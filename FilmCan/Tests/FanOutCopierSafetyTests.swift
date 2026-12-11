import XCTest
@testable import FilmCan

/// Thread-safe cancel flag for driving FanOutCopier.Configuration.shouldCancel.
private final class CancelBox: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    func set() { lock.lock(); cancelled = true; lock.unlock() }
    func get() -> Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
}

/// Deliberate-fault and performance tests for the fan-out engine.
/// These hit real temp dirs (and, where noted, a real small disk image) and
/// inject errors to prove the safety contracts hold and that copy throughput
/// has not regressed (e.g. an accidental re-introduction of F_NOCACHE).
final class FanOutCopierSafetyTests: XCTestCase {

    var tmpDir: URL!

    override func setUp() async throws {
        tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fanout-safety-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tmpDir = tmpDir {
            // Restore perms in case a test left a dir read-only, so removal works.
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: tmpDir.path)
            try? FileManager.default.removeItem(at: tmpDir)
        }
    }

    // MARK: - Helpers

    /// Fast random fill (per-byte `UInt8.random` is far too slow for >100MB).
    private func randomData(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        return Data(bytes)
    }

    // MARK: - Performance regression

    /// Pure copy throughput (fast verify = no re-read). Catches the F_NOCACHE
    /// regression that capped SSD→SSD at ~160 MB/s. Floor is 200 MB/s: comfortably
    /// above the bug (~160) yet below healthy-but-loaded throughput (~300+ measured
    /// on a busy machine), so it flags the regression without flaking under CI load.
    /// A higher floor (400) tripped on machine contention alone.
    func test_perf_throughput_fastMode_aboveFloor() async throws {
        let sizeBytes = 128 * 1024 * 1024 // 128 MB
        let sourceURL = tmpDir.appendingPathComponent("perf-source.bin")
        try randomData(sizeBytes).write(to: sourceURL)

        let dest = tmpDir.appendingPathComponent("perf-dest")
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)

        let config = FanOutCopier.Configuration(
            sources: [sourceURL.path],
            destinations: [
                DestWriter.Config(destPath: dest.path, displayName: "Perf",
                                  verifyMode: .fast, requiresFullFsync: false, chunkSize: nil)
            ],
            verifyMode: .fast,
            mhlBasePath: nil,
            dryRun: false,
            progressHandler: nil
        )

        let start = Date()
        let results = try await FanOutCopier(config: config).run()
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(results[0].success)

        let mbps = (Double(sizeBytes) / (1024 * 1024)) / elapsed
        print(String(format: "⏱  fan-out copy throughput: %.0f MB/s (%d MB in %.3fs)",
                     mbps, sizeBytes / (1024 * 1024), elapsed))

        XCTAssertGreaterThan(mbps, 200,
            "Copy throughput \(Int(mbps)) MB/s below floor — possible F_NOCACHE / caching regression")
    }

    // MARK: - Safety: unwritable destination

    /// A read-only destination must abort the run with a clear error and must
    /// NOT leave a partially-copied data file at a good sibling destination.
    func test_safety_unwritableDestination_abortsWithoutCopyingData() async throws {
        let fm = FileManager.default
        let sourceURL = tmpDir.appendingPathComponent("src.bin")
        try randomData(512 * 1024).write(to: sourceURL)

        let goodDest = tmpDir.appendingPathComponent("good-dest")
        let badDest = tmpDir.appendingPathComponent("bad-dest")
        try fm.createDirectory(at: goodDest, withIntermediateDirectories: true)
        try fm.createDirectory(at: badDest, withIntermediateDirectories: true)
        // Make the bad dest read-only so .filmcan/MHL scaffolding can't be created.
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: badDest.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: badDest.path) }

        let config = FanOutCopier.Configuration(
            sources: [sourceURL.path],
            destinations: [
                DestWriter.Config(destPath: goodDest.path, displayName: "Good",
                                  verifyMode: .paranoid, requiresFullFsync: false, chunkSize: nil),
                DestWriter.Config(destPath: badDest.path, displayName: "Bad",
                                  verifyMode: .paranoid, requiresFullFsync: false, chunkSize: nil)
            ],
            verifyMode: .paranoid,
            mhlBasePath: nil,
            dryRun: false,
            progressHandler: nil
        )

        do {
            _ = try await FanOutCopier(config: config).run()
            XCTFail("Run should throw when a destination is unwritable")
        } catch {
            // Expected — any thrown error is acceptable here.
        }

        // Safety contract: no real data file copied to the good dest on a
        // setup-time failure.
        let copied = goodDest.appendingPathComponent("src.bin")
        XCTAssertFalse(fm.fileExists(atPath: copied.path),
                       "No data must be copied when the run aborts at setup")
        // And no orphaned temp files anywhere under the good dest.
        if let items = try? fm.contentsOfDirectory(atPath: goodDest.path) {
            XCTAssertFalse(items.contains { $0.hasPrefix(".filmcan-") },
                           "No leftover temp files at good dest")
        }
    }

    // MARK: - Safety: cancellation

    /// Cancelling mid-copy must abort promptly and leave NO final file and NO
    /// orphaned temp file at the destination. The cancel flag is flipped on the
    /// first progress emit (called synchronously from the writer), so the writer
    /// hits its pre-finalize cancel check before renaming temp → final.
    func test_cancel_midCopy_abortsWithoutFinalFileOrTemp() async throws {
        let fm = FileManager.default
        let sourceURL = tmpDir.appendingPathComponent("cancel-src.bin")
        try randomData(64 * 1024 * 1024).write(to: sourceURL)

        let dest = tmpDir.appendingPathComponent("cancel-dest")
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)

        let box = CancelBox()
        let config = FanOutCopier.Configuration(
            sources: [sourceURL.path],
            destinations: [
                DestWriter.Config(destPath: dest.path, displayName: "C",
                                  verifyMode: .paranoid, requiresFullFsync: false, chunkSize: 65536)
            ],
            verifyMode: .paranoid,
            mhlBasePath: nil,
            dryRun: false,
            progressHandler: { _ in box.set() },
            shouldCancel: { box.get() }
        )

        let results = try await FanOutCopier(config: config).run()

        XCTAssertFalse(fm.fileExists(atPath: dest.appendingPathComponent("cancel-src.bin").path),
                       "Cancelled copy must not leave a finalized file")
        let items = (try? fm.contentsOfDirectory(atPath: dest.path)) ?? []
        XCTAssertFalse(items.contains { $0.hasPrefix(".filmcan-") },
                       "Cancelled copy must not leave a temp file (DestWriter.deinit cleans it)")
        XCTAssertTrue(results.allSatisfy { !$0.success },
                      "A cancelled destination must not report success")
    }

    // MARK: - Stop drains the verify lane, Stop Now abandons it

    private final class StopBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stop = false
        private var abandon = false
        private var released = false
        private var maxCopied = 0
        private var pending: [Int] = []
        func setStop() { lock.lock(); stop = true; lock.unlock() }
        func setAbandon() { lock.lock(); abandon = true; stop = true; lock.unlock() }
        func release() { lock.lock(); released = true; lock.unlock() }
        var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stop }
        var isAbandoned: Bool { lock.lock(); defer { lock.unlock() }; return abandon }
        var isReleased: Bool { lock.lock(); defer { lock.unlock() }; return released }
        func noteCopied(_ n: Int) -> Int {
            lock.lock(); defer { lock.unlock() }
            maxCopied = max(maxCopied, n); return maxCopied
        }
        func notePending(_ n: Int) { lock.lock(); pending.append(n); lock.unlock() }
        var pendingSeen: [Int] { lock.lock(); defer { lock.unlock() }; return pending }
    }

    /// Polls `condition` for up to 10 s from inside a synchronous engine hook.
    private static func waitUntil(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(10)
        while !condition() && Date() < deadline { Thread.sleep(forTimeInterval: 0.005) }
    }

    private func makeCard(files: Int, bytes: Int) throws -> (card: URL, dest: URL) {
        let card = tmpDir.appendingPathComponent("A001")
        let dest = tmpDir.appendingPathComponent("stop-dest")
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        for i in 0..<files {
            try randomData(bytes).write(to: card.appendingPathComponent(String(format: "C%04d.MOV", i)))
        }
        return (card, dest)
    }

    private func stopConfig(card: URL, dest: URL, mode: VerifyMode, box: StopBox,
                            progress: (@Sendable (DestProgress) -> Void)?) -> FanOutCopier.Configuration {
        var cfg = FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "D",
                                             verifyMode: mode, requiresFullFsync: false, chunkSize: 65536)],
            verifyMode: mode, mhlBasePath: nil, dryRun: false,
            progressHandler: progress,
            shouldCancel: { box.isStopped })
        cfg.shouldAbandonVerify = { box.isAbandoned }
        return cfg
    }

    private func manifestNames(dest: URL) -> Set<String> {
        Set(FanOutCopier.loadExistingMHLEntries(
            destPath: dest.path, rootName: "A001",
            rollFolder: dest.appendingPathComponent("A001").path).map(\.fileName))
    }

    private func chainCount(dest: URL) -> Int {
        ASCMHLChain.read(ascmhlDir: dest.appendingPathComponent("A001/ascmhl")).count
    }

    private static func isVerifyEmit(_ p: DestProgress) -> Bool {
        ["Verifying", "✓", "✗", "Stopped"].contains { p.currentFile.hasPrefix($0) }
    }

    /// First Stop stops copying but every file already copied is still verified
    /// and written to the (partial) manifest. The pending count only falls, to 0.
    func test_stop_drainsAlreadyCopiedFiles_intoPartialManifest() async throws {
        let (card, dest) = try makeCard(files: 5, bytes: 1024 * 1024)
        let box = StopBox()
        var cfg = stopConfig(card: card, dest: dest, mode: .fast, box: box, progress: { p in
            if box.noteCopied(p.filesCompleted) >= 3 { box.setStop() }
            if box.isReleased, Self.isVerifyEmit(p) { box.notePending(p.pendingVerifyFiles) }
        })
        // Hold the verify lane until three files are copied and Stop is pressed, so
        // copied-but-unverified files are waiting when the user stops.
        cfg._testOnDestReread = { _, _, _ in
            guard !box.isReleased else { return }
            Self.waitUntil { box.isStopped }
            Thread.sleep(forTimeInterval: 0.3)
            box.release()
        }

        let results = try await FanOutCopier(config: cfg).run()
        let r = try XCTUnwrap(results.first)

        let fm = FileManager.default
        let onDisk = Set(((try? fm.contentsOfDirectory(atPath: dest.appendingPathComponent("A001").path)) ?? [])
            .filter { $0.hasSuffix(".MOV") })
        XCTAssertEqual(onDisk.count, 3, "copying stops at the third file (plan order)")
        XCTAssertEqual(manifestNames(dest: dest), onDisk, "every copied file is verified and inscribed")
        XCTAssertEqual(chainCount(dest: dest), 0, "a stopped run never seals its generation")
        XCTAssertFalse(r.success)
        XCTAssertEqual(r.failureReason, .userCancel)
        XCTAssertEqual(r.verifiedSourcePaths.count, 3)

        let pending = box.pendingSeen
        XCTAssertFalse(pending.isEmpty)
        XCTAssertEqual(pending, pending.sorted(by: >), "the pending count never rises after Stop: \(pending)")
        XCTAssertEqual(pending.last, 0)
        XCTAssertLessThanOrEqual(pending.max() ?? 0, 3)
    }

    /// Stop pressed during the verify tail, once every file was copied: the drain
    /// verifies everything, so the run is complete and seals.
    func test_stop_duringVerifyTail_afterEverythingCopied_seals() async throws {
        let (card, dest) = try makeCard(files: 3, bytes: 512 * 1024)
        let box = StopBox()
        var cfg = stopConfig(card: card, dest: dest, mode: .fast, box: box, progress: { p in
            _ = box.noteCopied(p.filesCompleted)
        })
        cfg._testOnDestReread = { _, _, _ in
            guard !box.isStopped else { return }
            Self.waitUntil { box.noteCopied(0) >= 3 }
            Thread.sleep(forTimeInterval: 0.1)
            box.setStop()
        }

        let results = try await FanOutCopier(config: cfg).run()
        let r = try XCTUnwrap(results.first)
        XCTAssertTrue(r.success)
        XCTAssertEqual(manifestNames(dest: dest), ["C0000.MOV", "C0001.MOV", "C0002.MOV"])
        XCTAssertEqual(chainCount(dest: dest), 1)
    }

    private func runAbandon(mode: VerifyMode, atSourceReread: Bool) async throws -> (DestResult, URL, URL, TimeInterval) {
        let (card, dest) = try makeCard(files: 1, bytes: 8 * 1024 * 1024)
        let box = StopBox()
        var cfg = stopConfig(card: card, dest: dest, mode: mode, box: box, progress: { p in
            if atSourceReread, p.currentFile.hasPrefix("Verifying") { box.setAbandon() }
        })
        if !atSourceReread {
            cfg._testOnDestReread = { _, _, _ in box.setAbandon() }
        }
        let start = Date()
        let results = try await FanOutCopier(config: cfg).run()
        return (try XCTUnwrap(results.first), card, dest, Date().timeIntervalSince(start))
    }

    private func assertAbandoned(_ r: DestResult, dest: URL, file: StaticString = #filePath, line: UInt = #line) {
        let fm = FileManager.default
        let final = dest.appendingPathComponent("A001/C0000.MOV").path
        XCTAssertTrue(fm.fileExists(atPath: final), "an abandoned file keeps its final name", file: file, line: line)
        XCTAssertFalse(fm.fileExists(atPath: final + ".filmcan-unverified"), "Stop Now never quarantines", file: file, line: line)
        XCTAssertTrue(manifestNames(dest: dest).isEmpty, "an unchecked file is never inscribed", file: file, line: line)
        XCTAssertEqual(chainCount(dest: dest), 0, file: file, line: line)
        XCTAssertTrue(r.verifiedSourcePaths.isEmpty, file: file, line: line)
        XCTAssertFalse(r.success, file: file, line: line)
        XCTAssertEqual(r.failureReason, .userCancel, file: file, line: line)
    }

    func test_stopNow_fast_abandonsDestReread_keepsFileOutOfManifest() async throws {
        let (r, _, dest, _) = try await runAbandon(mode: .fast, atSourceReread: false)
        assertAbandoned(r, dest: dest)
    }

    func test_stopNow_paranoid_abandonsDestReread() async throws {
        let (r, _, dest, _) = try await runAbandon(mode: .paranoid, atSourceReread: false)
        assertAbandoned(r, dest: dest)
    }

    func test_stopNow_paranoid_abandonsSourceReread_deletesNothing() async throws {
        let (r, _, dest, _) = try await runAbandon(mode: .paranoid, atSourceReread: true)
        assertAbandoned(r, dest: dest)
    }

    func test_stoppingMessage_countsFilesStillBeingChecked() {
        XCTAssertEqual(DestinationListView.stoppingMessage(pendingVerifyFiles: 3, destinationCount: 2),
                       "Checking 3 files before stopping…")
        XCTAssertEqual(DestinationListView.stoppingMessage(pendingVerifyFiles: 1, destinationCount: 1),
                       "Checking 1 file before stopping…")
        XCTAssertEqual(DestinationListView.stoppingMessage(pendingVerifyFiles: 0, destinationCount: 2),
                       "Stopping the backups properly…")
        XCTAssertEqual(DestinationListView.stoppingMessage(pendingVerifyFiles: 0, destinationCount: 1),
                       "Stopping the backup properly…")
    }

    /// The next run adopts the abandoned file through the unmanifested-homonym hash
    /// compare: inscribed and proven without a recopy.
    func test_stopNow_thenSkipRun_adoptsAndInscribesTheFile() async throws {
        let (_, card, dest, _) = try await runAbandon(mode: .fast, atSourceReread: false)
        var cfg = FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "D",
                                             verifyMode: .fast, requiresFullFsync: false, chunkSize: 65536)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg.duplicatePolicy = .skip
        let results = try await FanOutCopier(config: cfg).run()
        let r = try XCTUnwrap(results.first)
        XCTAssertTrue(r.success)
        XCTAssertEqual(manifestNames(dest: dest), ["C0000.MOV"])
        XCTAssertTrue(r.verifiedSourcePaths.contains { $0.hasSuffix("/A001/C0000.MOV") })
    }

    // MARK: - Safety: insufficient space (real small disk image)

    /// Pre-flight must throw `insufficientSpace` and write NOTHING when the
    /// destination volume is too small for the payload. Uses a real ~12 MB
    /// disk image. Skips (not fails) if hdiutil isn't usable in this environment.
    /// QA 2026-12-11: the only destination vanished mid-file and history blamed the
    /// source ("Source corruption detected"). The copy stopped reading the source once
    /// every destination died, so its hash covered part of the file.
    func test_onlyDestinationDiesMidFile_paranoid_isNotSourceCorruption() async throws {
        let (card, dest) = try makeCard(files: 1, bytes: 128 * 1024 * 1024)
        var cfg = stopConfig(card: card, dest: dest, mode: .paranoid, box: StopBox(), progress: nil)
        cfg._testDestWriteFailsFileNames = ["C0000.MOV"]
        do {
            let results = try await FanOutCopier(config: cfg).run()
            let r = try XCTUnwrap(results.first)
            XCTAssertFalse(r.success)
            XCTAssertFalse(String(describing: r.failureReason).lowercased().contains("corrupt"),
                           String(describing: r.failureReason))
        } catch FanOutCopier.Error.sourceCorruption {
            XCTFail("a dead destination is not source corruption")
        }
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: dest.appendingPathComponent("A001/C0000.MOV").path))
    }

    func test_safety_insufficientSpace_onSmallVolume() async throws {
        let fm = FileManager.default

        // 12 MB volume, then try to copy a 40 MB payload into it.
        let imagePath = tmpDir.appendingPathComponent("tiny.dmg").path
        guard let mountPoint = try makeSmallVolume(imagePath: imagePath, megabytes: 12) else {
            throw XCTSkip("hdiutil not available / could not create test volume")
        }
        defer { detachVolume(mountPoint: mountPoint) }

        let sourceURL = tmpDir.appendingPathComponent("big.bin")
        try randomData(40 * 1024 * 1024).write(to: sourceURL)

        let config = FanOutCopier.Configuration(
            sources: [sourceURL.path],
            destinations: [
                DestWriter.Config(destPath: mountPoint, displayName: "Tiny",
                                  verifyMode: .fast, requiresFullFsync: false, chunkSize: nil)
            ],
            verifyMode: .fast,
            mhlBasePath: nil,
            dryRun: false,
            progressHandler: nil
        )

        do {
            _ = try await FanOutCopier(config: config).run()
            XCTFail("Should throw insufficientSpace")
        } catch let err as FanOutCopier.Error {
            switch err {
            case .insufficientSpace(let destPath, let available, let required):
                XCTAssertEqual(destPath, mountPoint)
                XCTAssertLessThan(available, required, "available must be < required")
            default:
                XCTFail("Wrong error: \(err)")
            }
        }

        // Nothing must have been written to the tiny volume.
        let copied = (mountPoint as NSString).appendingPathComponent("big.bin")
        XCTAssertFalse(fm.fileExists(atPath: copied),
                       "No data must be written when pre-flight rejects for space")
    }

    // MARK: - hdiutil helpers

    private func makeSmallVolume(imagePath: String, megabytes: Int) throws -> String? {
        let volName = "FCTiny-\(UUID().uuidString.prefix(8))"
        let create = Process()
        create.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        create.arguments = [
            "create", "-size", "\(megabytes)m", "-fs", "APFS",
            "-volname", String(volName), "-ov", imagePath
        ]
        try? create.run()
        create.waitUntilExit()
        guard create.terminationStatus == 0 else { return nil }

        let attach = Process()
        attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        attach.arguments = ["attach", imagePath, "-nobrowse"]
        let pipe = Pipe()
        attach.standardOutput = pipe
        try? attach.run()
        attach.waitUntilExit()
        guard attach.terminationStatus == 0 else { return nil }

        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        // Last whitespace-separated field of the matching line is the mount point.
        for line in out.split(separator: "\n") where line.contains("/Volumes/") {
            if let range = line.range(of: "/Volumes/") {
                return String(line[range.lowerBound...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private func detachVolume(mountPoint: String) {
        let detach = Process()
        detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        detach.arguments = ["detach", mountPoint, "-force"]
        try? detach.run()
        detach.waitUntilExit()
    }
}
