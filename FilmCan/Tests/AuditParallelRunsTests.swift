import XCTest
@testable import FilmCan

/// Audit 2026-12-22, lot 2: two movies copying at the same time, each with its own tab.
@MainActor
final class AuditParallelRunsTests: XCTestCase {

    private func result(_ destination: String, success: Bool = true) -> TransferResult {
        TransferResult(configurationName: "Movie", destination: destination,
                       startTime: Date(), endTime: Date(), success: success)
    }

    private func status(_ vm: TransferViewModel, _ destination: String,
                        _ id: UUID) -> TransferViewModel.DestinationPresentation.Status {
        let run = vm.runModel(for: id)
        return run.destinationPresentation(for: destination, configId: id, progress: run.progress).status
    }

    /// WIN-02: A copied to /dst. B saves there too and has copied nothing.
    func test_anotherMoviesResult_isNotShownInThisTab() {
        let main = TransferViewModel(), a = UUID(), b = UUID()
        main.activeConfigId = a
        main.lastRunConfigId = a
        main.results = [result("/dst")]
        XCTAssertEqual(status(main, "/dst", a), .done)
        XCTAssertEqual(status(main, "/dst", b), .pending)
        XCTAssertTrue(main.runModel(for: b).progress.perDestProgress.isEmpty)
    }

    func test_parallelRun_showsItsOwnBarsAndVerdict_duringAndAfter() {
        let main = TransferViewModel(), worker = TransferViewModel(isBackgroundWorker: true)
        let a = UUID(), b = UUID()
        main.activeConfigId = a
        main.lastRunConfigId = a
        main.results = [result("/dst")]
        main.registerConcurrentWorker(worker, configId: b)
        XCTAssertTrue(main.runModel(for: b) === worker)
        worker.results = [result("/dst", success: false)]
        main.finishConcurrentTransfer(configId: b, worker: worker)
        XCTAssertFalse(main.isTransferActive(for: b))
        XCTAssertEqual(status(main, "/dst", b), .failed)
        XCTAssertEqual(status(main, "/dst", a), .done)
        main.clearLastRun(for: b)
        XCTAssertEqual(status(main, "/dst", b), .pending)
    }

    /// EJC-04: Stop on the movie started first leaves the other one copying.
    func test_stoppingTheMainRun_leavesTheOtherMovieCopying() {
        let main = TransferViewModel(), worker = TransferViewModel(isBackgroundWorker: true)
        let a = UUID(), b = UUID()
        main.activeConfigId = a
        main.registerConcurrentWorker(worker, configId: b)
        main.cancelAll(for: a)
        XCTAssertTrue(main.isCancellingAll)
        XCTAssertFalse(worker.isCancellingAll)
        XCTAssertTrue(main.isTransferActive(for: b))
    }

    func test_quit_stopsEveryMovie() {
        let main = TransferViewModel(), worker = TransferViewModel(isBackgroundWorker: true)
        main.registerConcurrentWorker(worker, configId: UUID())
        main.cancelAll()
        XCTAssertTrue(main.isCancellingAll)
        XCTAssertTrue(worker.isCancellingAll)
    }

    /// WIN-03: stopped but not ended yet, the movie stays busy.
    func test_stoppedParallelRun_staysActiveUntilItReallyEnds() {
        let main = TransferViewModel(), first = TransferViewModel(isBackgroundWorker: true), b = UUID()
        main.registerConcurrentWorker(first, configId: b)
        main.cancelAll(for: b)
        XCTAssertTrue(first.isCancellingAll)
        XCTAssertTrue(main.isTransferActive(for: b))
        XCTAssertTrue(main.runModel(for: b).isCancellingAll)
        main.finishConcurrentTransfer(configId: b, worker: first)
        XCTAssertFalse(main.isTransferActive(for: b))
    }

    func test_endOfAnOldRun_doesNotForgetTheNewOne() async {
        let main = TransferViewModel(), b = UUID()
        let old = TransferViewModel(isBackgroundWorker: true), new = TransferViewModel(isBackgroundWorker: true)
        main.registerConcurrentWorker(old, configId: b)
        main.registerConcurrentWorker(new, configId: b)
        main.finishConcurrentTransfer(configId: b, worker: old)
        XCTAssertTrue(main.isTransferActive(for: b))
        XCTAssertTrue(main.runModel(for: b) === new)
    }

    /// WIN-12, and the capacity bars: what the parallel run found reaches the main window.
    func test_endOfAParallelRun_handsOverWhatItProved() {
        let main = TransferViewModel(), worker = TransferViewModel(isBackgroundWorker: true), b = UUID()
        main.registerConcurrentWorker(worker, configId: b)
        worker.setVerifiedDestinations(["/dst"], for: b, jobBytes: 100)
        worker.alreadyBackedUp = AlreadyBackedUpInfo(sources: ["/s"], destinations: ["/dst"], fileCount: 1, date: Date())
        main.finishConcurrentTransfer(configId: b, worker: worker)
        XCTAssertEqual(main.alreadyBackedUp?.sources, ["/s"])
        XCTAssertNil(worker.alreadyBackedUp)
        XCTAssertEqual(main.verifiedDestinationsByConfig[b], ["/dst"])
        XCTAssertEqual(main.heldBytes(for: b), ["/dst": 100])
    }

    /// WIN-04: names corrected for Netflix reach a run that starts next to another one.
    func test_parallelRun_keepsTheCorrectedRollNames() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("parallel-\(UUID().uuidString)")
        let card = tmp.appendingPathComponent("A 001#"), dest = tmp.appendingPathComponent("SSD")
        try fm.createDirectory(at: card, withIntermediateDirectories: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        try Data(repeating: 7, count: 4096).write(to: card.appendingPathComponent("C0001.MOV"))

        let main = TransferViewModel()
        main.activeConfigId = UUID()
        main.isTransferring = true
        var config = BackupConfiguration()
        config.sourcePaths = [card.path]
        config.destinationPaths = [dest.path]
        config.copyFolderContents = false
        config.logEnabled = false
        config.reportEnabled = false
        await main.startTransfer(config: config, rollNameFallbacks: [card.path: "A001_FIXED"])
        XCTAssertTrue(main.isTransferActive(for: config.id))
        for _ in 0..<1000 where main.isTransferActive(for: config.id) {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertFalse(main.isTransferActive(for: config.id))
        let written = (fm.enumerator(atPath: dest.path)?.allObjects as? [String] ?? []).filter { $0.hasSuffix("C0001.MOV") }
        XCTAssertEqual(written, ["A001_FIXED/C0001.MOV"])
        XCTAssertEqual(status(main, dest.path, config.id), .done)
    }

    /// VER-13: a locked card refuses the seal; the backup is complete all the same.
    func test_lockedCard_isStillKnownAsBackedUp() async throws {
        let fm = FileManager.default
        let card = fm.temporaryDirectory.appendingPathComponent("locked-\(UUID().uuidString)")
        try fm.createDirectory(at: card, withIntermediateDirectories: true)
        try Data(repeating: 7, count: 64).write(to: card.appendingPathComponent("C0001.MOV"))
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: card.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: card.path)
            try? fm.removeItem(at: card)
        }
        do {
            try await CardSealService.seal(source: card, preset: nil, destinationsVerified: ["/d"], mhlRef: nil)
            XCTFail("a locked card cannot be written to")
        } catch {}
        let locked = await CardSealService.evaluate(source: card)
        XCTAssertEqual(locked, .sealed)
        XCTAssertTrue(CardSealService.sealIsOnlyInMemory(source: card))

        // Unlocked with a new clip: no longer backed up.
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: card.path)
        try Data(repeating: 8, count: 64).write(to: card.appendingPathComponent("C0002.MOV"))
        let changed = await CardSealService.evaluate(source: card)
        XCTAssertEqual(changed, .broken(added: ["C0002.MOV"], missing: [], modified: []))
        try await CardSealService.seal(source: card, preset: nil, destinationsVerified: ["/d"], mhlRef: nil)
        XCTAssertFalse(CardSealService.sealIsOnlyInMemory(source: card))
    }
}
