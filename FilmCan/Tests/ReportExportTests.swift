import XCTest
import PDFKit
@testable import FilmCan

/// The CSV and JSON written next to every PDF report, and the SHA-256 of each roll's
/// checksum list.
@MainActor
final class ReportExportTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        tmp = fm.temporaryDirectory.appendingPathComponent("ReportExport-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? fm.removeItem(at: tmp)
    }

    /// Real fan-out run of CARD (A.mov, B.wav, meta.xml) to one temp destination.
    private func runBackup(verifyMode: VerifyMode = .fast) async throws -> (TransferResult, BackupConfiguration, URL) {
        let card = tmp.appendingPathComponent("CARD")
        try fm.createDirectory(at: card, withIntermediateDirectories: true)
        for n in ["A.mov", "B.wav", "meta.xml"] {
            try Data((0..<16 * 1024).map { _ in UInt8.random(in: 0...255) })
                .write(to: card.appendingPathComponent(n))
        }
        let dest = tmp.appendingPathComponent("dest")
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let cfg = FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "D1",
                                             verifyMode: verifyMode, requiresFullFsync: false, chunkSize: 32768)],
            verifyMode: verifyMode, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        let results = try await FanOutCopier(config: cfg).run()
        var fan = TransferResult(configurationName: "Proj", destination: dest.path,
                                 startTime: Date(), endTime: Date(), success: true)
        fan.destinationResults = results
        let exploded = TransferViewModel().explodeFanOutResult(fan, configName: "Proj")
        var config = BackupConfiguration()
        config.name = "Proj"
        config.day = "Day03"
        return (exploded[0], config, dest)
    }

    private func shasum(_ url: URL) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shasum")
        p.arguments = ["-a", "256", url.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        try p.run()
        p.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return String(out.split(separator: " ").first ?? "")
    }

    private func csvRows(_ text: String) -> [String] {
        text.components(separatedBy: "\r\n").filter { !$0.isEmpty }
    }

    /// Cells of one CSV line (RFC 4180 quoting).
    private func cells(_ line: String) -> [String] {
        var out: [String] = [], cell = "", quoted = false
        var chars = Array(line)[...]
        while let c = chars.popFirst() {
            if quoted {
                if c == "\"" {
                    if chars.first == "\"" { cell.append("\""); chars.removeFirst() } else { quoted = false }
                } else { cell.append(c) }
            } else if c == "\"" { quoted = true
            } else if c == "," { out.append(cell); cell = ""
            } else { cell.append(c) }
        }
        out.append(cell)
        return out
    }

    private func json(at path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func clip(_ rel: String, size: Int64 = 10, checksum: String? = nil,
                      status: BackupReport.Clip.Status? = nil, note: String? = nil) -> BackupReport.Clip {
        var c = BackupReport.Clip(relPath: rel, absolutePath: "/d/A001/" + rel, size: size,
                                  checksum: checksum, checksumAlgorithm: checksum == nil ? nil : "xxh128",
                                  isVideo: false, isAudio: false)
        c.status = status
        c.note = note
        return c
    }

    private func manualReport(_ clips: [BackupReport.Clip]) -> BackupReport {
        BackupReport(projectName: "P", episode: "", day: "D1", unit: "", destinationPath: "/d",
                     destinationVolumeName: "D", startedAt: Date(timeIntervalSince1970: 0),
                     endedAt: Date(timeIntervalSince1970: 60), success: true, verified: false,
                     warning: nil,
                     rolls: [BackupReport.Roll(name: "A001", folderPath: "/d/A001", mediaKind: .camera, clips: clips)],
                     appVersion: "1")
    }

    // MARK: - Files next to the PDF

    func test_generate_writesCSVAndJSONNextToThePDF() async throws {
        var (result, config, _) = try await runBackup()
        result.logFilePath = tmp.appendingPathComponent("logs/transfer_1.log").path
        try fm.createDirectory(at: tmp.appendingPathComponent("logs"), withIntermediateDirectories: true)

        let written = await BackupReportWriter.generate(result: result, config: config)
        let pdf = try XCTUnwrap(written)
        XCTAssertEqual(pdf, tmp.appendingPathComponent("logs/transfer_1_report.pdf").path)
        let csv = tmp.appendingPathComponent("logs/transfer_1_report.csv").path
        let jsonPath = tmp.appendingPathComponent("logs/transfer_1_report.json").path
        XCTAssertTrue(fm.fileExists(atPath: csv))
        XCTAssertTrue(fm.fileExists(atPath: jsonPath))

        let rows = csvRows(try String(contentsOfFile: csv, encoding: .utf8))
        XCTAssertEqual(rows.first, "roll,path,size,status,xxh128,destination,note")
        XCTAssertEqual(rows.count, 4)
        XCTAssertTrue(rows[1].hasPrefix("CARD,A.mov,16384,Verified this run,"), rows[1])

        let obj = try json(at: jsonPath)
        XCTAssertEqual(obj["film"] as? String, "Proj")
        XCTAssertEqual(obj["day"] as? String, "Day03")
        XCTAssertEqual(obj["verifyMode"] as? String, "fast")
        XCTAssertEqual((obj["files"] as? [[String: Any]])?.count, 3)
        XCTAssertNotNil(obj["startedAt"] as? String)
        XCTAssertEqual((obj["sources"] as? [String])?.map { ($0 as NSString).lastPathComponent }, ["CARD"])
        XCTAssertTrue(obj["sourceHealth"] is NSNull, "no health data: no verdict, never 'good' by default")
        // No temp file left behind.
        let names = try fm.contentsOfDirectory(atPath: tmp.appendingPathComponent("logs").path)
        XCTAssertEqual(Set(names), ["transfer_1_report.pdf", "transfer_1_report.csv", "transfer_1_report.json"])
    }

    func test_companionWriteFailure_neverFailsTheReport() async throws {
        let (result0, config, _) = try await runBackup()
        var result = result0
        result.logFilePath = tmp.appendingPathComponent("t.log").path
        // A folder squats the CSV's name: the CSV cannot be written.
        try fm.createDirectory(at: tmp.appendingPathComponent("t_report.csv"), withIntermediateDirectories: true)
        let pdf = await BackupReportWriter.generate(result: result, config: config)
        XCTAssertEqual(pdf, tmp.appendingPathComponent("t_report.pdf").path)
        XCTAssertTrue(fm.fileExists(atPath: tmp.appendingPathComponent("t_report.json").path))
    }

    // MARK: - CSV

    func test_csv_escapesCommasQuotesAndNewlines() {
        let report = manualReport([
            clip("plain.mov", checksum: "abc", status: .verifiedThisRun),
            clip("a,b \"c\"\nd.mov", status: .copiedNotVerified),
            clip("=SUM(A1).mov", status: .noProof, note: "Not in the checksum list"),
        ])
        let rows = csvRows(BackupReportWriter.csvText(report))
        XCTAssertEqual(rows[1], "A001,plain.mov,10,Verified this run,abc,/d,")
        XCTAssertEqual(rows[2], "A001,\"a,b \"\"c\"\"\nd.mov\",10,\"Copied, not verified\",,/d,")
        XCTAssertEqual(rows[3], "A001,'=SUM(A1).mov,10,No checksum,,/d,Not in the checksum list",
                       "a cell a spreadsheet would run as a formula is defused")
    }

    func test_csv_emptyReport_hasOnlyTheHeader() {
        let rows = csvRows(BackupReportWriter.csvText(manualReport([])))
        XCTAssertEqual(rows, ["roll,path,size,status,xxh128,destination,note"])
    }

    /// Same proof rule as the PDF: a file whose size no longer matches the list shows no checksum.
    func test_csv_unprovenFile_hasAnEmptyChecksumCell() async throws {
        let (result, config, dest) = try await runBackup()
        try Data(repeating: 1, count: 100).write(to: dest.appendingPathComponent("CARD/A.mov"))
        let report = BackupReport.build(result: result, config: config, appVersion: "1")
        let rows = csvRows(BackupReportWriter.csvText(report))
        let a = try XCTUnwrap(rows.first { $0.hasPrefix("CARD,A.mov,") })
        XCTAssertEqual(cells(a)[4], "", a)
        let b = try XCTUnwrap(rows.first { $0.hasPrefix("CARD,B.wav,") })
        XCTAssertEqual(cells(b)[4].count, 32, b)
    }

    func test_csv_verificationOff_hasNoChecksum() async throws {
        let (result, config, _) = try await runBackup(verifyMode: .off)
        let report = BackupReport.build(result: result, config: config, appVersion: "1")
        XCTAssertFalse(report.rolls[0].clips.isEmpty)
        XCTAssertTrue(report.rolls[0].clips.allSatisfy { $0.checksum == nil })
        for clip in report.rolls[0].clips where clip.checksum == nil {
            let row = try XCTUnwrap(csvRows(BackupReportWriter.csvText(report)).first { $0.hasPrefix("CARD,\(clip.relPath),") })
            XCTAssertEqual(cells(row)[4], "", row)
        }
        XCTAssertFalse(BackupReportWriter.csvText(report).contains("Verified this run"))
    }

    // MARK: - SHA-256 of the checksum list

    func test_checksumListSHA256_matchesShasum_inReportPDFAndJSON() async throws {
        var (result, config, dest) = try await runBackup()
        let ascDir = dest.appendingPathComponent("CARD/ascmhl")
        let latest = try XCTUnwrap(ASCMHLChain.latestManifestFileName(ascmhlDir: ascDir))
        let expected = try shasum(ascDir.appendingPathComponent(latest))
        XCTAssertEqual(expected.count, 64)

        let report = BackupReport.build(result: result, config: config, appVersion: "1")
        XCTAssertEqual(report.rolls[0].checksumList?.fileName, latest)
        XCTAssertEqual(report.rolls[0].checksumList?.sha256, expected)

        result.logFilePath = tmp.appendingPathComponent("r.log").path
        let written = await BackupReportWriter.generate(result: result, config: config)
        let pdf = try XCTUnwrap(written)
        let text = try XCTUnwrap(PDFDocument(url: URL(fileURLWithPath: pdf))?.string)
        XCTAssertTrue(text.contains(expected), "the full hash is printed in the PDF")
        let obj = try json(at: tmp.appendingPathComponent("r_report.json").path)
        let roll = try XCTUnwrap((obj["rolls"] as? [[String: Any]])?.first)
        let list = try XCTUnwrap(roll["checksumList"] as? [String: Any])
        XCTAssertEqual(list["sha256"] as? String, expected)
        XCTAssertEqual(list["file"] as? String, latest)
    }

    func test_checksumList_simpleStyle_hashesTheHiddenList_noneWhenAbsent() throws {
        let dest = tmp.appendingPathComponent("SSD")
        let roll = dest.appendingPathComponent("A001")
        try fm.createDirectory(at: roll, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: roll.appendingPathComponent("C.mov"))
        var dr = DestResult(destinationPath: dest.path, displayName: "SSD")
        dr.success = true
        dr.rollFolders = ["/Volumes/A001": roll.path]
        var result = TransferResult(configurationName: "P", destination: dest.path, startTime: Date(), success: true)
        result.destinationResults = [dr]
        var config = BackupConfiguration()
        config.hashListStyle = .simpleHidden

        XCTAssertNil(BackupReport.build(result: result, config: config, appVersion: "1").rolls[0].checksumList)

        let simple = dest.appendingPathComponent(".filmcan/hashlists/A001.mhl")
        try fm.createDirectory(at: simple.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: simple)
        let list = try XCTUnwrap(BackupReport.build(result: result, config: config, appVersion: "1").rolls[0].checksumList)
        XCTAssertEqual(list.fileName, "A001.mhl")
        // SHA-256("abc"), FIPS 180-2 test vector.
        XCTAssertEqual(list.sha256, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    // MARK: - JSON

    func test_json_carriesSourceHealth() async throws {
        var (result, config, _) = try await runBackup()
        let card = try XCTUnwrap(result.destinationResults.first?.rollFolders.keys.first)
        var h = SourceHealth()
        h.retriedReads = 2
        h.note(file: "A.mov")
        result.sourceHealth = [card: h]
        let report = BackupReport.build(result: result, config: config, appVersion: "1")
        let data = try BackupReportWriter.jsonData(report)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let health = try XCTUnwrap(obj["sourceHealth"] as? [String: Any])
        XCTAssertEqual(health["verdict"] as? String, "suspect")
        let cards = try XCTUnwrap(health["cards"] as? [[String: Any]])
        XCTAssertEqual(cards.first?["verdict"] as? String, "suspect")
        XCTAssertEqual(cards.first?["retriedReads"] as? Int, 2)
        XCTAssertEqual(cards.first?["files"] as? [String], ["A.mov"])
        XCTAssertEqual((obj["notices"] as? [[String: Any]])?.first?["title"] as? String, "Check card")
    }

    /// A result with no destination detail (older history record): header only, valid JSON.
    func test_legacyResultWithoutDestinationDetail_exportsAnEmptyReport() throws {
        let result = TransferResult(configurationName: "P", destination: "/gone", startTime: Date(), success: true)
        let report = BackupReport.build(result: result, config: BackupConfiguration(), appVersion: "1")
        XCTAssertEqual(csvRows(BackupReportWriter.csvText(report)), [BackupReportWriter.csvHeader.joined(separator: ",")])
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: BackupReportWriter.jsonData(report)) as? [String: Any])
        XCTAssertEqual((obj["files"] as? [Any])?.count, 0)
        XCTAssertEqual((obj["rolls"] as? [Any])?.count, 0)
        XCTAssertTrue(obj["verifyMode"] is NSNull)
        XCTAssertTrue(obj["sourceHealth"] is NSNull)
    }

    /// CSV columns and JSON file keys are the same names; the JSON adds `camera`.
    func test_csvColumnsAndJSONFileKeys_match() async throws {
        let (result, config, _) = try await runBackup()
        let report = BackupReport.build(result: result, config: config, appVersion: "1")
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: BackupReportWriter.jsonData(report)) as? [String: Any])
        let file = try XCTUnwrap((obj["files"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(file.keys), Set(BackupReportWriter.csvHeader + ["camera"]))
    }

    /// Absent values are written as null: keys never disappear.
    func test_json_absentValues_areExplicitNull() throws {
        let report = manualReport([clip("x.mov", status: nil, note: nil)])
        let text = String(decoding: try BackupReportWriter.jsonData(report), as: UTF8.self)
        for key in ["verifyMode", "sourceHealth", "warning", "alert", "recreated"] {
            XCTAssertTrue(text.contains("\"\(key)\" : null"), "\(key) missing: \(text)")
        }
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let file = try XCTUnwrap((obj["files"] as? [[String: Any]])?.first)
        for key in ["status", "xxh128", "note", "camera"] { XCTAssertTrue(file[key] is NSNull, key) }
        let roll = try XCTUnwrap((obj["rolls"] as? [[String: Any]])?.first)
        XCTAssertTrue(roll["checksumList"] is NSNull)
    }

    /// A card history that disagrees is in the JSON apart from the warning.
    func test_json_alert_apartFromWarning() throws {
        var report = manualReport([clip("x.mov", status: nil, note: nil)])
        report.alert = "A001: disagrees for C002.MOV"
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: BackupReportWriter.jsonData(report)) as? [String: Any])
        XCTAssertEqual(obj["alert"] as? String, "A001: disagrees for C002.MOV")
        XCTAssertTrue(obj["warning"] is NSNull)
    }

    /// A damaged newest generation: the checksums come from an earlier one, so the
    /// damaged file's SHA-256 is not printed as if it were the list behind them.
    func test_checksumList_damagedLatestGeneration_noSHA256() async throws {
        let (result, config, dest) = try await runBackup()
        let ascDir = dest.appendingPathComponent("CARD/ascmhl")
        let latest = try XCTUnwrap(ASCMHLChain.latestManifestFileName(ascmhlDir: ascDir))
        let damaged = latest.replacingOccurrences(of: "0001_", with: "0002_")
        XCTAssertNotEqual(damaged, latest)
        try Data("<not xml".utf8).write(to: ascDir.appendingPathComponent(damaged))
        XCTAssertEqual(ASCMHLChain.latestManifestFileName(ascmhlDir: ascDir), damaged)
        let report = BackupReport.build(result: result, config: config, appVersion: "1")
        XCTAssertNotNil(report.rolls[0].clips.first?.checksum, "checksums still come from generation 1")
        XCTAssertNil(report.rolls[0].checksumList)
    }

    /// A companion that cannot be written never leaves the previous one next to the new PDF.
    func test_companions_staleFileRemovedWhenTheNewWriteFails() throws {
        let pdf = tmp.appendingPathComponent("r_report.pdf")
        let csv = tmp.appendingPathComponent("r_report.csv")
        let json = tmp.appendingPathComponent("r_report.json")
        try Data("old".utf8).write(to: csv)
        try Data("old".utf8).write(to: json)
        BackupReportWriter.writeCompanions(manualReport([]), pdfPath: pdf.path) { data, url in
            if url.pathExtension == "csv" { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: url, options: .atomic)
        }
        XCTAssertFalse(fm.fileExists(atPath: csv.path))
        XCTAssertNotEqual(try String(contentsOf: json), "old")
    }

    // MARK: - Local copy

    func test_archive_copiesCSVAndJSONWithThePDF() throws {
        let dest = tmp.appendingPathComponent("SSD-A")
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let pdf = dest.appendingPathComponent("t_report.pdf")
        try Data("%PDF".utf8).write(to: pdf)
        try Data("csv".utf8).write(to: dest.appendingPathComponent("t_report.csv"))
        try Data("{}".utf8).write(to: dest.appendingPathComponent("t_report.json"))
        let out = tmp.appendingPathComponent("out")
        let written = ReportArchive.copy(pdfPath: pdf.path, hashLists: [], into: out).written
        XCTAssertEqual(Set(written.map(\.lastPathComponent)), ["t_report.pdf", "t_report.csv", "t_report.json"])
        XCTAssertEqual(try String(contentsOf: out.appendingPathComponent("t_report.csv")), "csv")
    }
}
