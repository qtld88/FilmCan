import XCTest
@testable import FilmCan

/// Stop during the preparation changes nothing about a card's folder, and what a repair
/// sees of the card's health is kept.
@MainActor
final class StopAndRepairHealthTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("stopprep-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? fm.removeItem(at: tmp)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }

    private func write(_ rel: String) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((0..<40_000).map { _ in UInt8.random(in: 0...255) }).write(to: url(rel))
    }

    /// A drive that already holds a roll "CARD" made from another card.
    private func sceneWithAnotherCardsRoll() throws -> URL {
        try write("CARD/b.mov"); try write("d/CARD/a.mov")
        let roll = url("d/CARD").path
        RollIdentityStore.write(RollIdentity(volumeUUID: "CARD-1", volumeName: "CARD",
                                             sourcePath: "/Volumes/CARD", lastSeen: Date()), rollFolder: roll)
        return RollIdentityStore.sidecarURL(rollFolder: roll)
    }

    func test_stopBeforeTheCopy_leavesTheOtherCardsIdentity() async throws {
        let sidecar = try sceneWithAnotherCardsRoll()
        var cfg = FanOutCopier.Configuration(
            sources: [url("CARD").path],
            destinations: [DestWriter.Config(destPath: url("d").path, displayName: "d", verifyMode: .fast,
                                             requiresFullFsync: false, chunkSize: nil)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false)
        cfg.shouldCancel = { true }
        cfg.rollIdentityHandler = { _ in true }
        do {
            _ = try await FanOutCopier(config: cfg).run()
            XCTFail("a stopped preparation ends as a cancellation")
        } catch is CancellationError {
        }
        XCTAssertTrue(try String(contentsOf: sidecar, encoding: .utf8).contains("CARD-1"))
    }

    func test_stopBeforeTheCopy_isAUserCancelForEveryDrive() async throws {
        let sidecar = try sceneWithAnotherCardsRoll()
        try fm.createDirectory(at: url("e"), withIntermediateDirectories: true)
        var movie = BackupConfiguration()
        movie.sourcePaths = [url("CARD").path]
        movie.destinationPaths = [url("d").path, url("e").path]
        movie.logEnabled = false
        movie.reportEnabled = false
        movie.engineOptions.verificationMode = .fast
        let vm = TransferViewModel(isBackgroundWorker: true)
        // Stop answers the roll question by itself: nobody is there to click.
        vm._testAdjustConfig = {
            $0.shouldCancel = { true }
            $0.rollIdentityHandler = { _ in true }
        }
        await vm.startTransfer(config: movie)

        XCTAssertEqual(vm.results.count, 2)
        for result in vm.results {
            XCTAssertFalse(result.success)
            XCTAssertEqual(result.errorMessage, DestFailureReason.userCancel.displayMessage)
            XCTAssertNil(result.alertMessage)
        }
        XCTAssertTrue(try String(contentsOf: sidecar, encoding: .utf8).contains("CARD-1"))
    }

    private func prompt(_ recommendation: RollIdentityRecommendation) -> RollIdentityPrompt {
        RollIdentityPrompt(rollName: "A", recommendation: recommendation, sourceVolumeName: "A",
                           recordedVolumeName: "A", recordedLastSeen: nil, proposedNewName: "A-2")
    }

    func test_promptAfterClose_neverResumesForAnotherCard() async {
        let coordinator = DuplicatePromptCoordinator()
        coordinator.close()
        let resume = await coordinator.resolveRollIdentity(prompt: prompt(.newCard))
        XCTAssertFalse(resume)
    }

    func test_pendingPromptAnsweredByStop_neverResumesForAnotherCard() async throws {
        let coordinator = DuplicatePromptCoordinator()
        let asked = prompt(.newCard)
        let answer = Task { await coordinator.resolveRollIdentity(prompt: asked) }
        for _ in 0..<200 where coordinator.activeRollIdentityPrompt == nil {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        coordinator.close()
        let resume = await answer.value
        XCTAssertFalse(resume)
    }

    func test_healthOfTwoReadingsOfACard_isSummed() {
        var first = SourceHealth()
        first.retriedReads = 1
        first.note(file: "a.mov")
        var second = SourceHealth()
        second.retriedReads = 2
        second.slowReads = 3
        second.failedReads = 4
        second.spotMismatches = 5
        second.filesReadDifferently = 6
        second.disconnected = true
        second.moreFiles = true
        second.note(file: "b.mov")
        first.add(second)
        XCTAssertEqual(first.retriedReads, 3)
        XCTAssertEqual(first.slowReads, 3)
        XCTAssertEqual(first.failedReads, 4)
        XCTAssertEqual(first.spotMismatches, 5)
        XCTAssertEqual(first.filesReadDifferently, 6)
        XCTAssertTrue(first.disconnected)
        XCTAssertTrue(first.moreFiles)
        XCTAssertEqual(first.files, ["a.mov", "b.mov"])
    }
}
