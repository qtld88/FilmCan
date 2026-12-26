import XCTest
@testable import FilmCan

/// Every read attempt seen by the `_testSourceReadAttempt` seam, plus a scripted fault.
private final class ReadLog: @unchecked Sendable {
    struct Attempt: Equatable { let name: String; let offset: Int64; let attempt: Int }
    private let lock = NSLock()
    private var attempts: [Attempt] = []
    private var cancelled = false
    private var state: [String: Int] = [:]

    func add(_ path: String, _ offset: Int64, _ attempt: Int) {
        lock.lock(); defer { lock.unlock() }
        attempts.append(.init(name: (path as NSString).lastPathComponent, offset: offset, attempt: attempt))
    }
    var all: [Attempt] { lock.lock(); defer { lock.unlock() }; return attempts }
    func of(_ name: String) -> [Attempt] { all.filter { $0.name == name } }

    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    /// Increments and returns a named counter (fire-once faults).
    func bump(_ key: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        state[key, default: 0] += 1
        return state[key]!
    }
}

/// Source reads are retried, timed and summed up in a per-root `SourceHealth`.
/// Real temp dirs; faults are injected per read attempt through
/// `FanOutCopier.Configuration._testSourceReadAttempt`.
final class FanOutCopierSourceReadRetryTests: XCTestCase {

    var tmpDir: URL!
    private let fm = FileManager.default
    /// Short pauses so a retry costs milliseconds in tests.
    private let fastPolicy = SourceReadPolicy(pauses: [0.01, 0.01, 0.01, 0.01])

    override func setUp() async throws {
        tmpDir = fm.temporaryDirectory
            .appendingPathComponent("fanout-retry-\(UUID().uuidString)")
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

    /// A card with a 40 MiB clip (several chunks) and a small one.
    private func makeCard() throws -> URL {
        let card = try makeDir("A001")
        try randomData(40 * 1024 * 1024).write(to: card.appendingPathComponent("clip.mov"))
        try randomData(256 * 1024).write(to: card.appendingPathComponent("small.mov"))
        return card
    }

    private func config(sources: [String], dests: [URL], verify: VerifyMode = .paranoid,
                        log: ReadLog, policy: SourceReadPolicy? = nil,
                        fault: (@Sendable (String, Int64, Int) throws -> Void)? = nil) -> FanOutCopier.Configuration {
        var cfg = FanOutCopier.Configuration(
            sources: sources,
            destinations: dests.map {
                DestWriter.Config(destPath: $0.path, displayName: $0.lastPathComponent,
                                  verifyMode: verify, requiresFullFsync: false, chunkSize: nil)
            },
            verifyMode: verify,
            mhlBasePath: nil,
            dryRun: false,
            progressHandler: nil,
            shouldCancel: { log.isCancelled }
        )
        cfg.sourceReadPolicy = policy ?? fastPolicy
        cfg._testSourceReadAttempt = { path, offset, attempt in
            log.add(path, offset, attempt)
            try fault?((path as NSString).lastPathComponent, offset, attempt)
        }
        return cfg
    }

    private func tempFiles(under root: URL) -> [String] {
        let e = fm.enumerator(atPath: root.path)
        var out: [String] = []
        while let p = e?.nextObject() as? String {
            if (p as NSString).lastPathComponent.hasPrefix(".filmcan-") { out.append(p) }
        }
        return out
    }

    // MARK: - Clean run

    func test_cleanRun_good_noRetries_eachChunkReadOncePerPass() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let log = ReadLog()
        // Default policy here: the real 5 s slow-read limit. Spot check off: this
        // counts the copy pass only (FanOutCopierSpotCheckTests counts the windows).
        var cfg = config(sources: [card.path], dests: [d1], verify: .fast, log: log, policy: SourceReadPolicy())
        cfg._testSpotCheckSource = false
        let copier = FanOutCopier(config: cfg)
        let results = try await copier.run()

        XCTAssertTrue(results.allSatisfy(\.success))
        XCTAssertEqual(Array(copier.sourceHealth.keys), [card.path], "one entry per source root")
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h, SourceHealth())
        XCTAssertEqual(h.verdict, .good)
        XCTAssertTrue(log.all.allSatisfy { $0.attempt == 1 }, "a clean run never retries")
        let offsets = log.of("clip.mov").map(\.offset)
        XCTAssertEqual(offsets, Array(Set(offsets)).sorted(), "Fast reads each chunk of the source once, in order")
        XCTAssertGreaterThan(offsets.count, 1)
    }

    // MARK: - Transient error

    func test_transientError_thenSuccess_copiedAndVerified_suspect() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1"), d2 = try makeDir("d2")
        let log = ReadLog()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1, d2], log: log,
            fault: { name, offset, attempt in
                if name == "clip.mov", offset > 0, attempt == 1, log.bump("transient") == 1 {
                    throw POSIXError(.EIO)
                }
            }))
        let results = try await copier.run()

        XCTAssertTrue(results.allSatisfy(\.success), "a read that works when tried again copies normally")
        let source = try Data(contentsOf: card.appendingPathComponent("clip.mov"))
        for d in [d1, d2] {
            let copy = try Data(contentsOf: d.appendingPathComponent("A001/clip.mov"))
            XCTAssertEqual(copy, source, "destination bytes identical (no partial chunk broadcast) at \(d.lastPathComponent)")
            let r = try XCTUnwrap(results.first { $0.destinationPath == d.path })
            XCTAssertTrue(r.verifiedSourcePaths.contains { $0.hasSuffix("clip.mov") }, "verified at \(d.lastPathComponent)")
        }
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h.retriedReads, 1)
        XCTAssertEqual(h.failedReads, 0)
        XCTAssertEqual(h.verdict, .suspect)
        let failedOffset = try XCTUnwrap(log.of("clip.mov").first { $0.attempt == 1 && $0.offset > 0 }?.offset)
        XCTAssertTrue(log.of("clip.mov").contains { $0.offset == failedOffset && $0.attempt == 2 },
                      "the retry reads the same offset")
    }

    // MARK: - Persistent error

    func test_persistentError_failsFilePerDest_unreliable_otherFilesCopied() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1"), d2 = try makeDir("d2")
        let log = ReadLog()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1, d2], log: log,
            fault: { name, offset, _ in
                if name == "clip.mov", offset > 0 { throw POSIXError(.EIO) }
            }))
        let results = try await copier.run()

        for d in [d1, d2] {
            XCTAssertFalse(fm.fileExists(atPath: d.appendingPathComponent("A001/clip.mov").path),
                           "no incomplete file at \(d.lastPathComponent)")
            XCTAssertTrue(fm.fileExists(atPath: d.appendingPathComponent("A001/small.mov").path))
            XCTAssertEqual(tempFiles(under: d), [])
            let r = try XCTUnwrap(results.first { $0.destinationPath == d.path })
            XCTAssertFalse(r.success)
            XCTAssertEqual(r.filesTransferred, 1)
        }
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h.failedReads, 1)
        XCTAssertEqual(h.verdict, .unreliable)
        let attempts = log.of("clip.mov").filter { $0.offset > 0 }.map(\.attempt)
        XCTAssertEqual(attempts, [1, 2, 3, 4, 5], "five attempts, then the file fails")
    }

    // MARK: - Slow read

    func test_slowRead_suspect() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let log = ReadLog()
        var policy = fastPolicy
        policy.slowReadSeconds = 0.5
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1], verify: .fast, log: log, policy: policy,
            fault: { name, offset, _ in
                if name == "clip.mov", offset == 0 { Thread.sleep(forTimeInterval: 0.8) }
            }))
        let results = try await copier.run()

        XCTAssertTrue(results.allSatisfy(\.success))
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertGreaterThanOrEqual(h.slowReads, 1)
        XCTAssertEqual(h.retriedReads, 0)
        XCTAssertEqual(h.verdict, .suspect)
    }

    // MARK: - Disconnected

    func test_disconnected_ENXIO_noRetry_fileFailsAsToday() async throws {
        try await assertDisconnected(code: .ENXIO)
    }

    func test_disconnected_ENODEV_noRetry_fileFailsAsToday() async throws {
        try await assertDisconnected(code: .ENODEV)
    }

    private func assertDisconnected(code: POSIXErrorCode) async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let log = ReadLog()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1], log: log,
            fault: { name, offset, _ in
                if name == "clip.mov", offset > 0 { throw POSIXError(code) }
            }))
        let results = try await copier.run()

        XCTAssertEqual(log.of("clip.mov").filter { $0.offset > 0 }.map(\.attempt), [1], "no retry storm")
        XCTAssertFalse(fm.fileExists(atPath: d1.appendingPathComponent("A001/clip.mov").path))
        XCTAssertTrue(fm.fileExists(atPath: d1.appendingPathComponent("A001/small.mov").path))
        XCTAssertEqual(tempFiles(under: d1), [])
        let r = try XCTUnwrap(results.first)
        XCTAssertFalse(r.success)
        guard case .ioError = r.failureReason else {
            return XCTFail("a disconnected source fails the file like any read error, got \(String(describing: r.failureReason))")
        }
        XCTAssertEqual(copier.sourceHealth[card.path]?.failedReads, 0, "a pulled card says nothing about its health")
    }

    // MARK: - Stop during a retry pause

    func test_cancelDuringBackoff_copy_isCancelledNotFailedRead() async throws {
        let card = try makeCard()
        let d1 = try makeDir("d1")
        let log = ReadLog()
        let slowPauses = SourceReadPolicy(pauses: [5, 5, 5, 5])
        let started = Date()
        let copier = FanOutCopier(config: config(
            sources: [card.path], dests: [d1], log: log, policy: slowPauses,
            fault: { name, offset, _ in
                if name == "clip.mov", offset > 0 {
                    // Stop arrives in the middle of the 5 s pause.
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { log.cancel() }
                    throw POSIXError(.EIO)
                }
            }))
        let results = try await copier.run()

        XCTAssertLessThan(Date().timeIntervalSince(started), 4, "Stop cuts the pause short")
        XCTAssertEqual(log.of("clip.mov").filter { $0.offset > 0 }.map(\.attempt), [1])
        XCTAssertFalse(fm.fileExists(atPath: d1.appendingPathComponent("A001/clip.mov").path))
        XCTAssertEqual(tempFiles(under: d1), [])
        let r = try XCTUnwrap(results.first)
        XCTAssertFalse(r.success)
        XCTAssertEqual(r.failureReason, .userCancel, "a stop is not a read error")
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h.failedReads, 0)
        XCTAssertEqual(h.retriedReads, 0)
    }

    func test_cancelDuringBackoff_paranoidSourceReread_isCancelledNotVerifyFailure() async throws {
        let card = try makeDir("A001")
        try randomData(256 * 1024).write(to: card.appendingPathComponent("only.mov"))
        let d1 = try makeDir("d1")
        let log = ReadLog()
        let slowPauses = SourceReadPolicy(pauses: [5, 5, 5, 5])
        let started = Date()
        var cfg = config(
            sources: [card.path], dests: [d1], log: log, policy: slowPauses,
            fault: { name, offset, attempt in
                // First read of offset 0 is the copy; the second is the Paranoid re-read.
                if name == "only.mov", offset == 0, attempt == 1, log.bump("reread") == 2 {
                    log.cancel(); throw POSIXError(.EIO)
                }
            })
        cfg.shouldAbandonVerify = { log.isCancelled }   // Stop Now: a plain Stop lets the checks finish
        let copier = FanOutCopier(config: cfg)
        let results = try await copier.run()

        XCTAssertLessThan(Date().timeIntervalSince(started), 4, "Stop cuts the pause short")
        let r = try XCTUnwrap(results.first)
        XCTAssertFalse(r.success)
        XCTAssertNotEqual(r.failureReason, .verify, "a stop during the source re-read is not a verification failure")
        XCTAssertEqual(r.failureReason, .userCancel)
        let h = try XCTUnwrap(copier.sourceHealth[card.path])
        XCTAssertEqual(h.failedReads, 0)
    }

    // MARK: - Task cancelled without a user Stop

    /// A cancelled Swift task (no Stop from the user) must not turn a retried read
    /// into "Source read failed: CancellationError": only Stop ends a retry pause.
    func test_taskCancelledWithoutStop_retryStillReads_notCountedAsFailure() async throws {
        let url = tmpDir.appendingPathComponent("clip.mov")
        let bytes = randomData(64 * 1024)
        try bytes.write(to: url)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let reads = SourceReads(
            policy: fastPolicy, shouldCancel: { false },
            attemptHook: { _, _, attempt in if attempt == 1 { throw POSIXError(.EIO) } })
        reads.reset(roots: [tmpDir.path])
        let task = Task { () -> Result<Data?, Swift.Error> in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                return .success(try await reads.readChunk(
                    fd: handle.fileDescriptor, path: url.path, root: self.tmpDir.path,
                    offset: 0, count: bytes.count))
            } catch { return .failure(error) }
        }
        let outcome = await task.value
        let data = try outcome.get()
        XCTAssertEqual(data, bytes, "the retry reads the bytes")
        let h = try XCTUnwrap(reads.snapshot[tmpDir.path])
        XCTAssertEqual(h.retriedReads, 1)
        XCTAssertEqual(h.failedReads, 0)
    }

    // MARK: - SourceHealth value

    func test_sourceHealth_verdictAndCodable() throws {
        XCTAssertEqual(SourceHealth().verdict, .good)
        XCTAssertEqual(SourceHealth(retriedReads: 1).verdict, .suspect)
        XCTAssertEqual(SourceHealth(slowReads: 2).verdict, .good, "a drive that was asleep")
        XCTAssertEqual(SourceHealth(slowReads: 3).verdict, .suspect)
        XCTAssertEqual(SourceHealth(slowReads: 1, verySlowReads: 1).verdict, .suspect)
        XCTAssertEqual(SourceHealth(retriedReads: 3, failedReads: 1).verdict, .unreliable)
        XCTAssertEqual(SourceHealth(spotMismatches: 1).verdict, .unreliable)
        XCTAssertEqual(SourceHealth(filesReadDifferently: 1).verdict, .unreliable)
        let h = SourceHealth(retriedReads: 2, slowReads: 1)
        let back = try JSONDecoder().decode(SourceHealth.self, from: JSONEncoder().encode(h))
        XCTAssertEqual(back, h)
    }
}
