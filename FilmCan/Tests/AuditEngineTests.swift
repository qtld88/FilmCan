import XCTest
@testable import FilmCan

/// Audit 2026-12-22: copy engine, hash lists and repair. Test names start with the
/// finding's ID. Real files in temp folders, no mocks.
final class AuditEngineTests: XCTestCase {

    private var tmp: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        // realpath: the enumerator reports /private/var paths, not the /var symlink.
        let raw = fm.temporaryDirectory.appendingPathComponent("audit-engine-\(UUID().uuidString)")
        try fm.createDirectory(at: raw, withIntermediateDirectories: true)
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        tmp = realpath(raw.path, &buffer) != nil ? URL(fileURLWithPath: String(cString: buffer)) : raw
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: tmp) }

    // MARK: Helpers

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var on = false
        func set() { lock.lock(); on = true; lock.unlock() }
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return on }
    }

    private func randomData(_ n: Int) -> Data { Data((0..<n).map { _ in UInt8.random(in: 0...255) }) }

    private func dir(_ rel: String) throws -> URL {
        let url = tmp.appendingPathComponent(rel)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    private func write(_ rel: String, bytes: Int = 8192) throws -> Data {
        let url = tmp.appendingPathComponent(rel)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = randomData(bytes)
        try data.write(to: url)
        return data
    }

    private func read(_ rel: String) -> Data? { try? Data(contentsOf: tmp.appendingPathComponent(rel)) }

    private func config(_ sources: [String], _ dests: [String],
                        mode: VerifyMode = .fast) -> FanOutCopier.Configuration {
        FanOutCopier.Configuration(
            sources: sources.map { tmp.appendingPathComponent($0).path },
            destinations: dests.map {
                DestWriter.Config(destPath: tmp.appendingPathComponent($0).path, displayName: $0,
                                  verifyMode: mode, requiresFullFsync: false, chunkSize: 32768)
            },
            verifyMode: mode, mhlBasePath: nil, dryRun: false, progressHandler: nil)
    }

    /// Stops the run as soon as the engine reads a file of `folder`.
    private func stop(_ cfg: inout FanOutCopier.Configuration, whenReading part: String) {
        let flag = Flag()
        cfg.shouldCancel = { flag.isSet }
        cfg._testSourceReadAttempt = { path, _, _ in if path.contains(part) { flag.set() } }
    }

    private func ascDir(_ roll: String) -> URL { tmp.appendingPathComponent(roll).appendingPathComponent("ascmhl") }

    private func chain(_ roll: String) -> [ASCMHLChain.Ref] { ASCMHLChain.read(ascmhlDir: ascDir(roll)) }

    /// Generations on disk the chain does not record.
    private func unchained(_ roll: String) -> [String] {
        let known = Set(chain(roll).map(\.path))
        return ASCMHLChain.manifestFilesOnDisk(ascmhlDir: ascDir(roll))
            .map(\.url.lastPathComponent).filter { !known.contains($0) }
    }

    private func chainedNames(_ roll: String) throws -> Set<String> {
        let name = try XCTUnwrap(ASCMHLChain.latestManifestPath(ascmhlDir: ascDir(roll)))
        return Set(try ASCMHLReader.read(url: ascDir(roll).appendingPathComponent(name)).map(\.relPath))
    }

    // MARK: MHL-05

    func test_MHL05_stopDuringSecondCard_sealsTheFirst_andTheRerunClosesTheSecond() async throws {
        try write("cards/A001/a1.mov"); try write("cards/A001/a2.mov")
        try write("cards/B001/b1.mov"); try write("cards/B001/b2.mov")
        _ = try dir("d1")
        var cfg = config(["cards/A001", "cards/B001"], ["d1"])
        stop(&cfg, whenReading: "/B001/b2")
        let stopped = try await FanOutCopier(config: cfg).run()

        XCTAssertEqual(stopped.first?.success, false)
        XCTAssertEqual(stopped.first?.failureReason, .userCancel)
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1], "the finished card is closed at the Stop")
        XCTAssertEqual(try chainedNames("d1/A001"), ["a1.mov", "a2.mov"])
        XCTAssertEqual(chain("d1/B001").count, 0, "the interrupted card is never closed")

        let again = try await FanOutCopier(config: config(["cards/A001", "cards/B001"], ["d1"])).run()
        XCTAssertEqual(again.first?.success, true)
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1], "nothing new: no new generation")
        XCTAssertEqual(chain("d1/B001").map(\.seq), [1])
        XCTAssertEqual(try chainedNames("d1/B001"), ["b1.mov", "b2.mov"])
        XCTAssertEqual(unchained("d1/A001") + unchained("d1/B001"), [])
    }

    /// What an earlier version (or a run that threw) left: a complete roll whose only
    /// list is partial. `d2` is already closed and must not get another generation.
    func test_MHL05_rerunWithNothingToCopy_closesALeftoverPartialList() async throws {
        try write("cards/A001/a1.mov"); try write("cards/A001/a2.mov")
        _ = try dir("d1"); _ = try dir("d2")
        _ = try await FanOutCopier(config: config(["cards/A001"], ["d1", "d2"])).run()
        // Turn d1's sealed generation into the partial one a Stop used to leave.
        let sealed = ascDir("d1/A001").appendingPathComponent(try XCTUnwrap(chain("d1/A001").first?.path))
        let xml = try String(contentsOf: sealed, encoding: .utf8).replacingOccurrences(
            of: "</process>", with: "</process>\n<!-- filmcan:partial reason=\"x\" -->")
        try xml.write(to: sealed, atomically: true, encoding: .utf8)
        try fm.removeItem(at: ASCMHLChain.chainURL(ascmhlDir: ascDir("d1/A001")))

        let results = try await FanOutCopier(config: config(["cards/A001"], ["d1", "d2"])).run()

        XCTAssertTrue(results.allSatisfy { $0.success && $0.filesTransferred == 0 })
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1])
        XCTAssertEqual(try chainedNames("d1/A001"), ["a1.mov", "a2.mov"])
        XCTAssertEqual(unchained("d1/A001"), [])
        XCTAssertEqual(chain("d2/A001").map(\.seq), [1], "an already closed roll is left alone")
        XCTAssertEqual(unchained("d2/A001"), [])
        XCTAssertEqual(results[0].mhlPaths.count, 1)
        XCTAssertTrue(results[0].mhlPaths.allSatisfy { fm.fileExists(atPath: $0) })
    }

    /// The leftover is closed too while another card is being copied.
    func test_MHL05_leftoverPartialList_isClosedWhileAnotherCardCopies() async throws {
        try write("cards/A001/a1.mov")
        let d1 = try dir("d1")
        _ = try await FanOutCopier(config: config(["cards/A001"], ["d1"])).run()
        let entries = FanOutCopier.loadManifestEntries(
            destPath: d1.path, rootName: "A001", rollFolder: d1.appendingPathComponent("A001").path)
        try fm.removeItem(at: ascDir("d1/A001"))
        let partial = try ASCMHLWriter(ascmhlDir: ascDir("d1/A001"), rollName: "A001")
        await partial.seed(entries)
        try await partial.finalizeAsPartial(reason: "x")

        try write("cards/B001/b1.mov")
        _ = try await FanOutCopier(config: config(["cards/A001", "cards/B001"], ["d1"])).run()
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1])
        XCTAssertEqual(unchained("d1/A001"), [])
        XCTAssertEqual(chain("d1/B001").map(\.seq), [1])
    }

    func test_MHL05_failedDestination_stillClosesItsCompleteCard() async throws {
        try write("cards/A001/a1.mov"); try write("cards/B001/b1.mov")
        _ = try dir("d1")
        var cfg = config(["cards/A001", "cards/B001"], ["d1"])
        cfg._testDestWriteFailsFileNames = ["b1.mov"]
        let results = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(results.first?.success, false)
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1])
        XCTAssertEqual(chain("d1/B001").count, 0)
    }

    func test_MHL05_runThatThrows_stillClosesItsCompleteCard() async throws {
        try write("cards/A001/a1.mov"); try write("cards/B001/b1.mov")
        _ = try dir("d1")
        var cfg = config(["cards/A001", "cards/B001"], ["d1"], mode: .paranoid)
        cfg._testCorruptSourceRereadFileNames = ["b1.mov"]
        do {
            _ = try await FanOutCopier(config: cfg).run()
            XCTFail("source corruption aborts the run")
        } catch FanOutCopier.Error.sourceCorruption {}
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1])
        XCTAssertEqual(chain("d1/B001").count, 0)
    }

    /// A card closed earlier, then offloaded again after more shooting. The Stop lands
    /// before its new clip: nothing new was learned, so no list is left beside the chain.
    func test_MHL05_stopBeforeTheNewClip_leavesNoStrayListBesideTheChain() async throws {
        try write("cards/A001/a1.mov")
        _ = try dir("d1")
        _ = try await FanOutCopier(config: config(["cards/A001"], ["d1"])).run()
        try write("cards/A001/a2.mov")
        var cfg = config(["cards/A001"], ["d1"])
        stop(&cfg, whenReading: "/A001/a2")
        let stopped = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(stopped.first?.success, false)
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1])
        XCTAssertEqual(unchained("d1/A001"), [])
        XCTAssertTrue(stopped[0].mhlPaths.allSatisfy { fm.fileExists(atPath: $0) })

        _ = try await FanOutCopier(config: config(["cards/A001"], ["d1"])).run()
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1, 2])
        XCTAssertEqual(try chainedNames("d1/A001"), ["a1.mov", "a2.mov"])
    }

    /// "Copy folder contents only": both cards share one list, which stays open until
    /// every card of the run is complete.
    func test_MHL05_flatRollsSharingOneList_closeOnlyWhenBothAreComplete() async throws {
        try write("cards/A001/a1.mov"); try write("cards/B001/b1.mov")
        _ = try dir("d1")
        var cfg = config(["cards/A001", "cards/B001"], ["d1"])
        cfg.copyFolderContents = true
        cfg._testDestWriteFailsFileNames = ["b1.mov"]
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(chain("d1").count, 0)
        cfg._testDestWriteFailsFileNames = []
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(chain("d1").map(\.seq), [1])
        XCTAssertEqual(try chainedNames("d1"), ["a1.mov", "b1.mov"])
        XCTAssertEqual(unchained("d1"), [])
    }

    /// A crash leaves the last checkpoint. It must say it is partial, or no later run
    /// would replace or close it.
    func test_MHL05_checkpointLeftByACrash_isPartial_andTheRerunClosesIt() async throws {
        let count = Constants.mhlFlushEveryFiles
        for i in 1...count { try write("cards/A001/c\(i).mov") }
        let d1 = try dir("d1")
        _ = try await FanOutCopier(config: config(["cards/A001"], ["d1"])).run()
        let entries = FanOutCopier.loadManifestEntries(
            destPath: d1.path, rootName: "A001", rollFolder: d1.appendingPathComponent("A001").path)
        try fm.removeItem(at: ascDir("d1/A001"))
        // The crash: every file appended (the last append writes the checkpoint), no seal.
        let crashed = try ASCMHLWriter(ascmhlDir: ascDir("d1/A001"), rollName: "A001")
        for e in entries { try await crashed.append(relPath: e.relPath, size: e.size, hash: e.hash, mtime: e.mtime) }
        XCTAssertEqual(unchained("d1/A001").count, 1)

        let results = try await FanOutCopier(config: config(["cards/A001"], ["d1"])).run()
        XCTAssertEqual(results.first?.filesTransferred, 0)
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1])
        XCTAssertEqual(unchained("d1/A001"), [])
        XCTAssertEqual(try chainedNames("d1/A001").count, count)
        let sealed = try String(contentsOf: ascDir("d1/A001").appendingPathComponent(XCTUnwrap(chain("d1/A001").first).path), encoding: .utf8)
        XCTAssertFalse(sealed.contains(ASCMHLChain.partialMarker))
    }

    /// A card that brings its own ASC MHL history: closed at a Stop like any other. A run
    /// that throws leaves it open, because only a finished run can say what it found
    /// about that history; the next run closes it with the history continued.
    func test_MHL05_cardWithItsOwnHistory_isClosedWithItsHistoryContinued() async throws {
        func put(_ data: Data, _ rel: String) throws {
            let url = tmp.appendingPathComponent(rel)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        let card = "cards/A001"
        try put(ReferenceCardFixture.clipA, "\(card)/Clips/A.mov")
        try put(ReferenceCardFixture.clipB, "\(card)/B.wav")
        try put(Data(ReferenceCardFixture.generation.utf8), "\(card)/ascmhl/\(ReferenceCardFixture.generationName)")
        try put(Data(ReferenceCardFixture.chain.utf8), "\(card)/ascmhl/ascmhl_chain.xml")
        try write("cards/B001/b1.mov")
        _ = try dir("d1"); _ = try dir("d2")

        var stopped = config([card, "cards/B001"], ["d1"])
        stop(&stopped, whenReading: "/B001/")
        _ = try await FanOutCopier(config: stopped).run()
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1, 2])
        XCTAssertEqual(chain("d1/A001").first?.path, ReferenceCardFixture.generationName)

        var thrown = config([card, "cards/B001"], ["d2"], mode: .paranoid)
        thrown._testCorruptSourceRereadFileNames = ["b1.mov"]
        do {
            _ = try await FanOutCopier(config: thrown).run()
            XCTFail("source corruption aborts the run")
        } catch FanOutCopier.Error.sourceCorruption {}
        XCTAssertEqual(chain("d2/A001").count, 0)
        let again = try await FanOutCopier(config: config([card], ["d2"])).run()
        XCTAssertEqual(again.first?.historyErrors, [])
        XCTAssertEqual(again.first?.historyNotes, [])
        XCTAssertEqual(chain("d2/A001").map(\.seq), [1, 2])
        XCTAssertEqual(unchained("d2/A001"), [])
    }
}
