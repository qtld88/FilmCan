import XCTest
@testable import FilmCan

/// Audit 2026-12-22, engine findings that waited for the owner's decision (2026-12-23).
/// Test names start with the finding's ID. Real files in temp folders, no mocks.
final class AuditEngineDecisionsTests: XCTestCase {

    private var tmp: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        // realpath: the enumerator reports /private/var paths, not the /var symlink.
        let raw = fm.temporaryDirectory.appendingPathComponent("audit-decisions-\(UUID().uuidString)")
        try fm.createDirectory(at: raw, withIntermediateDirectories: true)
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        tmp = realpath(raw.path, &buffer) != nil ? URL(fileURLWithPath: String(cString: buffer)) : raw
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: tmp) }

    // MARK: Helpers

    /// Things seen from another thread.
    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String] = []
        func add(_ s: String) { lock.withLock { items.append(s) } }
        var all: [String] { lock.withLock { items } }
        func count(_ part: String) -> Int { all.filter { $0.contains(part) }.count }
        func clear() { lock.withLock { items = [] } }
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func randomData(_ n: Int) -> Data { Data((0..<n).map { _ in UInt8.random(in: 0...255) }) }

    private func dir(_ rel: String) throws { try fm.createDirectory(at: url(rel), withIntermediateDirectories: true) }

    @discardableResult
    private func write(_ rel: String, _ data: Data? = nil, bytes: Int = 8192, date: Date? = nil) throws -> Data {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = data ?? randomData(bytes)
        try data.write(to: url(rel))
        if let date { try setDate(rel, date) }
        return data
    }

    private func setDate(_ rel: String, _ date: Date) throws {
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: url(rel).path)
    }

    private func date(_ rel: String) throws -> Date {
        try XCTUnwrap(fm.attributesOfItem(atPath: url(rel).path)[.modificationDate] as? Date)
    }

    private func read(_ rel: String) -> Data? { try? Data(contentsOf: url(rel)) }

    private func config(_ sources: [String], _ dests: [String], mode: VerifyMode = .fast) -> FanOutCopier.Configuration {
        FanOutCopier.Configuration(
            sources: sources.map { url($0).path },
            destinations: dests.map {
                DestWriter.Config(destPath: url($0).path, displayName: $0, verifyMode: mode,
                                  requiresFullFsync: false, chunkSize: 32768)
            },
            verifyMode: mode, mhlBasePath: nil, dryRun: false, progressHandler: nil)
    }

    private struct Outcome {
        let results: [DestResult]
        let plan: RunPlan
        var first: DestResult { results[0] }
        /// Would the run seal the card?
        var seals: Bool {
            CardSealService.shouldSeal(plannedDestinations: results.map(\.destinationPath), results: results.map {
                var r = TransferResult(configurationName: "m", destination: $0.destinationPath, startTime: Date())
                r.success = $0.success
                r.destinationResults = [$0]
                return r
            }, plan: plan)
        }
    }

    private func run(_ cfg: FanOutCopier.Configuration) async throws -> Outcome {
        let copier = FanOutCopier(config: cfg)
        let results = try await copier.run()
        return Outcome(results: results, plan: await copier.runPlan)
    }

    private func listed(_ dest: String, _ roll: String) -> Set<String> {
        Set(FanOutCopier.loadManifestEntries(destPath: url(dest).path, rootName: roll,
                                             rollFolder: url("\(dest)/\(roll)").path).map(\.relPath))
    }

    // MARK: ENG-03 — the card goes away before Paranoid reads it a second time

    func test_ENG03_cardGoneBeforeTheSecondRead_keepsTheCopies_notVerified() async throws {
        let clip = try write("cards/A001/clip.bin"), other = try write("cards/A001/other.bin")
        try dir("d1"); try dir("d2")
        var cfg = config(["cards/A001"], ["d1", "d2"], mode: .paranoid)
        cfg._testNilSourceRereadFileNames = ["clip.bin"]
        let o = try await run(cfg)

        for (i, d) in ["d1", "d2"].enumerated() {
            let r = o.results[i]
            XCTAssertEqual(read("\(d)/A001/clip.bin"), clip, "a complete copy is never deleted")
            XCTAssertEqual(read("\(d)/A001/other.bin"), other)
            XCTAssertFalse(r.success)
            XCTAssertEqual(r.failureReason, .sourceUnavailable, "nothing was found different")
            XCTAssertEqual(r.keptUnverifiedFiles, ["clip.bin"])
            XCTAssertEqual(listed(d, "A001"), ["other.bin"])
            XCTAssertTrue(UnverifiedLedger.load(rollFolder: url("\(d)/A001").path).contains("clip.bin"))
            XCTAssertFalse(r.verifiedSourcePaths.contains { $0.hasSuffix("clip.bin") })
            let shown = await TransferViewModel.destinationWarning(r)
            let warning = try XCTUnwrap(shown)
            XCTAssertTrue(warning.contains("clip.bin") && warning.contains("not verified"), warning)
        }
        XCTAssertFalse(o.seals)

        // The card is back: the file is compared before it counts.
        var again = config(["cards/A001"], ["d1", "d2"], mode: .paranoid)
        again.duplicatePolicy = .skip
        let next = try await run(again)
        XCTAssertTrue(next.results.allSatisfy(\.success))
        XCTAssertEqual(listed("d1", "A001"), ["clip.bin", "other.bin"])
        XCTAssertTrue(next.seals)
        XCTAssertFalse(UnverifiedLedger.load(rollFolder: url("d1/A001").path).contains("clip.bin"))
    }

    /// The message says "connect the card and run again to check": that run checks, it does
    /// not ask what to do with files FilmCan wrote itself.
    func test_ENG03_nextRun_checksTheKeptCopies_withoutAQuestion() async throws {
        let clip = try write("cards/A001/clip.bin")
        try write("cards/A001/other.bin")
        for policy in [OrganizationPreset.DuplicatePolicy.ask, .increment, .skip] {
            try dir("d1")
            var cfg = config(["cards/A001"], ["d1"], mode: .paranoid)
            cfg._testNilSourceRereadFileNames = ["clip.bin"]
            _ = try await run(cfg)

            let asked = Log()
            var again = config(["cards/A001"], ["d1"], mode: .paranoid)
            again.duplicatePolicy = policy
            again.duplicateResolver = { conflicts in conflicts.forEach { asked.add($0.resolvedPath) }; return [:] }
            let next = try await run(again)
            XCTAssertEqual(asked.all, [], "\(policy)")
            XCTAssertTrue(next.first.success, "\(policy)")
            XCTAssertTrue(next.seals, "\(policy)")
            XCTAssertEqual(listed("d1", "A001"), ["clip.bin", "other.bin"])
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: url("d1/A001").path).filter { $0.hasSuffix(".bin") }.count, 2)
            try fm.removeItem(at: url("d1"))
        }
        XCTAssertEqual(read("cards/A001/clip.bin"), clip)
    }

    /// The kept copy is not what the card holds: the question comes back, nothing is replaced.
    func test_ENG03_nextRun_keptCopyDiffers_asks() async throws {
        try write("cards/A001/clip.bin"); try dir("d1")
        var cfg = config(["cards/A001"], ["d1"], mode: .paranoid)
        cfg._testNilSourceRereadFileNames = ["clip.bin"]
        _ = try await run(cfg)
        let other = try write("d1/A001/clip.bin")
        let asked = Log()
        var again = config(["cards/A001"], ["d1"], mode: .paranoid)
        again.duplicatePolicy = .ask
        again.duplicateResolver = { conflicts in conflicts.forEach { asked.add($0.resolvedPath) }; return [:] }
        let next = try await run(again)
        XCTAssertEqual(asked.all, [url("d1/A001/clip.bin").path])
        XCTAssertEqual(read("d1/A001/clip.bin"), other)
        XCTAssertFalse(next.first.success)
        XCTAssertFalse(next.seals)
    }

    /// Part of the card was checked: the first list names only that part.
    func test_ENG03_firstCopy_newList_doesNotNameTheUnverifiedFile() async throws {
        try write("cards/A001/a.bin"); try write("cards/A001/b.bin")
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            try dir("d1")
            var cfg = config(["cards/A001"], ["d1"], mode: .paranoid)
            cfg.hashListStyle = style
            cfg._testNilSourceRereadFileNames = ["b.bin"]
            let failed = try await run(cfg)
            XCTAssertFalse(failed.first.success)
            XCTAssertNotNil(read("d1/A001/b.bin"))
            let list = try String(contentsOfFile: XCTUnwrap(failed.first.mhlPath), encoding: .utf8)
            XCTAssertTrue(list.contains("a.bin"))
            XCTAssertFalse(list.contains("b.bin"), "\(style)")
            try fm.removeItem(at: url("d1"))
        }
    }

    /// The re-copy could not be checked: the earlier verified copy is back under its name, so
    /// the list still names it, and the next run hashes it again.
    func test_ENG03_forceRecopy_newList_namesTheEarlierCopyPutBack() async throws {
        try write("cards/A001/a.bin"); try write("cards/A001/b.bin")
        try dir("d1")
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            var first = config(["cards/A001"], ["d1"], mode: .paranoid)
            first.hashListStyle = style
            first.forceRecopy = true
            _ = try await run(first)
            var force = first
            force._testNilSourceRereadFileNames = ["b.bin"]
            let failed = try await run(force)
            XCTAssertFalse(failed.first.success)
            XCTAssertNotNil(read("d1/A001/b.bin"))
            let list = try String(contentsOfFile: XCTUnwrap(failed.first.mhlPath), encoding: .utf8)
            XCTAssertTrue(list.contains("a.bin"))
            XCTAssertTrue(list.contains("b.bin"), "\(style)")
            XCTAssertEqual(read("d1/A001/b.bin"), read("cards/A001/b.bin"))
            XCTAssertTrue(UnverifiedLedger.load(rollFolder: url("d1/A001").path).contains("b.bin"))
            try fm.removeItem(at: url("d1")); try dir("d1")
        }
    }

    /// A run stopped by a corrupt file still remembers the unverified one.
    func test_ENG03_runThatThrows_remembersTheUnverifiedFile() async throws {
        try write("cards/A001/a.bin")
        try write("cards/B001/b.bin")
        try dir("d1")
        _ = try await run(config(["cards/A001", "cards/B001"], ["d1"], mode: .paranoid))
        var force = config(["cards/A001", "cards/B001"], ["d1"], mode: .paranoid)
        force.forceRecopy = true
        force._testNilSourceRereadFileNames = ["a.bin"]
        force._testCorruptSourceRereadFileNames = ["b.bin"]
        do { _ = try await run(force); XCTFail("corruption stops the run") } catch FanOutCopier.Error.sourceCorruption {}
        XCTAssertNotNil(read("d1/A001/a.bin"))
        XCTAssertTrue(UnverifiedLedger.load(rollFolder: url("d1/A001").path).contains("a.bin"))
    }

    // MARK: VER-09 — a file FilmCan did not write

    func test_VER09_adoptedFile_isNeverMovedNorDeleted_whenItsRereadFails() async throws {
        for mode in [VerifyMode.fast, .paranoid] {
            let clip = try write("cards/A001/clip.bin")
            try write("d1/A001/clip.bin", clip)
            var cfg = config(["cards/A001"], ["d1"], mode: mode)
            cfg.duplicatePolicy = .skip
            cfg._testForceDestReadHashNil = true
            let o = try await run(cfg)
            XCTAssertFalse(o.first.success)
            XCTAssertEqual(read("d1/A001/clip.bin"), clip, "\(mode): the user's own file stays where it was")
            XCTAssertFalse(fm.fileExists(atPath: url("d1/A001/clip.bin").path + FanOutCopier.quarantineSuffix))
            XCTAssertEqual(listed("d1", "A001"), [])
            try fm.removeItem(at: url("d1"))
        }
    }

    // MARK: VER-01 — same name, same size, other date

    /// Files whose bytes were read on the card or on the drive, through the engine's read seam.
    private func countingReads(_ cfg: inout FanOutCopier.Configuration, _ log: Log) {
        cfg._testSourceReadAttempt = { path, _, _ in log.add(path) }
    }

    func test_VER01_sameSizeOtherContent_isAConflict_neverSealed() async throws {
        let day = Date(timeIntervalSince1970: 1_760_000_000)
        for loose in [false, true] {
            let old = try write("cards/A001/clip.wav", date: day)
            try write("cards/A001/other.wav", date: day)
            try dir("d1")
            let sources = loose ? ["cards/A001/clip.wav", "cards/A001/other.wav"] : ["cards/A001"]
            let copy = loose ? "d1/clip.wav" : "d1/A001/clip.wav"
            let before = try await run(config(sources, ["d1"]))
            XCTAssertTrue(before.first.success)

            let new = try write("cards/A001/clip.wav", date: day.addingTimeInterval(90))
            var skip = config(sources, ["d1"])
            skip.duplicatePolicy = .skip
            let o = try await run(skip)
            XCTAssertFalse(o.first.success, "loose=\(loose)")
            XCTAssertFalse(o.first.verifiedSourcePaths.contains { $0.hasSuffix("clip.wav") })
            XCTAssertFalse(o.seals)
            XCTAssertEqual(read(copy), old, "the backed-up file is never overwritten silently")

            var over = config(sources, ["d1"])
            over.duplicatePolicy = .overwrite
            let done = try await run(over)
            XCTAssertTrue(done.first.success)
            XCTAssertEqual(done.first.filesTransferred, 1)
            XCTAssertEqual(read(copy), new)
            XCTAssertTrue(done.seals)
            try fm.removeItem(at: url("d1")); try fm.removeItem(at: url("cards"))
        }
    }

    func test_VER01_sameContentOtherDate_isReadOnTheCard_thenSkipped() async throws {
        let day = Date(timeIntervalSince1970: 1_760_000_000)
        for n in ["a", "b", "c"] { try write("cards/A001/\(n).wav", date: day) }
        try dir("d1")
        _ = try await run(config(["cards/A001"], ["d1"]))

        // Untouched card: nothing is read again.
        let reads = Log()
        var same = config(["cards/A001"], ["d1"])
        countingReads(&same, reads)
        let idle = try await run(same)
        XCTAssertEqual(idle.first.filesSkipped, 3)
        XCTAssertEqual(reads.all, [])

        try setDate("cards/A001/b.wav", day.addingTimeInterval(420))
        let o = try await run(same)
        XCTAssertEqual(o.first.filesTransferred, 0)
        XCTAssertEqual(o.first.filesSkipped, 3)
        XCTAssertTrue(o.seals)
        XCTAssertGreaterThan(reads.count("b.wav"), 0)
        XCTAssertEqual(reads.count("a.wav") + reads.count("c.wav"), 0, "only the file with another date costs time")
    }

    /// The card fails exactly while the file is compared: what changed is unknown, so the
    /// backed-up file is not replaced without asking.
    func test_VER01_otherDate_andTheCardCannotBeRead_isAConflict() async throws {
        let day = Date(timeIntervalSince1970: 1_760_000_000)
        let old = try write("cards/A001/clip.wav", date: day)
        try dir("d1")
        _ = try await run(config(["cards/A001"], ["d1"]))
        let new = try write("cards/A001/clip.wav", date: day.addingTimeInterval(90))
        let asked = Log()
        var cfg = config(["cards/A001"], ["d1"])
        cfg.duplicatePolicy = .ask
        cfg.duplicateResolver = { conflicts in
            conflicts.forEach { asked.add($0.resolvedPath) }
            return [:]
        }
        cfg._testSourceReadAttempt = { _, _, _ in if asked.all.isEmpty { throw POSIXError(.EIO) } }
        let o = try await run(cfg)
        XCTAssertEqual(asked.all.count, 1, "the question is asked")
        XCTAssertFalse(o.first.success)
        XCTAssertFalse(o.seals)
        XCTAssertEqual(read("d1/A001/clip.wav"), old)
        XCTAssertNotEqual(old, new)
    }

    /// FAT/exFAT after a time-zone or clock change: every date moves by the same hours.
    func test_VER01_wholeCardShiftedByWholeHours_isNotReadAgain_exceptTheOddFile() async throws {
        let day = Date(timeIntervalSince1970: 1_760_000_000)
        for n in ["a", "b", "c"] { try write("cards/A001/\(n).wav", date: day) }
        try dir("d1")
        _ = try await run(config(["cards/A001"], ["d1"]))
        let reads = Log()
        var cfg = config(["cards/A001"], ["d1"])
        countingReads(&cfg, reads)

        for n in ["a", "b", "c"] { try setDate("cards/A001/\(n).wav", day.addingTimeInterval(-7200)) }
        let shifted = try await run(cfg)
        XCTAssertEqual(shifted.first.filesSkipped, 3)
        XCTAssertTrue(shifted.seals)
        XCTAssertEqual(reads.all, [])

        try setDate("cards/A001/a.wav", day.addingTimeInterval(3600))
        let odd = try await run(cfg)
        XCTAssertEqual(odd.first.filesSkipped, 3)
        XCTAssertGreaterThan(reads.count("a.wav"), 0, "another shift than the rest of the card")
        XCTAssertEqual(reads.count("b.wav"), 0)

        for n in ["a", "b", "c"] { try setDate("cards/A001/\(n).wav", day.addingTimeInterval(15 * 3600)) }
        reads.clear()
        _ = try await run(cfg)
        XCTAssertGreaterThan(reads.count("b.wav"), 0, "no time zone is 15 hours away")
    }

    // MARK: MHL-03 — the general "never verified" mark

    func test_MHL03_generalMark_survivesAnotherCard_simpleLists() async throws {
        for (sub, damagedList) in [("d1", false), ("d2", true)] {
            let a = try write("cards/A001/A1.MOV")
            try write("cards/B001/B1.MOV"); try write("cards/C001/C1.MOV")
            try dir(sub)
            func cfg(_ cards: [String], _ mode: VerifyMode) -> FanOutCopier.Configuration {
                var c = config(cards.map { "cards/\($0)" }, [sub], mode: mode)
                c.copyFolderContents = true
                c.hashListStyle = .simpleHidden
                return c
            }
            _ = try await run(cfg(["A001"], .off))
            // What a crash of that run leaves: the general mark.
            let dest = url(sub).path
            try UnverifiedLedger.save(UnverifiedLedger(allUnverified: true, names: []), rollFolder: dest)
            let listA = SimpleMHLWriter.listURL(destRoot: dest, rollFolder: dest, rollName: "A001")
            let goodList = try Data(contentsOf: listA)
            if damagedList {
                try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: listA.path)
            }

            _ = try await run(cfg(["B001", "C001"], .fast))
            if damagedList {
                try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: listA.path)
                XCTAssertEqual(try Data(contentsOf: listA), goodList)
            }
            let ledger = UnverifiedLedger.load(rollFolder: dest)
            XCTAssertTrue(ledger.contains("A1.MOV"), "\(sub): \(ledger)")
            XCTAssertEqual(ledger.allUnverified, damagedList)
            if !damagedList { XCTAssertEqual(ledger.names, ["A1.MOV"]) }

            // The copy nobody ever compared is damaged: it is copied again, not proven.
            try write("\(sub)/A1.MOV")
            let again = try await run(cfg(["A001"], .paranoid))
            XCTAssertEqual(again.first.filesTransferred, 1)
            XCTAssertEqual(read("\(sub)/A1.MOV"), a)
            try fm.removeItem(at: url("cards"))
        }
    }

    // MARK: VER-11 — a link inside a source

    func test_VER11_linkInsideASource_isAskedAbout_andPreventsTheSeal() async throws {
        try write("elsewhere/x.mov")
        try write("cards/shoot/a.mov")
        try fm.createSymbolicLink(at: url("cards/shoot/RUSHES_J2"), withDestinationURL: url("elsewhere"))
        try dir("d1")

        do { _ = try await run(config(["cards/shoot"], ["d1"])); XCTFail("nobody agreed") } catch {
            XCTAssertTrue("\(error)".contains("RUSHES_J2"), "\(error)")
        }

        let asked = Log()
        var cfg = config(["cards/shoot"], ["d1"])
        cfg.unreadableHandler = { paths in paths.forEach { asked.add($0) }; return false }
        do { _ = try await run(cfg); XCTFail("the user said no") } catch is CancellationError {}
        XCTAssertNil(read("d1/shoot/a.mov"))
        XCTAssertEqual(asked.all.count, 1)
        XCTAssertTrue(LeftOutItem.question(asked.all).contains("link"))
        XCTAssertFalse(LeftOutItem.question(asked.all).contains("read"), "a link is not unreadable")

        cfg.unreadableHandler = { _ in true }
        let o = try await run(cfg)
        XCTAssertTrue(o.first.success)
        XCTAssertEqual(o.first.filesTransferred, 1)
        XCTAssertFalse(o.seals)
        XCTAssertFalse(MediaCatalogStore.isProven(o.first, sourcePath: url("cards/shoot").path, plan: o.plan))
    }

    /// Nobody is asked during a repair: the link was accepted when the run started.
    func test_VER11_repairFromTheCard_isNotStoppedByALink() async throws {
        let a = try write("cards/shoot/a.mov")
        try dir("elsewhere"); try dir("d1")
        try fm.createSymbolicLink(at: url("cards/shoot/L"), withDestinationURL: url("elsewhere"))
        var cfg = config(["cards/shoot"], ["d1"])
        cfg.unreadableHandler = { _ in true }
        cfg._testDestWriteFailsFileNames = ["a.mov"]
        let failed = try await run(cfg)
        XCTAssertFalse(failed.first.success)
        let outcome = await RepairCoordinator.repairFromSource(
            failed: failed.first, sources: [url("cards/shoot").path], organizationPreset: nil,
            copyFolderContents: false, duplicatePolicy: .ask, sourceMediaKinds: [:], hashListStyle: .ascMHL)
        XCTAssertTrue(outcome.allOK)
        XCTAssertEqual(read("d1/shoot/a.mov"), a)
    }

    func test_VER11_wording() {
        let link = LeftOutItem.link("/c/A001/L"), file = "/c/A001/LOCKED"
        XCTAssertEqual(LeftOutItem.note([file]), "1 item could not be read and was not copied.")
        XCTAssertEqual(LeftOutItem.note([link, LeftOutItem.link("/c/M")]), "2 links were not copied.")
        XCTAssertEqual(LeftOutItem.note([file, link]), "1 item could not be read and 1 link: not copied.")
        XCTAssertEqual(LeftOutItem.count([file, file]), "2 unreadable items")
        XCTAssertEqual(LeftOutItem.count([link]), "1 link")
        XCTAssertEqual(LeftOutItem.count([file, link]), "1 unreadable item and 1 link")
    }

    func test_VER11_excludedLinks_andALinkAsSource() async throws {
        try write("real/a.mov")
        try dir("cards"); try dir("d1")
        for name in [".Trashes", ".DS_Store", "ascmhl"] {
            try fm.createSymbolicLink(at: url("real/\(name)"), withDestinationURL: url("cards"))
        }
        try fm.createSymbolicLink(at: url("cards/A001"), withDestinationURL: url("real"))
        let found = await FileEnumerator.enumerateFiles(sources: [url("cards/A001").path], preset: nil)
        XCTAssertEqual(found.unreadable, [], "system and junk links are nobody's media")
        XCTAssertEqual(found.entries.map(\.relativePath), ["a.mov"], "a source that is a link is followed")

        // A pattern that leaves a file or a folder out leaves its link out too.
        try fm.createSymbolicLink(at: url("real/PROXIES"), withDestinationURL: url("d1"))
        try fm.createSymbolicLink(at: url("real/b.txt"), withDestinationURL: url("real/a.mov"))
        var preset = OrganizationPreset()
        preset.excludePatterns = DefaultExcludes.patterns + ["*/PROXIES/", "*.txt"]
        let filtered = await FileEnumerator.enumerateFiles(sources: [url("cards/A001").path], preset: preset)
        XCTAssertEqual(filtered.unreadable, [])
        // An include pattern speaks of files: a folder behind a link may hold some.
        preset.excludePatterns = []
        preset.includePatterns = ["*.mov"]
        let included = await FileEnumerator.enumerateFiles(sources: [url("cards/A001").path], preset: preset)
        XCTAssertEqual(included.unreadable, [LeftOutItem.link(url("cards/A001/PROXIES").path)])
    }

    func test_VER11_badge_doesNotCallASealedFolderCompleteWithALinkInIt() async throws {
        try write("cards/shoot/a.mov")
        try dir("d1")
        let o = try await run(config(["cards/shoot"], ["d1"]))
        let source = url("cards/shoot")
        try await CardSealService.seal(source: source, entries: CardSealService.entries(of: o.plan, source: source.path),
                                       preset: nil, destinationsVerified: ["d1"], mhlRef: nil)
        let before = await CardSealService.evaluate(source: source)
        XCTAssertEqual(before, .sealed)
        try fm.createSymbolicLink(at: url("cards/shoot/RUSHES_J2"), withDestinationURL: url("d1"))
        let after = await CardSealService.evaluate(source: source)
        XCTAssertEqual(after, .broken(added: ["RUSHES_J2"], missing: [], modified: []))
    }

    // MARK: VER-14 — the seal badge after a time-zone or clock change

    func test_VER14_badge_acceptsOneWholeHourShiftForTheWholeCard() async throws {
        let day = Date(timeIntervalSince1970: 1_760_000_000)
        let names = ["a.mov", "b.mov", "CLIPS/c.mov"]
        func shift(_ s: TimeInterval, _ files: [String]) throws {
            for n in files { try setDate("cards/A001/\(n)", day.addingTimeInterval(s)) }
        }
        for n in names { try write("cards/A001/\(n)", date: day) }
        try dir("d1")
        let o = try await run(config(["cards/A001"], ["d1"]))
        let source = url("cards/A001")
        try await CardSealService.seal(source: source, entries: CardSealService.entries(of: o.plan, source: source.path),
                                       preset: nil, destinationsVerified: ["d1"], mhlRef: nil)
        func badge() async -> SealState { await CardSealService.evaluate(source: source) }
        func changed(_ files: [String]) -> SealState { .broken(added: [], missing: [], modified: files) }

        var state = await badge()
        XCTAssertEqual(state, .sealed)
        for hours in [1.0, -2, 14] {
            try shift(hours * 3600, names)
            state = await badge()
            XCTAssertEqual(state, .sealed, "\(hours) h")
        }
        try shift(15 * 3600, names)
        state = await badge()
        XCTAssertEqual(state, changed(["CLIPS/c.mov", "a.mov", "b.mov"]))
        try shift(3600 + 420, names)
        state = await badge()
        XCTAssertEqual(state, changed(["CLIPS/c.mov", "a.mov", "b.mov"]), "7 minutes are not a time zone")
        try shift(0, names); try shift(420, ["b.mov"])
        state = await badge()
        XCTAssertEqual(state, changed(["b.mov"]))
        try shift(3600, ["b.mov"])
        state = await badge()
        XCTAssertEqual(state, changed(["b.mov"]), "one file alone is not the card's clock")
        try shift(3600, names); try write("cards/A001/a.mov", bytes: 100, date: day.addingTimeInterval(3600))
        state = await badge()
        XCTAssertEqual(state, changed(["a.mov"]), "another size is a change whatever the date")
    }

    // MARK: VER-17 — "Check data" reads the drive, not the memory

    private func pagesInMemory(_ rel: String) throws -> Int {
        let fd = open(url(rel).path, O_RDONLY)
        defer { close(fd) }
        let size = Int(lseek(fd, 0, SEEK_END)), page = Int(getpagesize())
        let map = try XCTUnwrap(mmap(nil, size, PROT_READ, MAP_SHARED, fd, 0))
        defer { munmap(map, size) }
        var pages = [CChar](repeating: 0, count: (size + page - 1) / page)
        XCTAssertEqual(mincore(map, size, &pages), 0)
        return pages.filter { $0 & 1 != 0 }.count
    }

    /// `F_NOCACHE` alone still serves the pages another app left in memory (measured).
    func test_VER17_checkData_readsTheDrive_notThePagesInMemory() throws {
        for bytes in [10_000, (9 << 20) + 77] {
            let data = try write("f.bin", bytes: bytes)
            _ = read("f.bin")
            XCTAssertGreaterThan(try pagesInMemory("f.bin"), 0, "the test proves nothing without cached pages")
            let hash = try XCTUnwrap(Hashing.hash(for: url("f.bin"), algorithm: .xxh128))
            XCTAssertEqual(try pagesInMemory("f.bin"), 0, "\(bytes) bytes were read from memory")
            let hasher = try XCTUnwrap(XXH128StreamingHasher())
            hasher.update(data: data)
            XCTAssertEqual(hash, try XCTUnwrap(hasher.finalize()).hexString)
        }
        try write("empty.bin", Data())
        XCTAssertNotNil(Hashing.hash(for: url("empty.bin"), algorithm: .xxh128))
    }

    // MARK: DOC-01 — "Re-verify on resume" reads the card and the drives

    func test_DOC01_reverify_copiesADamagedCopyAgain_onlyWhereItIsDamaged() async throws {
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            let a = try write("cards/A001/a.mov"), b = try write("cards/A001/b.mov")
            try dir("d1"); try dir("d2")
            var cfg = config(["cards/A001"], ["d1", "d2"])
            cfg.hashListStyle = style
            _ = try await run(cfg)
            try write("d1/A001/a.mov")   // same size, other bytes

            cfg.reVerifyExistingOnResume = true
            let o = try await run(cfg)
            XCTAssertEqual(o.results.map(\.filesTransferred), [1, 0], "\(style)")
            XCTAssertTrue(o.results.allSatisfy(\.success))
            XCTAssertEqual(read("d1/A001/a.mov"), a)
            XCTAssertEqual(read("d1/A001/b.mov"), b)
            XCTAssertTrue(o.seals)
            let again = try await run(cfg)
            XCTAssertEqual(again.results.map(\.filesSkipped), [2, 2])
            for d in ["d1", "d2"] { try fm.removeItem(at: url(d)) }
        }
    }

    /// The duplicate policy speaks of files that are not this clip's backup: not of a damaged one.
    func test_DOC01_andENG03_theDuplicatePolicyDoesNotGetInTheWay() async throws {
        for policy in [OrganizationPreset.DuplicatePolicy.skip, .ask, .verify, .increment, .overwrite] {
            let a = try write("cards/A001/a.mov")
            try dir("d1")
            var cfg = config(["cards/A001"], ["d1"], mode: .paranoid)
            cfg.duplicatePolicy = policy
            _ = try await run(cfg)

            try write("d1/A001/a.mov")
            cfg.reVerifyExistingOnResume = true
            let o = try await run(cfg)
            XCTAssertTrue(o.first.success, "\(policy): \(String(describing: o.first.failureReason))")
            XCTAssertEqual(o.first.filesTransferred, 1, "\(policy)")
            XCTAssertEqual(read("d1/A001/a.mov"), a, "\(policy)")
            XCTAssertTrue(o.seals, "\(policy)")

            // Paranoid could not read the card again over that backup; the copy then goes bad.
            cfg.reVerifyExistingOnResume = false
            var force = cfg
            force.forceRecopy = true
            force._testNilSourceRereadFileNames = ["a.mov"]
            let kept = try await run(force)
            XCTAssertFalse(kept.first.success, "\(policy)")
            XCTAssertEqual(read("d1/A001/a.mov"), a, "\(policy): the copy is never deleted")
            XCTAssertTrue(UnverifiedLedger.load(rollFolder: url("d1/A001").path).contains("a.mov"), "\(policy)")
            try write("d1/A001/a.mov")
            let next = try await run(cfg)
            XCTAssertTrue(next.first.success, "\(policy): \(String(describing: next.first.failureReason))")
            XCTAssertEqual(read("d1/A001/a.mov"), a, "\(policy)")
            XCTAssertTrue(next.seals, "\(policy)")
            try fm.removeItem(at: url("d1"))
        }
    }

    func test_DOC01_reverify_aCopyThatCannotBeRead_isNeverSkipped() async throws {
        let a = try write("cards/A001/a.mov")
        try dir("d1")
        _ = try await run(config(["cards/A001"], ["d1"]))
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: url("d1/A001/a.mov").path)
        var cfg = config(["cards/A001"], ["d1"])
        cfg.reVerifyExistingOnResume = true
        let o = try await run(cfg)
        XCTAssertEqual(o.first.filesSkipped, 0)
        XCTAssertTrue(o.first.success)
        XCTAssertEqual(read("d1/A001/a.mov"), a)
    }

    func test_DOC01_stopWhileTheCopyIsReadAgain_isAStop() async throws {
        try write("cards/A001/a.mov", bytes: 4096)
        try write("cards/A001/z.mov", bytes: 40 << 20)
        try dir("d1")
        _ = try await run(config(["cards/A001"], ["d1"]))
        let damaged = try write("d1/A001/z.mov", bytes: 40 << 20)
        let started = Log()
        var cfg = config(["cards/A001"], ["d1"])
        cfg.reVerifyExistingOnResume = true
        cfg._testSourceReadAttempt = { path, _, _ in if path.hasSuffix("z.mov") { started.add("z") } }
        cfg.shouldCancel = { started.count("z") > 0 }
        do {
            let o = try await run(cfg)
            XCTAssertFalse(o.first.success)
            XCTAssertFalse(o.seals)
        } catch {}
        XCTAssertEqual(read("d1/A001/z.mov"), damaged)
    }

    // MARK: MHL-10 — how often the checksum list is saved

    /// A clock the test moves by hand.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var seconds: TimeInterval = 100
        var now: TimeInterval { lock.withLock { seconds } }
        func advance(_ s: TimeInterval) { lock.withLock { seconds += s } }
    }

    private func namesOnDisk(_ writer: any MHLWriting) -> Int {
        guard let text = try? String(contentsOfFile: writer.manifestPath, encoding: .utf8) else { return 0 }
        return text.components(separatedBy: ".ari").count - 1
    }

    func test_MHL10_listIsSavedByTime_notByNumberOfFiles() async throws {
        let clock = Clock()
        let writers: [any MHLWriting] = [
            try ASCMHLWriter(ascmhlDir: url("roll/ascmhl"), rollName: "roll", saveInterval: 2, now: { clock.now }),
            try SimpleMHLWriter(destRoot: url("d1").path, rollName: "roll", saveInterval: 2, now: { clock.now }),
        ]
        for writer in writers {
            var saves = 0, onDisk = 0
            // 1000 images, 100 a second: 10 s.
            for i in 0..<1000 {
                try await writer.append(relPath: "\(i).ari", size: 1, hash: String(repeating: "a", count: 32), mtime: 1)
                clock.advance(0.01)
                let now = namesOnDisk(writer)
                if now != onDisk { saves += 1; onDisk = now }
                XCTAssertGreaterThanOrEqual(onDisk, i - 201, "a crash now costs more than 2 s of files")
            }
            XCTAssertLessThanOrEqual(saves, 6)
            XCTAssertGreaterThanOrEqual(saves, 5)
            try await writer.seal()
            XCTAssertEqual(namesOnDisk(writer), 1000, "the final list is whole")
        }
    }

    /// "Force re-copy" keeps the number of entries: that number must not decide.
    func test_MHL10_replacedEntries_areSavedAtTheSamePace() async throws {
        let clock = Clock()
        let w = try ASCMHLWriter(ascmhlDir: url("roll/ascmhl"), rollName: "roll", saveInterval: 2, now: { clock.now })
        await w.seed((0..<7).map { MHLEntry(relPath: "\($0).ari", size: 1, hash: "old\($0)", mtime: 1) })
        func saved() -> String { (try? String(contentsOfFile: w.manifestPath, encoding: .utf8)) ?? "" }
        try await w.append(relPath: "0.ari", size: 1, hash: "new0", mtime: 1)
        XCTAssertTrue(saved().contains("new0"))
        try await w.append(relPath: "1.ari", size: 1, hash: "new1", mtime: 1)
        XCTAssertFalse(saved().contains("new1"))
        clock.advance(2)
        try await w.append(relPath: "2.ari", size: 1, hash: "new2", mtime: 1)
        XCTAssertTrue(saved().contains("new1") && saved().contains("new2"))
    }

    // MARK: EJC-10 — the final flush of each drive

    func test_EJC10_oneFlushPerVolume_afterTheLastWrite_beforeDone() async throws {
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        try write("cards/A001/CLIPS/a.mov"); try setDate("cards/A001/CLIPS", day)
        try dir("d1"); try dir("d2")
        let log = Log()
        let d1 = url("d1").path, roll = url("d1/A001")
        VolumeFlush._testFlush = { path in
            let fm = FileManager.default
            let chained = !ASCMHLChain.read(ascmhlDir: roll.appendingPathComponent("ascmhl")).isEmpty
            let dated = (try? fm.attributesOfItem(atPath: roll.appendingPathComponent("CLIPS").path)[.modificationDate] as? Date) == day
            log.add("flush \(path == d1) chain \(chained) dates \(dated)")
            return EIO
        }
        defer { VolumeFlush._testFlush = nil }
        var cfg = config(["cards/A001"], ["d1", "d2"])
        cfg.progressHandler = { p in log.add("\(p.status)") }
        let o = try await run(cfg)
        XCTAssertTrue(o.results.allSatisfy(\.success), "a refused flush never fails the backup")
        XCTAssertTrue(o.seals)
        XCTAssertEqual(log.count("flush"), 1, "d1 and d2 are on one volume")
        let at = try XCTUnwrap(log.all.firstIndex(of: "flush true chain true dates true"), "\(log.all)")
        XCTAssertEqual(log.all[(at + 1)...].filter { $0 == "complete" }.count, 2, "done is said after the flush")

        // Nothing to copy: still one, the ledgers and the chain may have been written.
        log.clear()
        _ = try await run(cfg)
        XCTAssertEqual(log.count("flush"), 1)

        // A run that throws leaves lists behind too.
        try write("cards/A001/b.mov")
        cfg.verifyMode = .paranoid
        cfg._testCorruptSourceRereadFileNames = ["b.mov"]
        log.clear()
        do { _ = try await run(cfg); XCTFail("corruption") } catch FanOutCopier.Error.sourceCorruption {}
        XCTAssertEqual(log.count("flush"), 1)
    }

    func test_EJC10_aDriveThatIsGoneOrStuck_isNotWaitedFor() async throws {
        try dir("d1")
        let release = DispatchSemaphore(value: 0)
        VolumeFlush._testFlush = { _ in release.wait(); return 0 }
        defer { VolumeFlush._testFlush = nil; release.signal() }
        let start = ProcessInfo.processInfo.systemUptime
        await VolumeFlush.flush(volumesOf: [url("d1").path, url("gone").path], timeout: 0.3)
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 5)
    }

    func test_EJC10_theRealFlush_works() async throws {
        try write("d1/a.bin")
        await VolumeFlush.flush(volumesOf: [url("d1").path])
        XCTAssertEqual(VolumeFlush.fullSync(url("d1").path), 0)
        XCTAssertEqual(VolumeFlush.fullSync(url("gone").path), ENOENT)
    }

    @MainActor
    private func movie(_ card: String, _ dest: String, contentsOnly: Bool = false) -> BackupConfiguration {
        var c = BackupConfiguration()
        c.sourcePaths = [url(card).path]
        c.destinationPaths = [url(dest).path]
        c.copyFolderContents = contentsOnly
        c.logEnabled = false
        c.reportEnabled = false
        return c
    }

    @MainActor
    private func waitForEnd(_ main: TransferViewModel, _ config: BackupConfiguration) async throws {
        for _ in 0..<1000 where main.isTransferActive(for: config.id) {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertFalse(main.isTransferActive(for: config.id))
    }

    @MainActor
    func test_EJC10_theCardIsFlushedOnceItsSealIsWritten() async throws {
        try write("cards/A001/a.mov"); try dir("d1")
        let log = Log(), card = url("cards/A001")
        VolumeFlush._testFlush = { path in
            log.add("\(path == card.path) \(FileManager.default.fileExists(atPath: CardSealService.markerURL(for: card).path))")
            return 0
        }
        defer { VolumeFlush._testFlush = nil }
        let main = TransferViewModel()
        main.activeConfigId = UUID()
        main.isTransferring = true
        let config = movie("cards/A001", "d1")
        await main.startTransfer(config: config)
        try await waitForEnd(main, config)
        XCTAssertEqual(log.all, ["false false", "true true"], "the destination, then the sealed card")
    }

    // MARK: MHL-11 — two runs into one roll folder

    /// Holds a run at its first source read until `open` is called.
    private final class Gate: @unchecked Sendable {
        private let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var passed = false
        func hold() {
            guard lock.withLock({ defer { passed = true }; return !passed }) else { return }
            entered.signal()
            release.wait()
        }
        func waitUntilHeld() async { await withCheckedContinuation { c in
            DispatchQueue.global().async { self.entered.wait(); c.resume() }
        } }
        func open() { release.signal() }
    }

    func test_MHL11_secondRunIntoTheSameFolder_isRefusedBeforeAnyWrite() async throws {
        try write("cards/A001/a.mov"); try write("cards/B001/b.mov"); try write("loose/l.mov")
        try dir("d1"); try dir("d2")
        try fm.createSymbolicLink(at: url("alias"), withDestinationURL: url("d1"))
        func contents(_ card: String, _ dests: [String]) -> FanOutCopier.Configuration {
            var c = config([card], dests)
            c.copyFolderContents = true
            return c
        }
        let gate = Gate()
        var first = contents("cards/A001", ["d1"])
        first._testSourceReadAttempt = { _, _, _ in gate.hold() }
        let running = Task { [first] in try await self.run(first) }
        await gate.waitUntilHeld()

        for (source, dests) in [("cards/B001", ["d1"]), ("cards/B001", ["d2", "d1"]), ("cards/B001", ["alias"]), ("loose/l.mov", ["d1"])] {
            do {
                _ = try await run(contents(source, dests))
                XCTFail("\(source) → \(dests) must be refused")
            } catch let error as FanOutCopier.Error {
                guard case .rollFolderBusy(let folder) = error else { XCTFail("\(error)"); continue }
                XCTAssertTrue(error.localizedDescription.contains(folder))
            }
        }
        XCTAssertNil(read("d1/b.mov")); XCTAssertNil(read("d1/l.mov"))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: url("d2").path), [], "refused before any write, everywhere")

        // Another folder of the same drive is nobody's business.
        let other = try await run(config(["cards/B001"], ["d1"]))
        XCTAssertTrue(other.first.success)

        gate.open()
        let done = try await running.value
        XCTAssertTrue(done.first.success)
        let after = try await run(contents("cards/B001", ["d1"]))
        XCTAssertTrue(after.first.success)
        XCTAssertEqual(ASCMHLChain.read(ascmhlDir: url("d1/ascmhl")).map(\.seq), [1, 2])
        XCTAssertEqual(listed("d1", "").union(Set(FanOutCopier.loadManifestEntries(
            destPath: url("d1").path, rootName: "B001", rollFolder: url("d1").path).map(\.relPath))), ["a.mov", "b.mov"])
    }

    func test_MHL11_theFolderIsFreeAgain_howeverTheRunEnds() async throws {
        try write("cards/A001/a.mov"); try dir("d1")
        var thrown = config(["cards/A001"], ["d1"], mode: .paranoid)
        thrown._testCorruptSourceRereadFileNames = ["a.mov"]
        do { _ = try await run(thrown); XCTFail("corruption") } catch FanOutCopier.Error.sourceCorruption {}
        var failed = config(["cards/A001"], ["d1"])
        failed._testDestWriteFailsFileNames = ["a.mov"]
        _ = try? await run(failed)
        var stopped = config(["cards/A001"], ["d1"])
        stopped.shouldCancel = { true }
        _ = try? await run(stopped)
        let o = try await run(config(["cards/A001"], ["d1"]))
        XCTAssertTrue(o.first.success)
        XCTAssertNil(RollFoldersInUse.shared.claim([url("d1/A001").path], for: UUID()))
    }

    func test_MHL11_theRefusedMovie_saysWhy() {
        let results = TransferViewModel.failedRunResults(
            error: FanOutCopier.Error.rollFolderBusy("/Volumes/BK1/Day 1"), configName: "m",
            destinations: ["/Volumes/BK1", "/Volumes/BK2"], startedAt: Date())
        XCTAssertTrue(results[0].errorMessage?.contains("/Volumes/BK1/Day 1") == true)
        XCTAssertTrue(results[1].errorMessage?.hasPrefix("Not started") == true)
    }

    // MARK: MOV-01 — a card the filters leave out entirely

    private func filtered(_ sources: [String], include: [String] = [], exclude: [String] = []) -> FanOutCopier.Configuration {
        var preset = OrganizationPreset()
        preset.includePatterns = include
        preset.excludePatterns = exclude
        var cfg = config(sources, ["d1", "d2"])
        cfg.organizationPreset = preset
        return cfg
    }

    @MainActor
    func test_MOV01_aCardWithNoFileKept_isNamedInTheWarning() async throws {
        try write("cards/A001/A001C001.mxf"); try write("cards/A002/PRIVATE/C0001.MP4")
        try dir("cards/EMPTY"); try dir("d1"); try dir("d2")
        for cfg in [filtered(["cards/A001", "cards/A002", "cards/EMPTY"], include: ["A*"]),
                    filtered(["cards/A001", "cards/A002", "cards/EMPTY"], exclude: ["*.mp4"])] {
            for pass in ["copy", "already there"] {
                let o = try await run(cfg)
                for r in o.results {
                    XCTAssertTrue(r.success)
                    let warning = try XCTUnwrap(TransferViewModel.destinationWarning(r), pass)
                    XCTAssertTrue(warning.contains("A002") && warning.contains("patterns"), warning)
                    XCTAssertFalse(warning.contains("A001") || warning.contains("Nothing of EMPTY"), warning)
                    XCTAssertTrue(warning.contains("No file was found on EMPTY"), "the filters are not the cause: \(warning)")
                }
            }
        }
        let plain = try await run(config(["cards/A001", "cards/A002"], ["d1"]))
        XCTAssertNil(TransferViewModel.destinationWarning(plain.first))
    }

    func test_MOV01_alone_theErrorSpeaksOfThePatterns() async throws {
        try write("cards/A002/C0001.MP4"); try dir("cards/EMPTY"); try dir("d1"); try dir("d2")
        do { _ = try await run(filtered(["cards/A002"], include: ["A*"])); XCTFail("nothing kept") } catch {
            XCTAssertTrue(error.localizedDescription.contains("patterns"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("A002"))
            XCTAssertFalse(error.localizedDescription.contains("Failed to read"))
        }
        do { _ = try await run(filtered(["cards/EMPTY"], include: ["A*"])); XCTFail("empty card") } catch {
            XCTAssertFalse(error.localizedDescription.contains("patterns"), "the filters left nothing out")
        }
    }

    // MARK: Force re-copy stopped before its verification

    /// The list of the first backup names the file the force re-copy has just replaced:
    /// it must not vouch for a copy nobody has read back.
    func test_forceRecopyStoppedBeforeTheCheck_theOldListProvesNothing() async throws {
        for (style, mode) in [(HashListStyle.ascMHL, VerifyMode.fast), (.simpleHidden, .fast), (.ascMHL, .paranoid)] {
            let label = "\(style) \(mode)"
            let a = try write("cards/A001/a.bin")
            try dir("d1")
            var plain = config(["cards/A001"], ["d1"], mode: mode)
            plain.hashListStyle = style
            let backup = try await run(plain)
            XCTAssertTrue(backup.seals, label)

            let checking = Log()
            var force = plain
            force.forceRecopy = true
            force._testOnDestReread = { _, _, _ in checking.add("reread") }
            force.shouldCancel = { !checking.all.isEmpty }
            force.shouldAbandonVerify = { !checking.all.isEmpty }
            do {
                let o = try await run(force)
                XCTAssertFalse(o.first.success, label)
                XCTAssertFalse(o.seals, label)
            } catch is CancellationError {}
            XCTAssertEqual(checking.all.count, 1, label)

            let damaged = try write("d1/A001/a.bin")
            XCTAssertNotEqual(damaged, a)
            let next = try await run(plain)
            XCTAssertEqual(next.first.filesTransferred, 1, label)
            XCTAssertEqual(read("d1/A001/a.bin"), a, label)
            XCTAssertTrue(next.seals, label)
            XCTAssertTrue(UnverifiedLedger.load(rollFolder: url("d1/A001").path).isEmpty, label)
            try fm.removeItem(at: url("d1"))
        }
    }

    /// The mark is on disk before the first byte: a crash cannot lose it. A run that ends
    /// well leaves none.
    func test_forceRecopy_marksTheReplacedFilesBeforeTheFirstByte() async throws {
        try write("cards/A001/a.bin"); try write("cards/A001/b.bin")
        try dir("d1")
        _ = try await run(config(["cards/A001"], ["d1"]))
        let ledger = url("d1/A001").path, seen = Log()
        var force = config(["cards/A001"], ["d1"])
        force.forceRecopy = true
        force._testSourceReadAttempt = { _, _, _ in
            if seen.all.isEmpty { seen.add(UnverifiedLedger.load(rollFolder: ledger).names.sorted().joined(separator: ",")) }
        }
        let o = try await run(force)
        XCTAssertEqual(seen.all.first, "a.bin,b.bin")
        XCTAssertTrue(o.seals)
        XCTAssertTrue(UnverifiedLedger.load(rollFolder: ledger).isEmpty)
    }

    /// The files it never came to keep the proof they had: the next run does not read them
    /// again from the card.
    func test_forceRecopyStoppedEarly_leavesTheUntouchedFilesProven() async throws {
        for i in 0..<30 { try write(String(format: "cards/A001/c%02d.bin", i)) }
        try dir("d1")
        _ = try await run(config(["cards/A001"], ["d1"]))
        let roll = url("d1/A001").path, started = Log()
        var force = config(["cards/A001"], ["d1"])
        force.forceRecopy = true
        force._testSourceReadAttempt = { _, _, _ in started.add("read") }
        force.shouldCancel = { !started.all.isEmpty }
        do { _ = try await run(force) } catch is CancellationError {}
        let listed = UnverifiedLedger.load(rollFolder: roll).names
        XCTAssertFalse(listed.contains("c29.bin"), "\(listed.sorted())")
        XCTAssertLessThan(listed.count, 30)

        let read = Log()
        var next = config(["cards/A001"], ["d1"])
        next._testSourceReadAttempt = { path, _, _ in read.add((path as NSString).lastPathComponent) }
        let o = try await run(next)
        XCTAssertTrue(o.seals)
        XCTAssertFalse(read.all.contains("c29.bin"))
        XCTAssertTrue(Set(read.all).isSuperset(of: listed), "a file that was started is read again")
        XCTAssertTrue(UnverifiedLedger.load(rollFolder: roll).isEmpty)
    }

    // MARK: Stop Now, then Run

    /// Run that gets Stop, then Stop Now, during the first destination re-read.
    /// Returns the clips left under their real name.
    private func runStoppedDuringTheCheck(_ cfg: FanOutCopier.Configuration, dest: String) async throws -> Set<String> {
        let checking = Log()
        var stopped = cfg
        stopped._testOnDestReread = { _, _, _ in checking.add("reread") }
        stopped.shouldCancel = { !checking.all.isEmpty }
        stopped.shouldAbandonVerify = { !checking.all.isEmpty }
        do {
            let o = try await run(stopped)
            XCTAssertFalse(o.results.contains(where: \.success))
            XCTAssertFalse(o.seals)
        } catch is CancellationError {}
        return Set(try fm.contentsOfDirectory(atPath: url("\(dest)/A001").path).filter { $0.hasSuffix(".bin") })
    }

    /// "Files not yet checked stay on the drive [...]; the next backup checks them": it
    /// does not ask what to do with files FilmCan wrote itself.
    func test_stopNow_nextRun_checksTheCopies_withoutAQuestion() async throws {
        let clips = ["a.bin", "b.bin", "c.bin"]
        for clip in clips { try write("cards/A001/\(clip)") }
        for (style, mode) in [(HashListStyle.ascMHL, VerifyMode.fast), (.simpleHidden, .fast), (.ascMHL, .paranoid)] {
            for policy in [OrganizationPreset.DuplicatePolicy.ask, .increment, .skip] {
                let label = "\(style) \(mode) \(policy)"
                try dir("d1"); try dir("d2")
                var cfg = config(["cards/A001"], ["d1", "d2"], mode: mode)
                cfg.hashListStyle = style
                let kept = try await runStoppedDuringTheCheck(cfg, dest: "d1")
                XCTAssertFalse(kept.isEmpty, label)
                XCTAssertEqual(UnverifiedLedger.load(rollFolder: url("d1/A001").path).names,
                               kept.subtracting(listed("d1", "A001")), label)

                let asked = Log()
                var again = cfg
                again.duplicatePolicy = policy
                again.duplicateResolver = { conflicts in conflicts.forEach { asked.add($0.resolvedPath) }; return [:] }
                let next = try await run(again)
                XCTAssertEqual(asked.all, [], label)
                XCTAssertTrue(next.results.allSatisfy(\.success), label)
                XCTAssertTrue(next.seals, label)
                for d in ["d1", "d2"] {
                    for clip in clips { XCTAssertEqual(read("\(d)/A001/\(clip)"), read("cards/A001/\(clip)"), label) }
                    XCTAssertEqual(try fm.contentsOfDirectory(atPath: url("\(d)/A001").path).filter { $0.hasSuffix(".bin") }.count, 3, label)
                    XCTAssertTrue(UnverifiedLedger.load(rollFolder: url("\(d)/A001").path).isEmpty, label)
                    try fm.removeItem(at: url(d))
                }
            }
        }
    }

    /// The copy left by Stop Now is not what the card holds: the question stays, nothing is replaced.
    func test_stopNow_nextRun_copyDiffers_asks() async throws {
        try write("cards/A001/a.bin"); try dir("d1")
        let cfg = config(["cards/A001"], ["d1"])
        let kept = try await runStoppedDuringTheCheck(cfg, dest: "d1")
        XCTAssertEqual(kept, ["a.bin"])
        let other = try write("d1/A001/a.bin")
        let asked = Log()
        var again = cfg
        again.duplicatePolicy = .ask
        again.duplicateResolver = { conflicts in conflicts.forEach { asked.add($0.resolvedPath) }; return [:] }
        let next = try await run(again)
        XCTAssertEqual(asked.all, [url("d1/A001/a.bin").path])
        XCTAssertEqual(read("d1/A001/a.bin"), other)
        XCTAssertFalse(next.first.success)
        XCTAssertFalse(next.seals)
    }

    // MARK: Files already there, compared and kept

    /// A kept file was not transferred: history, log and messages count it as already there.
    func test_filesAlreadyThere_areNotCountedAsCopied() async throws {
        let a = try write("cards/A001/a.bin"), b = try write("cards/A001/b.bin")
        try write("cards/A001/c.bin")
        try write("d1/A001/a.bin", a); try write("d1/A001/b.bin", b)
        var cfg = config(["cards/A001"], ["d1"])
        cfg.duplicatePolicy = .skip
        let o = try await run(cfg)
        XCTAssertTrue(o.first.success)
        XCTAssertTrue(o.seals, "compared by hash: still a proof")

        var fanOut = TransferResult(configurationName: "M", destination: url("d1").path, startTime: Date(), endTime: Date(), success: true)
        fanOut.destinationResults = o.results
        let all = await TransferViewModel(isBackgroundWorker: true).explodeFanOutResult(fanOut, configName: "M")
        let shown = try XCTUnwrap(all.first)
        XCTAssertEqual(shown.filesTransferred, 1)
        XCTAssertEqual(shown.filesSkipped, 2)
        XCTAssertEqual(shown.transferredPaths, ["c.bin"])
    }

    /// Every file was already there but never proven: this run checked them, so it keeps
    /// its history, log and report instead of the "already backed up" message.
    @MainActor
    func test_everyFileAlreadyThere_butCheckedNow_isARealRun() async throws {
        let a = try write("cards/A001/a.bin")
        try write("d1/A001/a.bin", a)
        var movie = BackupConfiguration()
        movie.sourcePaths = [url("cards/A001").path]
        movie.destinationPaths = [url("d1").path]
        movie.duplicatePolicy = .skip
        movie.logEnabled = false
        movie.reportEnabled = false
        let vm = TransferViewModel(isBackgroundWorker: true)
        await vm.startTransfer(config: movie)
        XCTAssertNil(vm.alreadyBackedUp)
        let result = try XCTUnwrap(vm.results.first)
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.filesTransferred, 0)
        XCTAssertEqual(result.filesSkipped, 1)

        // Proven now: the next run has nothing to do and says so.
        await vm.startTransfer(config: movie)
        XCTAssertNotNil(vm.alreadyBackedUp)
    }

    /// The seal of an earlier backup is not the state of the copy under way.
    func test_sealBadge_isHiddenWhileTheCardIsCopied() {
        for state in [SealState.sealed, .broken(added: ["x"], missing: [], modified: [])] {
            XCTAssertEqual(state.shown(whileCopying: true), .none)
            XCTAssertEqual(state.shown(whileCopying: false), state)
        }
    }
}
