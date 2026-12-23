import XCTest
import Network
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

    func test_SET12_onlySuccessfulBackupsAreCounted() {
        let storage = ConfigurationStorage(baseDirectory: dir)
        let before = storage.totalTransferCount
        defer { storage.totalTransferCount = before }
        for success in [true, false, false] {
            storage.appendHistory(TransferHistoryEntry(
                configId: nil, configName: "x", startedAt: Date(), endedAt: Date(), success: success,
                sources: [], destinations: [], results: [],
                options: TransferOptionsSnapshot(config: BackupConfiguration(), presetName: nil),
                hashListPath: nil), retentionLimit: 0)
        }
        XCTAssertEqual(storage.totalTransferCount - before, 1)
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
