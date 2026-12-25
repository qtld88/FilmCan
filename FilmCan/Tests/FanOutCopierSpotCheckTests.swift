import XCTest
@testable import FilmCan

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]
    func bump(_ key: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        counts[key, default: 0] += 1
        return counts[key]!
    }
    func value(_ key: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return counts[key, default: 0]
    }
}

/// The first file name offered becomes the victim; counts its reads.
private final class Victim: @unchecked Sendable {
    private let lock = NSLock()
    private var chosen: String?
    private var reads = 0
    func isVictim(_ name: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if chosen == nil { chosen = name }
        return chosen == name
    }
    func bump() -> Int { lock.lock(); defer { lock.unlock() }; reads += 1; return reads }
    var name: String { lock.lock(); defer { lock.unlock() }; return chosen ?? "" }
}

/// Fast mode re-reads a few pieces of each source file and, at the first doubt, the
/// whole file. Real temp dirs; faults go through the engine's source read seams.
final class FanOutCopierSpotCheckTests: XCTestCase {

    var tmpDir: URL!
    private let fm = FileManager.default
    private let fastPolicy = SourceReadPolicy(pauses: [0.01, 0.01, 0.01, 0.01])
    private let clipSize = 40 * 1024 * 1024

    override func setUp() async throws {
        tmpDir = fm.temporaryDirectory.appendingPathComponent("fanout-spot-\(UUID().uuidString)")
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tmpDir { try? fm.removeItem(at: tmpDir) }
    }

    // MARK: - Helpers

    private func randomData(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        return Data(bytes)
    }

    private func makeDir(_ name: String) throws -> URL {
        let u = tmpDir.appendingPathComponent(name)
        try fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// A card with two multi-chunk clips and one small file.
    private func makeCard() throws -> URL {
        let card = try makeDir("A001")
        try randomData(clipSize).write(to: card.appendingPathComponent("a.mov"))
        try randomData(clipSize).write(to: card.appendingPathComponent("b.mov"))
        try randomData(256 * 1024).write(to: card.appendingPathComponent("small.mov"))
        return card
    }

    private func config(sources: [String], dests: [URL], verify: VerifyMode = .fast,
                        attempt: SourceReads.AttemptHook? = nil,
                        mutate: SourceReads.ReadMutator? = nil) -> FanOutCopier.Configuration {
        var cfg = FanOutCopier.Configuration(
            sources: sources,
            destinations: dests.map {
                DestWriter.Config(destPath: $0.path, displayName: $0.lastPathComponent,
                                  verifyMode: verify, requiresFullFsync: false, chunkSize: nil)
            },
            verifyMode: verify,
            mhlBasePath: nil,
            dryRun: false,
            progressHandler: nil
        )
        cfg.sourceReadPolicy = fastPolicy
        cfg._testSourceReadAttempt = attempt
        cfg._testSourceReadMutate = mutate
        return cfg
    }

    private func windowBytes(name: String, size: Int) -> Int64 {
        let s = Int64(size)
        return SpotCheck.plan(size: s, seed: SpotCheck.seed(name: name, size: s))
            .reduce(0) { $0 + Int64(SpotCheck.length(of: $1, size: s)) }
    }

    private func bytesRead(_ copier: FanOutCopier, _ card: URL, _ name: String) -> Int64 {
        // The engine reads sources by their resolved path (/private/var/...).
        let wanted = card.appendingPathComponent(name).resolvingSymlinksInPath().path
        return copier.sourceReads.bytesReadByPath.first {
            URL(fileURLWithPath: $0.key).resolvingSymlinksInPath().path == wanted
        }?.value ?? 0
    }

    // MARK: - Plan

    func test_plan_deterministic_firstWindowAlways_capped() {
        let gib: Int64 = 1 << 30
        let a = SpotCheck.plan(size: gib, seed: SpotCheck.seed(name: "A001/C0001.MXF", size: gib))
        let b = SpotCheck.plan(size: gib, seed: SpotCheck.seed(name: "A001/C0001.MXF", size: gib))
        XCTAssertEqual(a, b, "same path and size pick the same windows (resume)")
        XCTAssertEqual(a.first, 0, "the first window is always checked")
        XCTAssertEqual(a.count, 4, "1 GiB: 2 + 1 GiB / 512 MiB windows")
        XCTAssertEqual(a, Array(Set(a)).sorted())
        XCTAssertTrue(a.allSatisfy { $0 % Int64(SpotCheck.window) == 0 && $0 < gib })
        let other = SpotCheck.plan(size: gib, seed: SpotCheck.seed(name: "A001/C0002.MXF", size: gib))
        XCTAssertNotEqual(a, other, "another file gets other windows")

        let huge: Int64 = 200 << 30
        XCTAssertEqual(SpotCheck.plan(size: huge, seed: "x").count, 64, "at most 64 windows")
        XCTAssertEqual(SpotCheck.plan(size: 300 * 1024, seed: "x"), [0], "a small file is one window")
        XCTAssertEqual(SpotCheck.plan(size: 0, seed: "x"), [])
    }

    func test_sampler_windowSpanningTwoChunks_matchesDirectHash() throws {
        let size = 5 * 1024 * 1024 + 123
        let bytes = randomData(size)
        let plan = SpotCheck.plan(size: Int64(size), seed: "s")
        let sampler = SpotSampler(plan: plan, size: Int64(size))
        let chunk = 1_500_000   // not a multiple of the window
        var off = 0
        while off < size {
            let n = min(chunk, size - off)
            sampler.feed(offset: Int64(off), chunk: bytes.subdata(in: off..<(off + n)))
            off += n
        }
        XCTAssertEqual(sampler.windows.map(\.offset), plan)
        for w in sampler.windows {
            let direct = SpotCheck.hash(bytes.subdata(in: Int(w.offset)..<(Int(w.offset) + w.length)))
            XCTAssertEqual(w.hash, direct?.hexString)
        }
    }

    /// Offsets read per file name, in order (copy, then spot re-read).
    private final class OffsetLog: @unchecked Sendable {
        private let lock = NSLock()
        private var byName: [String: [Int64]] = [:]
        private var verified: Set<String> = []
        func add(_ name: String, _ offset: Int64) { lock.lock(); byName[name, default: []].append(offset); lock.unlock() }
        func of(_ name: String) -> [Int64] { lock.lock(); defer { lock.unlock() }; return byName[name] ?? [] }
        var first: String? { lock.lock(); defer { lock.unlock() }; return byName.keys.first }
        func markVerified(_ name: String) { lock.lock(); verified.insert(name); lock.unlock() }
        var anyVerified: Bool { lock.lock(); defer { lock.unlock() }; return !verified.isEmpty }
    }

    /// A real run stopped after its first clip, then resumed with a second
    /// destination: that clip is copied again (to the new drive only) and its spot
    /// check reads exactly the same pieces as the first run did.
    func test_stoppedThenResumed_sameClip_sameWindows() async throws {
        let card = try makeDir("A001")
        for n in ["a.mov", "b.mov", "c.mov"] {
            try randomData(clipSize).write(to: card.appendingPathComponent(n))
        }
        let d1 = try makeDir("d1"), d2 = try makeDir("d2")

        // Run 1: the first clip copies and verifies; the next clip's first read waits
        // for that, then the user stops.
        let run1 = OffsetLog()
        let firstClip = Victim()
        let stop = Counter()
        var cfg1 = config(
            sources: [card.path], dests: [d1],
            attempt: { path, offset, attempt in
                let name = (path as NSString).lastPathComponent
                run1.add(name, offset)
                guard attempt == 1, !firstClip.isVictim(name) else { return }
                let deadline = Date().addingTimeInterval(10)
                while !run1.anyVerified && Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
                _ = stop.bump("stop")
            })
        cfg1.shouldCancel = { stop.value("stop") > 0 }
        cfg1.progressHandler = { p in
            if p.currentFile.hasPrefix("✓") { run1.markVerified(p.currentFile) }
        }
        let results1 = try await FanOutCopier(config: cfg1).run()
        XCTAssertFalse(try XCTUnwrap(results1.first).success, "run 1 was stopped")
        let clip = firstClip.name
        XCTAssertTrue(fm.fileExists(atPath: d1.appendingPathComponent("A001/\(clip)").path))

        // Run 2: resume, with a new destination that still needs every clip.
        let run2 = OffsetLog()
        let results2 = try await FanOutCopier(config: config(
            sources: [card.path], dests: [d1, d2],
            attempt: { path, offset, _ in run2.add((path as NSString).lastPathComponent, offset) })).run()
        XCTAssertTrue(results2.allSatisfy(\.success))
        let r1 = try XCTUnwrap(results2.first { $0.destinationPath == d1.path })
        XCTAssertEqual(r1.filesTransferred, 2, "d1 resumes: \(clip) is not copied there again")

        let reads1 = run1.of(clip), reads2 = run2.of(clip)
        XCTAssertGreaterThan(reads1.count, Set(reads1).count, "run 1 re-read some pieces of \(clip)")
        XCTAssertEqual(reads2, reads1, "same copy reads and the same spot windows in the resumed run")
    }

    // MARK: - Clean run

    func test_cleanFastRun_good_extraReadsAreExactlyTheWindows() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1"), d2 = try makeDir("d2")
        let copier = FanOutCopier(config: config(sources: [card.path], dests: [d1, d2]))
        let results = try await copier.run()

        XCTAssertTrue(results.allSatisfy(\.success))
        XCTAssertEqual(copier.sourceHealth[card.path], SourceHealth())
        XCTAssertEqual(copier.sourceHealth[card.path]?.verdict, .good)
        for (name, size) in [("a.mov", clipSize), ("b.mov", clipSize), ("small.mov", 256 * 1024)] {
            XCTAssertEqual(bytesRead(copier, card, name), Int64(size) + windowBytes(name: name, size: size),
                           "\(name): one copy read plus the spot windows, nothing more")
        }
    }

    // MARK: - Window mismatch

    func test_windowMismatch_escalates_fileFailsOnAllDests_unreliable() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1"), d2 = try makeDir("d2")
        // A file the run did not write: must survive the corruption clean-up.
        try Data("keep".utf8).write(to: d1.appendingPathComponent("keep.txt"))
        // The first clip copied is the bad one, so the other is checked after it.
        let victim = Victim()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1, d2],
            mutate: { path, offset, bytes in
                let name = (path as NSString).lastPathComponent
                guard ["a.mov", "b.mov"].contains(name), offset == 0 else { return }
                // Every read of its first window after the copy's returns other bytes.
                if victim.isVictim(name), victim.bump() > 1 { bytes[0] ^= 0xFF }
            }))
        do {
            _ = try await copier.run()
            XCTFail("a file that reads differently twice is source corruption")
        } catch FanOutCopier.Error.sourceCorruption(let path) {
            XCTAssertTrue(path.hasSuffix(victim.name))
        }
        let bad = victim.name, good = bad == "a.mov" ? "b.mov" : "a.mov"
        for d in [d1, d2] {
            XCTAssertFalse(fm.fileExists(atPath: d.appendingPathComponent("A001/\(bad)").path),
                           "no copy of \(bad) is trusted at \(d.lastPathComponent)")
            XCTAssertTrue(fm.fileExists(atPath: d.appendingPathComponent("A001/\(good)").path))
        }
        XCTAssertTrue(fm.fileExists(atPath: d1.appendingPathComponent("keep.txt").path))
        XCTAssertEqual(bytesRead(copier, card, good),
                       2 * Int64(clipSize) + windowBytes(name: good, size: clipSize),
                       "once the card is unreliable, every remaining file is read again in full")
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h.spotMismatches, 1)
        XCTAssertEqual(h.filesReadDifferently, 1)
        XCTAssertEqual(h.verdict, .unreliable)
    }

    /// One window read wrong once, but the full second read matches the copy: the copy
    /// stands, the card is still reported unreliable.
    func test_windowMismatchOnce_fullRereadMatches_fileKept_unreliable() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let reads = Counter()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1],
            mutate: { path, offset, bytes in
                guard (path as NSString).lastPathComponent == "a.mov", offset == 0 else { return }
                if reads.bump("a0") == 2 { bytes[0] ^= 0xFF }
            }))
        let results = try await copier.run()
        XCTAssertTrue(results.allSatisfy(\.success))
        XCTAssertTrue(fm.fileExists(atPath: d1.appendingPathComponent("A001/a.mov").path))
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h.spotMismatches, 1)
        XCTAssertEqual(h.filesReadDifferently, 0)
        XCTAssertEqual(h.verdict, .unreliable)
    }

    // MARK: - Changed during copy

    func test_changedDuringCopy_classifiedApart_fileFails_noRunAbort() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1"), d2 = try makeDir("d2")
        let aPath = card.appendingPathComponent("a.mov").path
        let reads = Counter()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1, d2],
            mutate: { path, offset, bytes in
                guard (path as NSString).lastPathComponent == "a.mov", offset == 0 else { return }
                if reads.bump("a0") == 2 {
                    // Someone rewrote the file while it was copied.
                    bytes[0] ^= 0xFF
                    try? FileManager.default.setAttributes(
                        [.modificationDate: Date().addingTimeInterval(3600)], ofItemAtPath: aPath)
                }
            }))
        let results = try await copier.run()

        for d in [d1, d2] {
            XCTAssertFalse(fm.fileExists(atPath: d.appendingPathComponent("A001/a.mov").path))
            XCTAssertTrue(fm.fileExists(atPath: d.appendingPathComponent("A001/b.mov").path))
            let r = try XCTUnwrap(results.first { $0.destinationPath == d.path })
            XCTAssertFalse(r.success)
            XCTAssertFalse(r.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") })
        }
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h.spotMismatches, 0, "a file that changed is not the card's fault")
        XCTAssertEqual(h.filesReadDifferently, 0)
        XCTAssertEqual(h.verdict, .good)
    }

    /// A source the card can no longer stat (dying card, vanished entry) is card
    /// trouble, never "changed during copy".
    func test_windowMismatch_sourceGone_isCardFailureNotChange() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let aPath = card.appendingPathComponent("a.mov").path
        let reads = Counter()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1],
            mutate: { path, offset, bytes in
                guard (path as NSString).lastPathComponent == "a.mov", offset == 0 else { return }
                if reads.bump("a0") == 2 {
                    bytes[0] ^= 0xFF
                    try? FileManager.default.removeItem(atPath: aPath)
                }
            }))
        let results = try await copier.run()

        XCTAssertFalse(fm.fileExists(atPath: d1.appendingPathComponent("A001/a.mov").path))
        XCTAssertFalse(try XCTUnwrap(results.first).success)
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h.spotMismatches, 1, "the differing window counts against the card")
        XCTAssertEqual(h.verdict, .unreliable)
    }

    // MARK: - Retry anomaly

    func test_retriedRead_rehashesThatFileOnly() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let faults = Counter()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1],
            attempt: { path, offset, attempt in
                if (path as NSString).lastPathComponent == "a.mov", offset > 0, attempt == 1,
                   faults.bump("a") == 1 {
                    throw POSIXError(.EIO)
                }
            }))
        let results = try await copier.run()

        XCTAssertTrue(results.allSatisfy(\.success))
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h.retriedReads, 1)
        XCTAssertEqual(h.verdict, .suspect)
        XCTAssertEqual(bytesRead(copier, card, "a.mov"),
                       2 * Int64(clipSize) + windowBytes(name: "a.mov", size: clipSize),
                       "the file with the retried read is read again in full")
        XCTAssertEqual(bytesRead(copier, card, "b.mov"),
                       Int64(clipSize) + windowBytes(name: "b.mov", size: clipSize),
                       "a suspect card does not re-read the other files")
    }

    // MARK: - Stop

    func test_stopDuringSpotReread_isCancelledNotVerifyFailure() async throws {
        let card = try makeDir("A001")
        try randomData(256 * 1024).write(to: card.appendingPathComponent("only.mov"))
        let d1 = try makeDir("d1")
        let stopped = Counter()
        var cfg = config(
            sources: [card.path], dests: [d1],
            attempt: { path, offset, attempt in
                // First read of offset 0 is the copy; the second is the spot re-read.
                if (path as NSString).lastPathComponent == "only.mov", offset == 0, attempt == 1,
                   stopped.bump("reads") == 2 {
                    _ = stopped.bump("stop")
                    throw POSIXError(.EIO)
                }
            })
        cfg.sourceReadPolicy = SourceReadPolicy(pauses: [5, 5, 5, 5])
        cfg.shouldCancel = { stopped.value("stop") > 0 }
        cfg.shouldAbandonVerify = { stopped.value("stop") > 0 }   // Stop Now: a plain Stop lets the checks finish
        let started = Date()
        let results = try await FanOutCopier(config: cfg).run()

        XCTAssertLessThan(Date().timeIntervalSince(started), 4, "Stop cuts the pause short")
        let r = try XCTUnwrap(results.first)
        XCTAssertFalse(r.success)
        XCTAssertEqual(r.failureReason, .userCancel, "a stop during the spot check is not a verification failure")
    }

    func test_stopDuringEscalatedFullRehash_stopsWithinTheFile_userCancel() async throws {
        let card = try makeDir("A001")
        try randomData(clipSize).write(to: card.appendingPathComponent("a.mov"))
        let d1 = try makeDir("d1")
        let state = Counter()
        var cfg = config(
            sources: [card.path], dests: [d1],
            attempt: { path, offset, attempt in
                guard (path as NSString).lastPathComponent == "a.mov", attempt == 1 else { return }
                // One retried copy read: the file is re-hashed in full after the copy.
                if offset > 0, state.bump("fault") == 1 { throw POSIXError(.EIO) }
                // Offset 0 is read by the copy, the spot check, then the full re-hash.
                if offset == 0, state.bump("zero") == 3 { _ = state.bump("stop") }
            })
        cfg.shouldCancel = { state.value("stop") > 0 }
        cfg.shouldAbandonVerify = { state.value("stop") > 0 }   // Stop Now: a plain Stop lets the checks finish
        let copier = FanOutCopier(config: cfg)
        let results = try await copier.run()

        let r = try XCTUnwrap(results.first)
        XCTAssertFalse(r.success)
        XCTAssertEqual(r.failureReason, .userCancel)
        XCTAssertFalse(r.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") })
        XCTAssertLessThan(bytesRead(copier, card, "a.mov"),
                          2 * Int64(clipSize) + windowBytes(name: "a.mov", size: clipSize),
                          "Stop ends the full re-hash at the next chunk, not at the end of the clip")
    }

    // MARK: - Card that cannot be read a second time

    /// Every read of `name` at offset 0 after the copy's own fails with `error`.
    private func failSecondRead(_ name: String, _ error: POSIXError) -> SourceReads.AttemptHook {
        let reads = Counter()
        return { path, offset, _ in
            guard (path as NSString).lastPathComponent == name, offset == 0 else { return }
            if reads.bump("zero") > 1 { throw error }
        }
    }

    private func assertKeptWithNote(_ results: [DestResult], _ dests: [URL], file: String,
                                    line: UInt = #line) throws {
        for d in dests {
            XCTAssertTrue(fm.fileExists(atPath: d.appendingPathComponent("A001/\(file)").path),
                          "the destination copy of \(file) matches the copy-time hash: kept", line: line)
            let r = try XCTUnwrap(results.first { $0.destinationPath == d.path }, line: line)
            XCTAssertTrue(r.success, line: line)
            XCTAssertTrue(r.verifiedSourcePaths.contains { $0.hasSuffix(file) }, line: line)
            XCTAssertEqual(r.sourceNotRereadFiles, [file], line: line)
        }
    }

    /// Fast: the destination re-read matches, the card fails the second read with an
    /// I/O error. Before the spot check Fast never re-read the card: the copy is kept,
    /// with a note, and the card is failing.
    func test_fast_cardReadErrorOnSecondRead_destinationMatches_copyKept_cardFailing() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1"), d2 = try makeDir("d2")
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1, d2], attempt: failSecondRead("a.mov", POSIXError(.EIO))))
        let results = try await copier.run()
        try assertKeptWithNote(results, [d1, d2], file: "a.mov")
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertGreaterThan(h.failedReads, 0)
        XCTAssertEqual(h.verdict, .unreliable)
    }

    /// Choice A: a small file's second read is the whole file; same rule.
    func test_fast_smallFileSecondReadFails_copyKept() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1], attempt: failSecondRead("small.mov", POSIXError(.EIO))))
        let results = try await copier.run()
        try assertKeptWithNote(results, [d1], file: "small.mov")
        XCTAssertEqual(copier.sourceHealth[card.path]?.verdict, .unreliable)
    }

    func test_fast_cardDisconnectedOnSecondRead_copyKept_disconnected() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1], attempt: failSecondRead("a.mov", POSIXError(.ENXIO))))
        let results = try await copier.run()
        try assertKeptWithNote(results, [d1], file: "a.mov")
        XCTAssertEqual(copier.sourceHealth[card.path]?.disconnected, true)
    }

    /// The card fails its second read; one destination's own re-read fails (its copy
    /// vanished) or mismatches (its copy changed). Only the destinations whose re-read
    /// matched keep the file; the other fails it and gets no not-reread entry.
    private func assertOneDestinationLosesTheCopy(_ spoil: @escaping @Sendable (String) -> Void,
                                                  line: UInt = #line) async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1"), d2 = try makeDir("d2")
        var cfg = config(sources: [card.path], dests: [d1, d2],
                         attempt: failSecondRead("a.mov", POSIXError(.EIO)))
        let victim = d2.path
        cfg._testOnDestReread = { destPath, _, _ in
            guard destPath == victim else { return }
            spoil(destPath + "/A001/a.mov")
        }
        let results = try await FanOutCopier(config: cfg).run()

        XCTAssertTrue(fm.fileExists(atPath: d1.appendingPathComponent("A001/a.mov").path), line: line)
        let r1 = try XCTUnwrap(results.first { $0.destinationPath == d1.path }, line: line)
        XCTAssertTrue(r1.success, line: line)
        XCTAssertTrue(r1.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") }, line: line)
        XCTAssertEqual(r1.sourceNotRereadFiles, ["a.mov"], line: line)
        XCTAssertTrue(NotRereadLedger.load(rollFolder: d1.appendingPathComponent("A001").path).contains("a.mov"),
                      line: line)

        XCTAssertFalse(fm.fileExists(atPath: d2.appendingPathComponent("A001/a.mov").path),
                       "a copy whose own re-read failed is never kept", line: line)
        let r2 = try XCTUnwrap(results.first { $0.destinationPath == d2.path }, line: line)
        XCTAssertFalse(r2.success, line: line)
        XCTAssertFalse(r2.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") }, line: line)
        XCTAssertTrue(r2.sourceNotRereadFiles.isEmpty, line: line)
        // b.mov may be listed: it was accepted on a sample of this failing card.
        XCTAssertFalse(NotRereadLedger.load(rollFolder: d2.appendingPathComponent("A001").path).contains("a.mov"), line: line)
    }

    func test_fast_cardNotReread_oneDestinationRereadFails_onlyThatCopyDropped() async throws {
        try await assertOneDestinationLosesTheCopy { path in
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    func test_fast_cardNotReread_oneDestinationMismatches_onlyThatCopyDropped() async throws {
        try await assertOneDestinationLosesTheCopy { path in
            guard let h = FileHandle(forUpdatingAtPath: path) else { return }
            h.write(Data([0xDE, 0xAD, 0xBE, 0xEF]))
            try? h.close()
        }
    }

    /// A window read differently, then the full re-read of the file fails (read error
    /// or card gone): `.unreadable`, the file fails everywhere, no "kept" note.
    private func assertMismatchThenReadFailure(_ error: POSIXError, line: UInt = #line) async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1"), d2 = try makeDir("d2")
        let attempts = Counter(), reads = Counter()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1, d2],
            attempt: { path, offset, _ in
                guard (path as NSString).lastPathComponent == "a.mov", offset == 0 else { return }
                // 1: the copy, 2: the spot window, 3+: the full re-read.
                if attempts.bump("a0") >= 3 { throw error }
            },
            mutate: { path, offset, bytes in
                guard (path as NSString).lastPathComponent == "a.mov", offset == 0 else { return }
                if reads.bump("a0") == 2 { bytes[0] ^= 0xFF }
            }))
        let results = try await copier.run()
        for d in [d1, d2] {
            XCTAssertFalse(fm.fileExists(atPath: d.appendingPathComponent("A001/a.mov").path), line: line)
            XCTAssertTrue(fm.fileExists(atPath: d.appendingPathComponent("A001/b.mov").path), line: line)
            let r = try XCTUnwrap(results.first { $0.destinationPath == d.path }, line: line)
            XCTAssertFalse(r.success, line: line)
            XCTAssertFalse(r.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") }, line: line)
            XCTAssertTrue(r.sourceNotRereadFiles.isEmpty, line: line)
            XCTAssertFalse(NotRereadLedger.load(rollFolder: d.appendingPathComponent("A001").path).contains("a.mov"),
                           line: line)
        }
        let h = try XCTUnwrap(copier.sourceHealth[card.path], line: line)
        XCTAssertEqual(h.spotMismatches, 1, line: line)
        XCTAssertEqual(h.verdict, .unreliable, line: line)
    }

    func test_fast_windowMismatchThenReadError_unreadable_fileFails() async throws {
        try await assertMismatchThenReadFailure(POSIXError(.EIO))
    }

    func test_fast_windowMismatchThenDisconnect_unreadable_fileFails() async throws {
        try await assertMismatchThenReadFailure(POSIXError(.ENXIO))
    }

    /// A window read differently, then the card is gone on the next window read (the
    /// window loop, not the full re-read): `.unreadable`, the file fails everywhere.
    func test_fast_windowMismatchThenDisconnectOnNextWindow_unreadable_fileFails() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let reads = Counter()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1],
            attempt: { path, offset, _ in
                guard (path as NSString).lastPathComponent == "a.mov" else { return }
                // Windows are read in offset order: offset 0 first, then the others.
                if offset != 0, reads.value("flipped") > 0 { throw POSIXError(.ENXIO) }
            },
            mutate: { path, offset, bytes in
                guard (path as NSString).lastPathComponent == "a.mov", offset == 0 else { return }
                if reads.bump("a0") == 2 { bytes[0] ^= 0xFF; _ = reads.bump("flipped") }
            }))
        let results = try await copier.run()
        XCTAssertFalse(fm.fileExists(atPath: d1.appendingPathComponent("A001/a.mov").path))
        let r = try XCTUnwrap(results.first)
        XCTAssertFalse(r.success)
        XCTAssertFalse(r.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") })
        XCTAssertTrue(r.sourceNotRereadFiles.isEmpty)
        XCTAssertGreaterThan(SpotCheck.plan(size: Int64(clipSize),
                                            seed: SpotCheck.seed(name: "a.mov", size: Int64(clipSize))).count, 1,
                             "a.mov has a window after offset 0")
        XCTAssertEqual(copier.sourceHealth[card.path]?.disconnected, true)
    }

    /// A run that throws (source corruption) still lists a file kept without a second
    /// card read: its manifest entry is on disk, so the next run must not trust it.
    func test_fast_notRereadFile_listedEvenWhenTheRunThrows() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let bReads = Counter()
        let failA = failSecondRead("a.mov", POSIXError(.EIO))
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1], attempt: failA,
            mutate: { path, offset, bytes in
                guard (path as NSString).lastPathComponent == "b.mov", offset == 0 else { return }
                if bReads.bump("b0") > 1 { bytes[0] ^= 0xFF }
            }))
        do {
            _ = try await copier.run()
            XCTFail("b.mov reads differently twice: source corruption")
        } catch FanOutCopier.Error.sourceCorruption(let path) {
            XCTAssertTrue(path.hasSuffix("b.mov"))
        }
        XCTAssertTrue(fm.fileExists(atPath: d1.appendingPathComponent("A001/a.mov").path))
        XCTAssertTrue(NotRereadLedger.load(rollFolder: d1.appendingPathComponent("A001").path).contains("a.mov"))
    }

    /// Every read of `name` fails with `error`.
    private func failEveryRead(_ name: String, _ error: POSIXError) -> SourceReads.AttemptHook {
        { path, _, _ in
            if (path as NSString).lastPathComponent == name { throw error }
        }
    }

    /// The decision `TransferViewModel.sealVerifiedSources` takes for one card.
    private func sealable(_ copier: FanOutCopier, _ results: [DestResult], card: URL) async -> Bool {
        var r = TransferResult(configurationName: "cfg", destination: results.first?.destinationPath ?? "",
                               startTime: Date())
        r.success = results.allSatisfy(\.success)
        r.destinationResults = results
        r.sourceHealth = copier.sourceHealth
        let plan = await copier.runPlan
        return CardSealService.shouldSeal(plannedDestinations: results.map(\.destinationPath),
                                          results: [r], plan: plan)
            && CardSealService.healthRefusal(source: card.path, results: [r]) == nil
    }

    /// A copy kept because the card failed its second read rests on one read of the
    /// card. A later run of the same card must read it again before the card is sealed.
    func test_fast_notRereadFile_isReReadOnNextRun_beforeTheCardSeals() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let roll = d1.appendingPathComponent("A001").path

        let first = FanOutCopier(config: config(
            sources: [card.path], dests: [d1], attempt: failSecondRead("a.mov", POSIXError(.EIO))))
        let firstResults = try await first.run()
        try assertKeptWithNote(firstResults, [d1], file: "a.mov")
        let sealedFirst = await sealable(first, firstResults, card: card)
        XCTAssertFalse(sealedFirst)
        XCTAssertTrue(NotRereadLedger.load(rollFolder: roll).contains("a.mov"))

        // Still unreadable: skipped (the copy matches its manifest), never proven.
        let stillBad = FanOutCopier(config: config(
            sources: [card.path], dests: [d1], attempt: failEveryRead("a.mov", POSIXError(.EIO))))
        let stillBadResults = try await stillBad.run()
        let r2 = try XCTUnwrap(stillBadResults.first)
        XCTAssertFalse(r2.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") })
        XCTAssertTrue(r2.verifiedSourcePaths.contains { $0.hasSuffix("b.mov") })
        XCTAssertEqual(r2.sourceNotRereadFiles, ["a.mov"])
        XCTAssertTrue(fm.fileExists(atPath: d1.appendingPathComponent("A001/a.mov").path))
        let sealedStillBad = await sealable(stillBad, stillBadResults, card: card)
        XCTAssertFalse(sealedStillBad)
        XCTAssertTrue(NotRereadLedger.load(rollFolder: roll).contains("a.mov"))

        // The card reads again: the file is re-read, matches, the entry clears.
        let clean = FanOutCopier(config: config(sources: [card.path], dests: [d1]))
        let cleanResults = try await clean.run()
        XCTAssertEqual(bytesRead(clean, card, "a.mov"), Int64(clipSize), "a.mov read once from the card")
        XCTAssertEqual(bytesRead(clean, card, "b.mov"), 0, "a proven file is not read again")
        XCTAssertTrue(try XCTUnwrap(cleanResults.first).verifiedSourcePaths.contains { $0.hasSuffix("a.mov") })
        let sealedClean = await sealable(clean, cleanResults, card: card)
        XCTAssertTrue(sealedClean)
        XCTAssertTrue(NotRereadLedger.load(rollFolder: roll).isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: NotRereadLedger.url(rollFolder: roll).path))
    }

    /// The card now reads the kept file differently from its manifest: no proof, no seal,
    /// and the backed-up copy is left alone.
    func test_fast_notRereadFile_readsDifferentlyNextRun_neverProven_copyKept() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let roll = d1.appendingPathComponent("A001").path
        _ = try await FanOutCopier(config: config(
            sources: [card.path], dests: [d1], attempt: failSecondRead("a.mov", POSIXError(.EIO)))).run()
        let before = try Data(contentsOf: d1.appendingPathComponent("A001/a.mov"))

        let again = FanOutCopier(config: config(
            sources: [card.path], dests: [d1],
            mutate: { path, offset, bytes in
                if (path as NSString).lastPathComponent == "a.mov", offset == 0 { bytes[0] ^= 0xFF }
            }))
        let results = try await again.run()
        let r = try XCTUnwrap(results.first)
        XCTAssertFalse(r.verifiedSourcePaths.contains { $0.hasSuffix("a.mov") })
        XCTAssertFalse(r.historyErrors.isEmpty)
        let sealed = await sealable(again, results, card: card)
        XCTAssertFalse(sealed)
        XCTAssertEqual(try Data(contentsOf: d1.appendingPathComponent("A001/a.mov")), before)
        XCTAssertTrue(NotRereadLedger.load(rollFolder: roll).contains("a.mov"))
    }

    /// Paranoid: a source re-read that yields nothing fails the file, and keeps the copy (ENG-03).
    func test_paranoid_cardReadErrorOnSecondRead_stillFails() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1], verify: .paranoid,
            attempt: failSecondRead("a.mov", POSIXError(.EIO))))
        let results = try await copier.run()
        XCTAssertEqual(try Data(contentsOf: d1.appendingPathComponent("A001/a.mov")),
                       try Data(contentsOf: card.appendingPathComponent("a.mov")))
        let r = try XCTUnwrap(results.first)
        XCTAssertFalse(r.success)
        XCTAssertEqual(r.keptUnverifiedFiles, ["a.mov"])
        XCTAssertTrue(r.sourceNotRereadFiles.isEmpty)
    }

    // MARK: - Paranoid and Off unchanged

    func test_paranoid_noSpotWindows_wholeSourceReadTwice() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let copier = FanOutCopier(config: config(sources: [card.path], dests: [d1], verify: .paranoid))
        let results = try await copier.run()
        XCTAssertTrue(results.allSatisfy(\.success))
        XCTAssertEqual(bytesRead(copier, card, "a.mov"), 2 * Int64(clipSize))
        XCTAssertEqual(copier.sourceHealth[card.path]?.verdict, .good)
    }

    func test_off_noSpotCheck_sourceReadOnce() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let copier = FanOutCopier(config: config(sources: [card.path], dests: [d1], verify: .off))
        let results = try await copier.run()
        XCTAssertTrue(results.allSatisfy(\.success))
        XCTAssertEqual(bytesRead(copier, card, "a.mov"), Int64(clipSize))
    }

    // MARK: - Files already there, card that cannot be opened again, bad stream

    /// Fast: the card reads differently the second time. The copy that was already on
    /// the drive (Skip policy, identical content) is the user's: never deleted.
    func test_fast_sourceReadsDifferently_keepsPreexistingAdoptedFile() async throws {
        let card = try makeDir("A001")
        let content = randomData(256 * 1024)
        try content.write(to: card.appendingPathComponent("small.mov"))
        let d1 = try makeDir("d1"), d2 = try makeDir("d2")
        let existing = d1.appendingPathComponent("A001/small.mov")
        try fm.createDirectory(at: existing.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: existing)

        let copied = Counter()
        var cfg = config(sources: [card.path], dests: [d1, d2], mutate: { path, offset, bytes in
            guard (path as NSString).lastPathComponent == "small.mov", offset == 0 else { return }
            if copied.value("finalized") > 0 { bytes[0] ^= 0xFF }
        })
        cfg.duplicatePolicy = .skip
        // The writers are done once d2 holds the file: every later read is a second read.
        let written = d2.appendingPathComponent("A001/small.mov").path
        cfg._testSourceReadAttempt = { _, _, _ in
            if FileManager.default.fileExists(atPath: written) { _ = copied.bump("finalized") }
        }
        let copier = FanOutCopier(config: cfg)
        do {
            _ = try await copier.run()
            XCTFail("source corruption aborts the run")
        } catch FanOutCopier.Error.sourceCorruption {}

        XCTAssertEqual(copier.sourceHealth[card.path]?.filesReadDifferently, 1)
        XCTAssertFalse(fm.fileExists(atPath: written), "the copy this run wrote is deleted")
        XCTAssertEqual(try? Data(contentsOf: existing), content,
                       "a file this run did not write is never deleted")
    }

    /// Fast: the clip cannot even be opened for the second read. The copy is kept on its
    /// own re-read, but it carries the note and counts against the card.
    func test_fast_cardFileCannotBeOpenedAgain_copyKeptWithNote_cardFailing() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1],
            mutate: { path, _, _ in
                // The copy already holds its handle: only a new open is refused.
                if (path as NSString).lastPathComponent == "small.mov" { chmod(path, 0) }
            }))
        let results = try await copier.run()

        try assertKeptWithNote(results, [d1], file: "small.mov")
        XCTAssertTrue(NotRereadLedger.load(rollFolder: d1.appendingPathComponent("A001").path).contains("small.mov"))
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h.failedReads, 1)
        XCTAssertEqual(h.verdict, .unreliable)
    }

    /// The bytes handed to one drive differ from the card although its file reads back
    /// right: that drive fails the file, the other one keeps it.
    func test_streamHashDiffersOnOneDrive_onlyThatDriveFails() async throws {
        let card = try makeDir("A001")
        let content = randomData(256 * 1024)
        let source = card.appendingPathComponent("a.mov")
        try content.write(to: source)
        let good = try makeDir("good"), bad = try makeDir("bad")
        for d in [good, bad] { try content.write(to: d.appendingPathComponent("a.mov")) }
        let hash = try XCTUnwrap(SpotCheck.hash(content)?.hexString)

        func written(_ d: URL, streamHash: String) -> DestWriterResult {
            DestWriterResult(
                destPath: d.path, displayName: d.lastPathComponent, success: true,
                bytesTransferred: Int64(content.count), filesTransferred: 1, durationSec: 0, mhlPath: nil,
                failureReason: nil, verifyMode: .fast, destHashFromStream: streamHash,
                writtenFilePath: d.appendingPathComponent("a.mov").path)
        }
        let size = Int64(content.count)
        let copy = CopyResult(
            sourcePath: source.path, sourceURL: source, sourceName: "a.mov", chunkSz: 1 << 20,
            writerResults: [written(good, streamHash: hash),
                            written(bad, streamHash: String(repeating: "0", count: 32))],
            verifiedSourceHash: hash, cumulativeBytesBeforeSource: 0, sourceSize: size, sourceLogicalSize: size,
            sourceIndex: 0, totalSources: 1, totalBytesAllSources: size,
            bytesTotalByDest: [:], filesTotalByDest: [:], skippedByDest: [:], clockStart: Date(),
            rootName: "A001", rootPath: card.path, srcMtime: nil)
        let outcome = await FanOutCopier(config: config(sources: [card.path], dests: [good, bad])).verifySource(copy)

        XCTAssertEqual(outcome.verifyFailedDestPaths, [bad.path])
        XCTAssertFalse(outcome.sourceCorrupted)
        XCTAssertTrue(fm.fileExists(atPath: good.appendingPathComponent("a.mov").path))
        XCTAssertFalse(fm.fileExists(atPath: bad.appendingPathComponent("a.mov").path),
                       "a doubtful copy leaves its real name")
    }
}
