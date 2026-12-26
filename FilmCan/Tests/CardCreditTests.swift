import XCTest
@testable import FilmCan

/// "Already there" and "Complete" are about the card a run copied, never about whatever
/// sits at its path now.
@MainActor
final class CardCreditTests: XCTestCase {
    private var tmp: URL!
    private var suite = ""
    private var defaults: UserDefaults!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("cardcredit-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        suite = "cardcredit-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        for case let p as String in fm.enumerator(atPath: tmp.path) ?? .init() { chmod(tmp.appendingPathComponent(p).path, 0o755) }
        try? fm.removeItem(at: tmp)
        defaults.removePersistentDomain(forName: suite)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }

    private func write(_ rel: String, _ n: Int = 40_000) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((0..<n).map { _ in UInt8.random(in: 0...255) }).write(to: url(rel))
    }

    private func movie(_ dests: [String]) throws -> BackupConfiguration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var c = BackupConfiguration()
        c.sourcePaths = [url("cards/A001").path]
        c.destinationPaths = dests.map { url($0).path }
        c.logEnabled = false
        c.reportEnabled = false
        return c
    }

    private var store: PartialHeldStore { PartialHeldStore(defaults: defaults) }
    private var dest: String { url("d").path }

    /// A run that copied one of two clips to `d` and failed on the other.
    private func stoppedRun() async throws -> (TransferViewModel, BackupConfiguration) {
        try write("cards/A001/A1.MOV")
        try write("cards/A001/Z/A2.MOV")
        try fm.createDirectory(at: url("d/A001/Z"), withIntermediateDirectories: true)
        chmod(url("d/A001/Z").path, 0o555)
        let config = try movie(["d"])
        let vm = TransferViewModel(isBackgroundWorker: true, partialHeldStore: store)
        await vm.startTransfer(config: config)
        XCTAssertEqual(vm.results.first?.success, false, "scene")
        XCTAssertEqual(vm.partialHeldBytes(for: config.id)[dest], 40_000, "scene")
        return (vm, config)
    }

    private func finishedRun() async throws -> (TransferViewModel, BackupConfiguration) {
        try write("cards/A001/a.mov")
        let config = try movie(["d"])
        let vm = TransferViewModel(isBackgroundWorker: true, partialHeldStore: store)
        await vm.startTransfer(config: config)
        XCTAssertEqual(vm.results.first?.success, true, "scene")
        return (vm, config)
    }

    private func status(_ vm: TransferViewModel, _ id: UUID) -> TransferViewModel.DestinationPresentation.Status {
        let run = vm.runModel(for: id)
        return run.destinationPresentation(for: dest, configId: id, progress: run.progress).status
    }

    func test_theCreditOfAStoppedCard_isNotGivenToAnotherCard() async throws {
        let (vm, config) = try await stoppedRun()
        try fm.removeItem(at: url("cards/A001"))
        try write("cards/A001/B1.MOV", 30_000)
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertNil(vm.partialHeldBytes(for: config.id)[dest])
    }

    func test_theCreditIsNotShownWhileTheCardIsOut_andReturnsWithIt() async throws {
        let (vm, config) = try await stoppedRun()
        try fm.moveItem(at: url("cards/A001"), to: url("out"))
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertNil(vm.partialHeldBytes(for: config.id)[dest])
        try fm.moveItem(at: url("out"), to: url("cards/A001"))
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(vm.partialHeldBytes(for: config.id)[dest], 40_000)
    }

    func test_anotherCardNextToTheCopiedOne_keepsThePartialCredit() async throws {
        let (vm, config) = try await stoppedRun()
        try write("cards/A002/b.mov")
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths + [url("cards/A002").path])
        XCTAssertEqual(vm.partialHeldBytes(for: config.id)[dest], 40_000)
    }

    func test_theCreditSurvivesARelaunch_onlyForTheCardThatGaveIt() async throws {
        let (_, config) = try await stoppedRun()
        let relaunched = TransferViewModel(isBackgroundWorker: false, partialHeldStore: store)
        await relaunched.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(relaunched.partialHeldBytes(for: config.id)[dest], 40_000)
        await relaunched.refreshCardWitnesses(for: config.id, selection: [url("cards/A002").path])
        XCTAssertNil(relaunched.partialHeldBytes(for: config.id)[dest])
    }

    func test_anEntryKeptWithoutItsCard_givesNoCredit() async throws {
        let film = UUID()
        store.save([tmp.path: .init(bytes: 500, volumeId: DriveUtilities.volumeUUID(for: tmp.path))], for: film)
        let vm = TransferViewModel(isBackgroundWorker: false, partialHeldStore: store)
        await vm.refreshCardWitnesses(for: film, selection: [url("cards/A001").path])
        XCTAssertNil(vm.partialHeldBytes(for: film)[tmp.path])
    }

    func test_aFinishedDriveHoldsOnlyTheExactSelectionItCopied() async throws {
        let (vm, config) = try await finishedRun()
        XCTAssertEqual(vm.destinationsHolding(40_000, for: config.id), [dest])
        XCTAssertEqual(status(vm, config.id), .done)
        try write("cards/A002/b.mov")
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths + [url("cards/A002").path])
        XCTAssertEqual(vm.destinationsHolding(40_000, for: config.id), [])
        XCTAssertNil(vm.heldBytes(for: config.id)[dest])
        XCTAssertEqual(status(vm, config.id), .pending)
        XCTAssertTrue(vm.hidesFinishedRow(for: dest, configId: config.id))
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(status(vm, config.id), .done)
        XCTAssertFalse(vm.hidesFinishedRow(for: dest, configId: config.id))
        XCTAssertNil(vm.lastBackupCaption(for: dest, configId: config.id))
    }

    func test_aCardTakenOutAfterItsBackup_keepsTheDriveComplete() async throws {
        let (vm, config) = try await finishedRun()
        try fm.moveItem(at: url("cards/A001"), to: url("out"))
        // The path stays in the movie, or an auto-detected card leaves the list.
        for selection in [config.sourcePaths, []] {
            await vm.refreshCardWitnesses(for: config.id, selection: selection)
            XCTAssertEqual(status(vm, config.id), .done, "\(selection)")
            XCTAssertFalse(vm.hidesFinishedRow(for: dest, configId: config.id))
            XCTAssertEqual(vm.destinationsHolding(40_000, for: config.id), [], "no credit without the card")
        }
        try write("cards/A001/other.mov")
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(status(vm, config.id), .pending, "another card is there now")
    }

    func test_anEmptySourceInTheRun_doesNotHideTheResult_untilItHoldsAFile() async throws {
        try write("cards/A001/a.mov")
        try fm.createDirectory(at: url("cards/SOUND"), withIntermediateDirectories: true)
        var config = try movie(["d"])
        config.sourcePaths.append(url("cards/SOUND").path)
        let vm = TransferViewModel(isBackgroundWorker: true, partialHeldStore: store)
        await vm.startTransfer(config: config)
        XCTAssertEqual(status(vm, config.id), .done)
        XCTAssertEqual(vm.destinationsHolding(40_000, for: config.id), [dest])
        try write("cards/SOUND/T1.WAV")
        await vm.refreshCardWitnesses(for: config.id, selection: config.sourcePaths)
        XCTAssertEqual(status(vm, config.id), .pending)
        XCTAssertEqual(vm.destinationsHolding(40_000, for: config.id), [])
    }

    /// "Already backed up" keeps no result, yet the drive's row still says Complete.
    func test_theRowOfAnAlreadyBackedUpRun_isHiddenForAnotherCard() async throws {
        let (vm, config) = try await finishedRun()
        await vm.startTransfer(config: config)
        XCTAssertNotNil(vm.alreadyBackedUp, "scene")
        XCTAssertFalse(vm.hidesFinishedRow(for: dest, configId: config.id))
        await vm.refreshCardWitnesses(for: config.id, selection: [url("cards/A002").path])
        XCTAssertTrue(vm.hidesFinishedRow(for: dest, configId: config.id))
    }

    func test_theDriveCardDoesNotSayDoneForAnotherCard() async throws {
        try write("cards/A001/a.mov")
        try write("cards/A002/b.mov")
        let config = try movie(["d"])
        let storage = AppState.shared.storage
        storage.add(config)
        defer { storage.delete(config) }
        let vm = TransferViewModel(partialHeldStore: store)
        await vm.startTransfer(config: config)
        XCTAssertEqual(vm.results.first?.success, true, "scene")
        XCTAssertEqual(status(vm, config.id), .done, "scene")
        let editor = BackupEditorViewModel(config: config, storage: storage)
        editor.sourcePaths = [url("cards/A002").path]
        XCTAssertNotEqual(status(vm, config.id), .done, "no credit while the cards are read again")
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertNotEqual(status(vm, config.id), .done)
        XCTAssertEqual(vm.destinationsHolding(0, for: config.id), [])
        editor.sourcePaths = [url("cards/A001").path]
        for _ in 0..<200 where status(vm, config.id) != .done { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(status(vm, config.id), .done)
    }

    func test_aFailedDriveKeepsItsRow_andSaysWhichCardItWas() async throws {
        let (vm, config) = try await stoppedRun()
        await vm.refreshCardWitnesses(for: config.id, selection: [url("cards/A002").path])
        XCTAssertEqual(status(vm, config.id), .failed)
        XCTAssertFalse(vm.hidesFinishedRow(for: dest, configId: config.id))
        XCTAssertEqual(vm.lastBackupCaption(for: dest, configId: config.id), LF("Last backup: %@", "A001"))
        XCTAssertEqual(vm.results.count, 1, "Retry needs the result")
    }

    func test_theWitnessSpreadsItsFilesOverThePlan_andAcceptsOneClockShift() throws {
        for i in 0..<45 { try write(String(format: "card/%02d.mov", i), 10) }
        let root = url("card").path
        var plan = RunPlan()
        for i in 0..<45 {
            let name = String(format: "%02d.mov", i)
            let date = try XCTUnwrap(url("card/\(name)").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            plan.files.append(.init(sourcePath: "\(root)/\(name)", rootPath: root, relPath: name, size: 10,
                                    modified: Int64(date.timeIntervalSince1970) - 3600, isDirectoryRoot: true))
        }
        let witness = CardWitness.from(plan: plan)
        let files = try XCTUnwrap(witness.cards.first).files
        XCTAssertEqual(files.count, 20)
        XCTAssertEqual(files.first?.relPath, "00.mov")
        XCTAssertEqual(files.last?.relPath, "44.mov")
        XCTAssertTrue(witness.coversExactly(selection: [root]))
        try write("card/44.mov", 11)
        XCTAssertFalse(witness.stillThere(selection: [root]))
    }
}
