import XCTest
@testable import FilmCan

private final class ReadTally: @unchecked Sendable {
    private let lock = NSLock(); private var seen: [String: Int] = [:]
    @discardableResult func count(_ key: String) -> Int { lock.withLock { seen[key, default: 0] += 1; return seen[key]! } }
    func value(_ key: String) -> Int { lock.withLock { seen[key, default: 0] } }
}

/// A backup is announced good only for what was really read: from the card, from the
/// drive, for every card, and with the list of that backup.
@MainActor
final class HonestVerificationTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("honest-verify-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws {
        for case let p as String in fm.enumerator(atPath: tmp.path) ?? .init() { chmod(tmp.appendingPathComponent(p).path, 0o755) }
        try? fm.removeItem(at: tmp)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    @discardableResult private func write(_ rel: String, _ n: Int = 40_000) throws -> Data {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(count: n); d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try d.write(to: url(rel)); return d
    }
    private func config(_ cards: [String], _ dests: [String] = ["d"], _ mode: VerifyMode = .fast) throws -> FanOutCopier.Configuration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        return FanOutCopier.Configuration(sources: cards.map { url($0).path },
            destinations: dests.map { DestWriter.Config(destPath: url($0).path, displayName: $0, verifyMode: mode, requiresFullFsync: false, chunkSize: nil) },
            verifyMode: mode, mhlBasePath: nil, dryRun: false)
    }
    private func movie(_ cards: [String] = ["A001"], _ dests: [String] = ["d"], _ mode: VerifyMode = .fast) throws -> BackupConfiguration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var c = BackupConfiguration()
        c.sourcePaths = cards.map { url($0).path }; c.destinationPaths = dests.map { url($0).path }
        c.logEnabled = false; c.reportEnabled = false; c.engineOptions.verificationMode = mode
        return c
    }
    private func run(_ c: BackupConfiguration,
                     adjust: ((inout FanOutCopier.Configuration) -> Void)? = nil) async -> TransferViewModel {
        let vm = TransferViewModel(isBackgroundWorker: true)
        vm._testAdjustConfig = adjust
        await vm.startTransfer(config: c)
        return vm
    }
    private func seal(_ card: String = "A001") async -> SealState { await CardSealService.evaluate(source: url(card)) }

    // MARK: A file written with Verification Off was read from the card once

    private func checkedRunAfterOff(_ mode: VerifyMode) async throws {
        let size = 8 << 20
        try write("A001/a.mov", size)
        // A byte no spot-check window covers: only a full read of the card sees it.
        let windows = SpotCheck.plan(size: Int64(size), seed: SpotCheck.seed(name: "a.mov", size: Int64(size)))
        let hole = (1..<8).map { Int64($0) << 20 }.first { !windows.contains($0) }! + 5
        var off = try config(["A001"], ["d"], .off)
        let tally = ReadTally()
        off._testSourceReadMutate = { path, offset, bytes in
            guard path.hasSuffix("a.mov"), offset <= hole, hole < offset + Int64(bytes.count), tally.count("flip") == 1 else { return }
            bytes[Int(hole - offset)] ^= 0xFF
        }
        _ = try await FanOutCopier(config: off).run()
        XCTAssertFalse(fm.contentsEqual(atPath: url("A001/a.mov").path, andPath: url("d/A001/a.mov").path), "scene")

        let vm = await run(try movie(["A001"], ["d"], mode))
        let state = await seal()
        XCTAssertNotEqual(state, .sealed, "a damaged copy must not be announced as a full backup")
        XCTAssertNotNil(vm.results.first?.alertMessage ?? vm.alreadyBackedUp?.warnings.first)
    }
    func test_aParanoidRunAfterVerificationOff_readsTheCardAgain() async throws { try await checkedRunAfterOff(.paranoid) }
    func test_aFastRunAfterVerificationOff_readsTheCardAgain() async throws { try await checkedRunAfterOff(.fast) }

    func test_aCardUnreadableAfterVerificationOff_isReadByTheNextRunBeforeItSeals() async throws {
        try write("A001/a.mov")
        _ = try await FanOutCopier(config: try config(["A001"], ["d", "e"], .off)).run()

        var failing = try config(["A001"], ["d", "e"])
        failing._testSourceReadAttempt = { path, _, _ in if path.hasSuffix("a.mov") { throw POSIXError(.EIO) } }
        let second = try await FanOutCopier(config: failing).run()
        XCTAssertEqual(second.map(\.sourceNotRereadFiles), [["a.mov"], ["a.mov"]])
        for d in ["d", "e"] {
            XCTAssertEqual(NotRereadLedger.load(rollFolder: url("\(d)/A001").path).names, ["a.mov"],
                           "the card was never read a second time: the next run must still do it")
        }

        let reads = ReadTally()
        var both = try movie(["A001"], ["d", "e"])
        both.destinationCopyMode = .parallel
        _ = await run(both) { cfg in
            cfg._testSourceReadAttempt = { _, offset, attempt in if offset == 0, attempt == 1 { reads.count("a") } }
        }
        XCTAssertEqual(reads.value("a"), 1, "one card read for every destination")
        let state = await seal()
        XCTAssertEqual(state, .sealed)

        let again = ReadTally()
        _ = await run(try movie(["A001"], ["d", "e"])) { cfg in
            cfg._testSourceReadAttempt = { _, _, _ in again.count("a") }
        }
        XCTAssertEqual(again.value("a"), 0, "once proven, the card is not read again")
    }

    // MARK: Reads come from the drive, not from the memory of the Mac

    private func diskBytesRead() -> UInt64 {
        var info = rusage_info_v2()
        let ok = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0) } }
        return ok == 0 ? info.ri_diskio_bytesread : 0
    }

    func test_aCopyMadeByAnotherApp_isReadFromTheDrive() async throws {
        let size = 64 << 20
        let bytes = try write("A001/a.mov", size)
        try fm.createDirectory(at: url("d/A001"), withIntermediateDirectories: true)
        try bytes.write(to: url("d/A001/a.mov"))
        var c = try movie(); c.duplicatePolicy = .skip
        let before = diskBytesRead()
        _ = await run(c)
        let read = diskBytesRead() - before
        let state = await seal()
        XCTAssertEqual(state, .sealed, "scene")
        XCTAssertGreaterThanOrEqual(read, UInt64(size), "the copy found on the drive was checked from memory")
    }

    func test_theParanoidSecondRead_comesFromTheCard() async throws {
        let size = 64 << 20
        try write("A001/a.mov", size)
        let before = diskBytesRead()
        _ = try await FanOutCopier(config: try config(["A001"], ["d"], .paranoid)).run()
        // The copy just written, and the card again.
        XCTAssertGreaterThanOrEqual(diskBytesRead() - before, UInt64(2 * size),
                                    "the card was re-read from the memory of the Mac")
    }

    // MARK: A card that gives no file

    func test_anEmptyCard_isNamedOnEveryDrive() async throws {
        try write("A001/C1.MOV")
        try fm.createDirectory(at: url("B001"), withIntermediateDirectories: true)
        let r = try await FanOutCopier(config: try config(["A001", "B001"], ["d", "e"])).run()
        for dest in r {
            XCTAssertTrue(dest.historyNotes.contains { $0.contains("B001") && $0.contains("No file was found") },
                          "\(dest.historyNotes)")
            XCTAssertFalse(dest.historyNotes.contains { $0.contains("A001") }, "\(dest.historyNotes)")
        }
    }

    func test_aCardThatVanishesWhileTheCardsAreListed_stopsTheRun() async throws {
        try write("A001/C1.MOV"); try write("A001/locked.MOV")
        chmod(url("A001/locked.MOV").path, 0o000)
        try fm.createDirectory(at: url("A001/hidden"), withIntermediateDirectories: true)
        chmod(url("A001/hidden").path, 0o000)
        try fm.createDirectory(at: url("B001"), withIntermediateDirectories: true)
        var cfg = try config(["A001", "B001"])
        let gone = url("B001")
        cfg.unreadableHandler = { _ in try? FileManager.default.removeItem(at: gone); return true }
        do {
            _ = try await FanOutCopier(config: cfg).run()
            XCTFail("the run must stop: a card is gone")
        } catch FanOutCopier.Error.sourceNotFound(let path) {
            XCTAssertEqual(path, gone.path)
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: url("d").path), [], "nothing was written")
    }

    func test_aCardThatOnlyHasUnreadableItems_isNotCalledEmpty() async throws {
        try write("A001/C1.MOV"); try write("B001/hidden/C2.MOV")
        chmod(url("B001/hidden").path, 0o000)
        var cfg = try config(["A001", "B001"])
        cfg.unreadableHandler = { _ in true }
        let r = try await FanOutCopier(config: cfg).run()
        XCTAssertFalse(try XCTUnwrap(r.first).historyNotes.contains { $0.contains("No file was found") })
    }

    // MARK: The card's own history says a clip had already changed

    private func cardWithHistory(actions: [String]) throws {
        try write("CARD/C1.MOV", 5000)
        let now = try XCTUnwrap(Hashing.hash(for: url("CARD/C1.MOV"), algorithm: .xxh128))
        var chain = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<ascmhldirectory xmlns=\"urn:ASC:MHL:DIRECTORY:v2.0\">\n"
        try fm.createDirectory(at: url("CARD/ascmhl"), withIntermediateDirectories: true)
        for (i, action) in actions.enumerated() {
            let name = "000\(i + 1)_CARD_2026-12-1\(i)_100000Z.mhl"
            let data = Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0">
              <hashes><hash><path size="5000">C1.MOV</path><xxh128 action="\(action)" hashdate="2026-12-20T10:00:00+00:00">\(now)</xxh128></hash></hashes>
            </hashlist>

            """.utf8)
            try data.write(to: url("CARD/ascmhl/\(name)"))
            chain += "<hashlist sequencenr=\"\(i + 1)\"><path>\(name)</path><c4>\(C4Hash.id(of: data))</c4></hashlist>\n"
        }
        try Data((chain + "</ascmhldirectory>\n").utf8).write(to: url("CARD/ascmhl/ascmhl_chain.xml"))
    }
    private func lists(_ folder: String) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: url(folder).path)) ?? []).filter { $0.hasSuffix(".mhl") }.sorted()
    }

    func test_aClipTheCardsHistoryCallsFailed_raisesAnAlert() async throws {
        try cardWithHistory(actions: ["original", "Failed"])
        let r = try await FanOutCopier(config: try config(["CARD"])).run()
        let d = try XCTUnwrap(r.first)
        XCTAssertEqual(d.historyErrors.count, 1)
        XCTAssertTrue(d.historyErrors.first?.contains("C1.MOV") == true, "\(d.historyErrors)")
        XCTAssertEqual(lists("d/CARD/ascmhl").count, 1, "the card's history is not continued")
        XCTAssertEqual(lists("d/CARD/.filmcan/card-ascmhl-refused").count, 2, "it is kept aside")
    }

    func test_aFailedClipRaisesAnAlert_whenTheHistoryCannotBeContinued() async throws {
        for actions in [["failed"], ["original"]] {
            try cardWithHistory(actions: actions)
            var simple = try config(["CARD"]); simple.hashListStyle = .simpleHidden
            var flat = try config(["CARD"]); flat.copyFolderContents = true
            for cfg in [simple, flat] {
                let r = try await FanOutCopier(config: cfg).run()
                let errors = try XCTUnwrap(r.first).historyErrors
                XCTAssertEqual(errors.count, actions == ["failed"] ? 1 : 0, "\(errors)")
                XCTAssertTrue(errors.allSatisfy { $0.contains("C1.MOV") }, "\(errors)")
                try fm.removeItem(at: url("d"))
                try fm.createDirectory(at: url("d"), withIntermediateDirectories: true)
            }
            try fm.removeItem(at: url("CARD"))
        }
    }

    func test_aLaterListThatVerifiesTheClip_clearsTheFailedMark() async throws {
        try cardWithHistory(actions: ["failed", "verified"])
        let r = try await FanOutCopier(config: try config(["CARD"])).run()
        XCTAssertEqual(r.first?.historyErrors, [])
        XCTAssertEqual(lists("d/CARD/ascmhl").count, 3, "the card's history is continued")
    }

    // MARK: "Check data" reads the list of that backup

    private func simpleBackup() async throws -> (TransferHistoryEntry, BackupConfiguration) {
        for i in 1...3 { try write("A001/A\(i).MOV") }
        var c = try movie(); c.hashListStyle = .simpleHidden
        _ = await run(c)
        let entry = try XCTUnwrap(AppState.shared.storage.transferHistory.first { $0.configId == c.id })
        XCTAssertEqual(HistoryDataCheck.run(entry: entry, result: try XCTUnwrap(entry.results.first)).total, 3, "scene")
        return (entry, c)
    }

    func test_checkData_neverConfirmsWithTheListOfALaterBackup() async throws {
        let (entry, c) = try await simpleBackup()
        try fm.removeItem(at: url("d/A001")); try fm.removeItem(at: url("A001"))
        try write("A001/B1.MOV")
        _ = await run(c)
        let check = HistoryDataCheck.run(entry: entry, result: try XCTUnwrap(entry.results.first))
        XCTAssertFalse(check.isConfirmed)
        XCTAssertEqual(check.total, 0, "another backup's list says nothing about this one")
        XCTAssertEqual(check.mismatched + check.missing, 0)
        XCTAssertTrue(check.lines.contains { $0.contains("later backup") }, "\(check.lines)")
    }

    func test_checkData_stillChecksAfterTheSameCardAddedClips() async throws {
        let (entry, c) = try await simpleBackup()
        try write("A001/A0.MOV"); try write("A001/A4.MOV")
        _ = await run(c)
        let check = HistoryDataCheck.run(entry: entry, result: try XCTUnwrap(entry.results.first))
        XCTAssertTrue(check.isConfirmed, "\(check.lines)")
        XCTAssertEqual(check.total, 5)
    }

    func test_messagesNameOnlyTheCardsThatGaveFiles() async throws {
        try write("A001/C1.MOV")
        try fm.createDirectory(at: url("B001"), withIntermediateDirectories: true)
        let copier = FanOutCopier(config: try config(["A001", "B001"]))
        _ = try await copier.run()
        let plan = await copier.runPlan
        let sources = [url("A001").path, url("B001").path]
        XCTAssertEqual(plan.sourcesWithFiles(sources), [url("A001").path])
        XCTAssertEqual(RunPlan().sourcesWithFiles(sources), sources, "no listing: unchanged")
    }

    func test_theListSamplesSurviveHistory_andOlderEntriesHaveNone() async throws {
        let (entry, _) = try await simpleBackup()
        let line = try XCTUnwrap(entry.results.first)
        XCTAssertEqual(line.hashListSamples.values.map(\.count), [3])
        let data = try JSONEncoder().encode(line)
        XCTAssertEqual(try JSONDecoder().decode(TransferResultRecord.self, from: data).hashListSamples, line.hashListSamples)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "hashListSamples")
        let decoded = try JSONDecoder().decode(TransferResultRecord.self,
                                               from: try JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(decoded.hashListSamples, [:])
    }

    func test_aRepairReplacesTheListSamples() async throws {
        let (entry, _) = try await simpleBackup()
        let line = try XCTUnwrap(entry.results.first)
        AppState.shared.storage.recordRepair(
            destination: line.destination, startTime: line.startTime, filesHeld: 3,
            hashListPaths: line.hashListPaths, hashListSamples: ["list": ["a|1"]])
        let now = AppState.shared.storage.transferHistory.first { $0.id == entry.id }
        XCTAssertEqual(now?.results.first?.hashListSamples, ["list": ["a|1"]])
    }
}
