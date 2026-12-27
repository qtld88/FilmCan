import XCTest
import PDFKit
@testable import FilmCan

/// Audit 2026-12-22, lot 7: what the PDF report and its copy on the Mac say.
final class AuditReportsTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        tmp = fm.temporaryDirectory.appendingPathComponent("AuditReports-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: tmp) }

    // MARK: Helpers

    private func write(_ text: String, _ rel: String) throws {
        let url = tmp.appendingPathComponent(rel)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func planned(_ root: String, _ rels: [String], size: Int64 = 4) -> [PlannedSourceFile] {
        rels.map { PlannedSourceFile(sourcePath: "\(root)/\($0)", rootPath: root, relPath: $0, size: size,
                                     modified: 0, isDirectoryRoot: true) }
    }

    /// A list of FilmCan with one xxh128 entry per file of 4 bytes.
    private func ascList(_ folder: String, _ rels: [String]) throws {
        let hashes = rels.map {
            "<hash><path size=\"4\">\($0)</path><xxh128 action=\"original\">\(String(repeating: "a", count: 32))</xxh128></hash>"
        }.joined()
        try write("""
        <?xml version="1.0" encoding="UTF-8"?><hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0"><creatorinfo>\
        <creationdate>2026-12-23T00:00:00+01:00</creationdate><hostname>m</hostname><tool version="1">FilmCan</tool></creatorinfo>\
        <hashes>\(hashes)</hashes></hashlist>
        """, "\(folder)/ascmhl/0001_X_2026-12-23_000000Z.mhl")
    }

    private func result(_ dr: DestResult, error: String? = nil, warning: String? = nil) -> TransferResult {
        var r = TransferResult(configurationName: "P", destination: dr.destinationPath, startTime: Date(), endTime: Date(),
                               success: dr.success, errorMessage: error, warningMessage: warning)
        r.destinationResults = [dr]
        return r
    }

    private func dest(_ name: String = "D", success: Bool = true) -> DestResult {
        DestResult(destinationPath: tmp.appendingPathComponent(name).path, displayName: name, success: success)
    }

    private func build(_ r: TransferResult, _ plan: RunPlan? = nil, style: HashListStyle = .ascMHL,
                       kinds: [String: SourceMediaKind]? = nil) -> BackupReport {
        var c = BackupConfiguration(); c.name = "P"; c.hashListStyle = style
        return BackupReport.build(result: r, config: c, plan: plan, mediaKinds: kinds, appVersion: "1")
    }

    private func pdfText(_ report: BackupReport) throws -> (String, Int) {
        let url = tmp.appendingPathComponent("\(UUID().uuidString).pdf")
        try BackupReportWriter.render(report, thumbnails: [:], durations: [:], to: url)
        let doc = try XCTUnwrap(PDFDocument(url: url))
        return ((doc.string ?? "").replacingOccurrences(of: "\n", with: " "), doc.pageCount)
    }

    // MARK: PDF-01

    func test_PDF01_leftOutItems_neverVerified_andNamed() throws {
        try write("abcd", "D/A001/C1.mov"); try ascList("D/A001", ["C1.mov"])
        var d = dest(); d.rollFolders = ["/c/A001": tmp.path + "/D/A001"]; d.transferredFileNames = ["C1.mov"]
        let plan = RunPlan(files: planned("/c/A001", ["C1.mov"]), ignoredUnreadable: ["/c/A001/LOCKED"])
        XCTAssertTrue(build(result(d), RunPlan(files: plan.files)).verified, "control: nothing left out")
        let report = build(result(d), plan)
        XCTAssertFalse(report.verified)
        XCTAssertEqual(report.leftOut, ["A001/LOCKED"])
        let text = try pdfText(report).0
        XCTAssertFalse(text.contains("Verified ✓"), text)
        XCTAssertTrue(text.contains("A001/LOCKED"), text)
        let json = String(decoding: try BackupReportWriter.jsonData(report), as: UTF8.self)
        XCTAssertTrue(json.contains("A001/LOCKED"), json)
    }

    // MARK: PDF-02

    func test_PDF02_everyCardOfTheRunIsListed() throws {
        try write("abcd", "D/A001/C1.mov"); try ascList("D/A001", ["C1.mov"])
        try write("abcd", "D/B001/C2.mov"); try ascList("D/B001", ["C2.mov"])
        var d = dest(); d.rollFolders = ["/c/B001": tmp.path + "/D/B001"]
        d.plannedRollFolders = ["/c/A001": tmp.path + "/D/A001", "/c/B001": tmp.path + "/D/B001", "/c/E001": tmp.path + "/D/E001"]
        d.transferredFileNames = ["C2.mov"]; d.transferredByRoot = ["/c/B001": ["C2.mov"]]
        d.verifiedSourcePaths = ["/c/A001/C1.mov", "/c/B001/C2.mov"]
        let plan = RunPlan(files: planned("/c/A001", ["C1.mov"]) + planned("/c/B001", ["C2.mov"]) + planned("/c/E001", ["C3.mov"]))
        let report = build(result(d), plan)
        XCTAssertEqual(report.rolls.map(\.name), ["A001", "B001", "E001"])
        XCTAssertEqual(report.rolls.map(\.outcome), ["already there", nil, "not copied"])
        XCTAssertFalse(report.verified, "a card that is not on the drive")
        let text = try pdfText(report).0
        XCTAssertTrue(text.contains("already there") && text.contains("not copied"), text)
    }

    // MARK: PDF-03

    func test_PDF03_rollTitleIsTheFolderOnTheDrive() throws {
        try write("abcd", "D/A001/C1.mov"); try write("abcd", "D/A002/C1.mov"); try write("abcd", "D/loose.mov")
        var d = dest()
        d.rollFolders = ["/v/Untitled": tmp.path + "/D/A001", "/v/Untitled 1": tmp.path + "/D/A002"]
        XCTAssertEqual(build(result(d)).rolls.map(\.name), ["A001", "A002"])
        // A shared folder ("contents only") and a loose file keep the name of what was copied.
        d.rollFolders = ["/v/CARD": tmp.path + "/D"]; d.flatRollFiles = ["/v/CARD": ["loose.mov"]]
        XCTAssertEqual(build(result(d)).rolls.map(\.name), ["CARD"])
        d.rollFolders = ["/v/loose.mov": tmp.path + "/D"]; d.flatRollFiles = [:]
        let plan = RunPlan(files: [PlannedSourceFile(sourcePath: "/v/loose.mov", rootPath: "/v/loose.mov", relPath: "loose.mov",
                                                     size: 4, modified: 0, isDirectoryRoot: false)])
        let loose = build(result(d), plan).rolls
        XCTAssertEqual(loose.map(\.name), ["loose.mov"])
        XCTAssertEqual(loose.first?.clips.map(\.relPath), ["loose.mov"], "not the rest of the folder")
    }

    // MARK: PDF-04

    func test_PDF04_simpleList_checkedFilesAreVerified() throws {
        try write("abcd", "D/A001/C1.mov"); try write("abcd", "D/A001/C2.mov"); try write("abcd", "D/A001/other.mov")
        var d = dest(); d.rollFolders = ["/c/A001": tmp.path + "/D/A001"]
        d.transferredFileNames = ["C1.mov"]; d.verifiedSourcePaths = ["/c/A001/C1.mov", "/c/A001/C2.mov"]
        let plan = RunPlan(files: planned("/c/A001", ["C1.mov", "C2.mov"]))
        let clips = build(result(d), plan, style: .simpleHidden).rolls[0].clips
        XCTAssertEqual(clips.map(\.status), [.verifiedThisRun, .fromEarlierBackup, .noProof])
        XCTAssertNil(clips[0].note); XCTAssertNil(clips[0].checksum)
        try fm.removeItem(at: tmp.appendingPathComponent("D/A001/other.mov"))
        XCTAssertTrue(build(result(d), plan, style: .simpleHidden).verified)
        // A file changed on the drive since, or never read back, is not verified.
        try write("abcdef", "D/A001/C1.mov")
        XCTAssertFalse(build(result(d), plan, style: .simpleHidden).verified)
        try write("abcd", "D/A001/C1.mov"); d.verifiedSourcePaths = []; d.verifyMode = .off
        XCTAssertFalse(build(result(d), plan, style: .simpleHidden).verified)
    }

    // MARK: PDF-06

    func test_PDF06_statusIsNeverCut() throws {
        var report = build(result(dest()))
        report.recreated = BackupReport.Recreated(createdAt: Date(), hasChecksumList: true, missingFiles: ["a.mov", "b.mov", "c.mov"],
                                                  sizeChanged: 2, notListed: 14, recheck: nil, unreadableLists: 1)
        let text = try pdfText(report).0
        for part in ["3 missing", "2 changed size", "14 not in the list", "1 checksum list could not be read"] {
            XCTAssertTrue(text.contains(part), "\(part) cut: \(text)")
        }
    }

    // MARK: PDF-07

    func test_PDF07_failure_saysWhy_andHowManyFiles_andWhichAreMissing() throws {
        let names = (1...6).map { "C\($0).mov" }
        for n in names.prefix(3) { try write("abcd", "D/A001/\(n)") }
        try ascList("D/A001", Array(names.prefix(3)))
        var d = dest(success: false); d.failureReason = .full
        d.rollFolders = ["/c/A001": tmp.path + "/D/A001"]; d.transferredFileNames = Array(names.prefix(3))
        d.verifiedSourcePaths = Set(names.prefix(3).map { "/c/A001/\($0)" })
        let plan = RunPlan(files: planned("/c/A001", names))
        let report = build(result(d, error: "The drive is full"), plan)
        XCTAssertTrue(report.statusLine.hasPrefix("Failed: The drive is full"), report.statusLine)
        XCTAssertTrue(report.statusLine.contains("3 of 6 files"), report.statusLine)
        XCTAssertEqual(report.missingFiles, ["A001/C4.mov", "A001/C5.mov", "A001/C6.mov"])
        XCTAssertTrue(try pdfText(report).0.contains("A001/C5.mov"))
        d.failureReason = .userCancel
        let stopped = build(result(d, error: "Cancelled"), plan)
        XCTAssertTrue(stopped.statusLine.hasPrefix("Stopped"), stopped.statusLine)
        XCTAssertFalse(stopped.statusLine.contains("Failed"), stopped.statusLine)
    }

    // MARK: PDF-10

    func test_PDF10_cutPDF_keepsTheOldOne() async throws {
        let path = tmp.appendingPathComponent("r_report.pdf").path
        let report = build(result(dest()))
        let first = await BackupReportWriter.write(report, toPath: path)
        XCTAssertEqual(first, path)
        let before = try Data(contentsOf: URL(fileURLWithPath: path))
        let cut = await BackupReportWriter.write(report, toPath: path) { report, media, url in
            let pages = try BackupReportWriter.render(report, thumbnails: media.thumbnails, durations: media.durations, to: url)
            let whole = try Data(contentsOf: url)
            try whole.prefix(whole.count * 2 / 3).write(to: url)
            return pages
        }
        XCTAssertNil(cut)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path)), before)
        XCTAssertFalse(fm.fileExists(atPath: path + ".tmp"))
    }

    // MARK: PDF-11

    func test_PDF11_aReadThatNeverAnswers_givesTheHandBack() async {
        let start = Date()
        let out: BackupReportWriter.Timed<Int> = await BackupReportWriter.withTimeout(seconds: 0.3) {
            Thread.sleep(forTimeInterval: 4); return 1
        }
        guard case .timedOut = out else { return XCTFail("no timeout") }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        guard case .done(1?) = await BackupReportWriter.withTimeout(seconds: 5, { 1 }) else { return XCTFail("no answer") }
    }

    func test_PDF11_afterTwoTimeouts_theDriveIsNotAskedAgain() {
        let guardian = BackupReportWriter.DriveAnswers()
        guardian.timedOut(); XCTAssertFalse(guardian.gaveUp)
        guardian.answered(); guardian.timedOut(); XCTAssertFalse(guardian.gaveUp)
        guardian.timedOut(); XCTAssertTrue(guardian.gaveUp)
        guardian.answered(); XCTAssertTrue(guardian.gaveUp, "a late answer does not start it again")
    }

    // MARK: PDF-12

    func test_PDF12_aFolderOfPicturesIsOneRow() throws {
        func clip(_ rel: String, note: String? = nil) -> BackupReport.Clip {
            BackupReport.Clip(relPath: rel, absolutePath: "/x/" + rel, size: 1000, checksum: note == nil ? "ab" : nil,
                              checksumAlgorithm: "xxh128", isVideo: false, isAudio: false, note: note, status: .verifiedThisRun)
        }
        var clips = (1...5000).map { clip(String(format: "DCIM/DSC_%04d.JPG", $0)) }
        clips[2500].note = "Size changed"
        clips.append(clip("DCIM/notes.txt"))
        clips += (1...5).map { clip("STILLS/S\($0).JPG") }
        let rows = BackupReport.rows(clips)
        XCTAssertEqual(rows.map(\.clip.relPath), ["DCIM/DSC_0001.JPG", "DCIM/DSC_2501.JPG", "DCIM/notes.txt"]
                       + (1...5).map { "STILLS/S\($0).JPG" })
        XCTAssertEqual(rows[0].others.count, 4998)
        var report = build(result(dest()))
        report.rolls = [.init(name: "A001", folderPath: "/x", mediaKind: .camera, clips: clips)]
        let (text, pages) = try pdfText(report)
        XCTAssertLessThanOrEqual(pages, 3)
        XCTAssertTrue(text.contains("4999 pictures"), text)
        XCTAssertEqual(BackupReportWriter.csvText(report).components(separatedBy: "\r\n").count, 5008, "the CSV keeps every file")
    }

    // MARK: PDF-14

    func test_PDF14_kindIsTheOneOfTheRun() throws {
        try write("abcd", "D/S001/T1.wav")
        var d = dest(); d.rollFolders = ["/c/S001": tmp.path + "/D/S001"]
        XCTAssertEqual(build(result(d), kinds: ["/c/S001": .sound]).rolls.map(\.mediaKind), [.sound])
    }

    // MARK: PDF-15

    func test_PDF15_simpleListIsFoundUnderTheRollName() throws {
        try write("list", "D/.filmcan/hashlists/B007.mhl"); try write("abcd", "D/B007/C1.mov")
        var d = dest(); d.rollFolders = ["/v/Untitled": tmp.path + "/D/B007"]
        let lists = ReportArchive.hashLists(for: result(d), style: .simpleHidden)
        XCTAssertEqual(lists.map(\.roll), ["B007"])
        XCTAssertEqual(lists.map(\.url.lastPathComponent), ["B007.mhl"])
        // Another card's list, under the card's own name, is not this roll's.
        try fm.removeItem(at: tmp.appendingPathComponent("D/.filmcan/hashlists/B007.mhl"))
        try write("other", "D/.filmcan/hashlists/Untitled.mhl")
        XCTAssertTrue(ReportArchive.hashLists(for: result(d), style: .simpleHidden).isEmpty)
    }

    /// A roll in folders of its own keeps its simple list there (MHL-07).
    func test_MHL07_simpleListOfARollInADayFolder_isTheOneOfThatFolder() throws {
        try write("abcd", "D/Day 2/A001/C1.mov")
        try write("day 1", "D/.filmcan/hashlists/A001.mhl")
        var d = dest(); d.rollFolders = ["/v/A001": tmp.path + "/D/Day 2/A001"]
        let old = ReportArchive.hashLists(for: result(d), style: .simpleHidden)
        XCTAssertEqual(old.map { try? String(contentsOf: $0.url) }, ["day 1"], "lists written before are still found")
        try write("day 2", "D/Day 2/A001/.filmcan/hashlists/A001.mhl")
        let lists = ReportArchive.hashLists(for: result(d), style: .simpleHidden)
        XCTAssertEqual(lists.map { try? String(contentsOf: $0.url) }, ["day 2"])
    }

    // MARK: PDF-16

    func test_PDF16_sameClipNameOnTwoCards_eachHasItsOwnStatus() throws {
        for r in ["A001", "B001"] { try write("abcd", "D/\(r)/C1.mov"); try ascList("D/\(r)", ["C1.mov"]) }
        var d = dest()
        d.plannedRollFolders = ["/c/A001": tmp.path + "/D/A001", "/c/B001": tmp.path + "/D/B001"]
        d.rollFolders = ["/c/B001": tmp.path + "/D/B001"]
        d.transferredFileNames = ["C1.mov"]; d.transferredByRoot = ["/c/B001": ["C1.mov"]]
        XCTAssertEqual(build(result(d)).rolls.map { $0.clips[0].status }, [.fromEarlierBackup, .verifiedThisRun])
    }

    // MARK: PDF-05

    func test_PDF05_twoDestinationsOnOneDrive_keepBothReports() throws {
        let defaults = UserDefaults(suiteName: "AuditReports-\(UUID().uuidString)")!
        let base = tmp.appendingPathComponent("Mac"); defaults.set(base.path, forKey: ReportArchive.DefaultsKey.folder)
        var config = BackupConfiguration(); config.name = "P"; config.day = "Day1"
        func archive(_ name: String, _ text: String) throws -> ReportArchive.Outcome {
            try write(text, "\(name)/log_report.pdf")
            return ReportArchive.archive(pdfPath: tmp.path + "/\(name)/log_report.pdf", result: result(dest(name)),
                                         config: config, defaults: defaults)
        }
        let a = try archive("Master", "one"), b = try archive("Safety", "two")
        XCTAssertNil(a.problem); XCTAssertNil(b.problem)
        XCTAssertNotEqual(a.written.first?.path, b.written.first?.path)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(a.written.first)), "one")
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(b.written.first)), "two")
        // The next run of the first one goes back to its own folder.
        let next = try XCTUnwrap(archive("Master", "three").written.first)
        XCTAssertEqual(next.deletingLastPathComponent().path, a.written.first?.deletingLastPathComponent().path)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(a.written.first)), "one", "the first report stays")
    }

    // MARK: PDF-09, SET-04

    func test_PDF09_SET04_aReportThatCouldNotBeCopied_isSaid() throws {
        let defaults = UserDefaults(suiteName: "AuditReports-\(UUID().uuidString)")!
        let gone = "/Volumes/GONE-\(UUID().uuidString)/Reports"
        defaults.set(gone, forKey: ReportArchive.DefaultsKey.folder)
        XCTAssertNotNil(ReportArchive.folderProblem(defaults: defaults))
        try write("x", "D/log_report.pdf")
        let out = ReportArchive.archive(pdfPath: tmp.path + "/D/log_report.pdf", result: result(dest()),
                                        config: BackupConfiguration(), defaults: defaults)
        XCTAssertTrue(out.written.isEmpty)
        XCTAssertTrue(out.problem?.contains(gone) == true, out.problem ?? "nil")
        defaults.removeObject(forKey: ReportArchive.DefaultsKey.folder)
        XCTAssertNil(ReportArchive.folderProblem(defaults: defaults), "the default folder is made on first use")
    }
}
