import XCTest
@testable import FilmCan

/// A mark, a credit or a "Complete" speaks of one card, one set of clips and one drive.
@MainActor
final class CardProofScopeTests: XCTestCase {
    private var tmp: URL!
    private var suite = ""
    private var defaults: UserDefaults!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("proofscope-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        suite = "proofscope-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        for case let p as String in fm.enumerator(atPath: tmp.path) ?? .init() { chmod(tmp.appendingPathComponent(p).path, 0o755) }
        try? fm.removeItem(at: tmp)
        defaults.removePersistentDomain(forName: suite)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private var card: URL { url("cards/A001") }
    private var dest: String { url("d").path }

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

    private func finishedRun(_ config: BackupConfiguration) async -> TransferViewModel {
        let vm = TransferViewModel(isBackgroundWorker: true, partialHeldStore: PartialHeldStore(defaults: defaults))
        await vm.startTransfer(config: config)
        XCTAssertEqual(vm.results.first?.success, true, "scene")
        return vm
    }

    private func entries(_ folder: URL) async -> [CardSeal.Entry] {
        await FileEnumerator.enumerateFiles(sources: [folder.path], preset: nil).entries
            .map { .init(relPath: $0.relativePath, size: $0.logicalSize, modified: $0.modified) }
    }

    private func state(requiring: [String] = []) async -> SealState {
        await CardSealService.evaluate(source: card, requiring: requiring, defaults: defaults)
    }

    private final class FirstPath: @unchecked Sendable {
        private let lock = NSLock()
        private var path: String?
        func isFirst(_ candidate: String) -> Bool {
            lock.withLock {
                if path == nil { path = candidate }
                return path == candidate
            }
        }
    }

    // MARK: Damage found while another card is in the reader

    private func swapCards() throws {
        try fm.moveItem(at: card, to: url("away"))
        try write("cards/A001/OTHER.mov")
    }

    private func swapBack() throws {
        try fm.removeItem(at: card)
        try fm.moveItem(at: url("away"), to: card)
    }

    func test_damageFoundWhileAnotherCardIsInTheReader_unmarksTheCardWhenItReturns() async throws {
        try write("cards/A001/a.mov")
        let mine = await entries(card)
        try await CardSealService.seal(source: card, entries: mine, preset: nil, destinationsVerified: ["/d"], mhlRef: nil)
        try swapCards()
        CardSealService.withdraw(
            source: card, holding: mine.map { MHLEntry(relPath: $0.relPath, size: $0.size, hash: "x", mtime: $0.modified) },
            destination: "/d", defaults: defaults)
        try swapBack()
        let back = await state()
        XCTAssertEqual(back, SealState.none)
    }

    func test_aFailingCardReplacedByAnotherSealedOne_losesItsOwnMark() async throws {
        try write("cards/A001/a.mov")
        let mine = await entries(card)
        try await CardSealService.seal(source: card, entries: mine, preset: nil, destinationsVerified: ["/d"], mhlRef: nil)
        try swapCards()
        let other = await entries(card)
        try await CardSealService.seal(source: card, entries: other, preset: nil, destinationsVerified: ["/d"], mhlRef: nil)
        CardSealService.withdrawFailing(source: card, entries: mine, defaults: defaults)
        try swapBack()
        let back = await state()
        XCTAssertEqual(back, SealState.none)
    }

    func test_aFailingCardPulled_whileOneDriveWasRefused_losesItsMarkWhenItReturns() async throws {
        try write("cards/A001/a.mov")
        try write("cards/A001/b.mov")
        _ = await finishedRun(try movie(["d"]))
        let before = await CardSealService.evaluate(source: card)
        XCTAssertEqual(before, .sealed, "scene")
        var config = try movie(["e", "f"])
        config.destinationCopyMode = .sequential
        chmod(url("f").path, 0o555)
        let from = card, to = url("away")
        // The first clip read fails for good; the card is pulled at the next one.
        let first = FirstPath()
        let vm = TransferViewModel(isBackgroundWorker: true, partialHeldStore: PartialHeldStore(defaults: defaults))
        vm._testAdjustConfig = {
            $0._testSourceReadAttempt = { path, _, _ in
                if first.isFirst(path) { throw POSIXError(.EIO) }
                try? FileManager.default.moveItem(at: from, to: to)
                throw POSIXError(.ENXIO)
            }
        }
        await vm.startTransfer(config: config)
        XCTAssertTrue(vm.results.contains { $0.sourceHealth.values.contains { $0.verdict == .unreliable } }, "scene")
        XCTAssertFalse(fm.fileExists(atPath: card.path), "scene")
        try fm.moveItem(at: to, to: from)
        let back = await CardSealService.evaluate(source: card)
        XCTAssertEqual(back, SealState.none)
    }

    // MARK: Clips added since the run

    func test_aClipAddedSinceTheBackup_endsCompleteAndTheCredit() async throws {
        try write("cards/A001/a.mov")
        let config = try movie(["d"])
        let vm = await finishedRun(config)
        try write("cards/A001/.DS_Store", 10)
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(vm.destinationsHolding(0, for: config.id), [dest], "what the Finder writes is no clip")
        XCTAssertFalse(vm.hidesFinishedRow(for: dest, configId: config.id))

        try write("cards/A001/DCIM/b.mov")
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(vm.destinationsHolding(0, for: config.id), [])
        XCTAssertTrue(vm.hidesFinishedRow(for: dest, configId: config.id))
    }

    func test_aClipReplacedByAnother_onALongCard_endsCompleteAndTheCredit() async throws {
        for i in 0..<25 { try write(String(format: "cards/A001/C%02d.mov", i), 2_000) }
        let config = try movie(["d"])
        let vm = await finishedRun(config)
        try fm.removeItem(at: url("cards/A001/C04.mov"))
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(vm.destinationsHolding(0, for: config.id), [dest], "a clip less is still all backed up")
        try write("cards/A001/C25.mov", 2_000)
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(vm.destinationsHolding(0, for: config.id), [])
        XCTAssertTrue(vm.hidesFinishedRow(for: dest, configId: config.id))
    }

    func test_whatMacOSWritesBesideAClip_isNoNewClip() async throws {
        try write("cards/A001/a.mov")
        let config = try movie(["d"])
        let vm = await finishedRun(config)
        try write("cards/A001/._a.mov", 4_096)
        try write("cards/A001/.apdisk", 10)
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(vm.destinationsHolding(0, for: config.id), [dest])
        XCTAssertFalse(vm.hidesFinishedRow(for: dest, configId: config.id))
    }

    func test_aFileTheFiltersLeaveOut_addedSinceTheBackup_changesNothing() async throws {
        try write("cards/A001/a.mov")
        var preset = OrganizationPreset()
        preset.excludePatterns = ["*.txt"]
        let config = try movie(["d"])
        let vm = TransferViewModel(isBackgroundWorker: true, partialHeldStore: PartialHeldStore(defaults: defaults))
        await vm.startTransfer(config: config, organizationPresetOverride: preset)
        XCTAssertEqual(vm.results.first?.success, true, "scene")
        try write("cards/A001/notes.txt", 10)
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(vm.destinationsHolding(0, for: config.id), [dest])
    }

    func test_aClipAddedAfterAStoppedCopy_keepsWhatTheDriveHolds() async throws {
        try write("cards/A001/A1.MOV")
        try write("cards/A001/Z/A2.MOV")
        let config = try movie(["d"])
        try fm.createDirectory(at: url("d/A001/Z"), withIntermediateDirectories: true)
        chmod(url("d/A001/Z").path, 0o555)
        let vm = TransferViewModel(isBackgroundWorker: true, partialHeldStore: PartialHeldStore(defaults: defaults))
        await vm.startTransfer(config: config)
        XCTAssertEqual(vm.partialHeldBytes(for: config.id)[dest], 40_000, "scene")
        try write("cards/A001/A3.MOV")
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(vm.partialHeldBytes(for: config.id)[dest], 40_000)
    }

    // MARK: "Check data" in the history

    private func entry(_ vm: TransferViewModel, _ config: BackupConfiguration, startedAt: Date? = nil,
                       sources: [String]? = nil) throws -> TransferHistoryEntry {
        let result = try XCTUnwrap(vm.results.first)
        return TransferHistoryEntry(
            configId: config.id, configName: "", startedAt: startedAt ?? result.startTime, endedAt: Date(),
            success: true, sources: sources ?? config.sourcePaths, destinations: config.destinationPaths,
            results: [TransferResultRecord(from: result)],
            options: TransferOptionsSnapshot(config: config, presetName: nil))
    }

    func test_checkingAnOlderBackup_creditsNothingToTheCardSelectedNow() async throws {
        try write("cards/A001/a.mov")
        let config = try movie(["d"])
        let vm = await finishedRun(config)
        let older = try entry(vm, config, startedAt: Date(timeIntervalSinceNow: -86_400))
        vm.noteDataCheck(of: older, destination: url("e").path, confirmed: true)
        XCTAssertEqual(vm.verifiedDestinationsByConfig[config.id], [dest])
        let otherCard = try entry(vm, config, sources: [url("cards/B001").path])
        vm.noteDataCheck(of: otherCard, destination: url("e").path, confirmed: true)
        XCTAssertEqual(vm.verifiedDestinationsByConfig[config.id], [dest])
    }

    func test_checkingABackupAfterARelaunch_creditsNothing() async throws {
        try write("cards/A001/a.mov")
        let config = try movie(["d"])
        let run = try entry(await finishedRun(config), config)
        let relaunched = TransferViewModel(isBackgroundWorker: true, partialHeldStore: PartialHeldStore(defaults: defaults))
        relaunched.noteDataCheck(of: run, destination: dest, confirmed: true)
        XCTAssertEqual(relaunched.verifiedDestinationsByConfig[config.id] ?? [], [])
    }

    func test_checkingTheLastBackup_takesTheMarkAndGivesItBack() async throws {
        try write("cards/A001/a.mov")
        let config = try movie(["d"])
        let vm = await finishedRun(config)
        let run = try entry(vm, config)
        vm.noteDataCheck(of: run, destination: dest, confirmed: false)
        XCTAssertEqual(vm.verifiedDestinationsByConfig[config.id], [])
        vm.noteDataCheck(of: run, destination: dest, confirmed: true)
        XCTAssertEqual(vm.verifiedDestinationsByConfig[config.id], [dest])
    }

    // MARK: Another drive with the same name

    private func sealFor(_ volumes: [String: String], on dests: [String]) async throws {
        try write("cards/A001/a.mov")
        for d in dests { try fm.createDirectory(at: URL(fileURLWithPath: d), withIntermediateDirectories: true) }
        try await CardSealService.seal(source: card, entries: await entries(card), preset: nil,
                                       destinationsVerified: dests, destinationVolumes: volumes, mhlRef: nil)
    }

    func test_anotherDriveAtTheSamePath_isNotOneTheCardIsOn() async throws {
        let e = url("e").path
        try await sealFor([dest: "ANOTHER-DRIVE"], on: [dest, e])
        let both = await state(requiring: [dest, e])
        XCTAssertEqual(both, .elsewhere(on: [e], missing: [dest]))
        let one = await state(requiring: [dest])
        XCTAssertEqual(one, .elsewhere(on: [e], missing: [dest]))
        let known = await state(requiring: [e])
        XCTAssertEqual(known, .sealed, "a seal that does not know its drive counts as before")
    }

    func test_aCardOnlyOnAnotherDriveOfThatName_isNotMarked() async throws {
        try await sealFor([dest: "ANOTHER-DRIVE"], on: [dest])
        let asked = await state(requiring: [dest])
        XCTAssertEqual(asked, SealState.none)
    }

    func test_aRunRecordsItsDrives_andKeepsThoseOfTheEarlierRun() async throws {
        let id = try XCTUnwrap(DriveUtilities.volumeUUID(for: tmp.path), "scene")
        try await sealFor([url("old").path: "OLD-DRIVE"], on: [url("old").path])
        _ = await finishedRun(try movie(["d"]))
        let seal = try JSONDecoder().decode(CardSeal.self, from: Data(contentsOf: CardSealService.markerURL(for: card)))
        XCTAssertEqual(seal.destinationsVerified, [dest, url("old").path].sorted())
        XCTAssertEqual(seal.destinationVolumes, [dest: id, url("old").path: "OLD-DRIVE"])
        let now = await CardSealService.evaluate(source: card, requiring: [dest])
        XCTAssertEqual(now, .sealed)
    }
}
