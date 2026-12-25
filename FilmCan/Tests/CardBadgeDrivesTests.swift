import XCTest
@testable import FilmCan

/// The green mark on a card speaks of the drives the movie asks for, and never outlives
/// a card found failing.
@MainActor
final class CardBadgeDrivesTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("badgedrives-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        for case let p as String in fm.enumerator(atPath: tmp.path) ?? .init() { lchmod(tmp.appendingPathComponent(p).path, 0o755) }
        try? fm.removeItem(at: tmp)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private var card: URL { url("cards/A001") }

    private func write(_ rel: String, _ n: Int = 40_000) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((0..<n).map { _ in UInt8.random(in: 0...255) }).write(to: url(rel))
    }

    private func movie(_ dests: [String]) throws -> BackupConfiguration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var c = BackupConfiguration()
        c.sourcePaths = [card.path]
        c.destinationPaths = dests.map { url($0).path }
        c.logEnabled = false
        c.reportEnabled = false
        return c
    }

    private func run(_ dests: [String], reading: SourceReads.AttemptHook? = nil) async throws -> TransferViewModel {
        let vm = TransferViewModel(isBackgroundWorker: true)
        vm._testAdjustConfig = { $0._testSourceReadAttempt = reading }
        await vm.startTransfer(config: try movie(dests))
        return vm
    }

    private func state(requiring dests: [String] = []) async -> SealState {
        await CardSealService.evaluate(source: card, requiring: dests.map { url($0).path })
    }

    func test_aFailedSecondDrive_leavesTheCardNotGreenForIt() async throws {
        try write("cards/A001/a.mov")
        _ = try await run(["d"])
        try fm.createDirectory(at: url("e/A001"), withIntermediateDirectories: true)
        chmod(url("e/A001").path, 0o555)
        let vm = try await run(["d", "e"])
        XCTAssertEqual(vm.results.first { $0.destination == url("e").path }?.success, false, "scene")
        let both = await state(requiring: ["d", "e"])
        XCTAssertEqual(both, .elsewhere(on: [url("d").path], missing: [url("e").path]))
        let first = await state(requiring: ["d"])
        XCTAssertEqual(first, .sealed)
        let unasked = await state()
        XCTAssertEqual(unasked, .sealed)
    }

    func test_aChangedCardIsSaidChangedRatherThanElsewhere() async throws {
        try write("cards/A001/a.mov")
        _ = try await run(["d"])
        try write("cards/A001/b.mov")
        let changed = await state(requiring: ["e"])
        XCTAssertEqual(changed, .broken(added: ["b.mov"], missing: [], modified: []))
    }

    func test_twoRunsToTwoDrives_addUp() async throws {
        try write("cards/A001/a.mov")
        _ = try await run(["d"])
        _ = try await run(["e"])
        let both = await state(requiring: ["d", "e"])
        XCTAssertEqual(both, .sealed)
    }

    func test_aSealOfOtherFiles_givesNoDriveToTheNewOne() async throws {
        try write("cards/A001/a.mov")
        _ = try await run(["d"])
        try write("cards/A001/b.mov")
        _ = try await run(["e"])
        let both = await state(requiring: ["d", "e"])
        XCTAssertEqual(both, .elsewhere(on: [url("e").path], missing: [url("d").path]))
    }

    func test_aCardFoundFailing_losesTheMarkOfAnEarlierRun() async throws {
        try write("cards/A001/a.mov")
        _ = try await run(["d"])
        let before = await state()
        XCTAssertEqual(before, .sealed, "scene")
        let vm = try await run(["e"]) { path, _, _ in
            if path.hasSuffix("a.mov") { throw POSIXError(.EIO) }
        }
        XCTAssertEqual(vm.results.first?.sourceHealth.values.first?.verdict, .unreliable, "scene")
        let after = await state()
        XCTAssertEqual(after, SealState.none)
    }

    func test_aCardOnlyDisconnected_keepsTheMarkOfAnEarlierRun() async throws {
        try write("cards/A001/a.mov")
        _ = try await run(["d"])
        let vm = try await run(["e"]) { path, _, _ in
            if path.hasSuffix("a.mov") { throw POSIXError(.ENXIO) }
        }
        XCTAssertEqual(vm.results.first?.sourceHealth.values.first?.disconnected, true, "scene")
        let after = await state()
        XCTAssertEqual(after, .sealed)
    }

    func test_theBadgeIsReadAgainAtOnceWhenTheTickedDrivesChange() async throws {
        try write("cards/A001/a.mov")
        _ = try await run(["d"])
        let badge = CardSealBadgeModel(clock: { 0 })
        await badge.refresh(source: card.path, isCopying: false, forced: false, requiring: [url("d").path])
        XCTAssertEqual(badge.state, .sealed)
        await badge.refresh(source: card.path, isCopying: false, forced: false,
                            requiring: [url("d").path, url("e").path])
        XCTAssertEqual(badge.state, .elsewhere(on: [url("d").path], missing: [url("e").path]))
        XCTAssertEqual(badge.elsewhereText, LF("Backed up on %@, not on %@", "d", "e"), "both folders are on one drive")
    }

    func test_theEjectQuestionNamesTheDriveThatIsMissing() async throws {
        try write("cards/A001/a.mov")
        _ = try await run(["d"])
        let asked = await VolumeEjectFlow.unsealedCards(
            among: [card.path], on: ["/card"], requiring: [url("e").path], volumeRoot: { _ in "/card" })
        XCTAssertEqual(asked, [card.path])
        let text = VolumeEjectFlow.unsealedMessage(
            asked, listed: 1, elsewhere: [card.path: (on: "SSD1", missing: "SSD2")]).text
        XCTAssertTrue(text.hasPrefix(LF("%@ is backed up on %@, not on %@.", "A001", "SSD1", "SSD2")), text)
    }

    func test_twoFoldersOfOneDrive_goByTheirFolderNames() {
        let same = CardSealService.driveLists(on: ["/Volumes/SSD/Day 1"], missing: ["/Volumes/SSD/Copy"])
        XCTAssertEqual([same.on, same.missing], ["Day 1", "Copy"])
        let apart = CardSealService.driveLists(on: ["/Volumes/SSD1/Day 1"], missing: ["/Volumes/SSD2/Day 1"])
        XCTAssertEqual([apart.on, apart.missing], ["SSD1", "SSD2"])
    }
}
