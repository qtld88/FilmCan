import XCTest
@testable import FilmCan

/// One bad clip, one full drive or one crash costs only what it touched, and is named.
final class ClipFailsAloneTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        let base = fm.temporaryDirectory.appendingPathComponent("clipalone-\(UUID().uuidString)")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        tmp = URL(fileURLWithPath: String(cString: realpath(base.path, nil)))
    }

    override func tearDown() { try? fm.removeItem(at: tmp) }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }

    @discardableResult private func write(_ rel: String, _ n: Int = 50_000) throws -> Data {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(count: n)
        d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, n) }
        try d.write(to: url(rel))
        return d
    }

    private func config(_ dest: URL? = nil, _ mode: VerifyMode = .fast) throws -> FanOutCopier.Configuration {
        let d = dest ?? url("d")
        try fm.createDirectory(at: d, withIntermediateDirectories: true)
        return FanOutCopier.Configuration(
            sources: [url("A001").path],
            destinations: [DestWriter.Config(destPath: d.path, displayName: "d", verifyMode: mode,
                                             requiresFullFsync: false, chunkSize: nil)],
            verifyMode: mode, mhlBasePath: nil, dryRun: false)
    }

    private final class Asked: @unchecked Sendable {
        private let lock = NSLock(); private var names: [String] = []
        func add(_ n: [String]) { lock.lock(); names += n; lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return names }
    }

    // MARK: After a crash

    func test_aClipLandedBeforeACrash_isKeptWithoutAQuestion_anotherOneIsAsked() async throws {
        let same = try write("A001/a.mov"); try write("A001/b.mov")
        try fm.createDirectory(at: url("d/A001"), withIntermediateDirectories: true)
        try same.write(to: url("d/A001/a.mov"))
        let other = try write("d/A001/b.mov")
        let asked = Asked()
        var cfg = try config()
        cfg.duplicatePolicy = .ask
        cfg.duplicateResolver = { conflicts in asked.add(conflicts.map(\.fileName)); return [:] }
        let r = try await FanOutCopier(config: cfg).run()[0]
        XCTAssertEqual(asked.all, ["b.mov"])
        XCTAssertEqual(r.adoptedFileNames, ["a.mov"])
        XCTAssertEqual(try Data(contentsOf: url("d/A001/b.mov")), other)
    }

    // MARK: Room

    func test_aFullDrive_takesARunThatReplacesItsOwnFiles() async throws {
        let image = url("small.dmg").path
        func hdiutil(_ args: [String]) throws -> Bool {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); p.arguments = args
            p.standardOutput = Pipe(); p.standardError = Pipe()
            try p.run(); p.waitUntilExit(); return p.terminationStatus == 0
        }
        let mount = url("mnt")
        guard try hdiutil(["create", "-size", "48m", "-fs", "HFS+", "-volname", "small", image]),
              try hdiutil(["attach", image, "-nobrowse", "-mountpoint", mount.path]) else { throw XCTSkip("no hdiutil") }
        defer { _ = try? hdiutil(["detach", mount.path, "-force"]) }
        for i in 0..<12 { try write("A001/c\(i).mov", 2_500_000) }
        let dest = mount.appendingPathComponent("b")
        var cfg = try config(dest)
        let first = try await FanOutCopier(config: cfg).run()[0]
        XCTAssertTrue(first.success)
        cfg.forceRecopy = true
        let again = try await FanOutCopier(config: cfg).run()[0]
        XCTAssertTrue(again.success, String(describing: again.failureReason))
        XCTAssertEqual(again.filesTransferred, 12)
        // New clips do need their own room.
        for i in 0..<8 { try write("A001/n\(i).mov", 2_500_000) }
        do { _ = try await FanOutCopier(config: cfg).run(); XCTFail("does not fit") }
        catch FanOutCopier.Error.insufficientSpace {}
    }

    func test_anotherCopyRunning_countsAgainstTheRoomLeft() {
        let promises = SpacePromises(), run = UUID()
        promises.begin(["/v/a": 100, "/w/a": 5], run: run)
        promises.landed(30, at: "/v/a", run: run)
        let key: (String) -> String? = { $0.hasPrefix("/v") ? "v" : "w" }
        XCTAssertEqual(promises.bytes(onVolume: "v", keyFor: key), 70)
        func short() -> [DestinationSpaceCheck.Shortfall] {
            DestinationSpaceCheck.shortfalls(
                destinations: ["/v/b"], requiredBytes: 50,
                probe: { _ in .init(volumeKey: "v", available: 100, writableNow: 100) },
                promised: { promises.bytes(onVolume: $0, keyFor: key) })
        }
        XCTAssertEqual(short().first?.promised, 70)
        promises.end(run)
        XCTAssertEqual(short(), [])
    }

    // MARK: Causes and counts

    private func written(_ name: String) -> DestWriterResult {
        var r = DestWriterResult(destPath: "/d", displayName: "d", success: true, bytesTransferred: 10,
                                 filesTransferred: 1, durationSec: 0, mhlPath: nil, failureReason: nil,
                                 verifyMode: .fast, destHashFromStream: nil, writtenFilePath: "/d/\(name)")
        r.transferredRelPath = name
        return r
    }

    @MainActor func test_oneMismatch_countsOneFile_andIsNamedBehindAnotherCause() {
        var b = DestResultBuilder(destPath: "/tmp", displayName: "d", verifyMode: .fast)
        b.incorporate(written("a.mov"))
        b.incorporate(written("b.mov"), rejected: true)
        b.markVerificationFailed("b.mov")
        b.markCancelled()
        let r = b.build()
        XCTAssertEqual(r.filesFailedAfterCopy, 1)
        XCTAssertEqual(r.filesTransferred, 1)
        XCTAssertEqual(r.transferredFileNames, ["a.mov"])
        XCTAssertEqual(r.failureReason, .userCancel)
        XCTAssertTrue(TransferViewModel.destinationWarning(r)?.contains("b.mov") == true)
    }

    func test_aFileThatChanged_isNotBlamedOnTheCard() async throws {
        for mode in [VerifyMode.fast, .paranoid] {
            try write("A001/a.mov"); try write("A001/b.mov")
            let path = url("A001/b.mov")
            var cfg = try config(url("d-\(mode)"), mode)
            let done = Asked()
            cfg._testOnDestReread = nil
            cfg._testSourceReadAttempt = { p, offset, _ in
                guard p.hasSuffix("b.mov"), offset == 0 else { return }
                if done.all.isEmpty { done.add(["read"]) } else if done.all.count == 1 {
                    done.add(["changed"])
                    try? Data(repeating: 7, count: 50_000).write(to: path)
                }
            }
            let copier = FanOutCopier(config: cfg)
            let r = try await copier.run()[0]
            XCTAssertFalse(r.success, "\(mode)")
            XCTAssertEqual(r.transferredFileNames, ["a.mov"], "\(mode)")
            XCTAssertEqual(copier.sourceHealth[url("A001").path]?.verdict, .good, "\(mode)")
            XCTAssertTrue(r.failureReason?.displayMessage.contains("changed") == true, "\(mode) \(String(describing: r.failureReason))")
        }
    }

    func test_aListThatCannotBeWritten_isTheCauseShown() async throws {
        try write("A001/a.mov")
        var cfg = try config()
        cfg._testForceMHLAppendFailure = true
        let states = Asked()
        cfg.progressHandler = { p in states.add(["\(p.status)"]) }
        let r = try await FanOutCopier(config: cfg).run()[0]
        guard case .listNotWritten = r.failureReason else { return XCTFail("\(String(describing: r.failureReason))") }
        XCTAssertTrue(states.all.last?.contains("listNotWritten") == true, "the row does not stay green")
        XCTAssertEqual(r.mismatchedFiles, [])
    }

    // MARK: Slow reads

    func test_aDriveWakingUp_isNotAWornCard() {
        XCTAssertEqual(SourceHealth(slowReads: 2).verdict, .good)
        XCTAssertEqual(SourceHealth(slowReads: 3).verdict, .suspect)
        XCTAssertEqual(SourceHealth(slowReads: 1, verySlowReads: 1).verdict, .suspect)
    }
}
