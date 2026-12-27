import XCTest
@testable import FilmCan

/// The green mark of a card, and the checksum lists behind it, never claim too much.
@MainActor
final class CardMarkTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("cardmark-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? fm.removeItem(at: tmp) }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }

    @discardableResult private func write(_ rel: String, _ n: Int = 40_000) throws -> Data {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(count: n)
        d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try d.write(to: url(rel))
        return d
    }

    private func movie(_ dests: [String], cards: [String] = ["A001"]) throws -> BackupConfiguration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var c = BackupConfiguration()
        c.sourcePaths = cards.map { url($0).path }
        c.destinationPaths = dests.map { url($0).path }
        c.logEnabled = false
        c.reportEnabled = false
        c.engineOptions.verificationMode = .fast
        return c
    }

    private func engine(_ style: HashListStyle) throws -> FanOutCopier.Configuration {
        try fm.createDirectory(at: url("d"), withIntermediateDirectories: true)
        var cfg = FanOutCopier.Configuration(
            sources: [url("A001").path],
            destinations: [DestWriter.Config(destPath: url("d").path, displayName: "d", verifyMode: .fast,
                                             requiresFullFsync: false, chunkSize: nil)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false)
        cfg.hashListStyle = style
        return cfg
    }

    private func run(_ c: BackupConfiguration, preset: OrganizationPreset? = nil,
                     drive: PhysicalDrive.Lookup? = nil) async -> TransferViewModel {
        let vm = TransferViewModel(isBackgroundWorker: true)
        if let drive { vm.physicalDrive = drive }
        await vm.startTransfer(config: c, organizationPresetOverride: preset)
        return vm
    }

    // MARK: Copies on the card's own drive

    /// What sits under "card" is one device, the rest another.
    private let drives: PhysicalDrive.Lookup = { ($0 + "/").contains("/card/") ? "CARD" : "SSD" }

    func test_theOnlyCopyOnTheCardItself_isKeptButNotMarked() async throws {
        try write("card/DCIM/a.mov")
        let vm = await run(try movie(["card/BACKUP"], cards: ["card/DCIM"]), drive: drives)
        XCTAssertEqual(vm.results.first?.success, true)
        XCTAssertTrue(fm.fileExists(atPath: url("card/BACKUP/DCIM/a.mov").path))
        XCTAssertTrue(vm.results.first?.warningMessage?.contains("DCIM") == true)
        let state = await CardSealService.evaluate(source: url("card/DCIM"))
        XCTAssertEqual(state, .none)
    }

    func test_aCopyOnAnotherDriveToo_marksTheCard() async throws {
        try write("card/DCIM/a.mov")
        let vm = await run(try movie(["card/BACKUP", "ssd"], cards: ["card/DCIM"]), drive: drives)
        XCTAssertNil(vm.results.first?.warningMessage)
        let state = await CardSealService.evaluate(source: url("card/DCIM"))
        XCTAssertEqual(state, .sealed)
    }

    func test_twoVolumesOfOneDevice_countAsOneDrive() {
        func copy(_ volume: String, device: String?, onSource: Bool? = nil) -> CatalogCopy {
            CatalogCopy(destVolumeUUID: volume, destVolumeName: volume, rollFolderPath: "/Volumes/\(volume)/A001",
                        verified: true, date: Date(), destDeviceID: device, onSourceDrive: onSource)
        }
        func roll(_ copies: [CatalogCopy]) -> CatalogRoll {
            CatalogRoll(configId: nil, projectName: "M", shootDay: "1", rollName: "A001", mediaKind: .camera,
                        sourceVolumeUUID: nil, sourcePath: "/Volumes/A001", firstBackedUp: Date(), files: [], copies: copies)
        }
        XCTAssertEqual(roll([copy("P1", device: "D"), copy("P2", device: "D")]).coverage, .single)
        XCTAssertEqual(roll([copy("P1", device: "D"), copy("P2", device: "E")]).coverage, .safe(drives: 2))
        XCTAssertEqual(roll([copy("P1", device: nil), copy("P2", device: nil)]).coverage, .safe(drives: 2))
        XCTAssertEqual(roll([copy("P1", device: "D"), copy("P2", device: "E", onSource: true)]).coverage, .single)
    }

    func test_twoVolumesOfTheStartupDisk_haveTheSameKey() throws {
        let root = try XCTUnwrap(PhysicalDrive.key(for: "/"))
        XCTAssertEqual(PhysicalDrive.key(for: "/System/Volumes/Data"), root)
    }

    // MARK: Alerts

    func test_aCardWhoseHistoryDisagrees_losesItsMark() async throws {
        try write("A001/a.mov")
        _ = await run(try movie(["d"]))
        let before = await CardSealService.evaluate(source: url("A001"))
        XCTAssertEqual(before, .sealed)
        let w = try ASCMHLWriter(ascmhlDir: url("A001/ascmhl"), rollName: "A001")
        try await w.append(relPath: "a.mov", size: 40_000, hash: String(repeating: "0", count: 32), mtime: nil)
        try await w.seal()
        let vm = await run(try movie(["e"]))
        XCTAssertNotNil(vm.results.first?.alertMessage)
        XCTAssertEqual(vm.results.first?.success, true)
        let state = await CardSealService.evaluate(source: url("A001"))
        XCTAssertEqual(state, .none)
    }

    // MARK: Lists

    func test_fromSimpleToASCMHL_keepsTheSizes() async throws {
        try write("A001/C1.MOV", 5_000)
        _ = try await FanOutCopier(config: engine(.simpleHidden)).run()
        try write("A001/C2.MOV", 6_000)
        _ = try await FanOutCopier(config: engine(.ascMHL)).run()
        let list = try XCTUnwrap(ASCMHLChain.manifestFilesNewestFirst(ascmhlDir: url("d/A001/ascmhl")).first)
        let sizes = try ASCMHLReader.read(url: list).map { $0.size ?? -1 }.sorted()
        XCTAssertEqual(sizes, [5_000, 6_000])
    }

    func test_switchingToASCMHL_onACompleteRoll_saysNoListWasWritten() async throws {
        try write("A001/C1.MOV")
        _ = try await FanOutCopier(config: engine(.simpleHidden)).run()
        let r = try await FanOutCopier(config: engine(.ascMHL)).run()
        XCTAssertTrue(r.first?.historyNotes.contains { $0.contains("Force re-copy") } == true)
        let same = try await FanOutCopier(config: engine(.simpleHidden)).run()
        XCTAssertEqual(same.first?.historyNotes, [])
    }

    func test_anInvisibleCharacterInAName_keepsTheListReadableAndTheCardUnmarked() async throws {
        try write("A001/good.mov")
        try write("A001/B\u{03}C.mov")
        let vm = await run(try movie(["d"]))
        XCTAssertEqual(vm.results.first?.success, true)
        XCTAssertTrue(vm.results.first?.warningMessage?.contains("invisible character") == true)
        let list = try XCTUnwrap(ASCMHLChain.manifestFilesNewestFirst(ascmhlDir: url("d/A001/ascmhl")).first)
        XCTAssertEqual(try ASCMHLReader.read(url: list).map(\.relPath), ["good.mov"])
        let state = await CardSealService.evaluate(source: url("A001"))
        XCTAssertEqual(state, .none)
    }

    func test_verifyData_readsEveryClipOfARenamedRoll() async throws {
        try write("A001/C1.MOV")
        try write("A001/C2.MOV")
        var preset = OrganizationPreset()
        preset.useRenameTemplate = true
        preset.renameTemplate = "ROLL_{source}"
        var c = try movie(["d"])
        _ = await run(c, preset: preset)
        try write("A001/C3.MOV")
        c.hashListStyle = .simpleHidden
        _ = await run(c, preset: preset)
        let vm = await run(c, preset: preset)
        XCTAssertEqual(TransferViewModel.verifyBackedUp(try XCTUnwrap(vm.alreadyBackedUp)).total, 3)
    }

    func test_verifyData_contentsOnly_usesTheNewestList() async throws {
        try write("A001/C1.MOV")
        var c = try movie(["d"])
        c.copyFolderContents = true
        _ = await run(c)
        c.hashListStyle = .simpleHidden
        c.duplicatePolicy = .overwrite
        try write("A001/C1.MOV")
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 7_777)], ofItemAtPath: url("A001/C1.MOV").path)
        _ = await run(c)
        let vm = await run(c)
        let check = TransferViewModel.verifyBackedUp(try XCTUnwrap(vm.alreadyBackedUp))
        XCTAssertEqual(check.total, 1)
        XCTAssertEqual(check.mismatched, 0)
    }

    // MARK: Stop, refused files, refused flush

    func test_stopWhileTheDrivesAreRead_copiesNothing() async throws {
        try write("A001/a.mov")
        let vm = TransferViewModel(isBackgroundWorker: true)
        let c = try movie(["d"])
        let running = Task { await vm.startTransfer(config: c) }
        while !vm.isTransferring { await Task.yield() }
        vm.cancelAll(for: c.id)
        await running.value
        XCTAssertFalse(fm.fileExists(atPath: url("d/A001/a.mov").path))
        XCTAssertEqual(vm.results.first?.destinationResults.first?.failureReason, .userCancel)
        await vm.startTransfer(config: c)
        XCTAssertTrue(fm.fileExists(atPath: url("d/A001/a.mov").path), "the next Run copies")
    }

    func test_aClipTheCardRefusesToOpen_countsAgainstTheCard() {
        let reads = SourceReads(policy: SourceReadPolicy(), shouldCancel: nil)
        reads.recordRefusedOpen(path: "/card/a.mov", root: "/card")
        XCTAssertEqual(reads.snapshot["/card"]?.verdict, .unreliable)
        XCTAssertEqual(reads.snapshot["/card"]?.files, ["a.mov"])
        XCTAssertFalse(SourceReads.saysNothingOfTheCard(CocoaError(.fileReadUnknown)))
        XCTAssertTrue(SourceReads.saysNothingOfTheCard(CocoaError(.fileReadNoPermission)))
    }

    func test_aFlushTheDriveCouldNotDo_isAnError() {
        XCTAssertNoThrow(try DestWriter.settle(0, EIO))
        XCTAssertNoThrow(try DestWriter.settle(-1, ENOTSUP))
        XCTAssertThrowsError(try DestWriter.settle(-1, EIO))
        XCTAssertThrowsError(try DestWriter.settle(-1, ENOSPC))
    }
}
