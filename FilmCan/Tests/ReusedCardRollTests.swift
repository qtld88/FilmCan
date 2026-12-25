import XCTest
@testable import FilmCan

/// A card emptied in the camera and used again never replaces the clips it brought before.
@MainActor
final class ReusedCardRollTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("reused-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? fm.removeItem(at: tmp)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }

    @discardableResult
    private func write(_ rel: String, _ n: Int = 40_000, date: Date? = nil) throws -> Data {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(count: n)
        d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try d.write(to: url(rel))
        if let date { try fm.setAttributes([.modificationDate: date], ofItemAtPath: url(rel).path) }
        return d
    }

    private func config(_ card: String, _ dests: [String]) throws -> FanOutCopier.Configuration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        return FanOutCopier.Configuration(
            sources: [url(card).path],
            destinations: dests.map { DestWriter.Config(destPath: url($0).path, displayName: $0, verifyMode: .fast,
                                                        requiresFullFsync: false, chunkSize: nil) },
            verifyMode: .fast, mhlBasePath: nil, dryRun: false)
    }

    private let yesterday = Date(timeIntervalSinceNow: -90_000)

    private func movie(_ dests: [String]) throws -> BackupConfiguration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var c = BackupConfiguration()
        c.sourcePaths = [url("A001").path]; c.destinationPaths = dests.map { url($0).path }
        c.logEnabled = false; c.reportEnabled = false
        c.engineOptions.verificationMode = .fast
        c.duplicatePolicy = .overwrite
        return c
    }

    /// Runs, answering a roll question the way the sheet recommends. Returns the questions asked.
    private func run(_ c: BackupConfiguration) async -> [RollIdentityPrompt] {
        let vm = TransferViewModel(isBackgroundWorker: true)
        var asked: [RollIdentityPrompt] = []
        let answer = Task {
            while !Task.isCancelled {
                if let p = vm.activeRollIdentityPrompt {
                    asked.append(p)
                    vm.submitRollIdentity(isResume: RollIdentityResolver.defaultDecisionIsResume(p.recommendation))
                }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
        }
        await vm.startTransfer(config: c)
        answer.cancel()
        XCTAssertTrue(vm.results.first?.success == true || vm.alreadyBackedUp != nil)
        return asked
    }

    private func data(_ rel: String) -> Data? { try? Data(contentsOf: url(rel)) }

    private func reuseCard(_ name: String = "C0001.MOV") throws -> Data {
        try fm.removeItem(at: url("A001"))
        return try write("A001/" + name, 50_000)
    }

    func test_emptiedCard_isSavedBesideTheEarlierClips() async throws {
        let old = try write("A001/C0001.MOV", 30_000, date: yesterday)
        let c = try movie(["d"])
        _ = await run(c)
        let new = try reuseCard()
        let asked = await run(c)
        XCTAssertEqual(data("d/A001/C0001.MOV"), old)
        XCTAssertEqual(data("d/A001-2/C0001.MOV"), new)
        XCTAssertEqual(asked.map(\.proposedNewName), ["A001-2"])
    }

    func test_emptiedCard_withoutAnyoneToAsk_isSavedBesideTheEarlierClips() async throws {
        let old = try write("A001/C0001.MOV", 30_000, date: yesterday)
        _ = try await FanOutCopier(config: try config("A001", ["d"])).run()
        let new = try reuseCard()
        var cfg = try config("A001", ["d"]); cfg.duplicatePolicy = .overwrite
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(data("d/A001/C0001.MOV"), old)
        XCTAssertEqual(data("d/A001-2/C0001.MOV"), new)
    }

    func test_reusedCard_goesOnInItsNewFolderWithoutAQuestion() async throws {
        try write("A001/C0001.MOV", 30_000, date: yesterday)
        let c = try movie(["d"])
        _ = await run(c)
        _ = try reuseCard()
        _ = await run(c)
        let more = try write("A001/C0002.MOV", 20_000)
        let asked = await run(c)
        XCTAssertTrue(asked.isEmpty)
        XCTAssertEqual(data("d/A001-2/C0002.MOV"), more)
        XCTAssertFalse(fm.fileExists(atPath: url("d/A001-3").path))
    }

    func test_emptiedCard_onTwoDrives_getsOneNewNameForBoth() async throws {
        let old = try write("A001/C0001.MOV", 30_000, date: yesterday)
        let c = try movie(["d1", "d2"])
        _ = await run(c)
        let new = try reuseCard("C0009.MOV")
        _ = await run(c)
        for d in ["d1", "d2"] {
            XCTAssertEqual(data(d + "/A001/C0001.MOV"), old, d)
            XCTAssertEqual(data(d + "/A001-2/C0009.MOV"), new, d)
        }
    }

    func test_oneEarlierClipLeftOnTheCard_resumes() async throws {
        try write("A001/C0001.MOV", 30_000, date: yesterday)
        try write("A001/C0002.MOV", 30_000, date: yesterday)
        let c = try movie(["d"])
        _ = await run(c)
        try fm.removeItem(at: url("A001/C0001.MOV"))
        let new = try write("A001/C0003.MOV", 20_000)
        let asked = await run(c)
        XCTAssertTrue(asked.isEmpty)
        XCTAssertEqual(data("d/A001/C0003.MOV"), new)
        XCTAssertFalse(fm.fileExists(atPath: url("d/A001-2").path))
    }

    func test_interruptedFirstCopy_resumes() async throws {
        try write("A001/C0001.MOV", 30_000, date: yesterday)
        try write("A001/C0002.MOV", 30_000, date: yesterday)
        var first = try config("A001", ["d"]); first._testDestWriteFailsFileNames = ["C0002.MOV"]
        _ = try await FanOutCopier(config: first).run()
        _ = try await FanOutCopier(config: try config("A001", ["d"])).run()
        XCTAssertTrue(fm.fileExists(atPath: url("d/A001/C0002.MOV").path))
        XCTAssertFalse(fm.fileExists(atPath: url("d/A001-2").path))
    }

    func test_cardDatesShiftedByOneHour_resumes() async throws {
        try write("A001/C0001.MOV", 30_000, date: yesterday)
        let c = try movie(["d"])
        _ = await run(c)
        try fm.setAttributes([.modificationDate: yesterday.addingTimeInterval(3600)],
                             ofItemAtPath: url("A001/C0001.MOV").path)
        let asked = await run(c)
        XCTAssertTrue(asked.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: url("d/A001-2").path))
    }

    func test_simpleHashList_emptiedCard_isSavedBesideTheEarlierClips() async throws {
        let old = try write("A001/C0001.MOV", 30_000, date: yesterday)
        var first = try config("A001", ["d"]); first.hashListStyle = .simpleHidden
        first.duplicatePolicy = .overwrite
        _ = try await FanOutCopier(config: first).run()
        _ = try reuseCard("C0009.MOV")
        _ = try await FanOutCopier(config: first).run()
        XCTAssertEqual(data("d/A001/C0001.MOV"), old)
        XCTAssertTrue(fm.fileExists(atPath: url("d/A001-2/C0009.MOV").path))
    }

    /// Skip, Ask and the counter never replace a clip: the card stays in its roll, as before.
    func test_emptiedCard_withACounter_keepsBothClipsInItsRoll() async throws {
        let old = try write("A001/C0001.MOV", 30_000, date: yesterday)
        var cfg = try config("A001", ["d"]); cfg.duplicatePolicy = .increment
        _ = try await FanOutCopier(config: cfg).run()
        let new = try reuseCard()
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(data("d/A001/C0001.MOV"), old)
        XCTAssertEqual(data("d/A001/C0001_001.MOV"), new)
        XCTAssertFalse(fm.fileExists(atPath: url("d/A001-2").path))
    }

    func test_thirdReuse_asksOnce_withTheFirstFreeName() async throws {
        try write("A001/C0001.MOV", 30_000, date: yesterday)
        let c = try movie(["d"])
        _ = await run(c)
        _ = try reuseCard()
        _ = await run(c)
        try fm.removeItem(at: url("A001"))
        let third = try write("A001/C0001.MOV", 60_000)
        let asked = await run(c)
        XCTAssertEqual(asked.map(\.proposedNewName), ["A001-3"])
        XCTAssertEqual(data("d/A001-3/C0001.MOV"), third)
    }

    func test_emptiedCard_inARollWithoutAnIdentity_isSavedBesideTheEarlierClips() async throws {
        let old = try write("A001/C0001.MOV", 30_000, date: yesterday)
        let c = try movie(["d"])
        _ = await run(c)
        try fm.removeItem(at: RollIdentityStore.sidecarURL(rollFolder: url("d/A001").path))
        let new = try reuseCard()
        let asked = await run(c)
        XCTAssertEqual(asked.map(\.recommendation), [.reusedCard])
        XCTAssertEqual(data("d/A001/C0001.MOV"), old)
        XCTAssertEqual(data("d/A001-2/C0001.MOV"), new)
        let again = await run(c)
        XCTAssertTrue(again.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: url("d/A001-3").path))
    }

    /// The camera writes the same small index file on every card.
    func test_simpleHashList_aSidecarLeftOnTheCard_isNotAnEarlierClip() async throws {
        let old = try write("A001/C0001.MOV", 2 << 20, date: yesterday)
        let index = try write("A001/INDEX.XML", 500, date: yesterday)
        var cfg = try config("A001", ["d"]); cfg.hashListStyle = .simpleHidden
        cfg.duplicatePolicy = .overwrite
        _ = try await FanOutCopier(config: cfg).run()
        let new = try reuseCard()
        try index.write(to: url("A001/INDEX.XML"))
        try fm.setAttributes([.modificationDate: yesterday], ofItemAtPath: url("A001/INDEX.XML").path)
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(data("d/A001/C0001.MOV"), old)
        XCTAssertEqual(data("d/A001-2/C0001.MOV"), new)
    }

    func test_preview_namesTheFolderTheReusedCardGoesOnIn() async throws {
        try write("A001/C0001.MOV", 30_000, date: yesterday)
        let c = try movie(["d"])
        _ = await run(c)
        _ = try reuseCard()
        _ = await run(c)
        func planned(_ checkingClips: Bool) -> [String: String] {
            FanOutCopier.recognizedRollNames(sources: c.sourcePaths, destinations: c.destinationPaths,
                                             placement: .init(), checkingClips: checkingClips)
        }
        XCTAssertEqual(planned(true), [url("A001").path: "A001-2"])
        XCTAssertEqual(planned(false), [:])
    }
}
