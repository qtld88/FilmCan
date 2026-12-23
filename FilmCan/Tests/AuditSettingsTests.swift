import XCTest
import Network
import SwiftUI
@testable import FilmCan

/// Audit 2026-12-22, lot 6: settings and notifications. One test per finding, named by its ID.
@MainActor
final class AuditSettingsTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("audit-settings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    // MARK: SET-12

    func test_SET12_onlySuccessfulBackupsAreCounted() throws {
        let suite = "audit.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let storage = ConfigurationStorage(baseDirectory: dir, userDefaults: defaults)
        for success in [true, false, false] {
            storage.appendHistory(TransferHistoryEntry(
                configId: nil, configName: "x", startedAt: Date(), endedAt: Date(), success: success,
                sources: [], destinations: [], results: [],
                options: TransferOptionsSnapshot(config: BackupConfiguration(), presetName: nil),
                hashListPath: nil), retentionLimit: 0)
        }
        XCTAssertEqual(storage.totalTransferCount, 1)
    }

    // MARK: SET-07

    func test_SET07_aNameGivenToAGenericCardIsListed() {
        let film = UUID()
        let listed = RecognitionMemory.rolls(
            states: [:], movies: [(id: film, name: "Citizen K")],
            genericNames: [film.uuidString: ["U1|": "Untitled_01"]], mountedNames: ["U1": "Untitled"])
        XCTAssertEqual(listed.first?.rolls.map(\.rollName), ["Untitled_01"])
        XCTAssertEqual(listed.first?.rolls.first?.isGenericName, true)
        XCTAssertEqual(listed.first?.rolls.first?.driveName, "Untitled")
    }

    // MARK: SET-09

    func test_SET09_everyAccentIsReadable_asTextAndUnderText() {
        let panel = Color(hexString: AppearanceDefaults.panelHex)
        for hex in [AppearanceDefaults.accentKodak, AppearanceDefaults.accentFuji, AppearanceDefaults.accentSony,
                    AppearanceDefaults.accentRed, AppearanceDefaults.accentArri] {
            let accent = Color(hexString: hex)
            XCTAssertGreaterThanOrEqual(FilmCanTheme.contrast(FilmCanTheme.readable(accent, on: panel), panel), 4.5, hex)
            let best = max(FilmCanTheme.contrast(.black, accent), FilmCanTheme.contrast(.white, accent))
            XCTAssertGreaterThanOrEqual(best, 4.5, hex)
        }
        XCTAssertEqual(FilmCanTheme.contrast(.black, Color(hexString: "#015CA5")), 3.1, accuracy: 0.1)
    }

    // MARK: NOT-14

    func test_NOT14_onlyARefusalIsCalledBlocked() {
        XCTAssertTrue(NotificationService.isBlocked(.denied))
        XCTAssertFalse(NotificationService.isBlocked(.authorized))
        XCTAssertFalse(NotificationService.isBlocked(.notDetermined))
    }

    // MARK: QCK-17

    func test_QCK17_theMoviesOwnChoiceBeatsTheGuess_aHandPickedOneBeatsBoth() {
        var film = BackupConfiguration()
        film.name = "Film"
        let item = { (kind: SourceMediaKind) in QuickCopyFormModel.Item(path: "/v/ZOOM", isDirectory: true, kind: kind) }
        var form = QuickCopyFormModel(items: [item(.sound)])
        form.savedFilms = [film]
        form.selectFilm(film.id, drives: ([item(.camera)], []))
        XCTAssertEqual(form.items.map(\.kind), [.camera])
        form.setKind(.sound, for: "/v/ZOOM")
        form.selectFilm(film.id, drives: ([item(.camera)], []))
        XCTAssertEqual(form.items.map(\.kind), [.sound])
    }

    // MARK: NOT-15

    /// Answers each request on 127.0.0.1 with the next status of its script.
    private final class LocalServer {
        let listener: NWListener
        private var statuses: [Int]
        private(set) var hits = 0
        private let queue = DispatchQueue(label: "audit.local-server")

        init(statuses: [Int]) throws {
            self.statuses = statuses
            let parameters = NWParameters.tcp
            parameters.requiredInterfaceType = .loopback
            listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in self?.answer(connection) }
            let ready = DispatchSemaphore(value: 0)
            listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
            listener.start(queue: queue)
            _ = ready.wait(timeout: .now() + 5)
        }

        var url: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/hook" }

        private func answer(_ connection: NWConnection) {
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] _, _, _, _ in
                guard let self else { return }
                hits += 1
                let status = statuses.isEmpty ? 200 : statuses.removeFirst()
                let reply = "HTTP/1.1 \(status) X\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    private func post(to url: String, delays: [TimeInterval] = [0.05, 0.05]) async -> NtfyOutcome {
        let saved = WebhookService.retryDelays
        WebhookService.retryDelays = delays
        defer { WebhookService.retryDelays = saved }
        return await withCheckedContinuation { done in
            WebhookService.sendJSON(urlString: url, headers: [:], payload: ["a": 1]) { done.resume(returning: $0) }
        }
    }

    func test_NOT15_aPassingFailureIsRetried_aRefusalIsNot() async throws {
        let recovering = try LocalServer(statuses: [503, 200])
        let first = await post(to: recovering.url)
        XCTAssertEqual(first, .sent(status: 200))
        XCTAssertEqual(recovering.hits, 2)

        let refusing = try LocalServer(statuses: [401, 200])
        let second = await post(to: refusing.url)
        XCTAssertEqual(second, .httpFailure(status: 401, tokenWasSent: false))
        XCTAssertEqual(refusing.hits, 1)
    }

    func test_NOT15_theLastFailureIsKeptUntilAMessageArrives() throws {
        let suite = "audit.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        DeliveryLog.record(.httpFailure(status: 401, tokenWasSent: true), on: .webhook, defaults: defaults)
        XCTAssertTrue(try XCTUnwrap(defaults.string(forKey: DeliveryLog.key(.webhook))).contains("401"))
        XCTAssertNil(defaults.string(forKey: DeliveryLog.key(.ntfy)))
        DeliveryLog.record(.sent(status: 200), on: .webhook, defaults: defaults)
        XCTAssertNil(defaults.string(forKey: DeliveryLog.key(.webhook)))
    }

    // MARK: NOT-04

    func test_NOT04_aWebhookThatCannotWorkSaysWhy() async throws {
        let rejected = await post(to: "http://192.168.1.20:5678/webhook/x")
        XCTAssertEqual(rejected, .rejectedURL)
        XCTAssertTrue(rejected.webhookMessage.contains("https://"))
        let server = try LocalServer(statuses: [403])
        let refused = await post(to: server.url)
        XCTAssertEqual(refused, .httpFailure(status: 403, tokenWasSent: false))
        XCTAssertTrue(refused.webhookMessage.contains("403"))
    }

    // MARK: SET-02

    func test_SET02_everyWindowIsDark() {
        XCTAssertEqual(NSApp.appearance?.name, .darkAqua)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        XCTAssertEqual(window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), .darkAqua)
    }

    // MARK: SET-03, SET-08

    private final class FakeSecrets: SecretStore {
        var values: [String: String] = [:]
        var refuses = false
        func read(_ account: String) -> SecretRead {
            if refuses { return .refused(-25293) }
            return values[account].map(SecretRead.value) ?? .empty
        }
        func set(_ value: String, for account: String) -> Bool {
            if refuses { return false }
            values[account] = value
            return true
        }
        func delete(_ account: String) { values[account] = nil }
    }

    func test_SET03_aRefusalIsSaid_andIsNotAnEmptyField() {
        let store = FakeSecrets()
        XCTAssertNil(SecretField.load("k", store: store).problem)
        XCTAssertNil(SecretField.save("v", for: "k", store: store))
        XCTAssertEqual(SecretField.load("k", store: store).text, "v")
        store.refuses = true
        XCTAssertNotNil(SecretField.load("k", store: store).problem)
        XCTAssertNotNil(SecretField.save("v", for: "k", store: store))
    }

    func test_SET08_emptiedHeadersStayEmpty() {
        let store = FakeSecrets()
        store.values = ["webhookSecret": "OLD", "webhookHeaders": ""]
        SecretsMigration.moveWebhookSecretIntoHeaders(store: store)
        XCTAssertEqual(store.values["webhookHeaders"], "")
        XCTAssertNil(store.values["webhookSecret"])

        store.values = ["webhookSecret": "OLD"]
        store.refuses = true
        SecretsMigration.moveWebhookSecretIntoHeaders(store: store)
        XCTAssertEqual(store.values, ["webhookSecret": "OLD"])
    }
}
