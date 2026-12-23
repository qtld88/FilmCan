import XCTest
@testable import FilmCan

/// Audit 2026-12-22: what the messages of a run say. One test per finding, named by its ID.
@MainActor
final class AuditMessagesTests: XCTestCase {
    private func settings(ntfy: Bool = false, webhook: String = "", fullPaths: Bool = false) -> NotificationSettings {
        NotificationSettings(
            notifyOnComplete: false, notifyOnError: false, ntfyEnabled: ntfy, ntfyURL: ntfy ? webhook : "",
            ntfyTitleTemplate: "{source}'s backup to {destinations} for {movie} : {backupStatus}",
            ntfyMessageTemplate: NotificationSettings.defaultMessageTemplate,
            webhookEnabled: !webhook.isEmpty, webhookURL: webhook, webhookIncludeFullPaths: fullPaths)
    }

    private func config(_ destinations: [String]) -> BackupConfiguration {
        var c = BackupConfiguration()
        c.name = "Film"
        c.destinationPaths = destinations
        return c
    }

    private func result(_ destination: String, error: String? = nil, warning: String? = nil,
                        verify: VerifyMode = .fast, skipped: Int = 0) -> TransferResult {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var r = TransferResult(configurationName: "Film", destination: destination, startTime: start,
                               endTime: start.addingTimeInterval(5), success: error == nil,
                               errorMessage: error, warningMessage: warning,
                               filesTransferred: skipped > 0 ? 0 : 3, filesSkipped: skipped,
                               wasVerified: error == nil && verify != .off)
        r.destinationResults = [DestResult(destinationPath: destination, displayName: "d",
                                           success: error == nil, verifyMode: verify)]
        return r
    }

    private func summary(_ r: TransferResult, sources: [String] = ["/Volumes/A001"], destinations: [String],
                         ignored: Int = 0, fullPaths: Bool = false) -> NotificationSummaryBuilder.DestinationNotificationSummary {
        NotificationSummaryBuilder.destinationSummary(
            sources: sources, config: config(destinations), result: r, totalFiles: 3, totalBytes: 1_000,
            ignoredUnreadable: ignored, settings: settings(), fullPaths: fullPaths)
    }

    func test_NOT01_aMessageNamesOnlyItsOwnDrive_evenWithTheSavedDefaultTitle() {
        let s = summary(result("/Volumes/SSD_A"), destinations: ["/Volumes/SSD_A", "/Volumes/SSD_B"])
        XCTAssertEqual(s.messageTitle, "A001's backup to \"SSD_A\" for Film : Done.")
        XCTAssertFalse(s.messageBody.contains("SSD_B"), s.messageBody)
        XCTAssertFalse(s.messageBody.contains("No backup failed"), s.messageBody)
        XCTAssertEqual(s.fields["{destinations}"], "\"SSD_A\" and \"SSD_B\"")
    }

    func test_NOT03_twoFoldersOfTheSameNameAreToldApart() {
        let places = ["/Volumes/SSD_A/Rushes", "/Volumes/SSD_B/Rushes"]
        let texts = places.map { summary(result($0), destinations: places) }
        XCTAssertTrue(texts[0].body.contains("Rushes on SSD_A"), texts[0].body)
        XCTAssertTrue(texts[1].messageTitle.contains("Rushes on SSD_B"), texts[1].messageTitle)
        let v2 = NotificationDispatcher.aggregatedMessage(
            sources: ["/Volumes/A001"], config: config(places), results: places.map { result($0) })
        XCTAssertTrue(v2.body.contains("Rushes on SSD_A ✓, Rushes on SSD_B ✓"), v2.body)
    }

    func test_NOT07_fullPathsOnlyWhenAsked_errorIncluded() {
        let failed = result("/Volumes/BK/Rushes", error: "Source not found: /Volumes/A001/My clips/C 1.MOV")
        let names = summary(failed, destinations: ["/Volumes/BK/Rushes"])
        XCTAssertEqual(names.fields["{backupDetails}"], "Source not found: C 1.MOV")
        XCTAssertFalse((names.messageBody + names.messageTitle + names.fields.values.joined()).contains("/Volumes"))
        let full = summary(failed, destinations: ["/Volumes/BK/Rushes"], fullPaths: true)
        XCTAssertEqual(full.fields["{destination}"], "/Volumes/BK/Rushes")
        XCTAssertEqual(full.fields["{source}"], "/Volumes/A001")
        XCTAssertTrue(full.messageBody.contains("/Volumes/A001/My clips/C 1.MOV"), full.messageBody)
    }

    func test_NOT07_withoutFolders_leavesOrdinaryTextAlone() {
        for (text, expected) in [
            ("Cannot read \"/Volumes/A/x y/z.mov\" now", "Cannot read \"z.mov\" now"),
            ("/Volumes/A/a.mov and /Volumes/B/b.mov", "a.mov and b.mov"),
            ("3/4 files, see https://a.b/c/d", "3/4 files, see https://a.b/c/d"),
            ("Not enough space on \"BK\": needs 5 GB", "Not enough space on \"BK\": needs 5 GB")
        ] { XCTAssertEqual(NotificationSummaryBuilder.withoutFolders(text), expected) }
    }

    func test_NOT08_everyCardIsNamed() {
        let s = summary(result("/Volumes/BK"), sources: ["/Volumes/A001", "/Volumes/ZOOM"], destinations: ["/Volumes/BK"])
        XCTAssertTrue(s.body.contains("from A001 and ZOOM has been backed up"), s.body)
        XCTAssertEqual(s.fields["{sources}"], "\"A001\" and \"ZOOM\"")
        let twins = summary(result("/Volumes/BK"), sources: ["/Volumes/A/DCIM", "/Volumes/B/DCIM"], destinations: ["/Volumes/BK"])
        XCTAssertEqual(twins.fields["{source}"], "DCIM on A and DCIM on B")
    }

    func test_NOT10_theReserveIsAlwaysSaid() {
        let to = ["/Volumes/BK"]
        for s in [summary(result(to[0], verify: .off), destinations: to)] {
            XCTAssertTrue(s.messageBody.contains("not checked after the copy"), s.messageBody)
            XCTAssertTrue(s.body.contains("not checked after the copy"), s.body)
        }
        XCTAssertTrue(summary(result(to[0]), destinations: to, ignored: 2).body.contains("2 unreadable items were left out"))
        XCTAssertTrue(summary(result(to[0], warning: "The checksum list was not written."), destinations: to)
            .messageBody.contains("The checksum list was not written."))
        XCTAssertEqual(summary(result(to[0]), destinations: to).fields["{backupDetails}"],
                       "Every copied file was read back and checked.")
    }

    func test_NOT21_aStopIsNotAFailure_andSentencesRead() {
        let to = ["/Volumes/BK"]
        let stopped = summary(result(to[0], error: DestFailureReason.userCancel.displayMessage), destinations: to)
        XCTAssertFalse(stopped.messageBody.lowercased().contains("failed"), stopped.messageBody)
        let failed = summary(result(to[0], error: "Disk full"), destinations: to)
        XCTAssertTrue(failed.messageBody.contains("could not be backed up to BK (failed after 5s).\nDisk full"), failed.messageBody)
        let there = summary(result(to[0], skipped: 3), destinations: to)
        XCTAssertTrue(there.messageBody.contains("was already in place at BK."), there.messageBody)
    }

    // MARK: NOT-06

    private final class SlowStore: SecretStore {
        let answer = DispatchSemaphore(value: 0)
        private(set) var reads = 0
        func read(_ account: String) -> SecretRead { reads += 1; answer.wait(); return .value("X-Key: 1") }
        func set(_ value: String, for account: String) -> Bool { true }
        func delete(_ account: String) {}
    }

    func test_NOT06_sendingNeverWaitsForTheKeychain() {
        let store = SlowStore()
        let secrets = NotificationSecrets(store: store)
        let start = Date()
        NotificationDispatcher.sendWebhook(["a": 1], settings(webhook: "ftp://nowhere"), secrets: secrets)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)

        let pending = expectation(description: "still pending"), sent = expectation(description: "sent")
        PendingMessages.whenSent(timeout: 0.3) { XCTAssertEqual(store.reads, 1); pending.fulfill() }
        wait(for: [pending], timeout: 3)
        store.answer.signal()
        PendingMessages.whenSent(timeout: 5) { sent.fulfill() }
        wait(for: [sent], timeout: 3)
        XCTAssertEqual(secrets.value(NotificationSecrets.webhookHeaders), "X-Key: 1")
        XCTAssertEqual(store.reads, 1, "asked once per run, at its start")
        UserDefaults.standard.removeObject(forKey: DeliveryLog.key(.webhook))
    }

    // MARK: NOT-02

    func test_NOT02_anUnansweredQuestionIsAnnounced_anAnsweredOneIsNot() async throws {
        let saved = TransferViewModel.waitingAlertDelay
        defer { TransferViewModel.waitingAlertDelay = saved }
        TransferViewModel.waitingAlertDelay = 0.1
        let vm = TransferViewModel(isBackgroundWorker: true)
        var alerts: [String] = []
        vm.sendWaitingAlert = { alerts.append($0) }

        let first = Task { await vm.resolveUnreadable(paths: ["/a", "/b"]) }
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(alerts, ["2 items on the card cannot be read."])
        vm.resolveUnreadable(proceed: true)
        let proceed = await first.value
        XCTAssertTrue(proceed)

        TransferViewModel.waitingAlertDelay = 0.4
        let second = Task { await vm.resolveUnreadable(paths: ["/a"]) }
        try await Task.sleep(nanoseconds: 100_000_000)
        vm.resolveUnreadable(proceed: false)
        _ = await second.value
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(alerts.count, 1)
    }

    /// "Cancel" at the unreadable-files question is the user's choice, not a failure.
    func test_NOT17_cancelAtTheUnreadableQuestion_readsAsCancelled() {
        let rs = TransferViewModel.failedRunResults(
            error: CancellationError(), configName: "M", destinations: ["/Volumes/A", "/Volumes/B"], startedAt: Date())
        XCTAssertEqual(rs.map(\.destination), ["/Volumes/A", "/Volumes/B"])
        for r in rs {
            XCTAssertFalse(r.success)
            XCTAssertEqual(r.errorMessage, "Cancelled by user")
            XCTAssertEqual(r.destinationResults.first?.failureReason, .userCancel)
        }
    }

    /// A run the engine refuses: every card says why, none keeps "Estimating…".
    func test_HIS12_refusedRun_isSaidOnEveryCard() {
        let rows = ["/v/BK1", "/v/SMALL"].map { DestProgress(id: $0, displayName: $0, status: .active) }
        let results = TransferViewModel.failedRunResults(
            error: FanOutCopier.Error.insufficientSpace(destPath: "/v/SMALL", available: 1, required: 5),
            configName: "M", destinations: ["/v/BK1", "/v/SMALL"], startedAt: Date())
        let shown = TransferViewModel.rows(rows, afterRefusedRun: results).map { row -> String in
            guard case .failed(let reason) = row.status else { return "not failed" }
            XCTAssertEqual(InlineFanOutProgress.etaLabel(eta: nil, status: row.status), "—")
            return reason.displayMessage
        }
        XCTAssertTrue(shown[0].hasPrefix("Not started: Not enough space on"), shown[0])
        XCTAssertTrue(shown[1].hasPrefix("Not enough space on"), shown[1])

        let cancelled = TransferViewModel.failedRunResults(
            error: CancellationError(), configName: "M", destinations: ["/v/BK1"], startedAt: Date())
        XCTAssertEqual(TransferViewModel.rows([rows[0]], afterRefusedRun: cancelled).map(\.status), [.failed(.userCancel)])
        let alreadyLost = DestProgress(id: "/v/BK1", displayName: "", status: .failed(.driveDisconnected("BK1")))
        XCTAssertEqual(TransferViewModel.rows([alreadyLost], afterRefusedRun: results).map(\.status), [alreadyLost.status],
                       "a cause seen live is kept")
    }

    /// Nothing to copy, but a list still cannot be written: "Already backed up" says it, once.
    func test_VER08_alreadyBackedUp_keepsTheWarnings() {
        func result(_ dest: String, _ warning: String?) -> TransferResult {
            TransferResult(configurationName: "M", destination: dest, startTime: Date(), endTime: Date(),
                           success: true, warningMessage: warning)
        }
        XCTAssertEqual(TransferViewModel.warningsToShow([result("/a", "list not written"), result("/b", nil),
                                                         result("/c", "list not written")]), ["list not written"])
        XCTAssertEqual(TransferViewModel.warningsToShow([result("/a", nil)]), [])
    }

    // MARK: NOT-13

    func test_NOT13_webhookFieldsHaveTheDocumentedKeys_andTheOldOnes() {
        let sent = NotificationDispatcher.webhookFields(["{movie}": "Amélie", "{backupStatus}": "Done."])
        XCTAssertEqual(sent, ["movie": "Amélie", "{movie}": "Amélie", "backupStatus": "Done.", "{backupStatus}": "Done."])
    }
}
