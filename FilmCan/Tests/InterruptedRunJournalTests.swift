import XCTest
@testable import FilmCan

/// QA 2026-12-10 #15: a killed run left no history entry.
final class InterruptedRunJournalTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("journal-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func marker(_ name: String, at t: TimeInterval) -> InterruptedRunJournal.Marker {
        .init(configId: UUID(), configName: name, startedAt: Date(timeIntervalSince1970: t),
              sources: ["/Volumes/CARD"], destinations: ["/Volumes/A/m", "/Volumes/B/m"],
              options: TransferOptionsSnapshot(config: BackupConfiguration(), presetName: nil))
    }

    func test_finishedRun_leavesNothing() {
        let journal = InterruptedRunJournal(directory: dir)
        journal.end(journal.begin(marker("Done", at: 1000)))
        XCTAssertEqual(journal.takeLeftovers().count, 0)
    }

    func test_killedRun_becomesOneFailedEntry_perDestinationResult_onlyOnce() throws {
        let journal = InterruptedRunJournal(directory: dir)
        XCTAssertNotNil(journal.begin(marker("Older", at: 1000)))
        XCTAssertNotNil(journal.begin(marker("Killed", at: 2000)))
        let entries = journal.takeLeftovers()
        XCTAssertEqual(entries.map(\.configName), ["Killed", "Older"])
        let e = try XCTUnwrap(entries.first)
        XCTAssertFalse(e.success)
        XCTAssertEqual(e.results.map(\.destination), ["/Volumes/A/m", "/Volumes/B/m"])
        XCTAssertTrue(e.results.allSatisfy { !$0.success && !$0.wasVerified
            && $0.errorMessage == InterruptedRunJournal.interruptedMessage })
        XCTAssertEqual(journal.takeLeftovers().count, 0, "a marker is reported once")
    }

    func test_unreadableMarker_isRemovedWithoutEntry() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: dir.appendingPathComponent("x.json"))
        let journal = InterruptedRunJournal(directory: dir)
        XCTAssertEqual(journal.takeLeftovers().count, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [])
    }
}
