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

    /// A card closed on d1, then sent to d1 and d2 with a Stop: d1 needs nothing, so its
    /// chain stays valid with no stray partial (it gets the same generation as after a
    /// run that ends, listing the files already there).
    func test_MHL05_stopWhileAnotherDriveCatchesUp_leavesTheClosedDriveValid() async throws {
        try write("cards/A001/a1.mov"); try write("cards/A001/a2.mov")
        _ = try dir("d1"); _ = try dir("d2")
        _ = try await FanOutCopier(config: config(["cards/A001"], ["d1"])).run()
        var cfg = config(["cards/A001"], ["d1", "d2"])
        stop(&cfg, whenReading: "/A001/a2")
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(unchained("d1/A001"), [])
        XCTAssertEqual(chain("d1/A001").map(\.seq), [1, 2])
        XCTAssertEqual(try chainedNames("d1/A001"), ["a1.mov", "a2.mov"])
        XCTAssertEqual(chain("d2/A001").count, 0)

        _ = try await FanOutCopier(config: config(["cards/A001"], ["d1", "d2"])).run()
        XCTAssertEqual(unchained("d1/A001") + unchained("d2/A001"), [])
        XCTAssertEqual(chain("d2/A001").map(\.seq), [1])
        XCTAssertEqual(try chainedNames("d2/A001"), ["a1.mov", "a2.mov"])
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

    // MARK: ENG-01

    /// Every file and folder under the test folder: a refusal must change nothing.
    private func tree() -> Set<String> {
        Set((fm.enumerator(atPath: tmp.path)?.allObjects as? [String]) ?? [])
    }

    private func assertSelfCopyRefused(_ cfg: FanOutCopier.Configuration, _ what: String,
                                       line: UInt = #line) async {
        let before = tree()
        do {
            let r = try await FanOutCopier(config: cfg).run()
            XCTFail("\(what): not refused, success=\(r.map(\.success))", line: line)
        } catch FanOutCopier.Error.sourceAlreadyAtDestination(let names) {
            XCTAssertFalse(names.isEmpty, line: line)
        } catch FanOutCopier.Error.destinationInsideSource {
        } catch { XCTFail("\(what): \(error)", line: line) }
        XCTAssertEqual(tree(), before, "\(what): nothing is written", line: line)
    }

    func test_ENG01_sourceFolderAlreadyInTheDestination_isRefused() async throws {
        let clip = try write("BK1/A001/DCIM/clip.mov")
        _ = try dir("BK2")
        for policy in [OrganizationPreset.DuplicatePolicy.skip, .overwrite, .increment, .ask] {
            var cfg = config(["BK1/A001"], ["BK2", "BK1"])
            cfg.duplicatePolicy = policy
            await assertSelfCopyRefused(cfg, "\(policy)")
        }
        XCTAssertEqual(read("BK1/A001/DCIM/clip.mov"), clip)
    }

    func test_ENG01_otherWaysOntoTheOriginal_areRefused() async throws {
        try write("BK1/A001/clip.mov"); try write("BK1/loose.mov")
        await assertSelfCopyRefused(config(["BK1/loose.mov"], ["BK1"]), "a loose file")

        var contents = config(["BK1/A001"], ["BK1/A001"])
        contents.copyFolderContents = true
        await assertSelfCopyRefused(contents, "contents only, onto the same folder")

        try fm.createSymbolicLink(at: tmp.appendingPathComponent("link"),
                                  withDestinationURL: tmp.appendingPathComponent("BK1"))
        await assertSelfCopyRefused(config(["BK1/A001"], ["link"]), "a linked destination")
        if fm.fileExists(atPath: tmp.appendingPathComponent("bk1").path) {   // case-insensitive volume
            await assertSelfCopyRefused(config(["BK1/A001"], ["bk1"]), "the same path in another case")
        }
    }

    func test_ENG01_destinationInsideTheCard_isRefused() async throws {
        try write("A001/clip.mov"); _ = try dir("A001/backup")
        await assertSelfCopyRefused(config(["A001"], ["A001"]), "the card itself")
        await assertSelfCopyRefused(config(["A001"], ["A001/backup"]), "a folder of the card")
    }

    /// A second copy elsewhere on the same drive, and a neighbour whose name starts the
    /// same, are real copies.
    func test_ENG01_realCopiesOnTheSameDrive_stillRun() async throws {
        let clip = try write("BK1/A001/clip.mov")
        _ = try dir("BK1/copies"); _ = try dir("BK1/A001-copies")
        let r = try await FanOutCopier(config: config(["BK1/A001"], ["BK1/copies", "BK1/A001-copies"])).run()
        XCTAssertTrue(r.allSatisfy(\.success))
        XCTAssertEqual(read("BK1/copies/A001/clip.mov"), clip)
        XCTAssertEqual(read("BK1/A001-copies/A001/clip.mov"), clip)

        var flat = config(["BK1/A001"], ["BK1"])
        flat.copyFolderContents = true
        let f = try await FanOutCopier(config: flat).run()
        XCTAssertTrue(f.allSatisfy(\.success))
        XCTAssertEqual(read("BK1/clip.mov"), clip)
    }

    // MARK: ENG-02

    /// Every file of a folder of the test tree, by name.
    private func files(_ rel: String) -> [String: Data] {
        var out: [String: Data] = [:]
        for name in (try? fm.contentsOfDirectory(atPath: tmp.appendingPathComponent(rel).path)) ?? [] {
            if let data = read("\(rel)/\(name)"), !name.hasPrefix(".") { out[name] = data }
        }
        return out
    }

    func test_ENG02_counterStyleWithout001_neverOverwrites() async throws {
        for (n, style) in ["_01", "-copy", "", " ", "-v1"].enumerated() {
            let clip = try write("c\(n)/A001/clip.mov")
            var before: [String: Data] = [:]
            for name in ["clip.mov", "clip\(style).mov", "clip_001.mov"] {
                before[name] = try write("d\(n)/A001/\(name)")
            }
            var cfg = config(["c\(n)/A001"], ["d\(n)"])
            cfg.duplicatePolicy = .increment
            cfg.duplicateCounterTemplate = style
            let r = try await FanOutCopier(config: cfg).run()
            XCTAssertEqual(r.first?.success, true, "style '\(style)'")

            var after = files("d\(n)/A001")
            for (name, data) in before {
                XCTAssertEqual(after.removeValue(forKey: name), data, "style '\(style)': \(name) was replaced")
            }
            XCTAssertEqual(Array(after.values), [clip], "style '\(style)': the clip has a name of its own")
        }
    }

    /// A style without a number keeps its plain first name, as the question shows it.
    func test_ENG02_counterStyleWithout001_firstNameIsTheStyleItself() async throws {
        let clip = try write("c/A001/clip.mov")
        try write("d/A001/clip.mov")
        var cfg = config(["c/A001"], ["d"])
        cfg.duplicatePolicy = .increment
        cfg.duplicateCounterTemplate = "-v1"
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(read("d/A001/clip-v1.mov"), clip)
    }

    func test_ENG02_noFreeCounterName_isAConflict_nothingIsReplaced() async throws {
        try write("c/A001/clip.mov"); try write("c/A001/other.mov")
        try write("d/A001/clip.mov")
        for i in 1...999 { try write("d/A001/" + String(format: "clip_%03d.mov", i), bytes: 8) }
        let before = files("d/A001")
        var cfg = config(["c/A001"], ["d"])
        cfg.duplicatePolicy = .increment
        let r = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(r.first?.success, false)
        XCTAssertEqual(r.first?.failureReason, .conflict)
        var after = files("d/A001")
        XCTAssertNotNil(after.removeValue(forKey: "other.mov"), "the other clips still copy")
        XCTAssertEqual(after, before)
    }

    @MainActor
    func test_ENG02_repairFromSource_addCounter_keepsTheForeignFile() async throws {
        let clip = try write("c/A001/clip.mov")
        let foreign = try write("d/A001/clip.mov")
        let failed = DestResult(
            destinationPath: tmp.appendingPathComponent("d").path, displayName: "d", success: false,
            filesTransferred: 0, filesSkipped: 0, filesFailedAfterCopy: 1, bytesTransferred: 0,
            failureReason: .ioError("simulated"), mhlPath: nil, durationSec: 0, verifyMode: .fast)
        let outcome = await RepairCoordinator.repairFromSource(
            failed: failed, sources: [tmp.appendingPathComponent("c/A001").path],
            organizationPreset: nil, copyFolderContents: false, duplicatePolicy: .increment,
            sourceMediaKinds: [:], hashListStyle: .ascMHL)
        XCTAssertTrue(outcome.allOK)
        XCTAssertEqual(files("d/A001"), ["clip.mov": foreign, "clip_001.mov": clip])
    }

    // MARK: ENG-04

    func test_ENG04_counterName_neverLandsOnAnotherClipOfTheCard() async throws {
        let t1 = try write("c/A001/T1.WAV")
        let t1b = try write("c/A001/T1_001.WAV")
        let t1c = try write("c/A001/t1_002.wav")   // same name as T1_002.WAV on APFS and exFAT
        let foreign = try write("d/A001/T1.WAV")
        var cfg = config(["c/A001"], ["d"])
        cfg.duplicatePolicy = .increment
        let r = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(r.first?.success, true)
        XCTAssertEqual(r.first?.filesTransferred, 3)
        XCTAssertEqual(files("d/A001"), ["T1.WAV": foreign, "T1_003.WAV": t1, "T1_001.WAV": t1b, "t1_002.wav": t1c])
        XCTAssertEqual(try chainedNames("d/A001"), ["T1_003.WAV", "T1_001.WAV", "t1_002.wav"])
    }

    /// Two loose folders dumped together: the name planned by the OTHER card counts too,
    /// at each destination on its own.
    func test_ENG04_counterName_avoidsTheOtherCardsNames() async throws {
        let t1 = try write("c/A001/T1.WAV")
        let other = try write("c/B001/T1_001.WAV")
        let foreign = try write("d1/T1.WAV")
        _ = try dir("d2")
        var cfg = config(["c/A001", "c/B001"], ["d1", "d2"])
        cfg.copyFolderContents = true
        cfg.duplicatePolicy = .increment
        let r = try await FanOutCopier(config: cfg).run()
        XCTAssertTrue(r.allSatisfy(\.success))
        XCTAssertEqual(files("d1"), ["T1.WAV": foreign, "T1_002.WAV": t1, "T1_001.WAV": other])
        XCTAssertEqual(files("d2"), ["T1.WAV": t1, "T1_001.WAV": other])
    }

    // MARK: PDF-02, PDF-16

    func test_PDF02_PDF16_eachCardsOwnOutcome_isInTheDestinationResult() async throws {
        try write("c/A001/C1.mov"); try write("c/B001/C1.mov")
        _ = try dir("d1")
        let (a, b) = (tmp.appendingPathComponent("c/A001").path, tmp.appendingPathComponent("c/B001").path)
        func folders(_ dest: String) -> [String: String] {
            [a: tmp.appendingPathComponent("\(dest)/A001").path, b: tmp.appendingPathComponent("\(dest)/B001").path]
        }
        _ = try await FanOutCopier(config: config(["c/A001"], ["d1"])).run()

        let both = try await FanOutCopier(config: config(["c/A001", "c/B001"], ["d1"])).run()
        XCTAssertEqual(both.first?.plannedRollFolders, folders("d1"))
        XCTAssertEqual(both.first?.transferredByRoot, [b: ["C1.mov"]])
        XCTAssertEqual(both.first?.transferredFileNames, ["C1.mov"])
        XCTAssertEqual(both.first?.rollFolders, [b: folders("d1")[b]!], "unchanged: written rolls only")

        let nothing = try await FanOutCopier(config: config(["c/A001", "c/B001"], ["d1"])).run()
        XCTAssertEqual(nothing.first?.plannedRollFolders, folders("d1"))
        XCTAssertEqual(nothing.first?.transferredByRoot, [:])

        _ = try dir("d2")
        var failing = config(["c/A001", "c/B001"], ["d2"])
        failing._testDestWriteFailsFileNames = ["C1.mov"]
        let failed = try await FanOutCopier(config: failing).run()
        XCTAssertEqual(failed.first?.success, false)
        XCTAssertEqual(failed.first?.plannedRollFolders, folders("d2"))
        XCTAssertEqual(failed.first?.transferredByRoot, [:])
    }

    // MARK: HIS-03

    /// d1 got the whole card; d2 holds another clip named a.mov and the user kept it.
    private func cardWithAConflictOnD2() async throws -> (foreign: Data, clips: [Data], failed: DestResult, sibling: DestResult) {
        let clips = [try write("c/A001/a.mov"), try write("c/A001/b.mov")]
        let foreign = try write("d2/A001/a.mov")
        _ = try dir("d1")
        var cfg = config(["c/A001"], ["d1", "d2"])
        cfg.duplicatePolicy = .skip
        let r = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(r.map(\.success), [true, false])
        XCTAssertEqual(r[1].failureReason, .conflict)
        return (foreign, clips, r[1], r[0])
    }

    func test_HIS03_repairFromSibling_keepsADifferentFileAlreadyThere() async throws {
        let s = try await cardWithAConflictOnD2()
        try fm.removeItem(at: tmp.appendingPathComponent("d2/A001/b.mov"))
        let outcome = await RepairCoordinator.repairFromSibling(failed: s.failed, sibling: s.sibling)
        XCTAssertFalse(outcome.allOK)
        XCTAssertEqual(outcome.perFile.filter { !$0.success }.map(\.fileName), ["A001/a.mov"], "the line names the file")
        XCTAssertEqual(files("d2/A001"), ["a.mov": s.foreign, "b.mov": s.clips[1]], "the missing clip is repaired")
        XCTAssertEqual(chain("d2/A001").count, 0, "an incomplete repair never closes the list")
    }

    /// Files already there with the right content count as repaired, read from the disk.
    func test_HIS03_repairFromSibling_keepsIdenticalFiles_andClosesTheRoll() async throws {
        let s = try await cardWithAConflictOnD2()
        try s.clips[0].write(to: tmp.appendingPathComponent("d2/A001/a.mov"))
        let inode = try fm.attributesOfItem(atPath: tmp.appendingPathComponent("d2/A001/b.mov").path)[.systemFileNumber] as? Int
        let outcome = await RepairCoordinator.repairFromSibling(failed: s.failed, sibling: s.sibling)
        XCTAssertTrue(outcome.allOK)
        XCTAssertEqual(files("d2/A001"), ["a.mov": s.clips[0], "b.mov": s.clips[1]])
        XCTAssertEqual(try fm.attributesOfItem(atPath: tmp.appendingPathComponent("d2/A001/b.mov").path)[.systemFileNumber] as? Int,
                       inode, "an identical file is not rewritten")
        XCTAssertEqual(chain("d2/A001").count, 1)
        XCTAssertEqual(try chainedNames("d2/A001"), ["a.mov", "b.mov"])
    }

    @MainActor
    func test_HIS03_repairFromTheCard_skipOrAsk_keepsADifferentFileAlreadyThere() async throws {
        let s = try await cardWithAConflictOnD2()
        for policy in [OrganizationPreset.DuplicatePolicy.skip, .ask] {
            let outcome = await RepairCoordinator.repairFromSource(
                failed: s.failed, sources: [tmp.appendingPathComponent("c/A001").path],
                organizationPreset: nil, copyFolderContents: false, duplicatePolicy: policy,
                sourceMediaKinds: [:], hashListStyle: .ascMHL)
            XCTAssertFalse(outcome.allOK)
            XCTAssertEqual(read("d2/A001/a.mov"), s.foreign)
        }
    }

    // MARK: MHL-02

    private final class Queries: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [FanOutCopier.RollIdentityQuery] = []
        func add(_ q: FanOutCopier.RollIdentityQuery) { lock.lock(); list.append(q); lock.unlock() }
        var all: [FanOutCopier.RollIdentityQuery] { lock.lock(); defer { lock.unlock() }; return list }
    }

    /// X is already on d1. d2 holds another card, Y, of the same name, whose clip has the
    /// same name and size as X's.
    private func twoCardsNamedA001() async throws -> (x: Data, y: Data) {
        let x = try write("x/A001/clip.mov"), y = try write("y/A001/clip.mov")
        _ = try dir("d1"); _ = try dir("d2")
        _ = try await FanOutCopier(config: config(["x/A001"], ["d1"])).run()
        _ = try await FanOutCopier(config: config(["y/A001"], ["d2"])).run()
        return (x, y)
    }

    func test_MHL02_otherCardOnAnyDestination_isNeverMerged() async throws {
        let (x, y) = try await twoCardsNamedA001()
        let roll = try XCTUnwrap(read("d2/A001/.filmcan/roll.json"))
        for (n, order) in [["d1", "d2"], ["d2", "d1"]].enumerated() {
            for policy in [OrganizationPreset.DuplicatePolicy.overwrite, .skip] {
                for asks in [true, false] {
                    let queries = Queries()
                    var cfg = config(["x/A001"], order)
                    cfg.duplicatePolicy = policy
                    if asks { cfg.rollIdentityHandler = { q in queries.add(q); return false } }
                    let r = try await FanOutCopier(config: cfg).run()
                    let what = "order \(n), \(policy), asks \(asks)"
                    XCTAssertTrue(r.allSatisfy(\.success), what)
                    XCTAssertEqual(queries.all.map(\.recommendation), asks ? [.newCard] : [], what)
                    XCTAssertEqual(queries.all.map(\.proposedNewName), asks ? ["A001-2"] : [], what)
                    XCTAssertEqual(files("d2/A001"), ["clip.mov": y], what)
                    XCTAssertEqual(read("d2/A001/.filmcan/roll.json"), roll, "\(what): still Y's roll")
                    XCTAssertEqual(chain("d2/A001").count, 1, what)
                    XCTAssertEqual(files("d2/A001-2"), ["clip.mov": x], what)
                    XCTAssertEqual(files("d1/A001"), ["clip.mov": x], what)
                }
            }
        }
        XCTAssertFalse(fm.fileExists(atPath: tmp.appendingPathComponent("d2/A001-3").path), "a rerun resumes A001-2")
    }

    /// Unsure on the second drive only (a roll without `roll.json`): the user is asked.
    func test_MHL02_unknownRollOnTheSecondDestination_asks() async throws {
        _ = try await twoCardsNamedA001()
        try fm.removeItem(at: tmp.appendingPathComponent("d2/A001/.filmcan/roll.json"))
        let queries = Queries()
        var cfg = config(["x/A001"], ["d1", "d2"])
        cfg.rollIdentityHandler = { q in queries.add(q); return false }
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(queries.all.map(\.recommendation), [.unknown])
    }

    func test_MHL02_sameCardOnEveryDestination_resumesWithoutAQuestion() async throws {
        try write("x/A001/clip.mov"); _ = try dir("d1"); _ = try dir("d2"); _ = try dir("d3")
        _ = try await FanOutCopier(config: config(["x/A001"], ["d1", "d2"])).run()
        let queries = Queries()
        var cfg = config(["x/A001"], ["d1", "d2", "d3"])
        cfg.rollIdentityHandler = { q in queries.add(q); return false }
        let r = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(r.map(\.filesTransferred), [0, 0, 1])
        XCTAssertTrue(queries.all.isEmpty)
    }

    // MARK: VER-02

    /// A real read(2) error in the middle of the check, as a bad sector or a pulled drive
    /// gives: the handle's descriptor is replaced by a write-only one (EBADF). It used to
    /// raise an Objective-C exception, which ends the process.
    func test_VER02_readError_givesNoHash_andNeverStopsTheApp() throws {
        try write("clip.mov"); try write("other.mov")   // not empty: an empty file is never read
        let handle = try FileHandle(forReadingFrom: tmp.appendingPathComponent("clip.mov"))
        let writeOnly = open(tmp.appendingPathComponent("other.mov").path, O_WRONLY)
        XCTAssertGreaterThanOrEqual(writeOnly, 0)
        XCTAssertEqual(dup2(writeOnly, handle.fileDescriptor), handle.fileDescriptor)
        close(writeOnly)
        XCTAssertNil(Hashing.hashData(handle: handle, bufferSize: 4096, algorithm: .xxh128))
        try? handle.close()
    }

    /// "Check data" goes on after a file it cannot read.
    func test_VER02_unreadableFile_isCounted_andTheCheckGoesOn() throws {
        let clip = try write("d/A001/good.mov")
        try write("d/A001/bad.mov")
        let bad = tmp.appendingPathComponent("d/A001/bad.mov").path
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: bad)
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: bad) }
        let good = tmp.appendingPathComponent("d/A001/good.mov")

        let hasher = try XCTUnwrap(XXH128StreamingHasher())
        hasher.update(data: clip)
        let hash = hasher.finalize().hexString
        XCTAssertEqual(Hashing.hash(for: good, algorithm: .xxh128), hash)
        let report = HashListVerifier.verify(
            entries: [MHLEntry(relPath: "bad.mov", size: 1, hash: hash, mtime: nil),
                      MHLEntry(relPath: "good.mov", size: 8192, hash: hash, mtime: nil),
                      MHLEntry(relPath: "gone.mov", size: 1, hash: hash, mtime: nil)],
            base: tmp.appendingPathComponent("d/A001").path)
        XCTAssertEqual(report?.total, 2)
        XCTAssertEqual(report?.unread, 1, "a file that cannot be read is not a different file")
        XCTAssertEqual(report?.mismatched, 0)
        XCTAssertEqual(report?.missing, 1, "the check goes on after the unreadable file")
    }

    /// A drive pulled during "Check data" said "3 missing, 1 different": the copy looked damaged.
    func test_VER02_drivePulledDuringTheCheck_leavesFilesUnread_notMissing() {
        let entries = ["a.mov", "b.mov"].map { MHLEntry(relPath: $0, size: 1, hash: "00", mtime: nil) }
        let report = HashListVerifier.verify(entries: entries, base: "/Volumes/QA_NOT_THERE_\(UUID().uuidString)/A001")
        XCTAssertEqual([report?.total, report?.missing, report?.mismatched, report?.unread], [0, 0, 0, 2])

        var check = HistoryDataCheck(destination: "/Volumes/BK1", recordedSuccess: true)
        check.total = 1
        check.unread = 4
        XCTAssertFalse(check.isConfirmed)
        XCTAssertEqual(check.lines, [
            "1 file checked, all match their checksum.",
            "4 files could not be read, so not checked. Is BK1 still connected?"])
    }

    // MARK: MOV-06, MOV-02

    private func folders(_ rel: String) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: tmp.appendingPathComponent(rel).path)) ?? []).filter { !$0.hasPrefix(".") }
    }

    /// Two passes of one run (drive after drive), then a repair: one folder name. The
    /// speed and the recorded "last seen" keep the real clock.
    @MainActor
    func test_MOV06_passesOfOneRun_shareTheirFolderName() async throws {
        try write("c/A001/clip.mov")
        _ = try dir("d1"); _ = try dir("d2"); _ = try dir("d3")
        var preset = OrganizationPreset()
        preset.folderTemplate = "{datetime}"
        preset.useFolderTemplate = true
        let runDate = Date(timeIntervalSince1970: 1_700_000_000)   // 2023: never "now"
        for dest in ["d1", "d2"] {
            var cfg = config(["c/A001"], [dest])
            cfg.organizationPreset = preset
            cfg.runDate = runDate
            let r = try await FanOutCopier(config: cfg).run()
            XCTAssertEqual(r.first?.success, true)
        }
        let failed = DestResult(
            destinationPath: tmp.appendingPathComponent("d3").path, displayName: "d3", success: false,
            filesTransferred: 0, filesSkipped: 0, filesFailedAfterCopy: 1, bytesTransferred: 0,
            failureReason: .ioError("simulated"), mhlPath: nil, durationSec: 0, verifyMode: .fast)
        let outcome = await RepairCoordinator.repairFromSource(
            failed: failed, sources: [tmp.appendingPathComponent("c/A001").path],
            organizationPreset: preset, copyFolderContents: false, duplicatePolicy: .skip,
            sourceMediaKinds: [:], hashListStyle: .ascMHL, runDate: runDate)
        XCTAssertTrue(outcome.allOK)

        let name = try XCTUnwrap(folders("d1").first)
        XCTAssertTrue(name.hasPrefix("202311"), name)
        XCTAssertEqual(folders("d1"), [name])
        XCTAssertEqual(folders("d2"), [name])
        XCTAssertEqual(folders("d3"), [name])
        let seen = RollIdentityStore.read(rollFolder: tmp.appendingPathComponent("d1/\(name)/A001").path)?.lastSeen
        XCTAssertLessThan(abs(try XCTUnwrap(seen).timeIntervalSinceNow), 60)
    }

    // MARK: EJC-05

    /// A run that starts on the same drive sweeps the leftover temps of its folders: the
    /// temp a repair is writing is not a leftover.
    /// Afterwards, repaired or not, its name protects nothing any more.
    func test_EJC05_sweepDuringARepair_keepsItsTempFile() async throws {
        let block = try write("d1/clip.mov", bytes: 1 << 20)
        var big = Data()
        for _ in 0..<96 { big.append(block) }
        let source = tmp.appendingPathComponent("d1/clip.mov")
        try big.write(to: source)
        let hash = try await FanOutCopier.rereadHashDetached(url: source, chunkSz: 1 << 20)

        for (folder, expected) in [("good", hash), ("bad", "00")] {
            let dest = try dir(folder)
            let done = Flag()
            let sweep = Task { () -> Set<String> in
                var seen = Set<String>()
                while !done.isSet {
                    let names = (try? FileManager.default.contentsOfDirectory(atPath: dest.path)) ?? []
                    seen.formUnion(names.filter { $0.hasPrefix(".filmcan-") })
                    await OrphanCleaner.shared.cleanOrphans(rollFolders: [dest], destRoots: [dest])
                }
                return seen
            }
            var failure: Error?
            do {
                try await SiblingDestSource().copyFromSibling(
                    fileName: "clip.mov", from: source.path, to: dest.appendingPathComponent("clip.mov").path,
                    expectedHash: expected, requiresFullFsync: false, chunkSize: 1 << 16)
            } catch { failure = error }
            done.set()
            let temps = await sweep.value
            XCTAssertEqual(read("\(folder)/clip.mov"), folder == "good" ? big : nil, folder)
            if folder == "bad" {
                guard case SiblingDestSource.Error.hashMismatch? = failure else { return XCTFail("\(String(describing: failure))") }
            } else {
                XCTAssertNil(failure)
            }
            let temp = try XCTUnwrap(temps.first, "\(folder): the sweep ran while the repair was writing")
            try Data([1]).write(to: dest.appendingPathComponent(temp))
            await OrphanCleaner.shared.cleanOrphans(rollFolders: [dest], destRoots: [])
            XCTAssertFalse(fm.fileExists(atPath: dest.appendingPathComponent(temp).path), folder)
        }
    }

    /// The same sweep while the copy engine creates its temp files: each creation works.
    func test_EJC05_sweepWhileTempFilesAreCreated_neverFailsACopy() async throws {
        let dest = try dir("d")
        let done = Flag()
        let sweep = Task {
            while !done.isSet { await OrphanCleaner.shared.cleanOrphans(rollFolders: [dest], destRoots: [dest]) }
        }
        var failed = 0
        for i in 0..<3000 {
            do {
                let w = try await DestWriter(destPath: dest.appendingPathComponent("c.mov").path,
                                             displayName: "d", verifyMode: .fast, requiresFullFsync: false)
                try await w.write(data: Data([1]))
                if i % 100 == 0 { try await w.finalize(fileHash: "", sourceSize: 1) } else { await w.discard() }
            } catch { failed += 1 }
        }
        done.set(); await sweep.value
        XCTAssertEqual(failed, 0)
        XCTAssertEqual(read("d/c.mov"), Data([1]))
    }

    // MARK: MHL-04

    func test_MHL04_namesWithEdgeSpaces_surviveTheList_andTheNextRun() async throws {
        let names = ["001.wav", " 001.wav", "end ", "Icon\r"]
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            let card = "\(style)/A001", dest = "\(style)-d1"
            for n in names { try write("\(card)/\(n)") }
            _ = try dir(dest)
            var cfg = config([card], [dest])
            cfg.hashListStyle = style
            _ = try await FanOutCopier(config: cfg).run()
            try write("\(card)/002.wav")   // the next list is seeded with the first one
            let again = try await FanOutCopier(config: cfg).run()

            XCTAssertEqual(again.first?.success, true)
            XCTAssertEqual(again.first?.filesTransferred, 1, "\(style): only the new file is copied")
            let list = try XCTUnwrap(again.first?.mhlPaths.first)
            let report = try XCTUnwrap(HashListVerifier.verify(
                hashListPath: list, rootsFallback: [tmp.appendingPathComponent(dest).path]))
            XCTAssertEqual([report.total, report.missing, report.mismatched], [5, 0, 0], "\(style)")
        }
    }

    /// A list FilmCan wrote before the fix holds a bare carriage return, which XML reads
    /// back as a line feed.
    func test_MHL04_olderList_withABareCarriageReturn_isReadAsWritten() throws {
        let xml = "<hashlist version=\"2.0\" xmlns=\"urn:ASC:MHL:v2.0\"><hashes><hash>"
            + "<path size=\"1\">Icon\r</path><xxh128>ab</xxh128></hash></hashes></hashlist>"
        XCTAssertEqual(try ASCMHLReader.read(data: Data(xml.utf8)).map(\.relPath), ["Icon\r"])
    }

    func test_MHL04_aNameListedTwice_neverStopsTheApp_theFirstCounts() async throws {
        let twice = [MHLEntry(relPath: "a.mov", size: 1, hash: "11", mtime: nil),
                     MHLEntry(relPath: "a.mov", size: 1, hash: "22", mtime: nil)]
        let asc = try ASCMHLWriter(ascmhlDir: ascDir("R"), rollName: "R")
        await asc.seed(twice)
        try await asc.seal()
        XCTAssertEqual(try ASCMHLReader.read(url: URL(fileURLWithPath: asc.manifestPath)).map(\.hash), ["11"])
        let simple = try SimpleMHLWriter(destRoot: tmp.path, rollName: "R")
        await simple.seed(twice)
        try await simple.seal()
        XCTAssertEqual(try SimpleMHLReader.read(url: URL(fileURLWithPath: simple.manifestPath)).map(\.hash), ["11"])
    }

    // MARK: ENG-05

    /// Files under a folder, hidden ones left out, as "folder/name".
    private func visible(_ rel: String) -> Set<String> {
        Set((fm.enumerator(atPath: tmp.appendingPathComponent(rel).path)?.allObjects as? [String] ?? [])
            .filter { $0.hasSuffix(".mov") && !$0.contains("/.") && !$0.hasPrefix(".") })
    }

    func test_ENG05_oneLockedFile_failsAlone_andIsNamed() async throws {
        for i in 1...6 { try write("A001/c\(i).mov") }
        _ = try dir("d1"); _ = try dir("d2")
        _ = try await FanOutCopier(config: config(["A001"], ["d1", "d2"])).run()
        var new: [String: Data] = [:]
        for i in 1...6 { new["c\(i).mov"] = try write("A001/c\(i).mov", bytes: 9000) }
        let locked = tmp.appendingPathComponent("d1/A001/c2.mov")
        let before = try Data(contentsOf: locked)
        try fm.setAttributes([.immutable: true], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: locked.path) }

        var cfg = config(["A001"], ["d1", "d2"])
        cfg.duplicatePolicy = .overwrite
        let results = try await FanOutCopier(config: cfg).run()

        XCTAssertFalse(results[0].success)
        XCTAssertEqual(results[0].filesTransferred, 5)
        XCTAssertEqual(results[0].filesFailedAfterCopy, 1)
        XCTAssertTrue(results[0].failureReason?.displayMessage.contains("c2.mov") == true,
                      String(describing: results[0].failureReason))
        for (name, data) in new where name != "c2.mov" { XCTAssertEqual(read("d1/A001/\(name)"), data, name) }
        XCTAssertEqual(try Data(contentsOf: locked), before, "the locked file is untouched")
        XCTAssertTrue(results[1].success)
        for (name, data) in new { XCTAssertEqual(read("d2/A001/\(name)"), data, name) }

        // Unlocked, the next run copies that file only and closes the roll.
        try fm.setAttributes([.immutable: false], ofItemAtPath: locked.path)
        let again = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(again.map(\.success), [true, true])
        XCTAssertEqual(again.map(\.filesTransferred), [1, 0])
        XCTAssertEqual(read("d1/A001/c2.mov"), new["c2.mov"])
        XCTAssertEqual(unchained("d1/A001"), [])
    }

    func test_ENG05_longFileNames_areCopied() async throws {
        let long = String(repeating: "n", count: 251) + ".mov"
        let accents = String(repeating: "\u{e9}", count: 110) + ".mov"
        for name in ["a.mov", long, accents, "z.mov"] { try write("A001/\(name)") }
        _ = try dir("d1"); _ = try dir("d2")
        let results = try await FanOutCopier(config: config(["A001"], ["d1", "d2"], mode: .paranoid)).run()
        XCTAssertEqual(results.map(\.success), [true, true])
        for d in ["d1", "d2"] {
            for name in ["a.mov", long, accents, "z.mov"] {
                XCTAssertEqual(read("\(d)/A001/\(name)"), read("A001/\(name)"), "\(d) \(name.prefix(8))")
            }
        }
    }

    func test_ENG05_repairFromSibling_acceptsALongName() async throws {
        let long = String(repeating: "n", count: 251) + ".mov"
        try write("s/\(long)"); _ = try dir("d")
        let source = tmp.appendingPathComponent("s/\(long)")
        let hash = try XCTUnwrap(Hashing.hash(for: source, algorithm: .xxh128))
        try await SiblingDestSource().copyFromSibling(
            fileName: long, from: source.path, to: tmp.appendingPathComponent("d/\(long)").path,
            expectedHash: hash, requiresFullFsync: false)
        XCTAssertEqual(read("d/\(long)"), read("s/\(long)"))
    }

    func test_ENG05_folderWithoutWriteAccess_failsOnlyItsFiles() async throws {
        for i in 1...3 { try write("A001/LOCKED/c\(i).mov"); try write("A001/OPEN/c\(i).mov") }
        let locked = try dir("d1/A001/LOCKED")
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        let results = try await FanOutCopier(config: config(["A001"], ["d1"])).run()
        XCTAssertEqual(results[0].success, false)
        XCTAssertEqual(visible("d1/A001"), ["OPEN/c1.mov", "OPEN/c2.mov", "OPEN/c3.mov"])
        XCTAssertEqual(results[0].filesFailedAfterCopy, 3)
        XCTAssertEqual(chain("d1/A001").count, 0, "an incomplete card is never closed")
    }

    /// A destination that cannot be written at all is still given up at the first file.
    func test_ENG05_destinationThatTurnsReadOnly_isGivenUp() async throws {
        for i in 1...6 { try write("A001/c\(i).mov") }
        let d1 = try dir("d1"); _ = try dir("d2")
        let roll = d1.appendingPathComponent("A001").path
        defer { for p in [d1.path, roll] { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p) } }
        var cfg = config(["A001"], ["d1", "d2"])
        cfg._testSourceReadAttempt = { path, _, _ in
            guard path.hasSuffix(".mov") else { return }
            for p in [roll, d1.path] {
                try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: p)
            }
        }
        let results = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(results.map(\.success), [false, true])
        XCTAssertEqual(results[0].filesFailedAfterCopy, 1, "the other files are not even tried")
        XCTAssertEqual(results[1].filesTransferred, 6)
    }

    func test_ENG05_theCauseShown_isWhatStoppedTheDrive() {
        func result(_ text: String, usable: Bool) -> DestWriterResult {
            DestWriterResult(destPath: "/d", displayName: "d", success: false, bytesTransferred: 0,
                             filesTransferred: 0, durationSec: 0, mhlPath: nil, failureReason: .ioError(text),
                             verifyMode: .fast, destHashFromStream: nil, writtenFilePath: "/d/x",
                             destinationStillUsable: usable)
        }
        var b = DestResultBuilder(destPath: "/d", displayName: "d", verifyMode: .fast)
        b.incorporate(result("c1 locked", usable: true))
        b.incorporate(result("c2 locked", usable: true))
        XCTAssertEqual(b.build().failureReason, .ioError("c1 locked"))
        b.incorporate(result("disk full", usable: false))
        XCTAssertEqual(b.build().failureReason, .ioError("disk full"))
        XCTAssertEqual(b.build().filesFailedAfterCopy, 3)
    }

    // MARK: VER-04

    func test_VER04_fileThatGrowsAfterThePlan_failsAlone() async throws {
        for mode in [VerifyMode.fast, .paranoid] {
            for i in 1...6 { try write("\(mode)/A001/c\(i).mov") }
            let clips = tmp.appendingPathComponent("\(mode)/A001")
            _ = try dir("\(mode)/d1"); _ = try dir("\(mode)/d2")
            let grown = Flag()
            var cfg = config(["\(mode)/A001"], ["\(mode)/d1", "\(mode)/d2"], mode: mode)
            // The first progress report comes after the plan, before the first copy.
            cfg.progressHandler = { _ in
                guard !grown.isSet else { return }
                grown.set()
                if let h = try? FileHandle(forWritingTo: clips.appendingPathComponent("c3.mov")) {
                    _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(count: 10)); try? h.close()
                }
            }
            let results = try await FanOutCopier(config: cfg).run()
            for (i, d) in ["d1", "d2"].enumerated() {
                XCTAssertFalse(results[i].success)
                XCTAssertEqual(results[i].filesFailedAfterCopy, 1, "\(mode)")
                XCTAssertTrue(results[i].failureReason?.displayMessage.contains("c3.mov") == true,
                              String(describing: results[i].failureReason))
                XCTAssertEqual(visible("\(mode)/\(d)/A001"), ["c1.mov", "c2.mov", "c4.mov", "c5.mov", "c6.mov"])
            }
        }
    }

    // MARK: ENG-08

    private func counterConfig(_ sources: [String], _ dests: [String], style: HashListStyle = .ascMHL,
                               mode: VerifyMode = .fast) -> FanOutCopier.Configuration {
        var cfg = config(sources, dests, mode: mode)
        cfg.duplicatePolicy = .increment
        cfg.hashListStyle = style
        return cfg
    }

    func test_ENG08_numberedCopy_isRecognisedByTheNextRuns() async throws {
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            for counter in ["_001", "-v1"] {
                let base = "\(style)\(counter)"
                let clip = try write("\(base)/c/A001/DCIM/C1.MOV")
                let foreign = try write("\(base)/d/A001/DCIM/C1.MOV")
                var cfg = counterConfig(["\(base)/c/A001"], ["\(base)/d"], style: style)
                cfg.duplicateCounterTemplate = counter
                let expected = ["C1.MOV": foreign, "C1\(counter).MOV": clip]
                for run in 1...3 {
                    let r = try await FanOutCopier(config: cfg).run()
                    XCTAssertEqual(r.first?.success, true)
                    XCTAssertEqual(r.first?.filesTransferred, run == 1 ? 1 : 0, "\(base) run \(run)")
                    XCTAssertEqual(r.first?.filesSkipped, run == 1 ? 0 : 1, "\(base) run \(run)")
                    XCTAssertEqual(r.first?.verifiedSourcePaths.count, 1, "still proven for the seal")
                    XCTAssertEqual(files("\(base)/d/A001/DCIM"), expected)
                }
            }
        }
    }

    /// A reused card that starts again at C0001: its names are in the list, for other clips.
    func test_ENG08_reusedCard_isCopiedOnce_andANewClipStaysTheOnlyOneCopied() async throws {
        let old = try write("c/A001/C1.MOV")
        _ = try dir("d1"); _ = try dir("d2")
        _ = try await FanOutCopier(config: counterConfig(["c/A001"], ["d1"])).run()
        let new = try write("c/A001/C1.MOV", bytes: 9000)
        _ = try await FanOutCopier(config: counterConfig(["c/A001"], ["d1"])).run()
        let added = try write("c/A001/C2.MOV")
        let r = try await FanOutCopier(config: counterConfig(["c/A001"], ["d1", "d2"])).run()
        XCTAssertEqual(r.map(\.success), [true, true])
        XCTAssertEqual(r.map(\.filesTransferred), [1, 2])
        XCTAssertEqual(files("d1/A001"), ["C1.MOV": old, "C1_001.MOV": new, "C2.MOV": added])
        XCTAssertEqual(files("d2/A001"), ["C1.MOV": new, "C2.MOV": added])
        XCTAssertEqual(try chainedNames("d1/A001"), ["C1.MOV", "C1_001.MOV", "C2.MOV"])
    }

    /// A numbered file that is not this clip is never taken for it.
    func test_ENG08_otherNumberedFiles_areNeverTakenForTheClip() async throws {
        // The card's own C1_001.MOV, same size and same date as C1.MOV.
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        func stamp(_ rel: String) throws {
            try fm.setAttributes([.modificationDate: when], ofItemAtPath: tmp.appendingPathComponent(rel).path)
        }
        let own = try write("c/A001/C1_001.MOV"); try stamp("c/A001/C1_001.MOV")
        _ = try dir("d")
        _ = try await FanOutCopier(config: counterConfig(["c/A001"], ["d"])).run()
        let c1 = try write("c/A001/C1.MOV"); try stamp("c/A001/C1.MOV")
        let foreign = try write("d/A001/C1.MOV")
        let r = try await FanOutCopier(config: counterConfig(["c/A001"], ["d"])).run()
        XCTAssertEqual(r.first?.filesTransferred, 1)
        XCTAssertEqual(files("d/A001"), ["C1.MOV": foreign, "C1_001.MOV": own, "C1_002.MOV": c1])

        // Same size, other content, other date (the clip was replaced on the card).
        let changed = try write("c/A001/C1.MOV")
        _ = try await FanOutCopier(config: counterConfig(["c/A001"], ["d"])).run()
        XCTAssertEqual(files("d/A001"),
                       ["C1.MOV": foreign, "C1_001.MOV": own, "C1_002.MOV": c1, "C1_003.MOV": changed])
    }

    /// Same clip with another date (time-zone shift on a FAT card): its content decides.
    func test_ENG08_otherDateSameContent_isRecognised() async throws {
        try write("c/A001/C1.MOV"); try write("d/A001/C1.MOV")
        _ = try await FanOutCopier(config: counterConfig(["c/A001"], ["d"])).run()
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)],
                             ofItemAtPath: tmp.appendingPathComponent("c/A001/C1.MOV").path)
        let r = try await FanOutCopier(config: counterConfig(["c/A001"], ["d"])).run()
        XCTAssertEqual(r.first?.filesTransferred, 0)
        XCTAssertEqual(files("d/A001").count, 2)
    }

    /// The numbered copy was damaged or removed: the clip is copied again, and a copy made
    /// with Verification Off is checked before it counts.
    func test_ENG08_numberedCopy_goesThroughTheSameChecksAsAnyOther() async throws {
        let clip = try write("c/A001/C1.MOV"); let foreign = try write("d/A001/C1.MOV")
        _ = try await FanOutCopier(config: counterConfig(["c/A001"], ["d"], mode: .off)).run()
        let ok = try await FanOutCopier(config: counterConfig(["c/A001"], ["d"])).run()
        XCTAssertEqual(ok.first?.filesTransferred, 0)
        XCTAssertEqual(ok.first?.verifiedSourcePaths.count, 1)

        _ = try write("d/A001/C1_001.MOV", bytes: 100)   // cut short
        let r = try await FanOutCopier(config: counterConfig(["c/A001"], ["d"])).run()
        XCTAssertEqual(r.first?.filesTransferred, 1)
        XCTAssertEqual(files("d/A001")["C1.MOV"], foreign)
        XCTAssertEqual(files("d/A001")["C1_002.MOV"], clip)
    }

    /// With Ask, a drive that already holds the numbered copy asks nothing while another
    /// drive receives the clip.
    func test_ENG08_ask_asksOnlyForTheDriveThatNeedsTheClip() async throws {
        try write("c/A001/C1.MOV"); try write("d1/A001/C1.MOV"); _ = try dir("d2")
        _ = try await FanOutCopier(config: counterConfig(["c/A001"], ["d1"])).run()
        let asked = Flag()
        var cfg = counterConfig(["c/A001"], ["d1", "d2"])
        cfg.duplicateResolver = { _ in asked.set(); return [:] }
        let r = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(r.map(\.success), [true, true])
        XCTAssertEqual(r.map(\.filesTransferred), [0, 1])
        XCTAssertFalse(asked.isSet)
    }

    // MARK: MHL-12

    func test_MHL12_cardNamesDifferingOnlyByCase_getTwoFolders() async throws {
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            for flat in [false, true] {
                let base = "\(style)\(flat)"
                let a = try write("\(base)/x/CARD/A.mov"); let b = try write("\(base)/y/Card/B.mov")
                let e = try write("\(base)/z/Caf\u{e9}/C.mov"); let f = try write("\(base)/zz/Cafe\u{301}/D.mov")
                _ = try dir("\(base)/d")
                var cfg = config(["x/CARD", "y/Card", "z/Caf\u{e9}", "zz/Cafe\u{301}"].map { "\(base)/\($0)" }, ["\(base)/d"])
                cfg.hashListStyle = style
                cfg.copyFolderContents = flat
                for run in 1...2 {
                    let r = try await FanOutCopier(config: cfg).run()
                    XCTAssertEqual(r.first?.success, true)
                    XCTAssertEqual(r.first?.filesTransferred, run == 1 ? 4 : 0, base)
                    guard run == 1 else { continue }
                    let listed = (r.first?.mhlPaths ?? []).flatMap {
                        HashListVerifier.readEntries(url: URL(fileURLWithPath: $0))?.map(\.relPath) ?? []
                    }
                    XCTAssertEqual(listed.sorted(), ["A.mov", "B.mov", "C.mov", "D.mov"], "\(base): no checksum is lost")
                }
                XCTAssertEqual(read("\(base)/d/\(flat ? "" : "CARD/")A.mov"), a)
                XCTAssertEqual(read("\(base)/d/Card-2/B.mov"), b)
                XCTAssertEqual(read("\(base)/d/\(flat ? "" : "Caf\u{e9}/")C.mov"), e)
                XCTAssertEqual(read("\(base)/d/Cafe\u{301}-2/D.mov"), f)
            }
        }
    }

    // MARK: ENG-06

    func test_ENG06_looseFileAdded_keepsTheEarlierOnesListed() async throws {
        for name in ["a.mov", "b.mov", "c.mov"] { try write("s/\(name)") }
        _ = try dir("d")
        _ = try await FanOutCopier(config: config(["s/a.mov", "s/b.mov"], ["d"])).run()
        let all = ["s/a.mov", "s/b.mov", "s/c.mov"]
        let added = try await FanOutCopier(config: config(all, ["d"])).run()
        XCTAssertEqual(added.first?.filesTransferred, 1)
        XCTAssertEqual(try chainedNames("d"), ["a.mov", "b.mov", "c.mov"])

        let asked = Flag()
        var cfg = config(all, ["d"])
        cfg.duplicateResolver = { _ in asked.set(); return [:] }
        let again = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(again.first?.success, true)
        XCTAssertEqual(again.first?.filesTransferred, 0)
        XCTAssertFalse(asked.isSet)

        // A file removed from the drive does not stay listed.
        try fm.removeItem(at: tmp.appendingPathComponent("d/a.mov"))
        try write("s/e.mov")
        _ = try await FanOutCopier(config: config(["s/b.mov", "s/e.mov"], ["d"])).run()
        XCTAssertEqual(try chainedNames("d"), ["b.mov", "c.mov", "e.mov"])
    }

    /// A loose file dropped where a card was copied "contents only": the card stays listed.
    func test_ENG06_looseFileBesideAFlatCard_keepsTheCardListed() async throws {
        for i in 1...4 { try write("A001/DCIM/c\(i).mov") }
        try write("s/x.mov"); _ = try dir("d")
        var cfg = config(["A001"], ["d"])
        cfg.copyFolderContents = true
        _ = try await FanOutCopier(config: cfg).run()
        _ = try await FanOutCopier(config: config(["s/x.mov"], ["d"])).run()
        XCTAssertEqual(try chainedNames("d"), Set((1...4).map { "DCIM/c\($0).mov" } + ["x.mov"]))
        let again = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(again.first?.filesTransferred, 0)
    }

    // MARK: MHL-07

    private func dayPreset() -> OrganizationPreset {
        var p = OrganizationPreset()
        p.folderTemplate = "{date}"
        p.useFolderTemplate = true
        return p
    }

    /// One simple-list run of `source` on day `day`, into day folders.
    private func simpleRun(_ source: String, day: Int, dest: String = "d",
                           flat: Bool = false) async throws -> DestResult {
        var cfg = config([source], [dest])
        cfg.hashListStyle = .simpleHidden
        cfg.organizationPreset = dayPreset()
        cfg.copyFolderContents = flat
        cfg.runDate = Date(timeIntervalSince1970: 1_700_000_000 + Double(day) * 86_400)
        let r = try await FanOutCopier(config: cfg).run()
        return try XCTUnwrap(r.first)
    }

    func test_MHL07_simpleList_sameCardNameOnTwoDays_keepsBoth() async throws {
        for flat in [false, true] {
            let d = "d\(flat)"
            for i in 1...3 { try write("\(d)-mon/A001/m\(i).mov"); try write("\(d)-tue/A001/t\(i).mov") }
            _ = try dir(d)
            let monday = try await simpleRun("\(d)-mon/A001", day: 1, dest: d, flat: flat)
            let tuesday = try await simpleRun("\(d)-tue/A001", day: 2, dest: d, flat: flat)
            XCTAssertTrue(monday.success && tuesday.success)
            for (result, letter) in [(monday, "m"), (tuesday, "t")] {
                let list = try XCTUnwrap(result.mhlPaths.first)
                XCTAssertEqual(try SimpleMHLReader.read(url: URL(fileURLWithPath: list)).map(\.relPath).sorted(),
                               (1...3).map { "\(letter)\($0).mov" }, "flat \(flat)")
                let report = try XCTUnwrap(HashListVerifier.verify(hashListPath: list))
                XCTAssertEqual([report.total, report.missing, report.mismatched], [3, 0, 0])
                let folder = try XCTUnwrap(result.rollFolders.values.first)
                XCTAssertEqual(HashListVerifier.newestList(
                    rollFolder: folder, destination: result.destinationPath)?.standardizedFileURL.path,
                               URL(fileURLWithPath: list).standardizedFileURL.path)
            }
            let again = try await simpleRun("\(d)-mon/A001", day: 1, dest: d, flat: flat)
            XCTAssertEqual(again.filesTransferred, 0, "Monday still resumes from its own list")
        }
    }

    /// Without folders by day nothing moves: the list stays where it always was.
    func test_MHL07_simpleList_plainLayout_keepsItsPlace_andOldListsStillResume() async throws {
        try write("A001/a.mov"); _ = try dir("d")
        var cfg = config(["A001"], ["d"])
        cfg.hashListStyle = .simpleHidden
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertNotNil(read("d/.filmcan/hashlists/A001.mhl"))

        // An older version kept a day folder's list there too: it still resumes.
        try write("c/B001/b1.mov"); _ = try dir("e")
        let first = try await simpleRun("c/B001", day: 1, dest: "e")
        let old = tmp.appendingPathComponent("e/.filmcan/hashlists/B001.mhl")
        try fm.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: URL(fileURLWithPath: try XCTUnwrap(first.mhlPaths.first)), to: old)
        let before = try Data(contentsOf: old)
        try write("c/B001/b2.mov")
        let second = try await simpleRun("c/B001", day: 1, dest: "e")
        XCTAssertEqual(second.filesTransferred, 1)
        let list = URL(fileURLWithPath: try XCTUnwrap(second.mhlPaths.first))
        XCTAssertEqual(try SimpleMHLReader.read(url: list).map(\.relPath).sorted(), ["b1.mov", "b2.mov"])
        XCTAssertEqual(try Data(contentsOf: old), before, "the old list is not touched")
    }

    // MARK: MHL-08

    func test_MHL08_simpleList_checkData_findsTheFiles() async throws {
        for i in 1...3 { try write("A001/DCIM/c\(i).mov") }
        _ = try dir("d")
        var cfg = config(["A001"], ["d"])
        cfg.hashListStyle = .simpleHidden
        let r = try await FanOutCopier(config: cfg).run()
        let report = try XCTUnwrap(HashListVerifier.verify(hashListPath: try XCTUnwrap(r.first?.mhlPaths.first)))
        XCTAssertEqual([report.total, report.missing, report.mismatched], [3, 0, 0])
        try fm.removeItem(at: tmp.appendingPathComponent("d/A001/DCIM/c2.mov"))
        let after = try XCTUnwrap(HashListVerifier.verify(hashListPath: try XCTUnwrap(r.first?.mhlPaths.first)))
        XCTAssertEqual([after.total, after.missing, after.mismatched], [3, 1, 0])
    }

    // MARK: ENG-10

    func test_ENG10_repairFromSibling_worksWithSimpleLists() async throws {
        for preset in [nil, dayPreset()] {
            for flat in [false, true] {
                let base = "\(preset == nil ? "plain" : "days")\(flat)"
                let a1 = try write("\(base)/c/A001/DCIM/a1.mov"); let a2 = try write("\(base)/c/A001/a2.mov")
                let b1 = try write("\(base)/c/B001/b1.mov")
                _ = try dir("\(base)/d1"); let d2 = try dir("\(base)/d2")
                func cfg(_ dests: [String]) -> FanOutCopier.Configuration {
                    var c = config(["\(base)/c/A001", "\(base)/c/B001"], dests.map { "\(base)/\($0)" })
                    c.hashListStyle = .simpleHidden
                    c.organizationPreset = preset
                    c.copyFolderContents = flat
                    c.runDate = Date(timeIntervalSince1970: 1_700_000_000)
                    return c
                }
                let ran = try await FanOutCopier(config: cfg(["d1"])).run()
                let sibling = try XCTUnwrap(ran.first)
                let failed = DestResult(
                    destinationPath: d2.path, displayName: "d2", success: false, filesTransferred: 0,
                    filesSkipped: 0, filesFailedAfterCopy: 1, bytesTransferred: 0,
                    failureReason: .ioError("simulated"), mhlPath: nil, durationSec: 0, verifyMode: .fast)
                let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: sibling)
                XCTAssertTrue(outcome.allOK, "\(base) \(outcome.perFile)")
                XCTAssertEqual(outcome.fileCount, 3)

                let copied = Dictionary(uniqueKeysWithValues: visible("\(base)/d2").map {
                    (($0 as NSString).lastPathComponent, read("\(base)/d2/\($0)"))
                })
                XCTAssertEqual(copied, ["a1.mov": a1, "a2.mov": a2, "b1.mov": b1])
                XCTAssertEqual(visible("\(base)/d1"), visible("\(base)/d2"), "same folders as the good drive")
                // The repaired drive has its own lists: the next run copies nothing.
                let again = try await FanOutCopier(config: cfg(["d1", "d2"])).run()
                XCTAssertEqual(again.map(\.success), [true, true])
                XCTAssertEqual(again.map(\.filesTransferred), [0, 0], base)
            }
        }
    }

    /// The repaired drive keeps what its own simple list already recorded.
    func test_ENG10_repair_keepsTheRepairedDrivesEarlierEntries() async throws {
        try write("c/A001/old.mov"); _ = try dir("d1"); let d2 = try dir("d2")
        func cfg(_ d: [String]) -> FanOutCopier.Configuration {
            var c = config(["c/A001"], d); c.hashListStyle = .simpleHidden; return c
        }
        _ = try await FanOutCopier(config: cfg(["d2"])).run()
        try fm.removeItem(at: tmp.appendingPathComponent("c/A001/old.mov"))
        try write("c/A001/new.mov")
        let ran = try await FanOutCopier(config: cfg(["d1"])).run()
        let failed = DestResult(
            destinationPath: d2.path, displayName: "d2", success: false, filesTransferred: 0,
            filesSkipped: 0, filesFailedAfterCopy: 1, bytesTransferred: 0,
            failureReason: .ioError("simulated"), mhlPath: nil, durationSec: 0, verifyMode: .fast)
        let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: try XCTUnwrap(ran.first))
        XCTAssertTrue(outcome.allOK)
        let list = tmp.appendingPathComponent("d2/.filmcan/hashlists/A001.mhl")
        XCTAssertEqual(try SimpleMHLReader.read(url: list).map(\.relPath).sorted(), ["new.mov", "old.mov"])
    }

    // MARK: VER-08

    /// The chain could not be written: the complete list stayed outside it. Running again
    /// with nothing to copy closes it, as the warning says.
    func test_VER08_completeListLeftOutOfTheChain_isClosedByTheNextRun() async throws {
        try write("c/A001/a.mov"); _ = try dir("d")
        let cfg = config(["c/A001"], ["d"])
        _ = try await FanOutCopier(config: cfg).run()
        let index = ASCMHLChain.chainURL(ascmhlDir: ascDir("d/A001"))
        try fm.setAttributes([.immutable: true], ofItemAtPath: index.path)
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: index.path) }
        try write("c/A001/b.mov")
        let second = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(second.first?.success, true)
        XCTAssertNotNil(second.first?.manifestUnsealedReason)
        let open = unchained("d/A001")
        XCTAssertEqual(open.count, 1)

        // Still locked: the warning comes back, and no other list piles up.
        let locked = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(locked.first?.success, true)
        XCTAssertNotNil(locked.first?.manifestUnsealedReason)
        XCTAssertEqual(unchained("d/A001"), open)

        try fm.setAttributes([.immutable: false], ofItemAtPath: index.path)
        for _ in 0..<2 {
            let r = try await FanOutCopier(config: cfg).run()
            XCTAssertEqual(r.first?.success, true)
            XCTAssertEqual(r.first?.filesTransferred, 0)
            XCTAssertNil(r.first?.manifestUnsealedReason)
            XCTAssertEqual(chain("d/A001").map(\.seq), [1, 2], "no hole, and no new list once closed")
            XCTAssertEqual(try chainedNames("d/A001"), ["a.mov", "b.mov"])
            XCTAssertEqual(unchained("d/A001"), [])
            XCTAssertEqual(chain("d/A001").last?.path, open.first, "the same file, not a new one")
        }
    }

    /// Same after a chain that could not be read was set aside.
    func test_VER08_unreadableChainSetAside_theNextRunStartsANewOne() async throws {
        try write("c/A001/a.mov"); _ = try dir("d")
        let cfg = config(["c/A001"], ["d"])
        _ = try await FanOutCopier(config: cfg).run()
        try Data("garbage".utf8).write(to: ASCMHLChain.chainURL(ascmhlDir: ascDir("d/A001")))
        try write("c/A001/b.mov")
        let second = try await FanOutCopier(config: cfg).run()
        XCTAssertNotNil(second.first?.manifestUnsealedReason)
        let listsBefore = Set(try fm.contentsOfDirectory(atPath: ascDir("d/A001").path))

        for _ in 0..<2 {
            let r = try await FanOutCopier(config: cfg).run()
            XCTAssertNil(r.first?.manifestUnsealedReason)
            XCTAssertEqual(try chainedNames("d/A001"), ["a.mov", "b.mov"])
            XCTAssertEqual(chain("d/A001").map(\.seq), [3])
        }
        XCTAssertTrue(listsBefore.isSubset(of: try fm.contentsOfDirectory(atPath: ascDir("d/A001").path)),
                      "the earlier lists and the set-aside chain are kept")
    }

    /// Another tool's list outside the chain is not ours to close or replace.
    func test_VER08_anotherToolsUnchainedList_isLeftAlone() async throws {
        try write("c/A001/a.mov"); _ = try dir("d")
        let cfg = config(["c/A001"], ["d"])
        _ = try await FanOutCopier(config: cfg).run()
        let foreign = ascDir("d/A001").appendingPathComponent("0002_A001_2026-01-01_000000Z.mhl")
        try Data("""
            <hashlist version="2.0"><creatorinfo><tool>Other</tool></creatorinfo><hashes><hash>\
            <path size="1">a.mov</path><md5>00</md5></hash></hashes></hashlist>
            """.utf8).write(to: foreign)
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(chain("d/A001").map(\.seq), [1])
        try write("c/A001/b.mov")
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertTrue(fm.fileExists(atPath: foreign.path))
        XCTAssertEqual(chain("d/A001").map(\.seq), [1, 3])
    }

    // MARK: ENG-14

    /// ASC MHL, then the simple list, then back: a clip added in between stays known.
    func test_ENG14_changingTheListStyle_keepsEveryClipKnown() async throws {
        try write("c/A001/C1.MOV"); _ = try dir("d")
        let asked = Flag()
        func run(_ style: HashListStyle) async throws -> DestResult {
            var cfg = config(["c/A001"], ["d"])
            cfg.hashListStyle = style
            cfg.duplicateResolver = { _ in asked.set(); return [:] }
            let r = try await FanOutCopier(config: cfg).run()
            return try XCTUnwrap(r.first)
        }
        _ = try await run(.ascMHL)
        try write("c/A001/C2.MOV")
        let added = try await run(.simpleHidden)
        XCTAssertEqual(added.filesTransferred, 1)
        let again = try await run(.simpleHidden)
        XCTAssertTrue(again.success)
        XCTAssertEqual(again.filesTransferred, 0)
        XCTAssertEqual(again.verifiedSourcePaths.count, 2)

        try write("c/A001/C3.MOV")
        let back = try await run(.ascMHL)
        XCTAssertEqual(back.filesTransferred, 1)
        XCTAssertEqual(try chainedNames("d/A001"), ["C1.MOV", "C2.MOV", "C3.MOV"])
        XCTAssertFalse(asked.isSet)
    }

    /// A clip replaced after the change of style: the newer list is the one believed.
    func test_ENG14_clipReplacedAfterTheChange_newerListWins() async throws {
        try write("c/A001/C1.MOV"); _ = try dir("d")
        var cfg = config(["c/A001"], ["d"])
        _ = try await FanOutCopier(config: cfg).run()
        cfg.hashListStyle = .simpleHidden
        cfg.duplicateResolver = { asked in
            Dictionary(asked.map { ($0.resolvedPath, FanOutCopier.ConflictDecision(policy: .overwrite)) }, uniquingKeysWith: { a, _ in a })
        }
        let new = try write("c/A001/C1.MOV", bytes: 9000)
        let replaced = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(replaced.first?.filesTransferred, 1)
        let again = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(again.first?.success, true)
        XCTAssertEqual(again.first?.filesTransferred, 0)
        XCTAssertEqual(read("d/A001/C1.MOV"), new)
    }

    /// The simple list older versions kept at the destination may be another day's card
    /// of the same name: beside an ASC MHL list it proves nothing.
    func test_ENG14_anotherDaysSimpleList_provesNothing() async throws {
        try write("c/A001/a.mov"); _ = try dir("d")
        var cfg = config(["c/A001"], ["d"])
        cfg.organizationPreset = dayPreset()
        cfg.runDate = Date(timeIntervalSince1970: 1_700_000_000)
        let first = try await FanOutCopier(config: cfg).run()
        let roll = try XCTUnwrap(first.first?.rollFolders.values.first)
        let foreign = randomData(8192)
        let there = URL(fileURLWithPath: roll).appendingPathComponent("b.mov")
        try foreign.write(to: there)
        let hash = try XCTUnwrap(Hashing.hash(for: there, algorithm: .xxh128))
        let stale = try dir("d/.filmcan/hashlists").appendingPathComponent("A001.mhl")
        try Data("<hashlist>\n<file name=\"b.mov\"><hash>\(hash)</hash></file>\n</hashlist>\n".utf8).write(to: stale)
        try write("c/A001/b.mov")
        cfg.duplicatePolicy = .skip
        let r = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(r.first?.success, false, "another file is there: a conflict, never a proven copy")
        XCTAssertEqual(r.first?.verifiedSourcePaths.count, 1)
        XCTAssertEqual(try Data(contentsOf: there), foreign)
    }

    // MARK: VER-12

    func test_VER12_otherToolsChecksums_areNotCheckedAndNeverFalse() throws {
        try write("A001/a.mov"); try write("A001/b.mov"); try write("A001/c.mov")
        let hash = try XCTUnwrap(Hashing.hash(for: tmp.appendingPathComponent("A001/a.mov"), algorithm: .xxh128))
        let list = try dir("A001/ascmhl").appendingPathComponent("0001_A001_2026-01-01_000000Z.mhl")
        func save(_ hashes: String) throws {
            try Data("<hashlist version=\"2.0\"><hashes>\(hashes)</hashes></hashlist>".utf8).write(to: list)
        }
        let own = "<hash><path size=\"8192\">a.mov</path><xxh128>\(hash)</xxh128></hash>"
        let others = "<hash><path size=\"8192\">b.mov</path><md5>00</md5></hash>"
            + "<hash><path size=\"8192\">c.mov</path><xxh64>00</xxh64></hash>"
            + "<hash><path size=\"8192\">gone.mov</path><md5>00</md5></hash>"
        try save(own + others)
        let report = try XCTUnwrap(HashListVerifier.verify(hashListPath: list.path))
        XCTAssertEqual([report.total, report.missing, report.mismatched, report.otherAlgorithm], [2, 1, 0, 2])

        func check() -> HistoryDataCheck {
            var record = TransferResultRecord(from: TransferResult(
                configurationName: "M", destination: tmp.path, startTime: Date(), endTime: Date(), success: true))
            record.hashListPaths = [list.path]
            return HistoryDataCheck.run(entry: TransferHistoryEntry(
                configId: UUID(), configName: "M", startedAt: Date(), endedAt: Date(), success: true,
                sources: [], destinations: [tmp.path], results: [record],
                options: TransferOptionsSnapshot(config: BackupConfiguration(), presetName: nil),
                hashListPath: list.path, hashRoots: [], runContext: nil), result: record)
        }
        try save(own + "<hash><path size=\"8192\">b.mov</path><md5>00</md5></hash>")
        XCTAssertTrue(check().isConfirmed)
        XCTAssertTrue(check().lines.contains { $0.contains("1 file not checked") }, "\(check().lines)")

        // Nothing FilmCan can check: never a clean bill of health.
        try save("<hash><path size=\"8192\">b.mov</path><md5>00</md5></hash>")
        XCTAssertFalse(check().isConfirmed)
        XCTAssertEqual(check().total, 0)
        XCTAssertTrue(check().lines.contains { $0.contains("1 file not checked") }, "\(check().lines)")
        // Damage is still found beside them.
        try save("<hash><path size=\"8192\">a.mov</path><xxh128>00</xxh128></hash>" + others)
        XCTAssertEqual(HashListVerifier.verify(hashListPath: list.path)?.mismatched, 1)
    }

    // MARK: MOV-05

    private func copied(_ card: String, include: [String] = [], copyOnly: [String] = [],
                        exclude: [String] = []) -> Set<String> {
        var p = OrganizationPreset()
        p.includePatterns = include; p.copyOnlyPatterns = copyOnly; p.excludePatterns = exclude
        return Set(FileEnumerator.walk(sources: [tmp.appendingPathComponent(card).path], preset: p)
            .entries.map(\.relativePath))
    }

    /// Each example shown in Movie settings › Sources, on one card.
    func test_MOV05_everyExampleOfTheHelp_doesWhatItSays() throws {
        let all: Set<String> = [
            "A001C001_240101_0010.MOV", "B002.txt", "take.tmp", "CLIPS/x.ari", "CLIPS/x_proxy.MOV",
            "CLIPS/PROXIES/p.mov", "PROXIES/deep/q.mov", "Cache/k.bin", "CLIPS/Cache/k2.bin",
            "CLIPS/NotCache/n.bin", "PROXIES.mov"
        ]
        for f in all { try write("A001/\(f)", bytes: 10) }
        XCTAssertEqual(copied("A001"), all)
        XCTAssertEqual(copied("A001", exclude: ["*/PROXIES/"]),
                       all.subtracting(["CLIPS/PROXIES/p.mov", "PROXIES/deep/q.mov"]))
        XCTAssertEqual(copied("A001", exclude: ["*/Cache/"]),
                       all.subtracting(["Cache/k.bin", "CLIPS/Cache/k2.bin"]))
        XCTAssertEqual(copied("A001", exclude: ["*_proxy.MOV"]), all.subtracting(["CLIPS/x_proxy.MOV"]))
        XCTAssertEqual(copied("A001", exclude: ["*.tmp", ".DS_Store"]), all.subtracting(["take.tmp"]))
        XCTAssertEqual(copied("A001", copyOnly: ["CLIPS/*.ari"]), ["CLIPS/x.ari"])
        XCTAssertEqual(copied("A001", copyOnly: ["*.ari"]), ["CLIPS/x.ari"])
        XCTAssertEqual(copied("A001", include: ["A*"]), ["A001C001_240101_0010.MOV"])
        XCTAssertEqual(copied("A001", include: ["A001C001_240101_0010.MOV"]), ["A001C001_240101_0010.MOV"])
        // The same rule for the two lists that choose what is copied.
        XCTAssertEqual(copied("A001", copyOnly: ["*/PROXIES/"]), ["CLIPS/PROXIES/p.mov", "PROXIES/deep/q.mov"])
        XCTAssertEqual(copied("A001", exclude: ["Cache/"]),
                       all.subtracting(["Cache/k.bin", "CLIPS/Cache/k2.bin"]))
    }

    /// Patterns that already worked keep their effect, and one that names no folder skips nothing.
    func test_MOV05_otherPatterns_keepTheirEffect() throws {
        let all: Set<String> = ["PROXIES/a.mov", "CLIPS/PROXIES/b.mov", "CLIPS/c.mov"]
        for f in all { try write("A001/\(f)", bytes: 10) }
        XCTAssertEqual(copied("A001", exclude: ["*/PROXIES/*"]), all.subtracting(["CLIPS/PROXIES/b.mov"]))
        XCTAssertEqual(copied("A001", exclude: ["PROXIES/*"]), all.subtracting(["PROXIES/a.mov"]))
        for harmless in ["PROXIES", "*/PROXIES", "/", "*/", "**/", "A001/", "A*/CLIPS/"] {
            XCTAssertEqual(copied("A001", exclude: [harmless]), all, harmless)
        }
    }

    /// A card sealed when `*/PROXIES/` skipped nothing holds those files in its seal.
    func test_MOV05_sealWrittenBeforeFolderPatternsWorked_staysValid() async throws {
        try write("A001/CLIPS/c.mov"); try write("A001/PROXIES/p.mov")
        let card = tmp.appendingPathComponent("A001")
        var p = OrganizationPreset()
        let everything = FileEnumerator.walk(sources: [card.path], preset: p).entries.map {
            CardSeal.Entry(relPath: $0.relativePath, size: $0.logicalSize, modified: $0.modified)
        }
        p.excludePatterns = ["*/PROXIES/"]
        try await CardSealService.seal(source: card, entries: everything, preset: p,
                                       destinationsVerified: ["d"], mhlRef: nil)
        let valid = await CardSealService.evaluate(source: card)
        XCTAssertEqual(valid, .sealed)
        try fm.removeItem(at: card.appendingPathComponent("PROXIES/p.mov"))
        let gone = await CardSealService.evaluate(source: card)
        XCTAssertEqual(gone, .broken(added: [], missing: ["PROXIES/p.mov"], modified: []))
    }

    // MARK: ENG-11

    /// A run that ends as stopped: thrown as a cancellation, or cancelled everywhere.
    private func assertStopped(_ cfg: FanOutCopier.Configuration, _ message: String,
                               file: StaticString = #filePath, line: UInt = #line) async {
        do {
            let r = try await FanOutCopier(config: cfg).run()
            XCTAssertTrue(r.allSatisfy { !$0.success && $0.failureReason == .userCancel },
                          "\(message): \(r.map { ($0.success, $0.failureReason) })", file: file, line: line)
        } catch {
            XCTAssertTrue(error is CancellationError, "\(message): \(error)", file: file, line: line)
        }
    }

    func test_ENG11_stopDuringReverifyOfTheCard_endsAtOnce_neverASuccess() async throws {
        try write("c/A001/a.mov", bytes: 20 << 20); try write("c/A001/b.mov"); _ = try dir("d")
        _ = try await FanOutCopier(config: config(["c/A001"], ["d"])).run()
        let listed = try chainedNames("d/A001")
        let stopped = Flag(), readAfter = Flag(), asked = Flag()
        var cfg = config(["c/A001"], ["d"])
        cfg.reVerifyExistingOnResume = true
        cfg.shouldCancel = { stopped.isSet }
        cfg.duplicateResolver = { _ in asked.set(); return [:] }
        cfg._testSourceReadAttempt = { _, _, _ in if stopped.isSet { readAfter.set() }; stopped.set() }
        await assertStopped(cfg, "re-verify")
        XCTAssertTrue(stopped.isSet)
        XCTAssertFalse(readAfter.isSet, "nothing is read after the Stop")
        XCTAssertFalse(asked.isSet, "no question after the Stop")
        XCTAssertEqual(try chainedNames("d/A001"), listed)
        XCTAssertEqual(unchained("d/A001"), [])
    }

    /// Files written with Verification Off are read back at the drive on the next run.
    func test_ENG11_stopDuringARereadOfTheDrive_isNotASuccess() async throws {
        try write("c/A001/a.mov"); try write("c/A001/b.mov"); _ = try dir("d")
        _ = try await FanOutCopier(config: config(["c/A001"], ["d"], mode: .off)).run()
        for abandon in [false, true] {
            var cfg = config(["c/A001"], ["d"])
            if abandon { cfg.shouldAbandonVerify = { true } } else { cfg.shouldCancel = { true } }
            await assertStopped(cfg, "drive re-read, Stop Now \(abandon)")
        }
        let after = try await FanOutCopier(config: config(["c/A001"], ["d"])).run()
        XCTAssertEqual(after.first?.success, true)
        XCTAssertEqual(after.first?.filesTransferred, 0)
        XCTAssertEqual(after.first?.verifiedSourcePaths.count, 2)
    }

    /// Stop while a file already there is compared with the clip: a Stop, not a conflict.
    func test_ENG11_stopWhileComparingAnExistingFile_isAStop() async throws {
        let clip = try write("c/A001/a.mov"); let folder = try dir("d/A001")
        try clip.write(to: folder.appendingPathComponent("a.mov"))
        let readDone = Flag()
        var cfg = config(["c/A001"], ["d"])
        cfg.duplicatePolicy = .skip
        cfg._testSourceReadAttempt = { _, _, _ in readDone.set() }
        // True from the moment the temp file is gone: the comparison is then running.
        cfg.shouldCancel = {
            guard readDone.isSet else { return false }
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            return !names.contains { $0.hasPrefix(".") && $0 != ".filmcan" }
        }
        await assertStopped(cfg, "compare")
        XCTAssertEqual(read("d/A001/a.mov"), clip)
        XCTAssertEqual(chain("d/A001").count, 0)
    }

    // MARK: ENG-15

    private func mark(_ rel: String) throws {
        XCTAssertTrue(SpotlightIndexing.writeMarker(atVolumeRoot: tmp.appendingPathComponent(rel).path))
    }

    func test_ENG15_indexingMarker_isNotCopiedCountedOrListed() async throws {
        for i in 1...6 { try write("c/A001/CLIPS/c\(i).mov") }
        try mark("c/A001"); _ = try dir("d")
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            _ = try dir("d-\(style)")
            var cfg = config(["c/A001"], ["d-\(style)"])
            cfg.hashListStyle = style
            let copier = FanOutCopier(config: cfg)
            let r = try await copier.run()
            XCTAssertEqual(r.first?.success, true)
            XCTAssertEqual(r.first?.filesTransferred, 6)
            let plan = await copier.runPlan
            XCTAssertEqual(plan.files.count, 6)
            XCTAssertNil(read("d-\(style)/A001/.metadata_never_index"))
            let list = URL(fileURLWithPath: try XCTUnwrap(r.first?.mhlPaths.first))
            XCTAssertEqual(HashListVerifier.readEntries(url: list)?.count, 6)
        }
        // Not ours: a file of that name with something in it, or deeper, is copied.
        try write("c/B001/.metadata_never_index", bytes: 5); try write("c/B001/x/y.mov")
        try mark("c/B001/x")
        XCTAssertEqual(copied("c/B001"), [".metadata_never_index", "x/y.mov", "x/.metadata_never_index"])
    }

    /// A roll that lists the marker (written before) keeps resuming, and its list stays right.
    func test_ENG15_olderRollThatListsTheMarker_resumes() async throws {
        try write("c/A001/a.mov"); _ = try dir("d")
        let cfg = config(["c/A001"], ["d"])
        _ = try await FanOutCopier(config: cfg).run()
        // What an earlier version left: the marker on the card, at the drive and in the list.
        try mark("c/A001"); try mark("d/A001")
        let w = try ASCMHLWriter(ascmhlDir: ascDir("d/A001"), rollName: "A001")
        await w.seed(FanOutCopier.loadManifestEntries(destPath: tmp.appendingPathComponent("d").path, rootName: "A001",
                                                      rollFolder: tmp.appendingPathComponent("d/A001").path))
        let empty = try XCTUnwrap(Hashing.hash(
            for: tmp.appendingPathComponent("d/A001/.metadata_never_index"), algorithm: .xxh128))
        try await w.append(relPath: ".metadata_never_index", size: 0, hash: empty, mtime: nil)
        try await w.seal()

        let same = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(same.first?.success, true)
        XCTAssertEqual(same.first?.filesTransferred, 0)
        XCTAssertEqual(chain("d/A001").map(\.seq), [1, 2])
        try write("c/A001/b.mov")
        let more = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(more.first?.success, true)
        XCTAssertEqual(more.first?.filesTransferred, 1)
        XCTAssertEqual(try chainedNames("d/A001"), ["a.mov", "b.mov", ".metadata_never_index"])
        let list = ascDir("d/A001").appendingPathComponent(try XCTUnwrap(chain("d/A001").last?.path))
        let report = try XCTUnwrap(HashListVerifier.verify(hashListPath: list.path))
        XCTAssertEqual([report.total, report.missing, report.mismatched], [3, 0, 0])

        // That roll backed up in turn: its history lists the marker, so it goes with it.
        _ = try dir("e")
        let onward = try await FanOutCopier(config: config(["d/A001"], ["e"])).run()
        XCTAssertEqual(onward.first?.success, true)
        XCTAssertEqual(onward.first?.historyNotes, [])
        XCTAssertEqual(chain("e/A001").map(\.seq), [1, 2, 3, 4])
        XCTAssertNotNil(read("e/A001/.metadata_never_index"))
    }

    func test_ENG15_seals_withOrWithoutTheMarker_stayValid() async throws {
        try write("A001/a.mov")
        let card = tmp.appendingPathComponent("A001")
        func entries() -> [CardSeal.Entry] {
            FileEnumerator.walk(sources: [card.path], preset: nil).entries.map {
                CardSeal.Entry(relPath: $0.relativePath, size: $0.logicalSize, modified: $0.modified)
            }
        }
        let clips = entries()
        try mark("A001")
        let marker = CardSeal.Entry(relPath: ".metadata_never_index", size: 0, modified: 1_700_000_000)
        for sealed in [clips, clips + [marker]] {
            try await CardSealService.seal(source: card, entries: sealed, preset: nil,
                                           destinationsVerified: ["d"], mhlRef: nil)
            let state = await CardSealService.evaluate(source: card)
            XCTAssertEqual(state, .sealed, "\(sealed.count) entries")
        }
        try write("A001/new.mov")
        let state = await CardSealService.evaluate(source: card)
        XCTAssertEqual(state, .broken(added: ["new.mov"], missing: [], modified: []))
    }
}
