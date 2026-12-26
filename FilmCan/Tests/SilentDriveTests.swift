import XCTest
@testable import FilmCan

private final class Flag: @unchecked Sendable {
    private let lock = NSLock(); private var on = false
    func set() { lock.withLock { on = true } }
    var isSet: Bool { lock.withLock { on } }
}

private final class Rows: @unchecked Sendable {
    private let lock = NSLock(); private var all: [DestProgress] = []
    func add(_ p: DestProgress) { lock.withLock { all.append(p) } }
    func of(_ name: String) -> [DestProgress] { lock.withLock { all.filter { $0.displayName == name } } }
}

/// A drive that stops answering without an error (a network drive off the network, a stuck
/// enclosure): a write or a read never returns. The other drives must not wait for it.
final class SilentDriveTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("silent-\(UUID().uuidString)")
        try fm.createDirectory(at: url("CARD"), withIntermediateDirectories: true)
        signal(SIGPIPE, SIG_IGN)
    }

    override func tearDown() async throws { try? fm.removeItem(at: tmp) }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }

    private func config(_ limits: DriveWatch.Limits) throws -> FanOutCopier.Configuration {
        for d in ["a", "b"] { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var cfg = FanOutCopier.Configuration(
            sources: [url("CARD").path],
            destinations: ["a", "b"].map {
                DestWriter.Config(destPath: url($0).path, displayName: $0, verifyMode: .fast,
                                  requiresFullFsync: false, chunkSize: nil)
            },
            verifyMode: .fast, mhlBasePath: nil, dryRun: false)
        cfg._testDriveLimits = limits
        return cfg
    }

    private func clip(_ name: String, _ size: Int64) throws {
        fm.createFile(atPath: url("CARD/\(name)").path, contents: nil)
        XCTAssertEqual(truncate(url("CARD/\(name)").path, off_t(size)), 0)
    }

    /// Once the copy is under way, the file open on drive "b" becomes a full pipe: write(2)
    /// stays blocked in it, as on a drive that no longer answers.
    private func blockWritesOnB(_ cfg: inout FanOutCopier.Configuration, stuck: Flag) -> (reader: Int32, writer: Int32) {
        var ends: [Int32] = [0, 0]
        XCTAssertEqual(pipe(&ends), 0)
        let writer = ends[1]
        _ = fcntl(writer, F_SETFL, O_NONBLOCK)
        let junk = [UInt8](repeating: 0, count: 4096)
        while Darwin.write(writer, junk, 4096) > 0 {}
        while Darwin.write(writer, junk, 1) > 0 {}
        _ = fcntl(writer, F_SETFL, 0)
        let prefix = url("b").path + "/"
        cfg._testSourceReadAttempt = { path, offset, _ in
            guard path.hasSuffix("/big.mov"), offset > 0, !stuck.isSet else { return }
            for _ in 0..<200 {
                for fd in Int32(3)..<512 {
                    var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
                    guard fcntl(fd, F_GETPATH, &buf) == 0 else { continue }
                    let p = String(cString: buf)
                    if p.hasPrefix(prefix), p.contains("/.filmcan-") { dup2(writer, fd); stuck.set(); return }
                }
                usleep(10_000)
            }
        }
        return (ends[0], writer)
    }

    private func files(_ rel: String) -> [String] {
        (fm.enumerator(atPath: url(rel).path)?.compactMap { $0 as? String } ?? []).sorted()
    }

    private func waitUntil(_ seconds: Double, _ done: () -> Bool) async throws -> Bool {
        for _ in 0..<Int(seconds * 20) where !done() { try await Task.sleep(nanoseconds: 50_000_000) }
        return done()
    }

    func test_oneDriveNoLongerAnswers_theOtherGetsEveryClip() async throws {
        try clip("0.mov", 1 << 20); try clip("big.mov", 200 << 20); try clip("z.mov", 1 << 20)
        var cfg = try config(.init(call: 2, notice: 1))
        let rows = Rows(), stuck = Flag()
        cfg.progressHandler = { rows.add($0) }
        let pipe = blockWritesOnB(&cfg, stuck: stuck)
        let results = try await FanOutCopier(config: cfg).run()   // the drive is still stuck here
        XCTAssertTrue(stuck.isSet, "scene")
        let a = try XCTUnwrap(results.first { $0.displayName == "a" })
        let b = try XCTUnwrap(results.first { $0.displayName == "b" })
        XCTAssertTrue(a.success)
        XCTAssertEqual(a.verifiedSourcePaths.count, 3)
        XCTAssertFalse(b.success)
        XCTAssertEqual(b.failureReason, .timeout)
        XCTAssertFalse(b.verifiedSourcePaths.contains { $0.hasSuffix("big.mov") })
        XCTAssertLessThan(b.verifiedSourcePaths.count, 3)
        XCTAssertTrue(rows.of("b").contains { $0.currentFile == L("Waiting for the drive to answer…") && $0.status == .active })
        XCTAssertEqual(rows.of("b").last?.status, .failed(.timeout))

        // The drive wakes up after the run: nothing lands under a clip's name.
        close(pipe.reader); close(pipe.writer)
        let clean = try await waitUntil(5) { !files("b").contains { $0.contains(".filmcan-") } }
        XCTAssertTrue(clean, "\(files("b"))")
        XCTAssertFalse(files("b").contains("CARD/big.mov"))
        XCTAssertEqual(rows.of("b").last?.status, .failed(.timeout))
    }

    func test_stop_endsTheRun_whenOneDriveNoLongerAnswers() async throws {
        try clip("big.mov", 1 << 30)
        var cfg = try config(.init())
        let stuck = Flag(), stop = Flag(), ended = Flag()
        cfg.shouldCancel = { stop.isSet }
        let pipe = blockWritesOnB(&cfg, stuck: stuck)
        let copier = FanOutCopier(config: cfg)
        let run = Task { defer { ended.set() }; return try await copier.run() }
        let scene = try await waitUntil(5) { stuck.isSet }
        XCTAssertTrue(scene, "scene")
        stop.set()
        let done = try await waitUntil(20) { ended.isSet }
        XCTAssertTrue(done, "the run ends within 20 s of Stop")
        close(pipe.reader); close(pipe.writer)
        let results = try await run.value
        XCTAssertTrue(results.allSatisfy { !$0.success })
    }

    /// The drive goes silent when the finished copy is read back: neither proven nor called bad.
    func test_driveSilentDuringTheCheck_leavesTheCopyUnlisted() async throws {
        try clip("a.mov", 4 << 20)
        var cfg = try config(.init(call: 2, notice: 1))
        let copy = url("b/CARD/a.mov").path, onB = url("b").path, blocked = Flag()
        cfg._testOnDestReread = { dest, _, _ in
            guard dest == onB, !blocked.isSet else { return }
            // Opening a pipe nobody writes to never returns.
            if unlink(copy) == 0, mkfifo(copy, 0o644) == 0 { blocked.set() }
        }
        let results = try await FanOutCopier(config: cfg).run()
        XCTAssertTrue(blocked.isSet, "scene")
        XCTAssertEqual(results.map(\.success), [true, false])
        XCTAssertEqual(results.last?.failureReason, .timeout)
        XCTAssertTrue(results.last?.verifiedSourcePaths.isEmpty ?? false)
        XCTAssertTrue(files("b").contains("CARD/a.mov"), "neither moved nor deleted: \(files("b"))")
        XCTAssertFalse(files("b").contains { $0.hasSuffix(".mhl") }, "\(files("b"))")
        close(open(copy, O_RDWR | O_NONBLOCK))   // wakes the reader

        // Next run, drive back with the copy as written: read again, then listed.
        try fm.removeItem(atPath: copy)
        try fm.copyItem(at: url("CARD/a.mov"), to: URL(fileURLWithPath: copy))
        let again = try await FanOutCopier(config: try config(.init())).run()
        XCTAssertTrue(again.allSatisfy(\.success))
        XCTAssertTrue(files("b").contains { $0.hasSuffix(".mhl") })
    }

    func test_fileOfADriveGivenUp_neverLands() async throws {
        let target = url("CARD/clip.mov")
        try Data("earlier".utf8).write(to: target)
        let writer = try await DestWriter(destPath: target.path, displayName: "x", verifyMode: .fast,
                                          requiresFullFsync: false)
        try await writer.write(data: Data("late".utf8))
        do {
            _ = try await writer.finalize(fileHash: "", sourceSize: 4, keepReplaced: true, mayLand: { false })
            XCTFail("must not land")
        } catch {}
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "earlier")
        XCTAssertEqual(files("CARD"), ["clip.mov"])
    }

    /// Another run's sweep stuck on a silent drive never holds up the writers.
    func test_aSweepThatHangs_doesNotDelayTheWriters() async throws {
        let cleaner = OrphanCleaner(), swept = Flag(), written = Flag()
        for i in 0..<20_000 { fm.createFile(atPath: url("CARD/\(i).mov").path, contents: nil) }
        let dir = url("CARD")
        let sweep = Task {
            for _ in 0..<3 { await cleaner.cleanOrphans(rollFolders: [dir], destRoots: []) }
            swept.set()
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        cleaner.registerActive("x"); written.set()
        XCTAssertTrue(written.isSet && !swept.isSet, "registered while the sweep still runs")
        _ = await sweep.value
    }

    func test_runThatThrows_marksTheSilentDrive_andWritesNoLogThere() throws {
        struct Broken: Error {}
        let a = url("a").path, b = url("b").path
        for d in [a, b] { try fm.createDirectory(atPath: d, withIntermediateDirectories: true) }
        var results = TransferViewModel.failedRunResults(error: Broken(), configName: "M", destinations: [a, b],
                                                         startedAt: Date(), silent: [b])
        XCTAssertEqual(results.last?.destinationResults.first?.failureReason, .timeout)
        XCTAssertEqual(results.last?.errorMessage, DestFailureReason.timeout.displayMessage)
        XCTAssertTrue(results.first?.destinationResults.isEmpty ?? false)
        var config = BackupConfiguration(); config.logEnabled = true; config.logLocation = .sameAsDestination
        BackupLogWriter.writeFanOutLogs(config: config, sources: [url("CARD").path], results: &results, preset: nil)
        XCTAssertFalse(files("a").isEmpty, "scene")
        XCTAssertEqual(files("b"), [])
    }
}
