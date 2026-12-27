import XCTest
@testable import FilmCan

/// Reports, history and messages never call safe what was not copied or not proved.
@MainActor
final class ReportHonestyTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("honesty-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws {
        for case let p as String in fm.enumerator(atPath: tmp.path) ?? .init() { chmod(tmp.appendingPathComponent(p).path, 0o755) }
        try? fm.removeItem(at: tmp)
    }
    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func random(_ n: Int) -> Data { var d = Data(count: n); d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }; return d }
    private func write(_ rel: String, _ n: Int = 40_000) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        try random(n).write(to: url(rel))
    }
    private func movie(_ dests: [String], cards: [String] = ["cards/A001"]) throws -> BackupConfiguration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var c = BackupConfiguration()
        c.sourcePaths = cards.map { url($0).path }; c.destinationPaths = dests.map { url($0).path }
        c.logEnabled = false; c.reportEnabled = false; c.engineOptions.verificationMode = .fast
        return c
    }
    private func run(_ c: BackupConfiguration) async -> TransferViewModel {
        let vm = TransferViewModel(isBackgroundWorker: true); await vm.startTransfer(config: c); return vm
    }
    private func answeringYes(_ vm: TransferViewModel) -> Task<Void, Never> {
        Task { while !Task.isCancelled {
            if !vm.pendingUnreadableFiles.isEmpty { vm.resolveUnreadable(proceed: true) }
            try? await Task.sleep(nanoseconds: 10_000_000)
        } }
    }

    // MARK: A report made after the fact

    private func recreate(_ copy: CatalogCopy, ledger: [String], rechecked: [String: String?],
                          rollFiles: [CatalogFile] = []) -> BackupReport {
        var sums = ReportRecreation.Checksums()
        sums.byRelPath = ["A.MOV": .init(hash: "aa", size: 10), "B.MOV": .init(hash: "bb", size: 10)]
        let roll = CatalogRoll(configId: nil, projectName: "P", shootDay: "", rollName: "A001", mediaKind: .camera,
                               sourceVolumeUUID: nil, sourcePath: "/x", firstBackedUp: Date(), files: rollFiles, copies: [])
        return ReportRecreation.build(roll: roll, copy: copy, rollFolder: url("none").path,
            filesOnDisk: [CatalogFile(relPath: "A.MOV", size: 10), CatalogFile(relPath: "B.MOV", size: 10)],
            checksums: sums, rechecked: rechecked, unverified: UnverifiedLedger(names: Set(ledger)),
            now: Date(), appVersion: "1")
    }
    private func catalogCopy(verified: Bool = true) -> CatalogCopy {
        CatalogCopy(destVolumeUUID: nil, destVolumeName: "S", rollFolderPath: "/x", verified: verified, date: Date())
    }

    func test_recreatedReport_saysThatARereadFileWrittenUncheckedDiffers() throws {
        let r = try XCTUnwrap(recreate(catalogCopy(), ledger: ["B.MOV"],
                                       rechecked: ["A.MOV": "aa", "B.MOV": "damaged"]).recreated)
        XCTAssertEqual(r.recheck?.mismatched, 1)
        XCTAssertTrue(r.hasProblems)
        XCTAssertFalse(r.isFullyRechecked)
        XCTAssertFalse(recreate(catalogCopy(), ledger: ["B.MOV"], rechecked: ["A.MOV": "aa", "B.MOV": "damaged"]).success)
    }

    func test_recreatedReport_ofAFileWrittenUncheckedThatStillMatches_isNotGreen() throws {
        let report = recreate(catalogCopy(), ledger: ["B.MOV"], rechecked: ["A.MOV": "aa", "B.MOV": "bb"])
        let r = try XCTUnwrap(report.recreated)
        XCTAssertEqual(r.neverChecked, 1)
        XCTAssertFalse(r.hasProblems)
        XCTAssertFalse(r.isFullyRechecked)
        XCTAssertNil(report.rolls[0].clips.first { $0.relPath == "B.MOV" }?.checksum)
        XCTAssertTrue(r.statusText.contains("1 written with Verification Off"), r.statusText)
    }

    func test_recreatedReport_ofAnUnprovenCopy_isNotGreen() throws {
        var copy = catalogCopy(verified: false)
        copy.missingFiles = ["C.MOV"]
        let report = recreate(copy, ledger: [], rechecked: ["A.MOV": "aa", "B.MOV": "bb"])
        let r = try XCTUnwrap(report.recreated)
        XCTAssertFalse(r.isFullyRechecked && !r.hasProblems && report.success && r.missingFiles.isEmpty)
        XCTAssertEqual(r.lacking, ["C.MOV"])
        XCTAssertFalse(report.success)
        XCTAssertTrue(r.originalUnproven)
        XCTAssertTrue(r.statusText.contains("1 never copied to this drive"), r.statusText)
        let json = String(decoding: try BackupReportWriter.jsonData(report), as: UTF8.self)
        XCTAssertTrue(json.contains("C.MOV"), json)
    }

    func test_recreatedReport_overAnOlderTakeOfTheSameName_saysTheNewOneIsMissing() throws {
        var copy = catalogCopy()
        copy.missingFiles = ["B.MOV"]
        let report = recreate(copy, ledger: [], rechecked: ["A.MOV": "aa", "B.MOV": "bb"],
                              rollFiles: [CatalogFile(relPath: "A.MOV", size: 10), CatalogFile(relPath: "B.MOV", size: 99)])
        XCTAssertEqual(report.recreated?.lacking, ["B.MOV"])
        XCTAssertFalse(report.success)
        let same = recreate(copy, ledger: [], rechecked: ["A.MOV": "aa", "B.MOV": "bb"],
                            rollFiles: [CatalogFile(relPath: "B.MOV", size: 10)])
        XCTAssertEqual(same.recreated?.lacking, [])
    }

    // MARK: A clip refused because another one has its name

    func test_aRefusedClipWhoseNameDiffersByItsCase_leavesTheOlderFileWithoutProof() throws {
        try write("d/B001/c0001.mp4", 10)
        let root = url("cards/B001").path
        var dr = DestResult(destinationPath: url("d").path, displayName: "d", failureReason: .conflict, verifyMode: .fast)
        dr.plannedRollFolders = [root: url("d/B001").path]
        dr.rollFolders = [root: url("d/B001").path]
        dr.conflictFiles = [root: ["C0001.MP4"]]
        var result = TransferResult(configurationName: "", destination: url("d").path, startTime: Date(), success: false)
        result.destinationResults = [dr]
        let plan = RunPlan(files: [PlannedSourceFile(sourcePath: root + "/C0001.MP4", rootPath: root, relPath: "C0001.MP4",
                                                     size: 20, modified: 0, isDirectoryRoot: true)])
        let report = BackupReport.build(result: result, config: try movie(["d"], cards: ["cards/B001"]), plan: plan, appVersion: "1")
        XCTAssertEqual(report.rolls.flatMap(\.clips).map(\.note), [BackupReport.noteNameTaken])
    }

    func test_aClipRefusedForItsName_isNamedAsNotThere() async throws {
        try write("cards/A001/C0001.MP4", 10_000); try write("cards/B001/C0001.MP4", 20_000); try write("cards/B001/C0002.MP4", 20_000)
        var one = try movie(["d"]); one.copyFolderContents = true; one.duplicatePolicy = .skip
        let first = await run(one)
        var two = try movie(["d"], cards: ["cards/B001"]); two.copyFolderContents = true; two.duplicatePolicy = .skip
        let vm = await run(two)
        let result = try XCTUnwrap(vm.results.first)
        XCTAssertEqual(first.results.first?.success, true, "scene"); XCTAssertFalse(result.success, "scene")
        let root = url("cards/B001").path
        let plan = RunPlan(files: ["C0001.MP4", "C0002.MP4"].map {
            PlannedSourceFile(sourcePath: root + "/" + $0, rootPath: root, relPath: $0, size: 20_000, modified: 0, isDirectoryRoot: true)
        })
        let report = BackupReport.build(result: result, config: two, plan: plan, appVersion: "1")
        XCTAssertTrue(report.missingFiles.contains { $0.contains("C0001.MP4") }, "\(report.missingFiles)")
        let row = report.rolls.flatMap(\.clips).first { $0.relPath == "C0001.MP4" }
        XCTAssertNil(row?.checksum)
        XCTAssertEqual(row?.status, .noProof)
        XCTAssertEqual(report.filesDone, 1)
        XCTAssertTrue(result.errorMessage?.contains("C0001.MP4") == true, result.errorMessage ?? "-")
    }

    // MARK: One drive after the other

    func test_oneDriveRefused_theOtherKeepsItsPlan() async throws {
        try write("cards/A001/a.mov")
        try fm.createSymbolicLink(at: url("cards/A001/lien.mov"), withDestinationURL: url("cards/A001/a.mov"))
        var c = try movie(["d", "e"]); c.destinationCopyMode = .sequential
        chmod(url("e").path, 0o555)
        let vm = TransferViewModel(isBackgroundWorker: true), yes = answeringYes(vm); defer { yes.cancel() }
        await vm.startTransfer(config: c)
        let good = try XCTUnwrap(vm.results.first { $0.destination == url("d").path })
        XCTAssertTrue(good.success, "scene"); XCTAssertEqual(vm.results.filter { !$0.success }.count, 1, "scene")
        let last = try XCTUnwrap(Mirror(reflecting: vm).children.first { $0.label == "lastRun" }?.value as Any?, "scene")
        let lastRun = try XCTUnwrap(Mirror(reflecting: last).children.first?.value, "scene")
        let plan = Mirror(reflecting: lastRun).children.first { $0.label == "plan" }?.value as? RunPlan
        XCTAssertNotNil(plan)
        let report = BackupReport.build(result: good, config: c, plan: plan, appVersion: "1")
        XCTAssertFalse(report.verified)
        XCTAssertTrue(report.leftOut.contains { $0.contains("lien.mov") }, "\(report.leftOut)")
        let rolls = MediaCatalogStore.shared.rolls.filter { $0.configId == c.id }
        let copies = rolls.flatMap(\.copies)
        XCTAssertEqual(copies.count, 1, "only the drive that holds the card")

        // Retry is offered from a drive result, and a refused drive has none; asked anyway,
        // it still completes from the card with the run's plan.
        XCTAssertFalse(vm.results.flatMap(\.destinationResults).contains { $0.destinationPath == url("e").path })
        chmod(url("e").path, 0o755)
        let sibling = try XCTUnwrap(good.destinationResults.first)
        let repaired = await vm.repairFailedDest(failed: DestResult(destinationPath: url("e").path, displayName: "e"),
                                                 sibling: sibling, choice: .fromSource)
        XCTAssertTrue(repaired)
        XCTAssertTrue(fm.contentsEqual(atPath: url("cards/A001/a.mov").path, andPath: url("e/A001/a.mov").path))
    }

    func test_oneDriveRefused_theOtherIsCatalogedAsVerified_andTheCardIsNotMarked() async throws {
        try write("cards/A001/a.mov")
        var c = try movie(["d", "e"]); c.destinationCopyMode = .sequential
        chmod(url("e").path, 0o555)
        _ = await run(c)
        let copies = MediaCatalogStore.shared.rolls.filter { $0.configId == c.id }.flatMap(\.copies)
        XCTAssertEqual(copies.map(\.verified), [true])
        let state = await CardSealService.evaluate(source: url("cards/A001"))
        XCTAssertNotEqual(state, .sealed)
    }

    func test_oneDriveRefused_theOthersLogNamesWhatWasLeftOut() async throws {
        try write("cards/A001/a.mov")
        try fm.createSymbolicLink(at: url("cards/A001/lien.mov"), withDestinationURL: url("cards/A001/a.mov"))
        var c = try movie(["d", "e"]); c.destinationCopyMode = .sequential; c.logEnabled = true
        chmod(url("e").path, 0o555)
        let vm = TransferViewModel(isBackgroundWorker: true), yes = answeringYes(vm); defer { yes.cancel() }
        let known = Set(AppState.shared.storage.transferHistory.map(\.id))
        await vm.startTransfer(config: c)
        let entry = try XCTUnwrap(AppState.shared.storage.transferHistory.first { !known.contains($0.id) })
        let log = try XCTUnwrap(entry.results.first { $0.destination == url("d").path }?.logFilePath)
        let text = try String(contentsOfFile: log, encoding: .utf8)
        XCTAssertTrue(text.contains("lien.mov"), text)
    }

    // MARK: An alert on a run that copied nothing

    func test_anAlertOnARerun_isRecorded() async throws {
        try write("cards/A001/a.mov")
        var c = try movie(["d"])
        _ = await run(c)
        // The first run could not read a.mov again, and the card now reads something else.
        let ledger = NotRereadLedger.url(rollFolder: url("d/A001").path)
        try Data("{\"schemaVersion\":1,\"names\":[\"a.mov\"]}".utf8).write(to: ledger)
        let date = try XCTUnwrap(fm.attributesOfItem(atPath: url("cards/A001/a.mov").path)[.modificationDate] as? Date)
        try random(40_000).write(to: url("cards/A001/a.mov"))
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: url("cards/A001/a.mov").path)
        c.logEnabled = false
        let known = Set(AppState.shared.storage.transferHistory.map(\.id))
        let vm = await run(c)
        XCTAssertNil(vm.alreadyBackedUp)
        XCTAssertFalse(vm.results.isEmpty)
        XCTAssertNotNil(vm.results.first?.alertMessage)
        let entry = AppState.shared.storage.transferHistory.first { !known.contains($0.id) }
        XCTAssertNotNil(entry?.results.first?.alertMessage)
        XCTAssertEqual(entry?.results.first?.filesSkipped, 1)
    }

    // MARK: Quick Copy

    func test_quickCopy_saysThatTheCardIsFailing() async throws {
        let n = 6; for i in 1...n { try write("cards/A001/a\(i).mov", 3 << 20) }
        let c = try movie(["d"]); let src = url("cards/A001").path, dst = url("d/A001").path
        let watcher = Thread {
            var left = Set(1...n)
            while !left.isEmpty && !Thread.current.isCancelled {
                for i in left where access(dst + "/a\(i).mov", F_OK) == 0 { chmod(src + "/a\(i).mov", 0); left.remove(i) }
            }
        }
        watcher.start(); defer { watcher.cancel() }
        let vm = await run(c)
        let r = try XCTUnwrap(vm.results.first)
        XCTAssertTrue(r.success, "scene"); XCTAssertEqual(r.sourceHealth.values.map(\.verdict), [.unreliable], "scene")
        let text = QuickCopyResultText.of(r, verification: .fast, unreadableNote: nil)
        let shown = vm.sourceNotices(for: nil).values.map { $0.title + " " + $0.sentence }.joined(separator: " / ")
        XCTAssertTrue(shown.lowercased().contains("format") || shown.lowercased().contains("failing"), shown)
        XCTAssertNotEqual(text.tone, .good)
    }

    func test_quickCopy_isGreenOnlyWithoutAnyReserve() {
        var result = TransferResult(configurationName: "Ep01", destination: "/Volumes/DEST", startTime: Date(),
                                    endTime: Date(), success: true)
        func tone(_ note: String? = nil) -> QuickCopyResultText.Tone {
            QuickCopyResultText.of(result, verification: .fast, unreadableNote: note).tone
        }
        XCTAssertEqual(tone(), .good)
        XCTAssertEqual(tone("One folder was left out."), .warning)
        result.warningMessage = "The list was not written."
        XCTAssertEqual(tone(), .warning)
        result.alertMessage = "The card reads differently."
        XCTAssertEqual(tone(), .danger)
        XCTAssertEqual(QuickCopyResultText.alreadyBackedUp(warnings: []).tone, .good)
        XCTAssertEqual(QuickCopyResultText.alreadyBackedUp(warnings: ["Left out."]).tone, .warning)
    }

    // MARK: History

    func test_history_keepsWhatWasLeftOut() async throws {
        try write("cards/A001/a.mov")
        try fm.createSymbolicLink(at: url("cards/A001/OUBLIE.mov"), withDestinationURL: url("cards/A001/a.mov"))
        let c = try movie(["d"])
        let vm = TransferViewModel(isBackgroundWorker: true), yes = answeringYes(vm); defer { yes.cancel() }
        let known = Set(AppState.shared.storage.transferHistory.map(\.id))
        await vm.startTransfer(config: c)
        let e = try XCTUnwrap(AppState.shared.storage.transferHistory.first { !known.contains($0.id) }, "scene")
        let json = String(decoding: try JSONEncoder().encode(e.results), as: UTF8.self)
        XCTAssertTrue(e.success, "scene")
        XCTAssertTrue(json.contains("OUBLIE"), json)
        XCTAssertEqual(e.results.first?.leftOutCount, 1)
        guard case .warning(let text) = e.reserve else { return XCTFail("\(String(describing: e.reserve))") }
        XCTAssertTrue(text.contains("OUBLIE"), text)
    }

    func test_historyReserve_andAnOlderEntry() throws {
        var result = TransferResult(configurationName: "Ep01", destination: "/Volumes/DEST", startTime: Date(),
                                    endTime: Date(), success: true)
        func entry(success: Bool = true) -> TransferHistoryEntry {
            TransferHistoryEntry(configId: nil, configName: "Ep01", startedAt: Date(), endedAt: Date(), success: success,
                sources: [], destinations: [], results: [TransferResultRecord(from: result)],
                options: TransferOptionsSnapshot(config: BackupConfiguration(), presetName: nil))
        }
        XCTAssertNil(entry().reserve)
        result.warningMessage = "The list was not written."
        XCTAssertEqual(entry().reserve, .warning("The list was not written."))
        result.alertMessage = "The card reads differently."
        XCTAssertEqual(entry().reserve, .alert("The card reads differently."))
        XCTAssertNil(entry(success: false).reserve)

        let old = Data(#"{"destination":"/Volumes/DEST","success":true}"#.utf8)
        let record = try JSONDecoder().decode(TransferResultRecord.self, from: old)
        XCTAssertEqual(record.leftOut, [])
        XCTAssertEqual(record.leftOutCount, 0)
        XCTAssertNil(record.reserve)
    }

    // MARK: A custom message text

    private func summary(title: String, message: String, success: Bool = false,
                         error: String? = "Disk full") -> NotificationSummaryBuilder.DestinationNotificationSummary {
        var c = BackupConfiguration(); c.name = "Ep01"; c.destinationPaths = ["/Volumes/DEST"]
        let result = TransferResult(configurationName: "Ep01", destination: "/Volumes/DEST", startTime: Date(), endTime: Date(),
                                    success: success, errorMessage: error)
        let settings = NotificationSettings(notifyOnComplete: true, notifyOnError: true, ntfyEnabled: false, ntfyURL: "",
            ntfyTitleTemplate: title, ntfyMessageTemplate: message,
            webhookEnabled: false, webhookURL: "", webhookIncludeFullPaths: false)
        return NotificationSummaryBuilder.destinationSummary(sources: ["/Volumes/A001"], config: c, result: result,
                                                             totalFiles: 3, totalBytes: 1, settings: settings)
    }

    func test_aFailure_isAlwaysSaidWithACustomText() {
        let s = summary(title: "{movie}", message: "{source} has been copied to {destination}")
        let sent = s.messageTitle + " | " + s.messageBody
        XCTAssertTrue(sent.contains("Failed") || sent.contains("Disk full"), sent)
        XCTAssertEqual(s.messageTitle, "Failed: Ep01")
        XCTAssertEqual(s.messageBody.components(separatedBy: "\n").first, "Failed. Disk full")
    }

    func test_aCancelledRun_isAlwaysSaidWithACustomText() {
        let s = summary(title: "{movie}", message: "{source} has been copied", error: "Cancelled by user")
        XCTAssertEqual(s.messageTitle, "Cancelled by user: Ep01")
        XCTAssertTrue(s.messageBody.hasPrefix("Cancelled by user. "), s.messageBody)
    }

    func test_aCustomTextThatSaysTheOutcome_andASuccess_areLeftAlone() {
        let failed = summary(title: "{movie} {backupStatus}", message: "{source} {backupDetails}")
        XCTAssertEqual(failed.messageTitle, "Ep01 Failed.")
        XCTAssertEqual(failed.messageBody, "A001 Disk full")
        let ok = summary(title: "{movie}", message: "{source} has been copied", success: true, error: nil)
        XCTAssertEqual(ok.messageTitle, "Ep01")
        XCTAssertTrue(ok.messageBody.hasPrefix("A001 has been copied"), ok.messageBody)
    }
}
