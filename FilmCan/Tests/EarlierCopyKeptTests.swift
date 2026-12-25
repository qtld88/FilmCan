import XCTest
import os
@testable import FilmCan

private actor Asked { var n = 0; func add(_ k: Int) { n += k } }
private final class Once: @unchecked Sendable {
    private let lock = NSLock(); private var seen: [String: Int] = [:]
    func count(_ key: String) -> Int { lock.withLock { seen[key, default: 0] += 1; return seen[key]! } }
    func total(_ key: String) -> Int { lock.withLock { seen[key, default: 0] } }
}

/// A good copy already on a drive survives until its replacement is proven, and only a
/// copy of the same clip is replaced without a question.
@MainActor
final class EarlierCopyKeptTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("earlier-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws {
        for case let p as String in fm.enumerator(atPath: tmp.path) ?? .init() { chmod(tmp.appendingPathComponent(p).path, 0o755) }
        try? fm.removeItem(at: tmp)
    }
    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func random(_ n: Int) -> Data { var d = Data(count: n); d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }; return d }
    @discardableResult private func write(_ rel: String, _ n: Int = 40_000, date: Date? = nil) throws -> Data {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        let d = random(n); try d.write(to: url(rel))
        if let date { try fm.setAttributes([.modificationDate: date], ofItemAtPath: url(rel).path) }
        return d
    }
    private func config(_ card: String, _ dests: [String], _ mode: VerifyMode = .fast) throws -> FanOutCopier.Configuration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        return FanOutCopier.Configuration(sources: [url(card).path],
            destinations: dests.map { DestWriter.Config(destPath: url($0).path, displayName: $0, verifyMode: mode, requiresFullFsync: false, chunkSize: nil) },
            verifyMode: mode, mhlBasePath: nil, dryRun: false)
    }

    // MARK: another clip is never replaced without a question

    func test_forceRecopy_asksBeforeReplacingAnotherClipOfTheSameSize() async throws {
        let old = try write("CARD/C0001.DNG", 4096, date: Date(timeIntervalSinceNow: -90_000))
        _ = try await FanOutCopier(config: try config("CARD", ["d"])).run()
        try write("CARD/C0001.DNG", 4096, date: Date())
        var cfg = try config("CARD", ["d"]); cfg.forceRecopy = true; cfg.duplicatePolicy = .ask
        let asked = Asked()
        cfg.duplicateResolver = { await asked.add($0.count); return [:] }
        let r = try await FanOutCopier(config: cfg).run()
        let n = await asked.n
        XCTAssertEqual(try Data(contentsOf: url("d/CARD/C0001.DNG")), old,
                       "yesterday's clip replaced, \(n) question, success=\(r.first?.success ?? false)")
    }

    func test_forceRecopy_simpleList_keepsTheOtherCardsClip() async throws {
        let first = try write("a/SONY/C0001.MP4", 30_000, date: Date(timeIntervalSinceNow: -90_000))
        try write("b/SONY/C0001.MP4", 50_000)
        func cfg(_ card: String) throws -> FanOutCopier.Configuration {
            var c = try config(card, ["d"]); c.copyFolderContents = true; c.hashListStyle = .simpleHidden
            c.forceRecopy = true; c.duplicatePolicy = .ask; return c
        }
        _ = try await FanOutCopier(config: try cfg("a/SONY")).run()
        XCTAssertEqual(try? Data(contentsOf: url("d/C0001.MP4")), first, "setup")
        let asked = Asked()
        var second = try cfg("b/SONY"); second.duplicateResolver = { await asked.add($0.count); return [:] }
        let r = try await FanOutCopier(config: second).run()
        let n = await asked.n
        XCTAssertEqual(try? Data(contentsOf: url("d/C0001.MP4")), first,
                       "the other card's clip replaced, \(n) question, success=\(r.first?.success ?? false)")
    }

    func test_staleSimpleList_neverReplacesAThirdCardsClip() async throws {
        try write("A001/C0001.MP4", 4_000, date: Date(timeIntervalSinceNow: -90_000))
        var cfg = try config("A001", ["d"]); cfg.hashListStyle = .simpleHidden
        _ = try await FanOutCopier(config: cfg).run()
        try fm.createDirectory(at: url("d/Jour 1"), withIntermediateDirectories: true)
        try fm.moveItem(at: url("d/A001"), to: url("d/Jour 1/A001"))
        let other = try write("d/A001/C0001.MP4", 6_000)          // another card, put there by hand
        try write("A001/C0001.MP4", 8_000)                         // the card, used again
        let asked = Asked()
        cfg.duplicatePolicy = .ask; cfg.duplicateResolver = { await asked.add($0.count); return [:] }
        let r = try await FanOutCopier(config: cfg).run()
        let n = await asked.n
        XCTAssertEqual(try? Data(contentsOf: url("d/A001/C0001.MP4")), other,
                       "another card's clip replaced, \(n) question, success=\(r.first?.success ?? false)")
    }

    // MARK: the earlier copy survives a bad re-copy

    /// Force re-copy from a card whose second read differs.
    private func recopyFromAFailingCard(_ mode: VerifyMode) async throws -> Data {
        let good = try write("CARD/a.mov", 1 << 20)
        let first = try await FanOutCopier(config: try config("CARD", ["d1", "d2"], mode)).run()
        XCTAssertTrue(first.allSatisfy(\.success), "setup")
        var cfg = try config("CARD", ["d1", "d2"], mode); cfg.forceRecopy = true
        if mode == .paranoid { cfg._testCorruptSourceRereadFileNames = ["a.mov"] } else {
            let once = Once()
            cfg._testSourceReadMutate = { path, offset, bytes in
                guard path.hasSuffix("a.mov"), offset == 0, once.count(path) > 1 else { return }
                bytes[10] ^= 0xFF
            }
        }
        var message = "no error"
        do { _ = try await FanOutCopier(config: cfg).run() } catch { message = error.localizedDescription }
        for d in ["d1", "d2"] {
            XCTAssertEqual(try? Data(contentsOf: url("\(d)/CARD/a.mov")), good, "the good copy on \(d) is gone. \(message)")
        }
        return good
    }
    func test_fast_keepsTheEarlierGoodCopy() async throws { _ = try await recopyFromAFailingCard(.fast) }
    func test_paranoid_keepsTheEarlierGoodCopy() async throws { _ = try await recopyFromAFailingCard(.paranoid) }

    // MARK: what is left on the drive

    /// Names under `rel` that are a set-aside or an unverified copy.
    private func leftovers(_ rel: String) -> [String] {
        (fm.enumerator(atPath: url(rel).path)?.compactMap { $0 as? String } ?? [])
            .filter { $0.hasSuffix(FanOutCopier.replacedSuffix) || $0.hasSuffix(FanOutCopier.quarantineSuffix) }
    }
    private func asides(_ rel: String) -> [String] { leftovers(rel).filter { $0.hasSuffix(FanOutCopier.replacedSuffix) } }
    private func data(_ rel: String) -> Data? { try? Data(contentsOf: url(rel)) }
    private func run(_ c: FanOutCopier.Configuration) async throws -> [DestResult] {
        try await FanOutCopier(config: c).run()
    }

    func test_afterAFailedRecopy_theNextRunCopiesNothingAndProvesTheFile() async throws {
        for mode in [VerifyMode.fast, .paranoid] {
            _ = try await recopyFromAFailingCard(mode)
            XCTAssertEqual(asides("d1") + asides("d2"), [], "\(mode)")
            let next = try await run(try config("CARD", ["d1", "d2"], mode))
            for r in next {
                XCTAssertTrue(r.success, "\(mode)")
                XCTAssertEqual(r.filesTransferred, 0, "\(mode)")
                XCTAssertTrue(r.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") }, "\(mode)")
            }
            try fm.removeItem(at: url("d1")); try fm.removeItem(at: url("d2"))
        }
    }

    func test_forceRecopy_ofTheSameCard_asksNothingAndLeavesNothingAside() async throws {
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            try write("CARD/DCIM/a.mov"); try write("CARD/b.mov")
            var cfg = try config("CARD", ["d1", "d2"]); cfg.hashListStyle = style
            _ = try await run(cfg)
            let asked = Asked()
            cfg.forceRecopy = true; cfg.duplicatePolicy = .ask
            cfg.duplicateResolver = { await asked.add($0.count); return [:] }
            let r = try await run(cfg)
            let n = await asked.n
            XCTAssertEqual(n, 0, "\(style)")
            XCTAssertTrue(r.allSatisfy { $0.success && $0.filesTransferred == 2 }, "\(style)")
            XCTAssertEqual(leftovers("d1") + leftovers("d2"), [], "\(style)")
            try fm.removeItem(at: url("d1")); try fm.removeItem(at: url("d2"))
        }
    }

    /// A first backup, then a force re-copy changed by `break`: the earlier copy is back.
    private func assertEarlierCopyBack(_ mode: VerifyMode,
                                       _ sabotage: (inout FanOutCopier.Configuration) -> Void,
                                       file: StaticString = #filePath, line: UInt = #line) async throws {
        let good = try write("CARD/a.mov")
        _ = try await run(try config("CARD", ["d"], mode))
        var cfg = try config("CARD", ["d"], mode); cfg.forceRecopy = true
        sabotage(&cfg)
        let r = try await run(cfg)
        XCTAssertFalse(r.contains(where: \.success), file: file, line: line)
        XCTAssertFalse(r.contains { $0.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") } }, file: file, line: line)
        XCTAssertEqual(data("d/CARD/a.mov"), good, file: file, line: line)
        XCTAssertEqual(asides("d"), [], file: file, line: line)
        // A healthy run then trusts the restored copy.
        let next = try await run(try config("CARD", ["d"], mode))
        XCTAssertEqual(next.first?.success, true, file: file, line: line)
        XCTAssertEqual(next.first?.filesTransferred, 0, file: file, line: line)
        XCTAssertEqual(next.first?.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") }, true, file: file, line: line)
    }

    func test_unreadableDestinationReread_restoresTheEarlierCopy() async throws {
        for mode in [VerifyMode.fast, .paranoid] {
            try await assertEarlierCopyBack(mode) { $0._testForceDestReadHashNil = true }
            try fm.removeItem(at: url("d"))
        }
    }

    func test_paranoid_cardNotReadAgain_restoresTheEarlierCopy() async throws {
        try await assertEarlierCopyBack(.paranoid) { $0._testNilSourceRereadFileNames = ["a.mov"] }
    }

    func test_stopNow_restoresTheEarlierCopy() async throws {
        let checking = Once()
        let started = OSAllocatedUnfairLock(initialState: false)
        try await assertEarlierCopyBack(.fast) { cfg in
            cfg._testOnDestReread = { _, _, _ in _ = checking.count("reread"); started.withLock { $0 = true } }
            cfg.shouldCancel = { started.withLock { $0 } }
            cfg.shouldAbandonVerify = { started.withLock { $0 } }
        }
    }

    func test_overwriteOfAnotherFile_andABadCard_putsThatFileBack() async throws {
        try write("CARD/a.mov")
        let other = try write("d/CARD/a.mov", 12_345)
        var cfg = try config("CARD", ["d"], .paranoid)
        cfg.duplicatePolicy = .overwrite
        cfg._testCorruptSourceRereadFileNames = ["a.mov"]
        do { _ = try await run(cfg); XCTFail("corruption stops the run") } catch FanOutCopier.Error.sourceCorruption {}
        XCTAssertEqual(data("d/CARD/a.mov"), other)
        XCTAssertEqual(asides("d"), [])
    }

    /// Fast: the card fails its second read, so the earlier copy is what confirms the new one.
    private func cardNotReadAgain(earlierIsTheSame: Bool) async throws -> (DestResult, Data, Data) {
        let clip = try write("CARD/a.mov", 1 << 20)
        let earlier = earlierIsTheSame ? clip : try write("d/CARD/a.mov", 12_345)
        if earlierIsTheSame { _ = try await run(try config("CARD", ["d"])) }
        var cfg = try config("CARD", ["d"])
        cfg.duplicatePolicy = .overwrite; cfg.forceRecopy = earlierIsTheSame
        cfg.sourceReadPolicy = SourceReadPolicy(pauses: [0, 0, 0, 0], slowReadSeconds: 60)
        let reads = Once()
        cfg._testSourceReadAttempt = { path, offset, _ in
            guard path.hasSuffix("a.mov"), offset == 0 else { return }
            if reads.count("zero") > 1 { throw POSIXError(.EIO) }
        }
        let r = try await run(cfg)
        return (try XCTUnwrap(r.first), clip, earlier)
    }

    func test_fast_cardNotReadAgain_sameEarlierCopy_isKept() async throws {
        let (r, clip, _) = try await cardNotReadAgain(earlierIsTheSame: true)
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.sourceNotRereadFiles, ["a.mov"])
        XCTAssertEqual(data("d/CARD/a.mov"), clip)
        XCTAssertEqual(leftovers("d"), [])
    }

    func test_fast_cardNotReadAgain_otherEarlierCopy_isRestored() async throws {
        let (r, _, earlier) = try await cardNotReadAgain(earlierIsTheSame: false)
        XCTAssertFalse(r.success)
        XCTAssertEqual(data("d/CARD/a.mov"), earlier)
        XCTAssertEqual(asides("d"), [])
    }

    /// The copy on the drive is damaged, the new one is good, the card fails its second read:
    /// the damaged copy must not take the clip's name back.
    func test_cardNotReadAgain_aDamagedEarlierCopy_neverReplacesTheGoodNewOne() async throws {
        for mode in [VerifyMode.fast, .paranoid] {
            for truncated in [true, false] {
                let clip = try write("CARD/a.mov", 1 << 20)
                _ = try await run(try config("CARD", ["d"], mode))
                var bad = clip; bad[600_000] ^= 0xFF
                let h = try FileHandle(forWritingTo: url("d/CARD/a.mov"))
                if truncated { try h.truncate(atOffset: 500_000) } else { try h.write(contentsOf: bad) }
                try h.close()
                var cfg = try config("CARD", ["d"], mode); cfg.forceRecopy = !truncated
                cfg.sourceReadPolicy = SourceReadPolicy(pauses: [0, 0, 0, 0], slowReadSeconds: 60)
                let reads = Once()
                cfg._testSourceReadAttempt = { path, offset, _ in
                    guard path.hasSuffix("a.mov"), offset == 0 else { return }
                    // A cut-off copy is compared with the card before the copy.
                    if reads.count("zero") > (truncated ? 2 : 1) { throw POSIXError(.EIO) }
                }
                let r = try await run(cfg)
                let label = "\(mode), truncated \(truncated)"
                XCTAssertEqual(data("d/CARD/a.mov"), clip, label)
                XCTAssertEqual(leftovers("d"), [], label)
                XCTAssertEqual(r.first?.success, mode == .fast, label)
                let next = try await run(try config("CARD", ["d"], mode))
                XCTAssertEqual(next.first?.success, true, label)
                XCTAssertEqual(data("d/CARD/a.mov"), clip, label)
                try fm.removeItem(at: url("d"))
            }
        }
    }

    // MARK: after a crash

    func test_orphanCleaner_putsTheEarlierCopyBack() async throws {
        let p = FanOutCopier.replacedSuffix, q = FanOutCopier.quarantineSuffix
        let alone = try write("d/roll/alone.mov" + p, 100)
        let earlier = try write("d/roll/sub/both.mov" + p, 101)
        let unproven = try write("d/roll/sub/both.mov", 102)
        let shallow = try write("d/loose.mov" + p, 103)
        let inUse = try write("d/roll/busy.mov" + p, 104)
        let current = try write("d/roll/busy.mov", 105)
        // Two destinations set the same name aside: it stays protected until both are done.
        for _ in 0..<2 { await OrphanCleaner.shared.registerActive("busy.mov" + p) }
        await OrphanCleaner.shared.unregisterActive("busy.mov" + p)
        await OrphanCleaner.shared.cleanOrphans(rollFolders: [url("d/roll")], destRoots: [url("d")])
        await OrphanCleaner.shared.unregisterActive("busy.mov" + p)
        XCTAssertEqual(data("d/roll/alone.mov"), alone)
        XCTAssertEqual(data("d/roll/sub/both.mov"), earlier)
        XCTAssertEqual(data("d/roll/sub/both.mov" + q), unproven)
        XCTAssertEqual(data("d/loose.mov"), shallow)
        XCTAssertEqual(data("d/roll/busy.mov" + p), inUse)
        XCTAssertEqual(data("d/roll/busy.mov"), current)
        XCTAssertEqual(asides("d"), ["roll/busy.mov" + p])
    }

    // MARK: the writer

    private func writer(_ rel: String) async throws -> DestWriter {
        let w = try await DestWriter(destPath: url(rel).path, displayName: "d", verifyMode: .fast, requiresFullFsync: false)
        try await w.write(data: Data([1, 2, 3]))
        return w
    }

    func test_writer_secondRenameFails_theEarlierFileStaysInPlace() async throws {
        let earlier = try write("d/a.mov", 100)
        let w = try await writer("d/a.mov")
        for name in try fm.contentsOfDirectory(atPath: url("d").path) where name.hasPrefix(".filmcan-") {
            try fm.removeItem(at: url("d/" + name))
        }
        do { _ = try await w.finalize(fileHash: "", sourceSize: 3, keepReplaced: true); XCTFail("no temp to rename") }
        catch DestWriter.WriterError.finalizeFailed {}
        XCTAssertEqual(data("d/a.mov"), earlier)
        XCTAssertEqual(asides("d"), [])
    }

    func test_writer_firstRenameFails_nothingIsReplaced() async throws {
        let name = String(repeating: "n", count: 250)   // no room for the suffix
        let earlier = try write("d/" + name, 100)
        let w = try await writer("d/" + name)
        do { _ = try await w.finalize(fileHash: "", sourceSize: 3, keepReplaced: true); XCTFail("name too long") }
        catch DestWriter.WriterError.finalizeFailed(let code) { XCTAssertEqual(code, ENAMETOOLONG) }
        XCTAssertEqual(data("d/" + name), earlier)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: url("d").path), [name])
    }

    // MARK: the same clip is still replaced without a question

    func test_truncatedCopy_isCopiedAgainWithoutAQuestion() async throws {
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            let clip = try write("CARD/a.mov")
            var cfg = try config("CARD", ["d"]); cfg.hashListStyle = style
            _ = try await run(cfg)
            try clip.prefix(1000).write(to: url("d/CARD/a.mov"))
            let asked = Asked()
            cfg.duplicatePolicy = .ask
            cfg.duplicateResolver = { await asked.add($0.count); return [:] }
            let r = try await run(cfg)
            let n = await asked.n
            XCTAssertEqual(n, 0, "\(style)")
            XCTAssertEqual(r.first?.success, true, "\(style)")
            XCTAssertEqual(data("d/CARD/a.mov"), clip, "\(style)")
            XCTAssertEqual(leftovers("d"), [], "\(style)")
            try fm.removeItem(at: url("d"))
        }
    }

    func test_forceRecopy_everyDateShiftedByOneHour_asksNothing() async throws {
        for style in [HashListStyle.ascMHL, .simpleHidden] {
        let date = Date(timeIntervalSince1970: 1_760_000_000)
        try write("CARD/a.mov", date: date); try write("CARD/b.mov", date: date.addingTimeInterval(60))
        var first = try config("CARD", ["d"]); first.hashListStyle = style
        _ = try await run(first)
        for (name, offset) in [("a.mov", 3600.0), ("b.mov", 3660.0)] {
            try fm.setAttributes([.modificationDate: date.addingTimeInterval(offset)], ofItemAtPath: url("CARD/" + name).path)
        }
        var cfg = first; cfg.forceRecopy = true; cfg.duplicatePolicy = .ask
        let asked = Asked()
        cfg.duplicateResolver = { await asked.add($0.count); return [:] }
        // The card is read once per file, by the copy and its spot check only.
        let wholeReads = Once()
        cfg._testSourceReadAttempt = { path, offset, _ in if offset == 0 { _ = wholeReads.count(path) } }
        let r = try await run(cfg)
        let n = await asked.n
        XCTAssertEqual(n, 0, "\(style)")
        XCTAssertEqual(r.first?.filesTransferred, 2)
        XCTAssertEqual(wholeReads.total(url("CARD/a.mov").path), 2, "no read before the copy, \(style)")
        try fm.removeItem(at: url("d"))
        }
    }

    func test_verificationOff_forceRecopy_setsNothingAside() async throws {
        try write("CARD/a.mov")
        _ = try await run(try config("CARD", ["d"], .off))
        var cfg = try config("CARD", ["d"], .off); cfg.forceRecopy = true
        let seen = OSAllocatedUnfairLock(initialState: [String]())
        let dir = url("d/CARD").path
        cfg._testSourceReadAttempt = { _, _, _ in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            seen.withLock { $0 += names.filter { $0.hasSuffix(FanOutCopier.replacedSuffix) } }
        }
        let r = try await run(cfg)
        XCTAssertEqual(r.first?.success, true)
        XCTAssertEqual(seen.withLock { $0 }, [])
        XCTAssertEqual(leftovers("d"), [])
    }
}
