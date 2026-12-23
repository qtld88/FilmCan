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
}
