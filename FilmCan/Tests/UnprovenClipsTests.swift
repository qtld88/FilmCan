import XCTest
@testable import FilmCan

/// Counts how often a key was seen (read seams run on several threads).
private final class Tally: @unchecked Sendable {
    private let lock = NSLock(); private var seen: [String: Int] = [:]
    @discardableResult func count(_ key: String) -> Int { lock.withLock { seen[key, default: 0] += 1; return seen[key]! } }
    func value(_ key: String) -> Int { lock.withLock { seen[key, default: 0] } }
}
private final class Flag: @unchecked Sendable {
    private let lock = NSLock(); private var on = false
    func set() { lock.withLock { on = true } }
    var isSet: Bool { lock.withLock { on } }
}

/// A clip nobody proved (card failing, repair from a sibling, damage found by a data
/// check) must not be trusted by a later run.
@MainActor
final class UnprovenClipsTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("unproven-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws {
        for case let p as String in fm.enumerator(atPath: tmp.path) ?? .init() { lchmod(tmp.appendingPathComponent(p).path, 0o755) }
        try? fm.removeItem(at: tmp)
    }

    // MARK: Helpers

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    @discardableResult private func write(_ rel: String, _ n: Int = 40_000) throws -> Data {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(count: n); d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try d.write(to: url(rel)); return d
    }
    private func config(_ dests: [String], _ mode: VerifyMode = .fast, card: String = "A001") throws -> FanOutCopier.Configuration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        return FanOutCopier.Configuration(sources: [url(card).path],
            destinations: dests.map { DestWriter.Config(destPath: url($0).path, displayName: $0, verifyMode: mode, requiresFullFsync: false, chunkSize: nil) },
            verifyMode: mode, mhlBasePath: nil, dryRun: false)
    }
    private func movie(_ dests: [String], cards: [String] = ["A001"], mode: VerifyMode = .fast) throws -> BackupConfiguration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var c = BackupConfiguration()
        c.sourcePaths = cards.map { url($0).path }; c.destinationPaths = dests.map { url($0).path }
        c.logEnabled = false; c.reportEnabled = false; c.engineOptions.verificationMode = mode
        return c
    }
    private func run(_ c: BackupConfiguration) async -> TransferViewModel {
        let vm = TransferViewModel(isBackgroundWorker: true)
        // "Same card?" is answered yes: an unanswered prompt would hang the test.
        let yes = Task { while !Task.isCancelled {
            if vm.activeRollIdentityPrompt != nil { vm.submitRollIdentity(isResume: true) }
            try? await Task.sleep(nanoseconds: 10_000_000) } }
        defer { yes.cancel() }
        await vm.startTransfer(config: c); return vm
    }
    private func same(_ a: String, _ b: String) -> Bool { fm.contentsEqual(atPath: url(a).path, andPath: url(b).path) }
    private func seal(_ card: String = "A001") async -> SealState { await CardSealService.evaluate(source: url(card)) }
    private func notReread(_ folder: String) -> NotRereadLedger { NotRereadLedger.load(rollFolder: url(folder).path) }
    private func unverified(_ folder: String) -> UnverifiedLedger { UnverifiedLedger.load(rollFolder: url(folder).path) }
    private func damage(_ rel: String, at offset: Int = 20_000) throws {
        var bytes = try Data(contentsOf: url(rel)); bytes[offset] ^= 0xFF
        let h = try FileHandle(forWritingTo: url(rel)); try h.write(contentsOf: bytes); try h.close()
    }
    private func entry(_ r: TransferResultRecord, _ c: BackupConfiguration) -> TransferHistoryEntry {
        TransferHistoryEntry(configId: c.id, configName: c.name, startedAt: r.startTime, endedAt: Date(), success: true,
            sources: c.sourcePaths, destinations: c.destinationPaths, results: [r],
            options: TransferOptionsSnapshot(config: c, presetName: nil), hashListPath: r.hashListPath, hashRoots: r.hashRoots)
    }

    /// A hole the spot check of an 8 MiB "a.mov" never looks at.
    private func unsampledOffset(_ name: String, size: Int) -> Int64 {
        let windows = SpotCheck.plan(size: Int64(size), seed: SpotCheck.seed(name: name, size: Int64(size)))
        return (1..<8).map { Int64($0) << 20 }.first { !windows.contains($0) }! + 5
    }
    private func flip(at position: Int64, of name: String, reading n: Int, _ tally: Tally) -> SourceReads.ReadMutator {
        { path, offset, bytes in
            guard path.hasSuffix(name), offset <= position, position < offset + Int64(bytes.count),
                  tally.count(name) == n else { return }
            bytes[Int(position - offset)] ^= 0xFF
        }
    }

    // MARK: Card failing during a Fast run

    func test_clipsAcceptedBeforeTheCardFailed_areNotTrustedByTheNextRun() async throws {
        let size = 8 << 20
        try write("A001/a.mov", size); for i in 1...8 { try write("A001/m\(i).mov", size) }; try write("A001/z.mov", size)
        let tally = Tally()
        let badA = flip(at: unsampledOffset("a.mov", size: size), of: "a.mov", reading: 1, tally)
        let badZ = flip(at: 10, of: "z.mov", reading: 2, tally)
        var cfg = try config(["d"])
        cfg._testSourceReadMutate = { p, o, b in badA(p, o, b); badZ(p, o, b) }
        let copier = FanOutCopier(config: cfg)
        _ = try? await copier.run()
        XCTAssertEqual(copier.sourceHealth.values.map(\.verdict), [.unreliable], "scene: the card must be failing in run 1")
        XCTAssertTrue(fm.fileExists(atPath: url("d/A001/a.mov").path), "scene: a.mov missing")
        XCTAssertFalse(same("A001/a.mov", "d/A001/a.mov"), "scene: a.mov must be damaged")
        // Same card, another reader: healthy reads.
        let vm = await run(try movie(["d"]))
        let state = await seal()
        XCTAssertTrue(same("A001/a.mov", "d/A001/a.mov") || state != .sealed,
                      "damaged a.mov left on the drive, run success=\(vm.results.first?.success ?? false), card \(state)")
    }

    // MARK: Damage found by "Check data"

    func test_afterCheckDataFoundADamagedClip_aRerunDoesNotCallItSafe() async throws {
        let good = try write("A001/a.mov"); try write("A001/b.mov")
        let c = try movie(["d"])
        let first = await run(c)
        let record = TransferResultRecord(from: try XCTUnwrap(first.results.first))
        try damage("d/A001/a.mov")
        let check = HistoryDataCheck.run(entry: entry(record, c), result: record)
        XCTAssertEqual(check.mismatched, 1, "scene")
        first.noteDataCheck(of: url("d").path, confirmed: check.isConfirmed, for: c.id)
        // Only the rerun may put the mark back.
        try? fm.removeItem(at: CardSealService.markerURL(for: url("A001")))
        let vm = await run(c)
        let repaired = (try? Data(contentsOf: url("d/A001/a.mov"))) == good
        let state = await seal()
        XCTAssertTrue(repaired || state != .sealed,
                      "damaged a.mov stays on the drive, popup=\(vm.alreadyBackedUp != nil), card \(state)")
    }

    // MARK: Repair from a sibling drive

    /// Run 1: a.mov is read wrong, then the card cannot be read again. "good" notes it;
    /// "bad" is repaired from "good".
    private func repairedPair(damagedCopy: Bool = true,
                              beforeRepair: (() throws -> Void)? = nil) async throws -> SiblingRepairOutcome {
        let size = 8 << 20
        // "d.mov" comes after "a.mov" in the card's listing: a clip accepted before the card
        // turned out failing would be listed too.
        try write("A001/a.mov", size); try write("A001/d.mov", 40_000)
        try fm.createDirectory(at: url("bad/A001"), withIntermediateDirectories: true); chmod(url("bad/A001").path, 0o555)
        let hole = unsampledOffset("a.mov", size: size)
        let tally = Tally(), dead = Flag()
        var cfg = try config(["good", "bad"])
        cfg._testSourceReadMutate = { p, o, b in
            guard damagedCopy, p.hasSuffix("a.mov"), o <= hole, hole < o + Int64(b.count), tally.count("flip") == 1 else { return }
            b[Int(hole - o)] ^= 0xFF
        }
        cfg._testSourceReadAttempt = { p, o, attempt in
            guard p.hasSuffix("a.mov") else { return }
            if o == 0, attempt == 1, tally.count("open") > 1 { dead.set() }
            if dead.isSet { throw POSIXError(.EIO) }
        }
        let r = try await FanOutCopier(config: cfg).run()
        chmod(url("bad/A001").path, 0o755)
        let good = try XCTUnwrap(r.first { $0.destinationPath == url("good").path })
        let bad = try XCTUnwrap(r.first { $0.destinationPath == url("bad").path })
        XCTAssertTrue(good.success, "scene"); XCTAssertFalse(bad.success, "scene")
        XCTAssertEqual(same("A001/a.mov", "good/A001/a.mov"), !damagedCopy, "scene")
        XCTAssertEqual(notReread("good/A001").names, ["a.mov"], "scene")
        try beforeRepair?()
        return await RepairCoordinator.repairFromSibling(failed: bad, sibling: good)
    }

    func test_aRepairedDrive_stillAsksForTheSecondCardRead() async throws {
        let repair = try await repairedPair()
        XCTAssertTrue(repair.allOK, "scene: repair")
        let noted = notReread("bad/A001").names.sorted()
        // Control: with "good" alone the card is read again and refused.
        _ = await run(try movie(["good"]))
        let controlState = await seal()
        XCTAssertNotEqual(controlState, .sealed, "scene: control")
        let vm = await run(try movie(["bad"]))
        let state = await seal()
        XCTAssertTrue(same("A001/a.mov", "bad/A001/a.mov") || state != .sealed,
                      "damaged a.mov on the repaired drive, noted=\(noted), popup=\(vm.alreadyBackedUp != nil), card \(state)")
    }

    // MARK: Card health and the list of files to read again

    /// Card reads by file name during one engine run; `failing` makes the second read
    /// of z.mov return other bytes, so the card is judged failing.
    @discardableResult
    private func engine(_ dests: [String] = ["d"], _ mode: VerifyMode = .fast, failing: Bool = false,
                        reads: Tally = Tally(),
                        attempt: SourceReads.AttemptHook? = nil) async throws -> FanOutCopier {
        var cfg = try config(dests, mode)
        cfg._testSourceReadAttempt = { p, o, n in
            reads.count((p as NSString).lastPathComponent)
            try attempt?(p, o, n)
        }
        if failing { cfg._testSourceReadMutate = flip(at: 10, of: "z.mov", reading: 2, Tally()) }
        let copier = FanOutCopier(config: cfg)
        _ = try await copier.run()
        return copier
    }
    private func verdicts(_ c: FanOutCopier) -> [SourceHealth.Verdict] { c.sourceHealth.values.map(\.verdict) }
    private func hasNotRereadFile(_ folder: String = "d/A001") -> Bool {
        fm.fileExists(atPath: NotRereadLedger.url(rollFolder: url(folder).path).path)
    }

    func test_healthyFastRun_listsNothing_andTheNextRunReadsNothing() async throws {
        try write("A001/a.mov"); try write("A001/b.mov")
        let first = try await engine()
        XCTAssertEqual(verdicts(first), [.good])
        XCTAssertFalse(hasNotRereadFile())
        let reads = Tally()
        try await engine(reads: reads)
        XCTAssertEqual(reads.value("a.mov") + reads.value("b.mov"), 0)
        XCTAssertFalse(hasNotRereadFile())
    }

    func test_wornCard_listsNothing() async throws {
        try write("A001/a.mov"); try write("A001/z.mov")
        let copier = try await engine(attempt: { p, _, n in
            if p.hasSuffix("z.mov"), n == 1 { throw POSIXError(.EIO) }
        })
        XCTAssertEqual(verdicts(copier), [.suspect], "scene")
        XCTAssertFalse(hasNotRereadFile())
    }

    func test_afterAFailingRun_aHealthyRunReadsTheClipsAgainAndSeals() async throws {
        try write("A001/a.mov"); try write("A001/b.mov"); try write("A001/z.mov")
        let failing = try await engine(failing: true)
        XCTAssertEqual(verdicts(failing), [.unreliable], "scene")
        XCTAssertEqual(notReread("d/A001").names, ["a.mov", "b.mov", "z.mov"])
        let reads = Tally()
        try await engine(reads: reads)
        for name in ["a.mov", "b.mov", "z.mov"] { XCTAssertGreaterThan(reads.value(name), 0, name) }
        XCTAssertFalse(hasNotRereadFile())
        let vm = await run(try movie(["d"]))
        XCTAssertEqual(vm.results.first?.filesTransferred ?? 0, 0)
        let state = await seal()
        XCTAssertEqual(state, .sealed)
    }

    func test_aClipThatDiffers_isReported_thenForceRecopyReplacesItAndSeals() async throws {
        let size = 8 << 20
        try write("A001/a.mov", size); try write("A001/z.mov")
        var cfg = try config(["d"])
        let badA = flip(at: unsampledOffset("a.mov", size: size), of: "a.mov", reading: 1, Tally())
        let badZ = flip(at: 10, of: "z.mov", reading: 2, Tally())
        cfg._testSourceReadMutate = { p, o, b in badA(p, o, b); badZ(p, o, b) }
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertFalse(same("A001/a.mov", "d/A001/a.mov"), "scene")
        var c = try movie(["d"])
        let vm = await run(c)
        let said = (vm.alreadyBackedUp?.warnings ?? []) + vm.results.compactMap(\.alertMessage)
        XCTAssertTrue(said.contains { $0.contains("Force re-copy") }, "\(said)")
        var state = await seal()
        XCTAssertNotEqual(state, .sealed)
        c.forceRecopy = true
        _ = await run(c)
        XCTAssertTrue(same("A001/a.mov", "d/A001/a.mov"))
        XCTAssertFalse(hasNotRereadFile())
        state = await seal()
        XCTAssertEqual(state, .sealed)
    }

    func test_clipsSkippedFromAnEarlierRun_areListedWhenTheCardFailsLater() async throws {
        try write("A001/a.mov"); try write("A001/b.mov")
        try await engine()
        XCTAssertFalse(hasNotRereadFile(), "scene")
        try write("A001/z.mov")
        try await engine(failing: true)
        XCTAssertEqual(notReread("d/A001").names, ["a.mov", "b.mov", "z.mov"])
    }

    func test_paranoidRun_listsNoneOfTheFilesItCopied() async throws {
        try write("A001/a.mov"); try write("A001/z.mov")
        var cfg = try config(["d"], .paranoid)
        cfg._testSourceReadAttempt = { p, _, _ in if p.hasSuffix("z.mov") { throw POSIXError(.EIO) } }
        let copier = FanOutCopier(config: cfg)
        _ = try? await copier.run()
        XCTAssertEqual(verdicts(copier), [.unreliable], "scene")
        XCTAssertTrue(fm.fileExists(atPath: url("d/A001/a.mov").path), "scene")
        XCTAssertFalse(hasNotRereadFile())
    }

    /// One drive after the other: whichever pass sees the card fail, no drive keeps
    /// clips accepted on one read without listing them.
    func test_sequentialCopy_aCardFailingInOnePass_listsTheClipsOfEveryPass() async throws {
        for failingPass in [1, 2] {
            try write("A001/a.mov"); try write("A001/z.mov")
            var c = try movie(["d1", "d2"]); c.destinationCopyMode = .sequential
            let vm = TransferViewModel(isBackgroundWorker: true)
            let passes = Tally()
            vm._testAdjustConfig = { cfg in
                passes.count("pass")
                XCTAssertEqual(cfg.destinations.count, 1, "scene: sequential")
                guard passes.value("pass") == failingPass else { return }
                let reads = Tally()
                cfg._testSourceReadMutate = { path, offset, bytes in
                    guard path.hasSuffix("z.mov"), offset == 0, reads.count("z") == 2 else { return }
                    bytes[10] ^= 0xFF
                }
            }
            await vm.startTransfer(config: c)
            XCTAssertEqual(passes.value("pass"), 2, "scene")
            for d in ["d1", "d2"] {
                XCTAssertTrue(notReread("\(d)/A001").names.contains("a.mov"), "pass \(failingPass), \(d)")
            }
            _ = await run(try movie(["d1"]))
            XCTAssertFalse(notReread("d1/A001").names.contains("a.mov"), "read again by the next run")
            for d in ["A001", "d1", "d2"] { try fm.removeItem(at: url(d)) }
        }
    }

    /// The other drive's pass never started: the good drive's report still says what the filters left out.
    func test_sequentialCopy_aDriveThatFailsEarly_doesNotHideTheLeftOutFiles() async throws {
        try write("A001/a.mov"); try write("A001/b.xyz")
        var c = try movie(["d1", "d2"]); c.destinationCopyMode = .sequential; c.reportEnabled = true
        chmod(url("d2").path, 0o555)
        var preset = OrganizationPreset(); preset.excludePatterns = ["*.xyz"]
        let vm = TransferViewModel(isBackgroundWorker: true)
        await vm.startTransfer(config: c, organizationPresetOverride: preset)
        XCTAssertEqual(vm.results.filter(\.success).count, 1, "scene")
        var json: URL?
        for _ in 0..<200 where json == nil {
            json = fm.enumerator(at: url("d1"), includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }
                .first { $0.pathExtension == "json" && !$0.path.contains("/.filmcan/") }
            if json == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        }
        let report = try JSONSerialization.jsonObject(with: Data(contentsOf: XCTUnwrap(json))) as? [String: Any]
        XCTAssertEqual(report?["success"] as? Bool, true, "scene")
        XCTAssertEqual(report?["verified"] as? Bool, false)
    }

    func test_sequentialCopy_ofAHealthyCard_listsNothing() async throws {
        try write("A001/a.mov")
        var c = try movie(["d1", "d2"]); c.destinationCopyMode = .sequential
        _ = await run(c)
        XCTAssertFalse(hasNotRereadFile("d1/A001") || hasNotRereadFile("d2/A001"))
        let state = await seal()
        XCTAssertEqual(state, .sealed)
    }

    /// The card fails while the run still plans, then the run stops before any copy.
    func test_aRunStoppedWhilePlanning_stillListsTheClipsOfAFailingCard() async throws {
        try write("A001/a.mov"); try write("A001/m.mov"); try write("A001/n.mov")
        try write("A001/z.mov")   // never looked at
        try await engine()
        for name in ["m.mov", "n.mov"] {   // another date: the card is read while planning
            try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: name == "m.mov" ? -500_000 : -900_001)],
                                 ofItemAtPath: url("A001/\(name)").path)
        }
        var cfg = try config(["d"])
        let stop = Flag()
        cfg.sourceReadPolicy = SourceReadPolicy(pauses: [0, 0, 0, 0], slowReadSeconds: 60)
        cfg._testSourceReadAttempt = { path, _, _ in
            if path.hasSuffix("m.mov") { throw POSIXError(.EIO) }
            if path.hasSuffix("n.mov") { stop.set() }
        }
        cfg.shouldCancel = { stop.isSet }
        let copier = FanOutCopier(config: cfg)
        do { _ = try await copier.run(); XCTFail("scene: the run must stop") } catch {}
        XCTAssertEqual(verdicts(copier), [.unreliable], "scene")
        XCTAssertTrue(notReread("d/A001").names.isSuperset(of: ["a.mov", "n.mov", "z.mov"]))
    }

    // MARK: A damaged copy under a counter name

    func test_aDamagedNumberedCopy_neverSendsItsClipOverTheOtherCardsClip() async throws {
        let first = try write("one/C1.MOV"), second = try write("two/C1.MOV")
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -90_061)], ofItemAtPath: url("one/C1.MOV").path)
        func flat(_ card: String, _ mode: VerifyMode) throws -> FanOutCopier.Configuration {
            var c = try config(["d"], mode, card: card)
            c.copyFolderContents = true; c.duplicatePolicy = .increment; return c
        }
        for mode in [VerifyMode.fast, .off] {
            _ = try await FanOutCopier(config: try flat("one", .fast)).run()
            _ = try await FanOutCopier(config: try flat("two", .fast)).run()
            let numbered = try XCTUnwrap(try fm.contentsOfDirectory(atPath: url("d").path)
                .first { $0.hasPrefix("C1") && $0 != "C1.MOV" }, "scene")
            XCTAssertEqual(try Data(contentsOf: url("d/\(numbered)")), second, "scene")
            try damage("d/\(numbered)")
            try UnverifiedLedger.addDamaged([numbered], rollFolder: url("d").path)
            for _ in 1...2 { _ = try await FanOutCopier(config: try flat("two", mode)).run() }
            XCTAssertEqual(try Data(contentsOf: url("d/C1.MOV")), first, "\(mode): the other card's clip is gone")
            let copies = try fm.contentsOfDirectory(atPath: url("d").path).filter { $0.hasPrefix("C1") }
            XCTAssertEqual(try copies.filter { try Data(contentsOf: url("d/\($0)")) == second }.count, 1,
                           "\(mode): copied again once: \(copies)")
            try fm.removeItem(at: url("d"))
        }
    }

    // MARK: Repair

    func test_repairedDrive_healthyCard_readsThatClipOnlyThenSeals() async throws {
        let repair = try await repairedPair(damagedCopy: false)
        XCTAssertTrue(repair.allOK, "scene")
        XCTAssertEqual(notReread("bad/A001").names, ["a.mov"])
        let reads = Tally()
        try await engine(["bad"], reads: reads)
        XCTAssertGreaterThan(reads.value("a.mov"), 0)
        XCTAssertEqual(reads.value("d.mov"), 0)
        XCTAssertFalse(hasNotRereadFile("bad/A001"))
        _ = await run(try movie(["bad"]))
        let state = await seal()
        XCTAssertEqual(state, .sealed)
    }

    func test_repairFromASiblingWithoutAList_createsNone() async throws {
        try write("A001/a.mov")
        try fm.createDirectory(at: url("bad/A001"), withIntermediateDirectories: true); chmod(url("bad/A001").path, 0o555)
        let r = try await FanOutCopier(config: try config(["good", "bad"])).run()
        chmod(url("bad/A001").path, 0o755)
        let good = try XCTUnwrap(r.first { $0.destinationPath == url("good").path })
        let bad = try XCTUnwrap(r.first { $0.destinationPath == url("bad").path })
        let repair = await RepairCoordinator.repairFromSibling(failed: bad, sibling: good)
        XCTAssertTrue(repair.allOK, "scene")
        XCTAssertFalse(hasNotRereadFile("bad/A001"))
    }

    func test_repair_whenTheListCannotBeSaved_writesNoChecksumList() async throws {
        let repair = try await repairedPair(damagedCopy: false, beforeRepair: {
            let hidden = self.url("bad/A001/.filmcan")
            try self.fm.createDirectory(at: hidden, withIntermediateDirectories: true)
            chmod(hidden.path, 0o555)
        })
        XCTAssertNotNil(repair.listProblem)
        let lists = (try? fm.contentsOfDirectory(atPath: url("bad/A001/ascmhl").path)) ?? []
        XCTAssertEqual(lists.filter { $0.hasSuffix(".mhl") }, [])
    }

    // MARK: Damage found by a data check

    /// Copies A001 (a.mov, b.mov) to "d" and returns the run's history record.
    private func copied(_ mode: VerifyMode = .fast) async throws -> (BackupConfiguration, TransferResultRecord) {
        try write("A001/a.mov"); try write("A001/b.mov")
        let c = try movie(["d"], mode: mode)
        let vm = await run(c)
        return (c, TransferResultRecord(from: try XCTUnwrap(vm.results.first)))
    }
    private func check(_ c: BackupConfiguration, _ record: TransferResultRecord) -> HistoryDataCheck {
        HistoryDataCheck.run(entry: entry(record, c), result: record)
    }

    func test_checkData_takesTheMarkBack_andTheNextRunCopiesTheClipAgain() async throws {
        let (c, record) = try await copied()
        var state = await seal()
        XCTAssertEqual(state, .sealed, "scene")
        try damage("d/A001/a.mov")
        let found = check(c, record)
        XCTAssertEqual(found.mismatchedNames, ["A001/a.mov"])
        XCTAssertFalse(found.notNoted)
        XCTAssertTrue(found.lines.contains { $0.contains("A001/a.mov") }, "\(found.lines)")
        XCTAssertEqual(unverified("d/A001").damaged, ["a.mov"])
        state = await seal()
        XCTAssertEqual(state, SealState.none)
        let vm = await run(c)
        XCTAssertEqual(vm.results.first?.filesTransferred, 1)
        XCTAssertTrue(same("A001/a.mov", "d/A001/a.mov"))
        XCTAssertTrue(unverified("d/A001").damaged.isEmpty)
        state = await seal()
        XCTAssertEqual(state, .sealed)
    }

    func test_checkData_missingClip_takesTheMarkBack_withoutANote() async throws {
        let (c, record) = try await copied()
        try fm.removeItem(at: url("d/A001/a.mov"))
        let found = check(c, record)
        XCTAssertEqual(found.missingNames, ["A001/a.mov"])
        XCTAssertTrue(unverified("d/A001").damaged.isEmpty)
        let state = await seal()
        XCTAssertEqual(state, SealState.none)
    }

    func test_verifyData_namesTheClip_takesTheMarkBack_andTheNextRunCopiesIt() async throws {
        let (c, _) = try await copied()
        let again = await run(c)
        let info = try XCTUnwrap(again.alreadyBackedUp)
        try damage("d/A001/a.mov")
        let found = await again.verifyAlreadyBackedUp(info)
        XCTAssertEqual(found.mismatchedNames, ["A001/a.mov"])
        XCTAssertEqual(found.failedDestinations, [url("d").path])
        XCTAssertEqual(unverified("d/A001").damaged, ["a.mov"])
        var state = await seal()
        XCTAssertEqual(state, SealState.none)
        _ = await run(c)
        XCTAssertTrue(same("A001/a.mov", "d/A001/a.mov"))
        XCTAssertTrue(unverified("d/A001").damaged.isEmpty)
        state = await seal()
        XCTAssertEqual(state, .sealed)
    }

    func test_verificationOff_copiesOnlyTheDamagedClipAgain() async throws {
        let (c, record) = try await copied(.off)
        try damage("d/A001/a.mov")
        XCTAssertEqual(check(c, record).mismatched, 1, "scene")
        let listed = unverified("d/A001").names
        let vm = await run(c)
        XCTAssertEqual(vm.results.first?.filesTransferred, 1)
        XCTAssertEqual(vm.results.first?.filesSkipped, 1)
        XCTAssertTrue(same("A001/a.mov", "d/A001/a.mov"))
        XCTAssertTrue(unverified("d/A001").damaged.isEmpty)
        XCTAssertTrue(unverified("d/A001").names.isSuperset(of: listed), "nothing else was compared")
    }

    func test_ledgerWithoutTheDamagedKey_stillLoads() throws {
        let file = UnverifiedLedger.url(rollFolder: url("r").path)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"schemaVersion":1,"allUnverified":false,"names":["a.mov"]}"#.utf8).write(to: file)
        XCTAssertEqual(unverified("r"), UnverifiedLedger(allUnverified: false, names: ["a.mov"]))
    }

    func test_anotherCardAtTheSamePath_keepsItsMark() async throws {
        let (c, record) = try await copied()
        try fm.removeItem(at: url("A001"))
        try write("A001/a.mov", 50_000); try write("A001/b.mov", 50_000)
        try await CardSealService.seal(
            source: url("A001"),
            entries: ["a.mov", "b.mov"].map { CardSeal.Entry(relPath: $0, size: 50_000, modified: modified("A001/\($0)")) },
            preset: nil, destinationsVerified: [url("d").path], mhlRef: nil)
        try damage("d/A001/a.mov")
        XCTAssertEqual(check(c, record).mismatched, 1, "scene")
        let state = await seal()
        XCTAssertEqual(state, .sealed)
    }

    func test_unreadableClip_isNotNoted_andTheMarkStays() async throws {
        let (c, record) = try await copied()
        chmod(url("d/A001/a.mov").path, 0)
        let found = check(c, record)
        XCTAssertEqual(found.unread, 1, "scene")
        XCTAssertTrue(unverified("d/A001").damaged.isEmpty)
        let state = await seal()
        XCTAssertEqual(state, .sealed)
    }

    func test_readOnlyCard_theWithdrawnMarkIsNotShown_untilANewSeal() async throws {
        let (c, record) = try await copied()
        chmod(url("A001/.filmcan").path, 0o555)
        try damage("d/A001/a.mov")
        _ = check(c, record)
        XCTAssertTrue(fm.fileExists(atPath: CardSealService.markerURL(for: url("A001")).path), "scene")
        var state = await seal()
        XCTAssertEqual(state, SealState.none)
        chmod(url("A001/.filmcan").path, 0o755)
        _ = await run(c)
        state = await seal()
        XCTAssertEqual(state, .sealed)
    }

    func test_driveRefusingTheNote_isSaid() async throws {
        let (c, record) = try await copied()
        try damage("d/A001/a.mov")
        try fm.createDirectory(at: url("d/A001/.filmcan"), withIntermediateDirectories: true)
        chmod(url("d/A001/.filmcan").path, 0o555)
        let found = check(c, record)
        XCTAssertTrue(found.notNoted)
        XCTAssertTrue(found.lines.contains { $0.contains("Force re-copy") }, "\(found.lines)")
    }

    func test_longListsOfNames_areCut() {
        let lines = HashListVerifier.damageLines(different: (1...13).map { "A001/c\($0).mov" }, missing: [], notNoted: false)
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].contains("A001/c10.mov"))
        XCTAssertFalse(lines[0].contains("A001/c11.mov"))
        XCTAssertTrue(lines[0].contains("and 3 more"))
    }

    private func modified(_ rel: String) -> Int64 {
        let date = (try? fm.attributesOfItem(atPath: url(rel).path))?[.modificationDate] as? Date
        return Int64(date?.timeIntervalSince1970 ?? 0)
    }
}
