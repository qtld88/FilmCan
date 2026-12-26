import XCTest
import Network
@testable import FilmCan

/// What counts as delivered, what is told when nothing leaves, and titles that match the text.
@MainActor
final class MessageDeliveryTests: XCTestCase {
    /// Answers each request with `reply`, or never when nil.
    private final class Server {
        let listener: NWListener
        private(set) var hits = 0
        private var open: [NWConnection] = []
        private let queue = DispatchQueue(label: "message.server")

        init(reply: String?) throws {
            let parameters = NWParameters.tcp
            parameters.requiredInterfaceType = .loopback
            listener = try NWListener(using: parameters)
            let ready = DispatchSemaphore(value: 0)
            listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                open.append(connection)
                connection.start(queue: queue)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] _, _, _, _ in
                    self?.hits += 1
                    guard let reply else { return }
                    connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
                }
            }
            listener.start(queue: queue)
            _ = ready.wait(timeout: .now() + 5)
        }

        var url: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/hook" }
    }

    private func post(to url: String) async -> NtfyOutcome {
        let saved = (WebhookService.retryDelays, WebhookService.answerTimeout)
        (WebhookService.retryDelays, WebhookService.answerTimeout) = ([0.05, 0.05], 1)
        defer { (WebhookService.retryDelays, WebhookService.answerTimeout) = saved }
        return await withCheckedContinuation { done in
            WebhookService.sendJSON(urlString: url, headers: [:], payload: ["a": 1]) { done.resume(returning: $0) }
        }
    }

    private func defaults() throws -> UserDefaults {
        let suite = "messages.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    func test_aRedirection_isNotADelivery() async throws {
        for place in ["https://elsewhere.example/login", "/hook/"] {
            let server = try Server(reply: "HTTP/1.1 302 Found\r\nLocation: \(place)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            let outcome = await post(to: server.url)
            XCTAssertEqual(outcome, .httpFailure(status: 302, tokenWasSent: false), place)
            XCTAssertTrue(outcome.webhookMessage.contains("another"), outcome.webhookMessage)
            XCTAssertEqual(server.hits, 1, place)
        }
    }

    func test_aSlowWebhook_getsTheMessageOnce() async throws {
        let server = try Server(reply: nil)
        let outcome = await post(to: server.url)
        XCTAssertEqual(outcome, .unanswered)
        XCTAssertEqual(server.hits, 1)

        let store = try defaults()
        DeliveryLog.record(outcome, on: .webhook, defaults: store)
        XCTAssertNil(store.string(forKey: DeliveryLog.key(.webhook)))
        XCTAssertNotNil(store.string(forKey: DeliveryLog.unansweredKey(.webhook)))
    }

    func test_quittingWithAMessageOnItsWay_waits_thenNotesIt() throws {
        let store = try defaults()
        XCTAssertFalse(PendingMessages.leaveBeforeQuitting(defaults: store) {})
        PendingMessages.begin(.webhook)
        let quit = expectation(description: "quit")
        XCTAssertTrue(PendingMessages.leaveBeforeQuitting(timeout: 0.1, defaults: store) { quit.fulfill() })
        wait(for: [quit], timeout: 5)
        PendingMessages.end(.webhook)
        XCTAssertNotNil(store.string(forKey: DeliveryLog.key(.webhook)))
        XCTAssertNil(store.string(forKey: DeliveryLog.key(.ntfy)))
    }

    func test_theMainWindow_tellsAFailureAndAMissingAddress() throws {
        let store = try defaults()
        XCTAssertEqual(DeliveryLog.problems(defaults: store), [])
        store.set(true, forKey: "webhookEnabled")
        XCTAssertEqual(DeliveryLog.problems(defaults: store).count, 1, "on without an address")
        store.set("https://a.example/hook", forKey: "webhookURL")
        XCTAssertEqual(DeliveryLog.problems(defaults: store), [])
        DeliveryLog.record(.httpFailure(status: 401, tokenWasSent: true), on: .webhook, defaults: store)
        XCTAssertTrue(try XCTUnwrap(DeliveryLog.problems(defaults: store).first).contains("401"))
        store.set(false, forKey: "webhookEnabled")
        XCTAssertEqual(DeliveryLog.problems(defaults: store), [], "a channel turned off says nothing")
        store.set(true, forKey: "ntfyEnabled")
        store.set(true, forKey: PhonePush.DefaultsKey.useCustomServer)
        XCTAssertEqual(DeliveryLog.problems(defaults: store).count, 1)
    }

    func test_aHeaderLineWithoutAColon_isPointedOut() {
        let text = "X-One: 1\n\nBearer abc\n: nothing"
        XCTAssertEqual(WebhookService.ignoredHeaderLines(in: text), [3, 4])
        XCTAssertEqual(WebhookService.parseHeaders(from: text), ["X-One": "1"])
    }

    // MARK: Wording

    private func result(_ destination: String = "/Volumes/SSD/Camera") -> TransferResult {
        var r = TransferResult(configurationName: "Film", destination: destination, startTime: Date(), endTime: Date())
        r.destinationResults = [DestResult(destinationPath: destination, displayName: "d", success: true, verifyMode: .fast)]
        return r
    }

    private func summary(_ r: TransferResult, among destinations: [String] = [],
                         ignored: Int = 0) -> NotificationSummaryBuilder.DestinationNotificationSummary {
        var c = BackupConfiguration(); c.name = "Film"; c.destinationPaths = destinations
        let settings = NotificationSettings(
            notifyOnComplete: true, notifyOnError: true, ntfyEnabled: false, ntfyURL: "",
            ntfyTitleTemplate: "{backupStatus}", ntfyMessageTemplate: "", webhookEnabled: false, webhookURL: "",
            webhookIncludeFullPaths: false)
        return NotificationSummaryBuilder.destinationSummary(
            sources: ["/Volumes/A001"], config: c, result: r, totalFiles: 1, totalBytes: 1,
            ignoredUnreadable: ignored, settings: settings)
    }

    func test_theTitleSaysThatThereIsSomethingToRead() {
        XCTAssertEqual(summary(result()).messageTitle, "Done.")
        XCTAssertFalse(summary(result()).needsAttention)
        XCTAssertEqual(summary(result(), ignored: 3).messageTitle, "Done, with warnings.")
        var alarming = result()
        alarming.alertMessage = "The card reads differently."
        XCTAssertEqual(summary(alarming, ignored: 3).messageTitle, "Done, check the card.")
        XCTAssertTrue(summary(alarming).needsAttention)

        func grouped(_ r: TransferResult) -> NotificationDispatcher.AggregatedMessage {
            NotificationDispatcher.aggregatedMessage(sources: ["/Volumes/A001"], config: BackupConfiguration(), results: [r])
        }
        XCTAssertTrue(grouped(alarming).title.hasSuffix("Done, check the card."), grouped(alarming).title)
        var reserved = result()
        reserved.warningMessage = "The list was not written."
        XCTAssertTrue(grouped(reserved).title.hasSuffix("Done, with warnings."))
        XCTAssertTrue(grouped(reserved).body.contains("The list was not written."))
        XCTAssertTrue(grouped(result()).title.hasSuffix(": Done"))
    }

    func test_twoFoldersOfOneNameOnOneDrive_areToldApart() {
        let places = ["/Volumes/SSD/Day 1/Camera", "/Volumes/SSD/Double/Camera"]
        XCTAssertTrue(summary(result(places[0]), among: places).body.contains("Day 1/Camera on SSD"))
        XCTAssertTrue(summary(result(places[1]), among: places).body.contains("Double/Camera on SSD"))
        XCTAssertEqual(NotificationSummaryBuilder.placeName(places[0], among: [places[0], "/Volumes/SSD_B/Camera"]), "Camera on SSD")
        XCTAssertEqual(NotificationSummaryBuilder.placeName("/Users/a/x/Camera", among: ["/Users/a/y/Camera"]), "x/Camera")
    }

    func test_aChineseSentence_givesNoFolderAway() {
        for (text, expected) in [("未找到来源：/Volumes/A001 X/DCIM", "未找到来源：DCIM"),
                                 ("无法读取/Volumes/A001/C1.MOV", "无法读取C1.MOV"),
                                 ("素材/A001/C1.MOV", "素材/A001/C1.MOV")] {
            XCTAssertEqual(NotificationSummaryBuilder.withoutFolders(text), expected)
        }
    }
}
