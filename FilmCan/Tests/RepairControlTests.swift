import XCTest
@testable import FilmCan

/// A repair from another drive: it checks the room first, can be stopped, leaves no hidden
/// file behind, and offers only the drives that are there.
@MainActor
final class RepairControlTests: XCTestCase {
    private var tmp: URL!
    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("repairctl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    private func drives(hash wrong: String? = nil) async throws -> (failed: DestResult, sibling: DestResult) {
        let good = tmp.appendingPathComponent("good"), bad = tmp.appendingPathComponent("bad")
        for url in [good, bad] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        let writer = try ASCMHLWriter(ascmhlDir: good.appendingPathComponent("ascmhl"), rollName: "good")
        for name in ["a.bin", "b.bin"] {
            let file = good.appendingPathComponent(name)
            let data = Data(repeating: 7, count: 100_000)
            try data.write(to: file)
            let hasher = try XCTUnwrap(XXH128StreamingHasher())
            hasher.update(data: data)
            try await writer.append(relPath: name, size: 100_000, hash: wrong ?? hasher.finalize().hexString, mtime: nil)
        }
        try await writer.seal()
        var sibling = DestResult(destinationPath: good.path, displayName: "good")
        sibling.success = true
        sibling.mhlPath = writer.manifestPath
        var failed = DestResult(destinationPath: bad.path, displayName: "bad")
        failed.success = false
        return (failed, sibling)
    }
    private func left(_ dest: DestResult) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: dest.destinationPath)) ?? []
    }

    func test_notEnoughRoom_writesNothing_andSaysWhy() async throws {
        let (failed, sibling) = try await drives()
        let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: sibling, availableBytes: { _ in 150_000 })
        XCTAssertNotNil(outcome.refusal)
        XCTAssertFalse(outcome.allOK)
        XCTAssertEqual(left(failed), [])
    }

    func test_whatIsAlreadyThere_needsNoRoom() async throws {
        let (failed, sibling) = try await drives()
        try FileManager.default.copyItem(atPath: sibling.destinationPath + "/a.bin", toPath: failed.destinationPath + "/a.bin")
        let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: sibling, availableBytes: { _ in 150_000 })
        XCTAssertNil(outcome.refusal)
        XCTAssertTrue(outcome.allOK)
    }

    func test_stop_copiesNothingMore() async throws {
        let (failed, sibling) = try await drives()
        let control = RepairControl(destination: failed.destinationPath)
        control.stop()
        let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: sibling, control: control)
        XCTAssertFalse(outcome.allOK)
        XCTAssertFalse(left(failed).contains { $0.hasSuffix(".bin") }, "\(left(failed))")
    }

    func test_copyThatFails_leavesNoHiddenFile() async throws {
        let (failed, sibling) = try await drives(hash: String(repeating: "0", count: 32))
        let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: sibling)
        XCTAssertFalse(outcome.allOK)
        XCTAssertFalse(left(failed).contains { $0.hasSuffix(".bin") }, "\(left(failed))")
    }

    /// Real drives 2026-12-27: a repaired drive still said "B005.MP4 did not pass the check. Run again".
    func test_afterARepair_theDriveNoLongerAsksToRunAgain() async throws {
        var (failed, sibling) = try await drives()
        failed.failureReason = .ioError("gone")
        failed.mismatchedFiles = ["a.bin"]
        failed.keptUnverifiedFiles = ["b.bin"]
        failed.historyNotes = ["A note that stays."]
        let vm = TransferViewModel()
        let run = TransferResult(configurationName: "m", destination: "", startTime: Date(), endTime: Date(), success: false,
                                 destinationResults: [failed, sibling])
        vm.results = vm.explodeFanOutResult(run, configName: "m")
        XCTAssertTrue(vm.results[0].warningMessage?.contains("a.bin") == true)

        let ok = await vm.repairFailedDest(failed: failed, sibling: sibling, choice: .fromSibling)

        XCTAssertTrue(ok)
        XCTAssertEqual(vm.results[0].warningMessage, "A note that stays.")
        XCTAssertEqual(vm.results[0].destinationResults[0].mismatchedFiles, [])
    }

    func test_onlyConnectedDrivesAreOffered_fastestFirst() {
        func drive(_ path: String, _ ok: Bool) -> DestResult {
            var d = DestResult(destinationPath: path, displayName: path); d.success = ok; return d
        }
        let failed = drive("/f", false)
        let found = FailedDestRetryPanel.siblings(
            of: failed, among: [failed, drive("/slow", true), drive("/gone", true), drive("/fast", true), drive("/bad", false)],
            isMounted: { $0 != "/gone" }, speed: { $0 == "/fast" ? 900 : 100 })
        XCTAssertEqual(found.map(\.destinationPath), ["/fast", "/slow"])
        XCTAssertEqual(RetryRepairSheet.Origin.preferred(sourceAvailable: false, drives: found), .drive("/fast"))
        XCTAssertEqual(RetryRepairSheet.Origin.preferred(sourceAvailable: true, drives: found), .source)
        XCTAssertNil(RetryRepairSheet.Origin.preferred(sourceAvailable: false, drives: []))
    }

    // MARK: What stays on screen

    private func failedResult(_ destination: String) -> TransferResult {
        TransferResult(configurationName: "M", destination: destination, startTime: Date(), endTime: Date(), success: false)
    }

    func test_refreshDrives_keepsAFailure_butClearsASuccess() {
        let vm = TransferViewModel(), movie = UUID()
        vm.activeConfigId = movie
        vm.lastRunConfigId = movie
        vm.results = [failedResult("/d")]
        vm.clearLastRun(for: movie, keepingFailures: true)
        XCTAssertEqual(vm.results.count, 1)
        vm.clearLastRun(for: movie)
        XCTAssertEqual(vm.results.count, 0)
    }

    func test_anotherDriveAtTheSamePlace_getsNoCreditOfTheFirst() {
        let vm = TransferViewModel(), movie = UUID()
        vm.noteDrive("ONE", at: "/Volumes/BK/x")
        vm.verifiedDestinationsByConfig[movie] = ["/Volumes/BK/x", "/Volumes/OTHER"]
        vm.noteDrive("ONE", at: "/Volumes/BK/x")
        XCTAssertEqual(vm.verifiedDestinationsByConfig[movie]?.count, 2)
        vm.noteDrive("TWO", at: "/Volumes/BK/x")
        XCTAssertEqual(vm.verifiedDestinationsByConfig[movie], ["/Volumes/OTHER"])
    }

    // MARK: The unreadable-items question

    private func wait(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(condition())
    }

    func test_unreadableItems_areAskedOnce_forAllDrives() async {
        let vm = TransferViewModel()
        async let first = vm.resolveUnreadable(paths: ["/c/a", "/c/b"])
        await wait { !vm.pendingUnreadableFiles.isEmpty }
        vm.resolveUnreadable(proceed: true)
        let answer = await first
        XCTAssertTrue(answer)
        let second = await vm.resolveUnreadable(paths: ["/c/a", "/c/b"])
        XCTAssertTrue(second)
        XCTAssertTrue(vm.pendingUnreadableFiles.isEmpty)
    }

    func test_cancelAtTheUnreadableQuestion_stopsEveryDrive() async {
        let vm = TransferViewModel()
        async let first = vm.resolveUnreadable(paths: ["/c/a"])
        await wait { !vm.pendingUnreadableFiles.isEmpty }
        vm.resolveUnreadable(proceed: false)
        let answer = await first
        XCTAssertFalse(answer)
        XCTAssertTrue(vm.isCancellingAll)
    }

    func test_promptLine_namesTheMovieAndTheCard() {
        let cards = PromptMovieLine.cards(holding: ["/Volumes/A001/x.mov", LeftOutItem.link("/Volumes/A002/l")],
                                          among: ["/Volumes/A001", "/Volumes/A002", "/Volumes/A00"])
        XCTAssertEqual(cards, ["A001", "A002"])
        XCTAssertEqual(PromptMovieLine.text(movie: "Film", cards: ["A001"]), "Film · A001")
        XCTAssertNil(PromptMovieLine.text(movie: "", cards: []))
    }
}
