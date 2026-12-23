import XCTest
@testable import FilmCan

@MainActor
final class ExplodeFanOutResultTests: XCTestCase {

    func test_explodeFanOutResult_producesOneRecordPerDest() {
        let vm = TransferViewModel()
        let now = Date()

        var dr1 = DestResult(destinationPath: "/Volumes/CARD_A", displayName: "CARD_A")
        dr1.success = true
        dr1.filesTransferred = 10
        dr1.bytesTransferred = 1_000_000
        dr1.mhlPath = "/Volumes/CARD_A/.filmcan/hashlists/SRC.mhl"
        dr1.verifyMode = .paranoid

        var dr2 = DestResult(destinationPath: "/Volumes/CARD_B", displayName: "CARD_B")
        dr2.success = false
        dr2.filesTransferred = 3
        dr2.bytesTransferred = 300_000
        dr2.failureReason = .verify
        dr2.verifyMode = .paranoid

        var fanOut = TransferResult(
            configurationName: "MyConfig",
            destination: dr1.destinationPath,
            startTime: now,
            endTime: now.addingTimeInterval(10),
            success: false
        )
        fanOut.destinationResults = [dr1, dr2]

        let exploded = vm.explodeFanOutResult(fanOut, configName: "MyConfig")

        XCTAssertEqual(exploded.count, 2)

        let r1 = exploded[0]
        XCTAssertEqual(r1.destination, "/Volumes/CARD_A")
        XCTAssertTrue(r1.success)
        XCTAssertNil(r1.errorMessage)
        XCTAssertEqual(r1.hashListPath, "/Volumes/CARD_A/.filmcan/hashlists/SRC.mhl")
        XCTAssertTrue(r1.wasVerified)
        XCTAssertEqual(r1.destinationResults.count, 1)
        XCTAssertEqual(r1.destinationResults[0].destinationPath, "/Volumes/CARD_A")

        let r2 = exploded[1]
        XCTAssertEqual(r2.destination, "/Volumes/CARD_B")
        XCTAssertFalse(r2.success)
        XCTAssertNotNil(r2.errorMessage)
        XCTAssertFalse(r2.wasVerified)
        XCTAssertEqual(r2.destinationResults.count, 1)
        XCTAssertEqual(r2.destinationResults[0].destinationPath, "/Volumes/CARD_B")
    }

    // A clean copy+verify whose manifest failed to seal must stay success=true with
    // NO error, but surface a non-fatal warning carrying the seal reason.
    func test_explodeFanOutResult_manifestUnsealedSurfacesWarningNotFailure() {
        let vm = TransferViewModel()
        let now = Date()

        var dr = DestResult(destinationPath: "/Volumes/CARD_A", displayName: "CARD_A")
        dr.success = true
        dr.filesTransferred = 5
        dr.bytesTransferred = 500_000
        dr.verifyMode = .paranoid
        dr.manifestUnsealedReason = "disk full"

        var fanOut = TransferResult(
            configurationName: "Cfg", destination: dr.destinationPath,
            startTime: now, endTime: now, success: true)
        fanOut.destinationResults = [dr]

        let r = vm.explodeFanOutResult(fanOut, configName: "Cfg")[0]
        XCTAssertTrue(r.success, "Manifest seal failure must not fail the destination")
        XCTAssertNil(r.errorMessage)
        let warning = try? XCTUnwrap(r.warningMessage)
        XCTAssertNotNil(warning)
        XCTAssertTrue(warning?.contains("disk full") == true,
                      "Warning should carry the seal reason")
        XCTAssertTrue(warning?.contains("safe") == true,
                      "Warning should reassure the footage is safe")
    }

    func test_explodeFanOutResult_noWarningWhenManifestSealed() {
        let vm = TransferViewModel()
        var dr = DestResult(destinationPath: "/Volumes/X", displayName: "X")
        dr.success = true
        var fanOut = TransferResult(
            configurationName: "Cfg", destination: "/Volumes/X",
            startTime: Date(), endTime: Date(), success: true)
        fanOut.destinationResults = [dr]
        XCTAssertNil(vm.explodeFanOutResult(fanOut, configName: "Cfg")[0].warningMessage)
    }

    func test_explodeFanOutResult_preservesTimestamps() {
        let vm = TransferViewModel()
        let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let end = Date(timeIntervalSinceReferenceDate: 1_000_060)

        var dr = DestResult(destinationPath: "/Volumes/X", displayName: "X")
        dr.success = true
        dr.bytesTransferred = 512
        dr.verifyMode = .fast

        var fanOut = TransferResult(
            configurationName: "Cfg",
            destination: "/Volumes/X",
            startTime: start,
            endTime: end,
            success: true
        )
        fanOut.destinationResults = [dr]

        let exploded = vm.explodeFanOutResult(fanOut, configName: "Cfg")
        XCTAssertEqual(exploded[0].startTime, start)
        XCTAssertEqual(exploded[0].endTime, end)
    }

    // MARK: - QA 2026-12-10 (#8 B1, #12)

    func test_failedDest_neverGetsSafeAndVerifiedWarning() {
        let vm = TransferViewModel()
        var dr = DestResult(destinationPath: "/Volumes/SHUTTLE_B", displayName: "SHUTTLE_B")
        dr.success = false
        dr.failureReason = .ioError("The file couldn't be saved.")
        dr.manifestUnsealedReason = "No such file or directory"
        var fanOut = TransferResult(configurationName: "M", destination: dr.destinationPath,
                                    startTime: Date(), endTime: Date(), success: false)
        fanOut.destinationResults = [dr]
        let r = vm.explodeFanOutResult(fanOut, configName: "M")[0]
        XCTAssertNil(r.warningMessage, "a failed destination is never 'safe and hash-verified'")
        XCTAssertFalse(r.success)
    }

    func test_failureCause_ioFailureWinsOverVerifyLabel() {
        XCTAssertEqual(DestResultBuilder.failureCause(failures: [.ioError("gone")], verificationFailed: true,
                                                      destPath: "/tmp/x", exists: { _ in true }),
                       .ioError("gone"))
    }

    func test_failureCause_verifyOnlyKeepsVerifyLabel() {
        XCTAssertEqual(DestResultBuilder.failureCause(failures: [], verificationFailed: true,
                                                      destPath: "/tmp/x", exists: { _ in true }),
                       .verify)
    }

    func test_failureCause_driveGoneSaysDisconnected() {
        XCTAssertEqual(DestResultBuilder.failureCause(failures: [], verificationFailed: true,
                                                      destPath: "/Volumes/SHUTTLE_B/m12", exists: { _ in false }),
                       .driveDisconnected("SHUTTLE_B"))
    }

    func test_builder_failedDestDropsUnsealedReason() {
        var b = DestResultBuilder(destPath: "/tmp/x", displayName: "x", verifyMode: .paranoid)
        b.markManifestUnsealed("disk gone")
        b.markVerificationFailed()
        XCTAssertNil(b.build().manifestUnsealedReason)
    }

    // MARK: - QA 2026-12-10 #20a, #6, #8: run errors and totals

    func test_runError_oneResultPerDestination_spaceErrorOnItsDrive() {
        let err = FanOutCopier.Error.insufficientSpace(destPath: "/Volumes/TINY_SSD/m16",
                                                       available: 1_680_000_000, required: 3_410_000_000)
        let rs = TransferViewModel.failedRunResults(
            error: err, configName: "M",
            destinations: ["/Volumes/BKP_HFS/QA/m16", "/Volumes/TINY_SSD/m16"], startedAt: Date())
        XCTAssertEqual(rs.map(\.destination), ["/Volumes/BKP_HFS/QA/m16", "/Volumes/TINY_SSD/m16"])
        XCTAssertTrue(rs.allSatisfy { !$0.success })
        XCTAssertTrue(rs[1].errorMessage!.contains("\"TINY_SSD\""), rs[1].errorMessage!)
        XCTAssertTrue(rs[0].errorMessage!.hasPrefix("Not started"), rs[0].errorMessage!)
    }

    func test_runError_unnamedError_goesToEveryDestination() {
        let rs = TransferViewModel.failedRunResults(
            error: FanOutCopier.Error.noDestinations, configName: "M",
            destinations: ["/Volumes/A", "/Volumes/B"], startedAt: Date())
        XCTAssertEqual(rs.count, 2)
        XCTAssertTrue(rs.allSatisfy { $0.errorMessage == FanOutCopier.Error.noDestinations.localizedDescription })
    }

    func test_runError_nestedDestinations_culpritIsLongestMatch() {
        let err = FanOutCopier.Error.destinationUnwritable("/Volumes/A/inner")
        let rs = TransferViewModel.failedRunResults(
            error: err, configName: "M", destinations: ["/Volumes/A", "/Volumes/A/inner"], startedAt: Date())
        XCTAssertTrue(rs[0].errorMessage!.hasPrefix("Not started"), rs[0].errorMessage!)
        XCTAssertFalse(rs[1].errorMessage!.hasPrefix("Not started"), rs[1].errorMessage!)
    }

    /// Sequential copy: one pass per drive, each with its own times. The Retry panel
    /// must see both drives, or it never has a sibling to repair from.
    func test_retryPanel_seesEveryPassOfASequentialRun() {
        func pass(_ path: String, ok: Bool, at t: TimeInterval) -> TransferResult {
            var dr = DestResult(destinationPath: path, displayName: path)
            dr.success = ok
            var r = TransferResult(configurationName: "M", destination: path,
                                   startTime: Date(timeIntervalSince1970: t),
                                   endTime: Date(timeIntervalSince1970: t + 5), success: ok)
            r.destinationResults = [dr]
            return r
        }
        let drs = DestinationListView.runDestResults([pass("/Volumes/A", ok: true, at: 0),
                                                      pass("/Volumes/B", ok: false, at: 10)])
        XCTAssertEqual(drs.map(\.destinationPath), ["/Volumes/A", "/Volumes/B"])
        XCTAssertEqual(drs.map(\.success), [true, false])
    }

    /// Owner decision 2026-12-11: Fast reads the destination back too, so it counts
    /// as verified; Off never does.
    func test_explode_wasVerified_fastYes_offNo() {
        func exploded(_ mode: VerifyMode) -> TransferResult {
            var dr = DestResult(destinationPath: "/Volumes/A", displayName: "A")
            dr.success = true
            dr.verifyMode = mode
            var fanOut = TransferResult(configurationName: "M", destination: "/Volumes/A",
                                        startTime: Date(), endTime: Date(), success: true)
            fanOut.destinationResults = [dr]
            return TransferViewModel().explodeFanOutResult(fanOut, configName: "M")[0]
        }
        XCTAssertTrue(exploded(.fast).wasVerified)
        XCTAssertTrue(exploded(.paranoid).wasVerified)
        XCTAssertFalse(exploded(.off).wasVerified)
    }

    func test_explode_totalBytesIsPlannedTotal() {
        let vm = TransferViewModel()
        var dr = DestResult(destinationPath: "/Volumes/A", displayName: "A")
        dr.bytesTransferred = 5
        dr.bytesPlanned = 9
        var fanOut = TransferResult(configurationName: "M", destination: "/Volumes/A",
                                    startTime: Date(), endTime: Date(), success: false)
        fanOut.destinationResults = [dr]
        XCTAssertEqual(vm.explodeFanOutResult(fanOut, configName: "M")[0].totalBytes, 9)
    }

    /// QA 2026-12-11 #8: history kept the path of a list never written on a lost drive.
    func test_recordedHashListPath_failedDestWithoutFile_isNil() {
        XCTAssertNil(TransferViewModel.recordedHashListPath("/Volumes/GONE/a.mhl", success: false,
                                                             fileExists: { _ in false }))
        XCTAssertEqual(TransferViewModel.recordedHashListPath("/Volumes/B/a.mhl", success: false,
                                                               fileExists: { _ in true }), "/Volumes/B/a.mhl")
        XCTAssertEqual(TransferViewModel.recordedHashListPath("/Volumes/A/a.mhl", success: true,
                                                               fileExists: { _ in false }), "/Volumes/A/a.mhl")
        XCTAssertNil(TransferViewModel.recordedHashListPath(nil, success: true))
    }

    /// QA 2026-12-11 #9: a repaired destination's card stayed red.
    func test_repairedProgress_isCompleteAndFull() {
        var p = DestProgress(id: "/Volumes/B/r8", displayName: "r8")
        p.status = .failed(.ioError("I/O error"))
        p.failureReason = "I/O error"
        p.bytesTotal = 100
        p.bytesCompleted = 17
        p.verifyBytesTotal = 100
        p.verifyBytesCompleted = 10
        let r = TransferViewModel.repairedProgress(p)
        XCTAssertEqual(r.status, .complete)
        XCTAssertNil(r.failureReason)
        XCTAssertEqual(r.workFraction, 1)
        XCTAssertEqual(r.bytesCompleted, 100)
        XCTAssertEqual(r.verifyBytesCompleted, 100)
    }
}
