import XCTest
@testable import FilmCan

/// A check that finds a damaged clip while the card is not plugged in takes the card's
/// mark back when the card returns.
final class CardSealPendingWithdrawalTests: XCTestCase {
    private var tmp: URL!
    private var suite = ""
    private var defaults: UserDefaults!
    private let fm = FileManager.default

    override func setUp() async throws {
        tmp = fm.temporaryDirectory.appendingPathComponent("pendingseal-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        suite = "pendingseal-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? fm.removeItem(at: tmp)
    }

    private var card: URL { tmp.appendingPathComponent("A001") }
    private var away: URL { tmp.appendingPathComponent("unplugged") }

    private func sealedCard(on destinations: [String] = ["/d"]) async throws -> [MHLEntry] {
        try fm.createDirectory(at: card, withIntermediateDirectories: true)
        var file = card.appendingPathComponent("a.mov")
        try Data(repeating: 1, count: 100).write(to: file)
        // A rewritten file would otherwise give its previous date.
        file.removeAllCachedResourceValues()
        let date = try XCTUnwrap(file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        let modified = Int64(date.timeIntervalSince1970)
        try await CardSealService.seal(source: card,
                                       entries: [.init(relPath: "a.mov", size: 100, modified: modified)],
                                       preset: nil,
                                       destinationsVerified: destinations, mhlRef: nil)
        return [MHLEntry(relPath: "a.mov", size: 100, hash: "x", mtime: modified)]
    }

    private func checkWhileUnplugged(_ damaged: [MHLEntry], on destination: String = "/d") throws {
        try fm.moveItem(at: card, to: away)
        CardSealService.withdraw(source: card, holding: damaged, destination: destination, defaults: defaults)
        try fm.moveItem(at: away, to: card)
    }

    private func state() async -> SealState { await CardSealService.evaluate(source: card, defaults: defaults) }

    func test_theMarkIsTakenBackWhenTheCardReturns_andTheNoteIsUsedOnce() async throws {
        let damaged = try await sealedCard()
        try checkWhileUnplugged(damaged)
        let back = await state()
        XCTAssertEqual(back, SealState.none)
        XCTAssertFalse(fm.fileExists(atPath: CardSealService.markerURL(for: card).path))
        XCTAssertTrue(PendingSealWithdrawals(defaults: defaults).load().isEmpty)
    }

    func test_aSealMadeAfterTheCheck_isKept() async throws {
        let damaged = try await sealedCard()
        try checkWhileUnplugged(damaged)
        try await Task.sleep(nanoseconds: 20_000_000)
        _ = try await sealedCard()
        let back = await state()
        XCTAssertEqual(back, .sealed)
    }

    func test_aSealOfAnotherDriveOrAnotherClip_isKept() async throws {
        let damaged = try await sealedCard(on: ["/e"])
        try checkWhileUnplugged(damaged, on: "/d")
        try checkWhileUnplugged([MHLEntry(relPath: "other.mov", size: 100, hash: "x", mtime: nil)], on: "/e")
        let back = await state()
        XCTAssertEqual(back, .sealed)
    }

    func test_aCardFoundFailingThenPulled_losesItsMarkWhenItReturns() async throws {
        _ = try await sealedCard()
        let modified = try XCTUnwrap(card.appendingPathComponent("a.mov")
            .resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        try fm.moveItem(at: card, to: away)
        CardSealService.withdrawFailing(
            source: card,
            entries: [.init(relPath: "a.mov", size: 100, modified: Int64(modified.timeIntervalSince1970))],
            defaults: defaults)
        try fm.moveItem(at: away, to: card)
        let back = await state()
        XCTAssertEqual(back, SealState.none)
    }

    func test_theSameDamageFoundAgain_replacesItsNote() {
        let store = PendingSealWithdrawals(defaults: defaults)
        let first = Date(timeIntervalSince1970: 1_000), second = Date(timeIntervalSince1970: 2_000)
        for date in [first, second] {
            store.add(.init(source: "/c", destination: "/d", date: date,
                            damaged: (0..<30).map { .init(relPath: "\($0)", size: 1, mtime: nil) }))
        }
        store.add(.init(source: "/c", destination: "/e", date: first, damaged: [.init(relPath: "0", size: 1, mtime: nil)]))
        XCTAssertEqual(store.load().map(\.date), [second, first])
    }

    func test_onlyTheNewestTwoHundredNotes_areKept() {
        let store = PendingSealWithdrawals(defaults: defaults)
        for i in 0..<205 {
            store.add(.init(source: "/c/\(i)", destination: "/d", date: Date(),
                            damaged: (0..<30).map { .init(relPath: "\($0)", size: 1, mtime: nil) }))
        }
        let kept = store.load()
        XCTAssertEqual(kept.count, 200)
        XCTAssertEqual(kept.first?.source, "/c/5")
        XCTAssertEqual(kept.first?.damaged.count, 20)
    }
}
