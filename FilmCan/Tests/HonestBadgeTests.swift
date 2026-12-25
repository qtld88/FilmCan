import XCTest
@testable import FilmCan

/// The green "Backed up & verified" mark and the run's messages never claim more
/// than what was copied, and the mark follows the card.
@MainActor
final class HonestBadgeTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("honestbadge-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? fm.removeItem(at: tmp)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func exists(_ rel: String) -> Bool { fm.fileExists(atPath: url(rel).path) }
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

    private func preset(include: [String] = [], exclude: [String] = [], copyOnly: [String] = []) -> OrganizationPreset {
        var p = OrganizationPreset()
        p.includePatterns = include
        p.excludePatterns = exclude
        p.copyOnlyPatterns = copyOnly
        return p
    }

    private func run(_ preset: OrganizationPreset?, config: BackupConfiguration) async -> TransferViewModel {
        let vm = TransferViewModel(isBackgroundWorker: true)
        await vm.startTransfer(config: config, organizationPresetOverride: preset ?? OrganizationPreset())
        return vm
    }

    private func sealState() async -> SealState { await CardSealService.evaluate(source: card) }

    private func leftOutSentence(_ n: Int) -> String {
        LFPlural(n, "%lld file on %@ was left out by this movie's filters and has no copy from this backup.",
                 "%lld files on %@ were left out by this movie's filters and have no copy from this backup.", "A001")
    }

    // MARK: Filters

    func test_aCardCopiedInPartIsPartialAndTheRunSaysSo() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw")
        let vm = await run(preset(copyOnly: ["*.mov"]), config: try movie(["d"]))
        XCTAssertTrue(exists("d/A001/A.mov"))
        XCTAssertFalse(exists("d/A001/B.braw"))
        let result = try XCTUnwrap(vm.results.first)
        XCTAssertTrue(result.success)
        XCTAssertNil(result.errorMessage)
        XCTAssertTrue(result.warningMessage?.contains(leftOutSentence(1)) == true, "\(result.warningMessage ?? "nil")")
        XCTAssertTrue(leftOutSentence(1).contains("1") && leftOutSentence(1).contains("A001"))
        let state = await sealState()
        XCTAssertEqual(state, .partial(leftOut: 1))
    }

    func test_aSealMadeWithFiltersReadsPartialWithoutAnyMovie() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw"); try write("cards/A001/C.braw")
        try await CardSealService.seal(source: card, preset: preset(exclude: ["*.braw"]),
                                       destinationsVerified: [], mhlRef: nil)
        let state = await sealState()
        XCTAssertEqual(state, .partial(leftOut: 2))
    }

    /// Old seals may list files their own folder pattern now skips: those are covered.
    func test_filesAnOldSealCoversAreNotCountedAsLeftOut() async throws {
        try write("cards/A001/CLIPS/c.mov"); try write("cards/A001/PROXIES/p.mov")
        let everything = FileEnumerator.walk(sources: [card.path], preset: preset()).entries.map {
            CardSeal.Entry(relPath: $0.relativePath, size: $0.logicalSize, modified: $0.modified)
        }
        try await CardSealService.seal(source: card, entries: everything,
                                       preset: preset(exclude: ["*/PROXIES/", "*.braw"]),
                                       destinationsVerified: [], mhlRef: nil)
        let covered = await sealState()
        XCTAssertEqual(covered, .sealed)
        try write("cards/A001/CLIPS/B.braw")
        let state = await sealState()
        XCTAssertEqual(state, .partial(leftOut: 1))
    }

    func test_aLockedCardSealedWithAFilterReadsPartial() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw")
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: card.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: card.path) }
        do {
            try await CardSealService.seal(source: card, preset: preset(copyOnly: ["*.mov"]),
                                           destinationsVerified: [], mhlRef: nil)
            XCTFail("a locked card refuses the seal file")
        } catch {}
        XCTAssertTrue(CardSealService.sealIsOnlyInMemory(source: card))
        let state = await sealState()
        XCTAssertEqual(state, .partial(leftOut: 1))
    }

    func test_eachKindOfPatternIsCounted() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw")
        try write("cards/A001/PROXIES/p1.mov"); try write("cards/A001/PROXIES/p2.mov")
        try write("cards/A001/.DS_Store", 100)
        func count(_ p: OrganizationPreset) -> Int {
            FileEnumerator.walk(sources: [card.path], preset: p).leftOutByFilters[card.path] ?? 0
        }
        XCTAssertEqual(count(preset(include: ["*.mov"])), 1)
        XCTAssertEqual(count(preset(exclude: ["*.braw"])), 1)
        XCTAssertEqual(count(preset(copyOnly: ["*.braw"])), 3)
        XCTAssertEqual(count(preset(exclude: ["PROXIES/"])), 2)
        XCTAssertEqual(count(preset()), 0)
    }

    func test_aLooseFileLeftOutIsCountedButNotSystemClutter() throws {
        try write("loose/B.braw"); try write("loose/.DS_Store", 100)
        let found = FileEnumerator.walk(sources: [url("loose/B.braw").path, url("loose/.DS_Store").path],
                                        preset: preset(copyOnly: ["*.mov"]))
        XCTAssertEqual(found.leftOutByFilters, [url("loose/B.braw").path: 1])
        XCTAssertEqual(found.filteredOutSources, [url("loose/B.braw").path, url("loose/.DS_Store").path])
    }

    func test_systemClutterAloneStaysSealedWithoutWarning() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/.DS_Store", 100)
        try write("cards/A001/.Spotlight-V100/store.db", 100)
        let vm = await run(nil, config: try movie(["d"]))
        XCTAssertNil(vm.results.first?.warningMessage)
        let state = await sealState()
        XCTAssertEqual(state, .sealed)
    }

    func test_aPatternThatLeavesNothingOutStaysSealed() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/.DS_Store", 100)
        let vm = await run(preset(copyOnly: ["*.mov"]), config: try movie(["d"]))
        XCTAssertNil(vm.results.first?.warningMessage)
        let state = await sealState()
        XCTAssertEqual(state, .sealed)
    }

    func test_aFullSealIsKeptAfterAFilteredRun() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw")
        _ = await run(nil, config: try movie(["d1"]))
        let before = try Data(contentsOf: CardSealService.markerURL(for: card))
        let vm = await run(preset(copyOnly: ["*.mov"]), config: try movie(["d2"]))
        XCTAssertEqual(vm.results.first?.success, true)
        XCTAssertTrue(vm.results.first?.warningMessage?.contains(leftOutSentence(1)) == true)
        XCTAssertEqual(try Data(contentsOf: CardSealService.markerURL(for: card)), before)
        let state = await sealState()
        XCTAssertEqual(state, .sealed)
    }

    func test_aFullRunReplacesAPartialSeal() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw")
        _ = await run(preset(copyOnly: ["*.mov"]), config: try movie(["d1"]))
        let partial = await sealState()
        XCTAssertEqual(partial, .partial(leftOut: 1))
        _ = await run(nil, config: try movie(["d2"]))
        let full = await sealState()
        XCTAssertEqual(full, .sealed)
    }

    func test_aKeptFileAddedLaterBreaksAPartialSeal() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw")
        _ = await run(preset(copyOnly: ["*.mov"]), config: try movie(["d"]))
        try write("cards/A001/C.mov")
        let state = await sealState()
        XCTAssertEqual(state, .broken(added: ["C.mov"], missing: [], modified: []))
    }

    func test_ejectWarnsAboutAPartialCardAndSaysWhy() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw")
        try await CardSealService.seal(source: card, preset: preset(copyOnly: ["*.mov"]),
                                       destinationsVerified: [], mhlRef: nil)
        // A temporary folder is on the boot volume, which has no ejectable root.
        let unsealed = await VolumeEjectFlow.unsealedCards(among: [card.path], on: ["/card"],
                                                           volumeRoot: { _ in "/card" })
        XCTAssertEqual(unsealed, [card.path])
        let text = VolumeEjectFlow.unsealedMessage(unsealed, listed: 1, leftOut: [card.path: 1]).text
        XCTAssertFalse(text.contains(".."), text)
        let sentence = LFPlural(1, "The filters left %lld file of “%@” out of the backup.",
                                "The filters left %lld files of “%@” out of the backup.", "A001")
        XCTAssertTrue(text.contains(sentence), text)
    }

    func test_historyAndTheAlreadyBackedUpSheetCarryTheSentence() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw")
        let config = try movie(["d"])
        let filtered = preset(copyOnly: ["*.mov"])
        let first = await run(filtered, config: config)
        XCTAssertEqual(first.results.count, 1)
        let record = AppState.shared.storage.transferHistory.first { $0.configId == config.id }
        XCTAssertTrue(record?.results.first?.warningMessage?.contains(leftOutSentence(1)) == true,
                      "\(String(describing: record))")
        let again = await run(filtered, config: config)
        XCTAssertTrue(again.alreadyBackedUp?.warnings.contains { $0.contains(leftOutSentence(1)) } == true)
    }

    func test_sequentialCopyDoesNotDoubleTheCount() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw")
        var config = try movie(["d1", "d2"])
        config.destinationCopyMode = .sequential
        let vm = await run(preset(copyOnly: ["*.mov"]), config: config)
        XCTAssertEqual(vm.results.count, 2)
        for result in vm.results {
            XCTAssertEqual(result.warningMessage?.components(separatedBy: leftOutSentence(1)).count, 2,
                           "\(result.warningMessage ?? "nil")")
        }
        let state = await sealState()
        XCTAssertEqual(state, .partial(leftOut: 1))
        var a = RunPlan(); a.leftOutByFilters = ["/c": 1]
        var b = RunPlan(); b.leftOutByFilters = ["/c": 3]
        XCTAssertEqual(RunPlan.merged([a, b]).leftOutByFilters, ["/c": 3])
    }

    func test_aReportOfAFilteredRunIsNotVerified() async throws {
        try write("cards/A001/A.mov"); try write("cards/A001/B.braw")
        let config = try movie(["d"])
        let vm = await run(preset(copyOnly: ["*.mov"]), config: config)
        let result = try XCTUnwrap(vm.results.first)
        var plan = RunPlan()
        plan.leftOutByFilters = [card.path: 1]
        plan.files = [PlannedSourceFile(sourcePath: url("cards/A001/A.mov").path, rootPath: card.path,
                                        relPath: "A.mov", size: 40_000, modified: 0, isDirectoryRoot: true)]
        let report = BackupReport.build(result: result, config: config, plan: plan, appVersion: "1")
        XCTAssertFalse(report.verified)
        XCTAssertFalse(report.statusLine.contains("✓"), report.statusLine)
        plan.leftOutByFilters = [:]
        XCTAssertTrue(BackupReport.build(result: result, config: config, plan: plan, appVersion: "1").verified)
    }

    // MARK: The mark follows the card

    private final class Probe {
        var now: TimeInterval = 100
        var calls = 0
        var took: TimeInterval = 0
    }

    private func model(_ probe: Probe) -> CardSealBadgeModel {
        CardSealBadgeModel(clock: { probe.now }, evaluate: { url in
            probe.calls += 1
            probe.now += probe.took
            return await CardSealService.evaluate(source: url)
        })
    }

    private func sealedCard() async throws {
        try write("cards/A001/A.mov")
        try await CardSealService.seal(source: card, preset: nil, destinationsVerified: [], mhlRef: nil)
    }

    private let added = SealState.broken(added: ["B.mov"], missing: [], modified: [])

    func test_aPeriodicRefreshReadsAgainOnlyAfterTheDelay() async throws {
        try await sealedCard()
        let probe = Probe()
        let badge = model(probe)
        await badge.refresh(source: card.path, isCopying: false, forced: false)
        XCTAssertEqual(badge.state, .sealed)
        try write("cards/A001/B.mov")
        probe.now += 4.9
        await badge.refresh(source: card.path, isCopying: false, forced: false)
        XCTAssertEqual(probe.calls, 1)
        XCTAssertEqual(badge.state, .sealed)
        probe.now += 0.2
        await badge.refresh(source: card.path, isCopying: false, forced: false)
        XCTAssertEqual(probe.calls, 2)
        XCTAssertEqual(badge.state, added)
    }

    func test_aSlowReadWaitsTwentyTimesItsDuration() async throws {
        try await sealedCard()
        let probe = Probe()
        probe.took = 2
        let badge = model(probe)
        await badge.refresh(source: card.path, isCopying: false, forced: false)
        probe.now += 39
        await badge.refresh(source: card.path, isCopying: false, forced: false)
        XCTAssertEqual(probe.calls, 1)
        probe.now += 2
        await badge.refresh(source: card.path, isCopying: false, forced: false)
        XCTAssertEqual(probe.calls, 2)
    }

    func test_aForcedRefreshReadsAtOnce() async throws {
        try await sealedCard()
        let badge = model(Probe())
        await badge.refresh(source: card.path, isCopying: false, forced: false)
        try write("cards/A001/B.mov")
        await badge.refresh(source: card.path, isCopying: false, forced: true)
        XCTAssertEqual(badge.state, added)
    }

    func test_noReadDuringACopyAndAFreshOneAfterIt() async throws {
        try await sealedCard()
        let probe = Probe()
        let badge = model(probe)
        await badge.refresh(source: card.path, isCopying: false, forced: false)
        await badge.refresh(source: card.path, isCopying: true, forced: false)
        XCTAssertEqual(badge.state, .none)
        await badge.refresh(source: card.path, isCopying: true, forced: true)
        XCTAssertEqual(probe.calls, 1)
        XCTAssertEqual(badge.state, .none)
        // The run stopped or failed: the new file has no copy, the old green must not return.
        try write("cards/A001/B.mov")
        await badge.refresh(source: card.path, isCopying: false, forced: false)
        XCTAssertEqual(probe.calls, 2)
        XCTAssertEqual(badge.state, added)
    }

    /// Holds each evaluation until the test lets it go.
    private final class Gate {
        var waiting: [CheckedContinuation<SealState, Never>] = []
        var calls = 0
        func release(_ state: SealState) { waiting.removeFirst().resume(returning: state) }
    }

    private func gated(_ gate: Gate) -> CardSealBadgeModel {
        CardSealBadgeModel(clock: { 0 }, evaluate: { _ in
            gate.calls += 1
            return await withCheckedContinuation { gate.waiting.append($0) }
        })
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertTrue(condition())
    }

    func test_aResultForAnotherPathIsDropped() async throws {
        let gate = Gate()
        let badge = gated(gate)
        let first = Task { await badge.refresh(source: "/a", isCopying: false, forced: false) }
        try await until { gate.waiting.count == 1 }
        await badge.refresh(source: "/b", isCopying: false, forced: false)
        gate.release(.sealed)
        try await until { gate.waiting.count == 1 && gate.calls == 2 }
        XCTAssertEqual(badge.state, .none)
        gate.release(.partial(leftOut: 2))
        await first.value
        XCTAssertEqual(badge.state, .partial(leftOut: 2))
    }

    func test_aResultThatEndsAfterACopyStartedIsDropped() async throws {
        let gate = Gate()
        let badge = gated(gate)
        let first = Task { await badge.refresh(source: "/a", isCopying: false, forced: false) }
        try await until { gate.waiting.count == 1 }
        await badge.refresh(source: "/a", isCopying: true, forced: false)
        gate.release(.sealed)
        await first.value
        XCTAssertEqual(badge.state, .none)
        XCTAssertEqual(gate.calls, 1)
    }

    func test_twoForcedRequestsDuringAReadGiveOneMoreRead() async throws {
        let gate = Gate()
        let badge = gated(gate)
        let first = Task { await badge.refresh(source: "/a", isCopying: false, forced: false) }
        try await until { gate.waiting.count == 1 }
        await badge.refresh(source: "/a", isCopying: false, forced: true)
        await badge.refresh(source: "/a", isCopying: false, forced: true)
        XCTAssertEqual(gate.calls, 1)
        gate.release(.sealed)
        try await until { gate.calls == 2 && gate.waiting.count == 1 }
        XCTAssertEqual(badge.state, .sealed)
        gate.release(.partial(leftOut: 1))
        await first.value
        XCTAssertEqual(gate.calls, 2)
        XCTAssertEqual(badge.state, .partial(leftOut: 1))
    }
}
