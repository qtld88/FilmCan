import XCTest
@testable import FilmCan

/// A repair never takes the card now in the reader for the card the run copied.
@MainActor
final class RepairCardIdentityTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default
    private let big = 1_200_000

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("repaircard-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        for case let p as String in fm.enumerator(atPath: tmp.path) ?? .init() {
            chmod(tmp.appendingPathComponent(p).path, 0o755)
        }
        try? fm.removeItem(at: tmp)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func exists(_ rel: String) -> Bool { fm.fileExists(atPath: url(rel).path) }

    private func write(_ rel: String, _ n: Int = 40_000, date: Date? = nil) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data(count: n)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try data.write(to: url(rel))
        if let date { try fm.setAttributes([.modificationDate: date], ofItemAtPath: url(rel).path) }
    }

    private func movie(_ dests: [String]) throws -> BackupConfiguration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var c = BackupConfiguration()
        c.sourcePaths = [url("cards/A001").path]
        c.destinationPaths = dests.map { url($0).path }
        c.logEnabled = false
        c.reportEnabled = false
        c.engineOptions.verificationMode = .fast
        return c
    }

    private struct Scene {
        let vm: TransferViewModel
        let config: BackupConfiguration
        let good: DestResult
        let bad: DestResult
    }

    /// The card copied to "good"; "bad" refused the roll, and accepts writes again.
    private func oneDriveFailed() async throws -> Scene {
        try fm.createDirectory(at: url("bad/A001"), withIntermediateDirectories: true)
        chmod(url("bad/A001").path, 0o555)
        let c = try movie(["good", "bad"])
        let vm = TransferViewModel(isBackgroundWorker: true)
        await vm.startTransfer(config: c)
        let all = vm.results.flatMap(\.destinationResults)
        let good = try XCTUnwrap(all.first { $0.destinationPath == url("good").path })
        let bad = try XCTUnwrap(all.first { $0.destinationPath == url("bad").path })
        XCTAssertTrue(good.success, "scene")
        XCTAssertFalse(bad.success, "scene")
        chmod(url("bad/A001").path, 0o755)
        return Scene(vm: vm, config: c, good: good, bad: bad)
    }

    func test_retryFromTheCard_withAnotherCardInTheReader_isNotARepair() async throws {
        try write("cards/A001/CLIP/A1.MOV")
        try write("cards/A001/CLIP/A2.MOV")
        let s = try await oneDriveFailed()
        try fm.removeItem(at: url("cards/A001"))
        try write("cards/A001/CLIP/B1.MOV")

        let ok = await s.vm.repairFailedDest(failed: s.bad, sibling: s.good, choice: .fromSource)

        XCTAssertFalse(exists("bad/A001/CLIP/A1.MOV"), "scene")
        XCTAssertFalse(ok, "another card: the repair must be refused")
        XCTAssertNotEqual(s.vm.results.first { $0.destination == s.bad.destinationPath }?.success, true,
                          "the failed drive must not turn successful")
    }

    func test_repairFromAnotherDrive_neverTakesTheCardNowInTheReader() async throws {
        try write("cards/A001/CLIP/A1.MOV", big)
        try write("cards/A001/CLIP/A2.MOV", big)
        let s = try await oneDriveFailed()
        try fm.removeItem(at: url("cards/A001"))
        try write("cards/A001/CLIP/B1.MOV", big)
        try write("cards/A001/CLIP/B2.MOV", big)
        let card = url("cards/A001")
        let before = await CardSealService.evaluate(source: card)
        XCTAssertEqual(before, .none, "scene")

        let ok = await s.vm.repairFailedDest(failed: s.bad, sibling: s.good, choice: .fromSibling)

        XCTAssertTrue(ok, "scene")
        XCTAssertFalse(exists("bad/A001/CLIP/B1.MOV"), "scene")
        let hits = MediaCatalogStore.shared.earlierCopies(
            ofClipKeys: CardFingerprint.keys(forSource: card.path), mediaKind: .camera)
        XCTAssertTrue(hits.isEmpty, "the card never copied is said already copied")
        let after = await CardSealService.evaluate(source: card)
        XCTAssertEqual(after, .none, "the card never copied was sealed")
    }

    // MARK: Cards with fixed dates

    private let day = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeCard(_ names: [String] = ["A1", "A2", "A3"], size: Int? = nil, date: Date? = nil) throws {
        for (i, name) in names.enumerated() {
            try write("cards/A001/CLIP/\(name).MOV", (size ?? big) + i,
                      date: (date ?? day).addingTimeInterval(Double(i) * 60))
        }
    }

    private func roll(of s: Scene) throws -> CatalogRoll {
        let rolls = MediaCatalogStore.shared.rolls.filter { $0.configId == s.config.id }
        XCTAssertEqual(rolls.count, 1, "one roll for the card")
        return try XCTUnwrap(rolls.first)
    }

    func test_retryFromTheCard_sameNamesOtherContent_isRefusedAndWritesNothing() async throws {
        try makeCard()
        let s = try await oneDriveFailed()
        try fm.removeItem(at: url("cards/A001"))
        try makeCard(size: 900_000, date: day.addingTimeInterval(86_400 + 17))

        let mounted = await s.vm.runCardIsMounted(for: s.config.id)
        XCTAssertFalse(mounted)
        let ok = await s.vm.repairFailedDest(failed: s.bad, sibling: s.good, choice: .fromSource)

        XCTAssertFalse(ok)
        let written = (fm.enumerator(atPath: url("bad").path)?.allObjects as? [String] ?? [])
            .filter { $0.uppercased().hasSuffix(".MOV") }
        XCTAssertEqual(written, [], "nothing of the other card on the failed drive")
        let after = await CardSealService.evaluate(source: url("cards/A001"))
        XCTAssertEqual(after, .none)
    }

    func test_retryFromTheCard_withTheRightCard_repairsAndSeals() async throws {
        try makeCard()
        let s = try await oneDriveFailed()

        let mounted = await s.vm.runCardIsMounted(for: s.config.id)
        XCTAssertTrue(mounted)
        let ok = await s.vm.repairFailedDest(failed: s.bad, sibling: s.good, choice: .fromSource)

        XCTAssertTrue(ok)
        XCTAssertTrue(exists("bad/A001/CLIP/A1.MOV"))
        XCTAssertEqual(s.vm.results.first { $0.destination == s.bad.destinationPath }?.success, true)
        let state = await CardSealService.evaluate(source: url("cards/A001"))
        XCTAssertEqual(state, .sealed)
    }

    func test_repairFromAnotherDrive_withTheCardAbsent_completesItsOneRoll() async throws {
        try makeCard()
        let s = try await oneDriveFailed()
        let before = try roll(of: s)
        try fm.moveItem(at: url("cards/A001"), to: url("cards/away"))

        let ok = await s.vm.repairFailedDest(failed: s.bad, sibling: s.good, choice: .fromSibling)

        XCTAssertTrue(ok)
        let after = try roll(of: s)
        XCTAssertTrue(after.copies.contains { $0.rollFolderPath.hasPrefix(url("bad").path + "/") && $0.verified })
        XCTAssertEqual(after.clipKeys, before.clipKeys)
        XCTAssertEqual(after.sourceVolumeUUID, before.sourceVolumeUUID)
    }

    func test_repairFromAnotherDrive_withTheRightCard_stillSealsIt() async throws {
        try makeCard()
        let s = try await oneDriveFailed()

        let ok = await s.vm.repairFailedDest(failed: s.bad, sibling: s.good, choice: .fromSibling)

        XCTAssertTrue(ok)
        let state = await CardSealService.evaluate(source: url("cards/A001"))
        XCTAssertEqual(state, .sealed)
    }

    // MARK: Plan keys and card recognition

    /// The plan as the engine builds it.
    private func plan(of source: URL) async -> RunPlan {
        let found = await FileEnumerator.enumerateFiles(sources: [source.path], preset: OrganizationPreset())
        return RunPlan(files: found.entries.map {
            PlannedSourceFile(sourcePath: PlannedSourceFile.proofKey($0.sourcePath),
                              rootPath: $0.sourceRoot, relPath: $0.relativePath,
                              size: $0.logicalSize, modified: $0.modified,
                              isDirectoryRoot: $0.sourceIsDirectory)
        })
    }

    func test_planClipKeys_matchTheCardKeys_withLargeFiles() async throws {
        try makeCard()
        try write("cards/A001/CLIP/A1.XML", 100_000, date: day)
        try write("cards/A001/.hidden/H.MOV", big, date: day)
        try write("cards/A001/CLIP/Q.MOV" + FanOutCopier.quarantineSuffix, big, date: day)
        let planned = await plan(of: url("cards/A001")).files
        let keys = CardFingerprint.keys(forSource: url("cards/A001").path)
        XCTAssertEqual(keys.count, 3, "scene")
        XCTAssertEqual(CardFingerprint.keys(ofPlanned: planned), keys)
    }

    func test_planClipKeys_matchTheCardKeys_withShortTakesOnly() async throws {
        try write("cards/A001/T1.WAV", 200_000, date: day)
        try write("cards/A001/T2.WAV", 70_000, date: day)
        try write("cards/A001/notes.txt", 500, date: day)
        let planned = await plan(of: url("cards/A001")).files
        let keys = CardFingerprint.keys(forSource: url("cards/A001").path)
        XCTAssertEqual(keys.count, 2, "scene")
        XCTAssertEqual(CardFingerprint.keys(ofPlanned: planned), keys)
    }

    func test_cardIsMounted_followsThePlannedFiles() async throws {
        try makeCard()
        let source = url("cards/A001").path
        let planned = await plan(of: url("cards/A001"))
        let files = planned.files.map { URL(fileURLWithPath: $0.sourcePath) }
        XCTAssertEqual(files.count, 3, "scene")
        func mounted() -> Bool { RunCard.isMounted(planned, source: source) }
        func setDate(_ file: URL, _ date: Date) throws {
            try fm.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        }
        let dates = planned.files.map { Date(timeIntervalSince1970: TimeInterval($0.modified)) }
        XCTAssertTrue(mounted())
        XCTAssertFalse(RunCard.isMounted(RunPlan(), source: source))

        try write("cards/A001/CLIP/extra.MOV", 1000)
        XCTAssertTrue(mounted(), "an extra file does not matter")

        for (file, date) in zip(files, dates) { try setDate(file, date.addingTimeInterval(3600)) }
        XCTAssertTrue(mounted(), "every date one hour later is a clock shift")
        for (file, date) in zip(files, dates) { try setDate(file, date) }

        try setDate(files[0], dates[0].addingTimeInterval(90))
        XCTAssertFalse(mounted(), "one date changed")
        try setDate(files[0], dates[0])

        let data = try Data(contentsOf: files[1])
        try data.dropLast().write(to: files[1])
        try setDate(files[1], dates[1])
        XCTAssertFalse(mounted(), "one size changed")
        try data.write(to: files[1])
        try setDate(files[1], dates[1])
        XCTAssertTrue(mounted(), "scene")

        try fm.removeItem(at: files[2])
        XCTAssertFalse(mounted(), "one file missing")
    }

    func test_repairPlan_mustCoverEveryOriginalFile() async throws {
        try makeCard()
        let original = await plan(of: url("cards/A001"))
        XCTAssertTrue(RunCard.covers(original: original, repair: original))
        XCTAssertFalse(RunCard.covers(original: original, repair: nil))
        XCTAssertFalse(RunCard.covers(original: original,
                                      repair: RunPlan(files: Array(original.files.dropLast()))))
    }

    /// The card stops answering a second read while the repair copies it: the card is not
    /// marked as backed up, and the drive, the history and the card all say so.
    func test_cardFailingDuringTheRepair_isNotMarked() async throws {
        let n = 6
        for i in 1...n { try write("cards/A001/a\(i).mov", 3 << 20) }
        let s = try await oneDriveFailed()
        let src = url("cards/A001").path, dst = url("bad/A001").path
        let watcher = Thread {
            var left = Set(1...n)
            while !left.isEmpty && !Thread.current.isCancelled {
                for i in left where access(dst + "/a\(i).mov", F_OK) == 0 {
                    chmod(src + "/a\(i).mov", 0); left.remove(i)
                }
            }
        }
        watcher.start()
        defer { watcher.cancel() }

        let ok = await s.vm.repairFailedDest(failed: s.bad, sibling: s.good, choice: .fromSource)
        for i in 1...n { chmod(src + "/a\(i).mov", 0o644) }

        XCTAssertTrue(ok, "scene: the repair succeeds")
        XCTAssertFalse(NotRereadLedger.load(rollFolder: dst).isEmpty, "scene: a second read failed")
        let state = await CardSealService.evaluate(source: url("cards/A001"))
        XCTAssertNotEqual(state, .sealed)
        XCTAssertFalse(s.vm.results.isEmpty)
        for result in s.vm.results {
            XCTAssertEqual(result.sourceHealth.values.first?.verdict, .unreliable, result.destination)
        }
        let repaired = try XCTUnwrap(s.vm.results.first { $0.destination == s.bad.destinationPath })
        XCTAssertFalse(repaired.destinationResults.first?.sourceNotRereadFiles.isEmpty ?? true)
        XCTAssertTrue(repaired.warningMessage?.contains("could not be read a second time") ?? false,
                      repaired.warningMessage ?? "nil")
        let line = try XCTUnwrap(AppState.shared.storage.transferHistory.flatMap(\.results)
            .first { $0.destination == s.bad.destinationPath && $0.repairedAt != nil })
        XCTAssertEqual(line.sourceHealth.values.first?.verdict, .unreliable)
        XCTAssertTrue(line.warningMessage?.contains("could not be read a second time") ?? false,
                      line.warningMessage ?? "nil")
    }
}
