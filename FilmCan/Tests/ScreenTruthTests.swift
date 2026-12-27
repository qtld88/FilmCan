import XCTest
import SwiftUI
@testable import FilmCan

/// The screens and the help say what FilmCan really does.
@MainActor
final class ScreenTruthTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        tmp = fm.temporaryDirectory.appendingPathComponent("truth-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? fm.removeItem(at: tmp) }

    private func row(_ id: String, _ status: DestStatus, done: Int64 = 0) -> DestProgress {
        var r = DestProgress(id: id, displayName: id, status: status, bytesTotal: 100, verifyMode: .off)
        r.bytesCompleted = done
        return r
    }
    private func result(_ dest: String, success: Bool, _ reason: DestFailureReason? = nil) -> TransferResult {
        var r = TransferResult(configurationName: "", destination: dest, startTime: Date(), success: success)
        r.errorMessage = reason?.displayMessage
        r.destinationResults = [DestResult(destinationPath: dest, displayName: dest, success: success, failureReason: reason)]
        return r
    }

    // MARK: Drives

    func test_afterStop_everyDriveSaysStopped() {
        let rows = [row("a", .failed(.userCancel)), row("b", .active, done: 40), row("c", .complete)]
        let ended = TransferViewModel.rows(rows, endedAs: [
            DestResult(destinationPath: "a", displayName: "a", success: false, failureReason: .userCancel),
            DestResult(destinationPath: "b", displayName: "b", success: false, failureReason: .userCancel),
            DestResult(destinationPath: "c", displayName: "c", success: true)])
        XCTAssertEqual(ended.map(\.status), [.failed(.userCancel), .failed(.userCancel), .complete])
        XCTAssertEqual(ended[1].bytesCompleted, 40)
    }

    func test_oneDriveAfterTheOther_theNextOneWaits() {
        var rows = TransferViewModel.rowsInTurn([row("a", .preparing), row("b", .preparing)], starting: "a")
        XCTAssertEqual(rows.map(\.status), [.preparing, .pending])
        rows[0].status = .complete
        rows = TransferViewModel.rowsInTurn(rows, starting: "b")
        XCTAssertEqual(rows.map(\.status), [.complete, .preparing])
    }

    func test_oneDriveAfterTheOther_theTabBarMovesFromTheFirst() {
        let p = TransferProgress()
        p.isRunning = true
        p.perDestProgress = [row("a", .active, done: 50), row("b", .pending)]
        XCTAssertEqual(p.jobFraction, 0, accuracy: 0.001)
        p.copiesInTurn = true
        XCTAssertEqual(p.jobFraction, 0.25, accuracy: 0.001)
        p.perDestProgress = [row("a", .complete, done: 100), row("b", .active, done: 50)]
        XCTAssertEqual(p.jobFraction, 0.75, accuracy: 0.001)
        p.resetProgress()
        XCTAssertFalse(p.copiesInTurn)
    }

    func test_noRibbonGoesToADriveThatIsNotThere() {
        func node(_ total: Int64?) -> FlowLinkView.FlowNode {
            .init(id: "d", name: "d", sizeBytes: 0, totalBytes: total, availableBytes: 0)
        }
        XCTAssertFalse(FlowLinkView.drawsRibbon(to: node(nil)))
        XCTAssertFalse(FlowLinkView.drawsRibbon(to: node(0)))
        XCTAssertTrue(FlowLinkView.drawsRibbon(to: node(10)))
    }

    func test_theStripesFollowTheColourChosenInSettings() {
        XCTAssertEqual(FCCapacity.alreadyThere, FilmCanTheme.brandGreen)
        let key = "appearanceSuccessHex", before = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(before, forKey: key) }
        UserDefaults.standard.set("#123456", forKey: key)
        XCTAssertEqual(FCCapacity.alreadyThere, FilmCanTheme.brandGreen)
    }

    // MARK: Endings

    func test_quickCopyTitle_saysHowItEnded() {
        let ok = result("a", success: true), bad = result("b", success: false, .full), stop = result("c", success: false, .userCancel)
        XCTAssertEqual(QuickCopyProgressView.endTitle([]), L("Finished"))
        XCTAssertEqual(QuickCopyProgressView.endTitle([ok]), L("Finished"))
        XCTAssertEqual(QuickCopyProgressView.endTitle([bad]), L("Failed"))
        XCTAssertEqual(QuickCopyProgressView.endTitle([stop]), L("Stopped"))
        XCTAssertEqual(QuickCopyProgressView.endTitle([stop, bad]), L("Failed"))
        XCTAssertEqual(QuickCopyProgressView.endTitle([ok, bad]), L("Finished, not on every drive"))
    }

    func test_aStoppedRun_isNotAFailedOne_inHistory() throws {
        func entry(_ results: [TransferResultRecord]) -> TransferHistoryEntry {
            TransferHistoryEntry(configId: nil, configName: "", startedAt: Date(), endedAt: Date(),
                                 success: results.allSatisfy(\.success), sources: [], destinations: [], results: results,
                                 options: TransferOptionsSnapshot(config: BackupConfiguration(), presetName: nil))
        }
        let stopped = TransferResultRecord(from: result("a", success: false, .userCancel))
        let failed = TransferResultRecord(from: result("b", success: false, .full))
        let good = TransferResultRecord(from: result("c", success: true))
        XCTAssertTrue(entry([stopped, good]).wasStopped)
        XCTAssertFalse(entry([stopped, failed]).wasStopped)
        XCTAssertFalse(entry([good]).wasStopped)

        let back = try JSONDecoder().decode(TransferResultRecord.self, from: JSONEncoder().encode(stopped))
        XCTAssertTrue(back.wasStopped)
        // An entry written before the reason was kept.
        var old = failed
        old.errorMessage = "Cancelled by user"
        XCTAssertTrue(old.wasStopped)
    }

    // MARK: Sentences

    func test_theRunSentence_followsTheChoiceForExistingFiles() {
        func text(_ p: OrganizationPreset.DuplicatePolicy) -> String {
            RunSubtitle.text(sourceCount: 1, driveCount: 1, newFoldersPerDrive: [0], isRunning: false, duplicatePolicy: p)
        }
        XCTAssertEqual(text(.skip), L("Into existing folders: files already there are skipped"))
        XCTAssertEqual(text(.verify), text(.ask))
        XCTAssertEqual(Set([text(.skip), text(.overwrite), text(.increment), text(.ask)]).count, 4)
    }

    func test_whyTheMarkIsNotOnTheCard() {
        func why(_ code: CocoaError.Code) -> CardSealService.UnwrittenReason { .init(CocoaError(code)) }
        XCTAssertEqual(why(.fileWriteOutOfSpace), .full)
        XCTAssertEqual(why(.fileWriteVolumeReadOnly), .locked)
        XCTAssertEqual(why(.fileWriteNoPermission), .locked)
        XCTAssertEqual(why(.fileWriteUnknown), .other)
        let nested = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteUnknown.rawValue,
                             userInfo: [NSUnderlyingErrorKey: POSIXError(.ENOSPC)])
        XCTAssertEqual(CardSealService.UnwrittenReason(nested), .full)
        XCTAssertEqual(CardSealService.UnwrittenReason(POSIXError(.EROFS)), .locked)
        XCTAssertEqual(Set(CardSealService.UnwrittenReason.allCases.map(\.sentence)).count, 3)
    }

    /// What the help says about names and patterns is what the code does.
    func test_theHelpAboutNamesAndPatterns_isTrue() throws {
        XCTAssertFalse(FilmDriveDetector.matches("SOUND_01", pattern: "SOUND"))
        XCTAssertTrue(FilmDriveDetector.matches("sound", pattern: "SOUND"))
        XCTAssertTrue(FilmDriveDetector.matches("SOUND_01", pattern: "SOUND*"))

        for name in ["A001.mov", "A001.wav", "B001.mov"] { try Data([1]).write(to: tmp.appendingPathComponent(name)) }
        var preset = OrganizationPreset()
        preset.copyOnlyPatterns = ["*.mov"]
        func names() -> Set<String> { Set(FileEnumerator.walk(sources: [tmp.path], preset: preset).entries.map(\.relativePath)) }
        XCTAssertEqual(names(), ["A001.mov", "B001.mov"])
        preset.includePatterns = ["A*"]
        XCTAssertEqual(names(), ["A001.mov", "A001.wav"], "Include decides alone")
    }

    // MARK: Test of 2026-12-27

    /// A stop is the user's choice: the same orange stop sign everywhere, never the red of a failure.
    func test_aStop_isNeverShownAsAFailure() {
        XCTAssertEqual(FanOutProgressBar.fillColor(.failed(.userCancel)), FilmCanTheme.brandOrange)
        XCTAssertEqual(FanOutProgressBar.fillColor(.failed(.verify)), FilmCanTheme.brandRed)
        let badge = InlineFanOutProgress.failureBadge(.userCancel)
        XCTAssertEqual(badge.icon, "stop.circle.fill")
        XCTAssertEqual(badge.color, FilmCanTheme.brandOrange)
        XCTAssertEqual(InlineFanOutProgress.failureBadge(.verify).color, FilmCanTheme.dangerText)

        let vm = TransferViewModel()
        vm.results = [result("/a", success: false, .userCancel), result("/b", success: false, .verify)]
        func shown(_ d: String) -> TransferViewModel.DestinationPresentation.Status {
            vm.destinationPresentation(for: d, configId: nil, progress: TransferProgress()).status
        }
        XCTAssertEqual(shown("/a"), .paused)
        XCTAssertEqual(shown("/b"), .failed)

        func tone(_ r: TransferResult) -> QuickCopyResultText.Tone {
            QuickCopyResultText.of(r, verification: .fast, unreadableNote: nil).tone
        }
        XCTAssertEqual(tone(vm.results[0]), .warning)
        XCTAssertEqual(tone(vm.results[1]), .danger)
    }

    func test_theTabAndTheHistoryFrame_ofAStoppedBackup_areOrange() {
        func entry(_ r: TransferResult) -> TransferHistoryEntry {
            TransferHistoryEntry(configId: nil, configName: "", startedAt: Date(), endedAt: Date(),
                                 success: r.success, sources: [], destinations: [r.destination],
                                 results: [TransferResultRecord(from: r)],
                                 options: TransferOptionsSnapshot(config: BackupConfiguration(), presetName: nil))
        }
        let stopped = entry(result("/a", success: false, .userCancel))
        let failed = entry(result("/a", success: false, .verify))
        XCTAssertEqual(MovieTabStatus.of(stopped).icon, "stop.circle.fill")
        XCTAssertEqual(MovieTabStatus.of(stopped).color, FilmCanTheme.brandOrange)
        XCTAssertEqual(MovieTabStatus.of(failed).color, FilmCanTheme.brandRed)
        XCTAssertEqual(stopped.undoneColor, FilmCanTheme.brandOrange)
        XCTAssertEqual(failed.undoneColor, FilmCanTheme.brandRed)
    }

    /// A drive that refuses the file is plugged in: checking the cables is no advice.
    func test_aRefusedWrite_isNotBlamedOnTheCables() {
        for error in [DestWriter.WriterError.createFailed(errno: EACCES), .finalizeFailed(errno: EPERM)] {
            let reason = FanOutCopier.writeFailure(error, sourceName: "a.mov", destPath: tmp.path).reason
            XCTAssertTrue(reason.nextStep?.hasPrefix("FilmCan is not allowed to write") == true, reason.nextStep ?? "nil")
            XCTAssertTrue(reason.displayMessage.contains("a.mov"))
        }
        let io = FanOutCopier.writeFailure(DestWriter.WriterError.createFailed(errno: EIO),
                                           sourceName: "a.mov", destPath: tmp.path).reason
        XCTAssertEqual(io.nextStep, L("Check that the card and the drive are connected, then run again."))
    }

    func test_newTexts_haveTheirChinese() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "zh-Hans", ofType: "lproj"))
        let zh = try XCTUnwrap(Bundle(path: path))
        let advice = try XCTUnwrap(DestFailureReason.notAllowed("x").nextStep)
        for key in ["Movie %@", "Last backup was stopped", advice] {
            XCTAssertNotEqual(zh.localizedString(forKey: key, value: "-", table: nil), "-", key)
        }
    }
}
