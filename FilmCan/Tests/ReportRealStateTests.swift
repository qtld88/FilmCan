import XCTest
@testable import FilmCan

/// The report, the log and the messages at the end of a run say what is really on each drive.
@MainActor
final class ReportRealStateTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("realstate-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws {
        for case let p as String in fm.enumerator(atPath: tmp.path) ?? .init() { chmod(tmp.appendingPathComponent(p).path, 0o755) }
        try? fm.removeItem(at: tmp)
    }
    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func write(_ rel: String, _ n: Int = 40_000) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(count: n); d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try d.write(to: url(rel))
    }
    private func movie(_ dests: [String] = ["d"], sources: [String] = ["cards/A001"], mode: VerifyMode = .fast) throws -> BackupConfiguration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var c = BackupConfiguration()
        c.sourcePaths = sources.map { url($0).path }; c.destinationPaths = dests.map { url($0).path }
        c.logEnabled = false; c.reportEnabled = false; c.engineOptions.verificationMode = mode
        return c
    }
    private func run(_ c: BackupConfiguration) async -> TransferViewModel {
        let vm = TransferViewModel(isBackgroundWorker: true); await vm.startTransfer(config: c); return vm
    }
    private func planned(_ root: String, _ rels: [String], folder: Bool = true, size: Int64 = 10) -> [PlannedSourceFile] {
        rels.map { PlannedSourceFile(sourcePath: folder ? root + "/" + $0 : root, rootPath: root, relPath: $0,
                                     size: size, modified: 0, isDirectoryRoot: folder) }
    }
    private func result(_ dr: DestResult, success: Bool) -> TransferResult {
        var r = TransferResult(configurationName: "", destination: dr.destinationPath, startTime: Date(), success: success)
        r.destinationResults = [dr]
        return r
    }
    private func report(_ r: TransferResult, _ c: BackupConfiguration, _ files: [PlannedSourceFile]) -> BackupReport {
        BackupReport.build(result: r, config: c, plan: RunPlan(files: files), appVersion: "1")
    }

    // MARK: Every file with its real state

    func test_aSingleFileThatFailed_isInTheReport() throws {
        let root = url("cards/note.wav").path
        var dr = DestResult(destinationPath: url("d").path, displayName: "d", failureReason: .conflict, verifyMode: .fast)
        dr.plannedLooseFolders = [root: url("d").path]
        let r = report(result(dr, success: false), try movie(), planned(root, ["note.wav"], folder: false))
        XCTAssertEqual(r.missingFiles, ["note.wav"])
        XCTAssertFalse(dr.reportFolders.isEmpty)
    }

    func test_aSingleFileAlreadyThere_isInTheReport() async throws {
        try write("cards/note.wav"); try write("cards/A001/C1.MOV")
        let c = try movie(sources: ["cards/A001", "cards/note.wav"])
        _ = await run(c)
        try write("cards/A001/C2.MOV")
        let vm = await run(c)
        let last = try XCTUnwrap(vm.results.last)
        let r = BackupReport.build(result: last, config: c, appVersion: "1")
        XCTAssertEqual(last.destinationResults.first?.plannedLooseFolders.count, 1)
        XCTAssertTrue(r.rolls.contains { $0.folderPath == url("d").path }, "\(r.rolls.map(\.folderPath))")
    }

    func test_aDriveThatIsGone_keepsWhatTheRunKnows() throws {
        let root = url("cards/A001").path
        let files = planned(root, ["A.MOV", "B.MOV", "C.MOV"])
        var dr = DestResult(destinationPath: url("gone").path, displayName: "gone", failureReason: .driveDisconnected("gone"), verifyMode: .fast)
        dr.plannedRollFolders = [root: url("gone/A001").path]
        dr.transferredByRoot = [root: ["A.MOV"]]
        dr.verifiedSourcePaths = [files[0].sourcePath]
        let r = report(result(dr, success: false), try movie([]), files)
        XCTAssertEqual(r.missingFiles, ["A001/B.MOV", "A001/C.MOV"])
        XCTAssertEqual(r.rolls.flatMap(\.clips).map(\.relPath), ["A.MOV"])
        XCTAssertEqual(r.rolls.first?.clips.first?.status, .verifiedThisRun)
        XCTAssertEqual(r.rolls.first?.clips.first?.note, BackupReport.noteDriveGone)
    }

    func test_aHiddenFileOfTheCard_isListed_andFilmCansOwnAreNot() async throws {
        try write("cards/A001/C1.MOV"); try write("cards/A001/.private/meta.bin")
        let c = try movie()
        let vm = await run(c)
        let r = BackupReport.build(result: try XCTUnwrap(vm.results.last), config: c, plan: RunPlan(
            files: planned(url("cards/A001").path, ["C1.MOV", ".private/meta.bin"])), appVersion: "1")
        XCTAssertEqual(Set(r.rolls.flatMap(\.clips).map(\.relPath)), ["C1.MOV", ".private/meta.bin"])
        XCTAssertTrue(r.rolls.flatMap(\.clips).allSatisfy { $0.status == .verifiedThisRun })
    }

    func test_aCopyWhoseCheckDidNotFinish_isNotBlamedOnVerificationOff() throws {
        try write("d/A001/A.MOV", 10); try write("d/A001/B.MOV", 10)
        try UnverifiedLedger.save(UnverifiedLedger(names: ["A.MOV", "B.MOV"]), rollFolder: url("d/A001").path)
        let root = url("cards/A001").path
        var dr = DestResult(destinationPath: url("d").path, displayName: "d", failureReason: .userCancel, verifyMode: .paranoid)
        dr.plannedRollFolders = [root: url("d/A001").path]
        dr.transferredByRoot = [root: ["A.MOV"]]
        let r = report(result(dr, success: false), try movie(), planned(root, ["A.MOV", "B.MOV"]))
        XCTAssertEqual(r.rolls.flatMap(\.clips).map(\.note), [BackupReport.noteCheckUnfinished, BackupReport.noteWrittenUnchecked])
    }

    func test_withTheSimpleList_everyFileHasALine_andAnOldFileIsNotTheNewOne() throws {
        try write("d/A001/A.MOV", 10); try write("d/A001/A_001.MOV", 10)
        let root = url("cards/A001").path
        let files = planned(root, ["A.MOV"])
        var dr = DestResult(destinationPath: url("d").path, displayName: "d", success: true, verifyMode: .fast)
        dr.rollFolders = [root: url("d/A001").path]
        dr.transferredByRoot = [root: ["A_001.MOV"]]
        dr.plannedRollFiles = [root: ["A_001.MOV"]]
        dr.verifiedSourcePaths = [files[0].sourcePath]
        var c = try movie(); c.hashListStyle = .simpleHidden
        let clips = report(result(dr, success: true), c, files).rolls.flatMap(\.clips)
        XCTAssertEqual(clips.map(\.relPath), ["A.MOV", "A_001.MOV"])
        XCTAssertEqual(clips.map(\.status), [.noProof, .verifiedThisRun])
        XCTAssertEqual(clips.first?.note, BackupReport.noteNotChecked)
    }

    func test_aReportOfASharedFolder_countsOnlyItsOwnCard() {
        var sums = ReportRecreation.Checksums()
        sums.byRelPath = ["A.MOV": .init(hash: "aa", size: 10), "OTHER.MOV": .init(hash: "bb", size: 10)]
        let copy = CatalogCopy(destVolumeUUID: nil, destVolumeName: "S", rollFolderPath: "/x", verified: true,
                               date: Date(), flatRollFiles: ["A.MOV"])
        let roll = CatalogRoll(configId: nil, projectName: "P", shootDay: "", rollName: "A001", mediaKind: .camera,
                               sourceVolumeUUID: nil, sourcePath: "/x", firstBackedUp: Date(), files: [], copies: [])
        let r = ReportRecreation.build(roll: roll, copy: copy, rollFolder: url("none").path,
                                       filesOnDisk: [CatalogFile(relPath: "A.MOV", size: 10)], checksums: sums,
                                       unverified: UnverifiedLedger(), now: Date(), appVersion: "1")
        XCTAssertEqual(r.recreated?.missingFiles, [])
        XCTAssertTrue(r.success)
    }

    // MARK: No report replaces another one

    func test_aReportOfTheSameName_isKept() async throws {
        try write("logs/A001_report.pdf", 100)
        let before = try Data(contentsOf: url("logs/A001_report.pdf"))
        try write("cards/A001/C1.MOV")
        let c = try movie()
        let vm = await run(c)
        var r = try XCTUnwrap(vm.results.last)
        r.logFilePath = url("logs/A001.log").path
        let pdf = await BackupReportWriter.generate(result: r, config: c)
        XCTAssertEqual(pdf, url("logs/A001_report 2.pdf").path)
        XCTAssertEqual(try Data(contentsOf: url("logs/A001_report.pdf")), before)
        // Excel shows accents only when the CSV starts with this mark.
        XCTAssertEqual(try Data(contentsOf: url("logs/A001_report 2.csv")).prefix(3), Data([0xEF, 0xBB, 0xBF]))
    }

    func test_twoReportsOfTheSameName_areBothOnThisMac() throws {
        for card in ["one", "two"] {
            for ext in ["pdf", "csv", "json"] { try write("\(card)/001_report.\(ext)", 100) }
            try write("\(card)/A001.mhl", 100)
            ReportArchive.copy(pdfPath: url("\(card)/001_report.pdf").path, hashLists: [("A001", url("\(card)/A001.mhl"))], into: url("mac"))
        }
        // The same files once more add nothing.
        ReportArchive.copy(pdfPath: url("two/001_report.pdf").path, hashLists: [("A001", url("two/A001.mhl"))], into: url("mac"))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: url("mac").path).sorted(), [
            "001_report 2.csv", "001_report 2.json", "001_report 2.pdf", "001_report.csv", "001_report.json", "001_report.pdf",
            "A001 2.mhl", "A001.mhl"])
        XCTAssertTrue(fm.contentsEqual(atPath: url("two/001_report.json").path, andPath: url("mac/001_report 2.json").path))
    }

    // MARK: The drive is let go

    func test_eachDriveIsFreeAfterItsOwnReport_andTheReasonIsTheReport() async {
        let id = UUID().uuidString
        let (a, b) = ("/Volumes/RA-\(id)/x", "/Volumes/RB-\(id)/x")
        let jobs = ReportJobs()
        let job = jobs.begin(destinations: [a, b])
        XCTAssertTrue(VolumesInUse.shared.isOnlyWritingReport(path: a))
        XCTAssertEqual(FinderEjectGuard.reason(for: a), FinderEjectGuard.reportMessage)
        await jobs.write(a, of: job) {}
        XCTAssertFalse(VolumesInUse.shared.isBusy(path: a))
        XCTAssertTrue(VolumesInUse.shared.isBusy(path: b))

        let copy = VolumesInUse.shared.acquire(paths: [b])
        XCTAssertEqual(FinderEjectGuard.reason(for: b), FinderEjectGuard.busyMessage, "a copy on the drive comes first")
        VolumesInUse.shared.release(copy)

        // A report cut short ends, whatever is left of its pictures.
        let started = Date()
        async let written: Void = jobs.write(b, of: job) {
            _ = await BackupReportWriter.withTimeout(seconds: 20) { () async -> Int? in
                try? await Task.sleep(nanoseconds: 20_000_000_000); return 1
            }
        }
        try? await Task.sleep(nanoseconds: 200_000_000)
        jobs.finishWithoutPictures(on: ["/Volumes/RB-\(id)"])
        await written
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
        XCTAssertFalse(VolumesInUse.shared.isBusy(path: b))
        jobs.end(job)
        XCTAssertEqual(jobs.running, 0)
    }

    // MARK: After a repair, after a check done later

    func test_aRepair_writesASecondReport_andCompletesTheLog() async throws {
        try write("cards/A001/C1.MOV")
        try fm.createDirectory(at: url("bad/A001"), withIntermediateDirectories: true)
        chmod(url("bad/A001").path, 0o555)
        var c = try movie(["good", "bad"]); c.logEnabled = true; c.reportEnabled = true
        c.logLocation = .custom; c.customLogPath = url("Journaux été").path; c.logFileNameTemplate = "{destination}"
        let vm = await run(c)
        let all = vm.results.flatMap(\.destinationResults)
        let good = try XCTUnwrap(all.first { $0.success }), bad = try XCTUnwrap(all.first { !$0.success })
        func reports() -> [String] {
            ((try? fm.contentsOfDirectory(atPath: url("Journaux été").path)) ?? []).filter { $0.hasPrefix("bad") && $0.hasSuffix(".pdf") }.sorted()
        }
        func settle() async { for _ in 0..<200 where ReportJobs.shared.running > 0 { try? await Task.sleep(nanoseconds: 50_000_000) } }
        await settle()
        XCTAssertEqual(reports(), ["bad_report.pdf"], "scene")

        chmod(url("bad/A001").path, 0o755)
        let repaired = await vm.repairFailedDest(failed: bad, sibling: good, choice: .fromSource)
        XCTAssertTrue(repaired, "scene")
        await settle()
        XCTAssertEqual(reports(), ["bad_report 2.pdf", "bad_report.pdf"])
        let json = try String(contentsOf: url("Journaux été/bad_report 2.json"), encoding: .utf8)
        XCTAssertTrue(json.contains("\"success\" : true"), json)
        XCTAssertTrue(json.contains("Verified this run"), json)
        for _ in 0..<40 where !(try String(contentsOf: url("Journaux été/bad.log"), encoding: .utf8)).contains("Completed with Retry") {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(try String(contentsOf: url("Journaux été/bad.log"), encoding: .utf8).contains("Completed with Retry"))
    }

    func test_theLogSaysHowTheCopyWasChecked_andACheckDoneLater() async throws {
        try write("cards/A001/C1.MOV")
        func log(_ mode: VerifyMode, _ name: String) async throws -> String {
            var c = try movie(mode: mode); c.logEnabled = true
            c.logLocation = .custom; c.customLogPath = url("logs").path; c.logFileNameTemplate = name
            let vm = await run(c)
            XCTAssertNil(vm.alreadyBackedUp, name)
            return try String(contentsOf: url("logs/\(name).log"), encoding: .utf8)
        }
        let off = try await log(.off, "off")
        XCTAssertTrue(off.contains("Verification: Off"), off)
        let later = try await log(.fast, "later")
        XCTAssertTrue(later.contains("Verification: Fast check"), later)
        XCTAssertTrue(later.contains("checked by this one:\n  C1.MOV"), later)
        let vm = await run(try movie())
        XCTAssertNotNil(vm.alreadyBackedUp, "nothing left to prove")
    }

    func test_alreadyBackedUp_namesTheClipsLeftOut() async throws {
        try write("cards/A001/C1.MOV"); try write("cards/A001/LOCKED/C2.MOV")
        chmod(url("cards/A001/LOCKED").path, 0)
        addTeardownBlock { [url = url("cards/A001/LOCKED")] in chmod(url.path, 0o755) }
        let c = try movie()
        var info: AlreadyBackedUpInfo?
        for _ in 0..<2 {
            let vm = TransferViewModel(isBackgroundWorker: true)
            let yes = Task { while !Task.isCancelled {
                if !vm.pendingUnreadableFiles.isEmpty { vm.resolveUnreadable(proceed: true) }
                try? await Task.sleep(nanoseconds: 10_000_000)
            } }
            await vm.startTransfer(config: c); yes.cancel()
            info = vm.alreadyBackedUp
        }
        let reserves = try XCTUnwrap(info).reserves
        XCTAssertTrue(reserves.first?.contains("A001/LOCKED") == true, "\(reserves)")
    }

    // MARK: Accents

    func test_accentsStayInLogFoldersAndNames() {
        XCTAssertEqual(LogFolderNamer.resolveFolderPath(template: "/tmp/Journaux été & 拍摄", destination: "/d", sources: ["/Volumes/A"]),
                       "/tmp/Journaux été & 拍摄")
        XCTAssertEqual(LogFileNamer.makeFileName(template: "{source}", configName: "", destination: "/d", sources: ["/v/Été: A"]), "Été_ A.log")
    }
}
