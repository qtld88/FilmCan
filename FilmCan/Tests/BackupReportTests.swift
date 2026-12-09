import XCTest
import PDFKit
@testable import FilmCan

@MainActor
final class BackupReportTests: XCTestCase {
    var tmpDir: URL!

    override func setUp() async throws {
        tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BackupReportTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    /// Real fan-out run of a CARD dir (A.mov, B.wav, meta.xml) to one temp dest.
    private func runBackup() async throws -> (TransferResult, BackupConfiguration, URL) {
        let fm = FileManager.default
        let card = tmpDir.appendingPathComponent("CARD")
        try fm.createDirectory(at: card, withIntermediateDirectories: true)
        for n in ["A.mov", "B.wav", "meta.xml"] {
            try Data((0..<32 * 1024).map { _ in UInt8.random(in: 0...255) })
                .write(to: card.appendingPathComponent(n))
        }
        let dest = tmpDir.appendingPathComponent("dest")
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let cfg = FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "D1",
                                             verifyMode: .paranoid, requiresFullFsync: false, chunkSize: 32768)],
            verifyMode: .paranoid, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        let results = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(results.count, 1)

        var fan = TransferResult(configurationName: "Proj", destination: dest.path,
                                 startTime: Date(), endTime: Date(), success: true)
        fan.destinationResults = results
        let exploded = TransferViewModel().explodeFanOutResult(fan, configName: "Proj")
        var config = BackupConfiguration()
        config.name = "Proj"
        return (exploded[0], config, dest)
    }

    func test_build_listsAllFilesSortedAndSkipsAscmhl() async throws {
        let (result, config, _) = try await runBackup()
        let report = BackupReport.build(result: result, config: config, appVersion: "1.0")
        XCTAssertEqual(report.rolls.count, 1)
        let clips = report.rolls[0].clips
        XCTAssertEqual(clips.map(\.relPath), ["A.mov", "B.wav", "meta.xml"])
        XCTAssertFalse(clips.contains { $0.relPath.contains("ascmhl") })
        XCTAssertEqual(clips.map(\.isVideo), [true, false, false])
        XCTAssertEqual(clips.map(\.isAudio), [false, true, false])
        XCTAssertEqual(report.rolls[0].name, "CARD")
    }

    /// Fast kept a file the card could not read a second time: still verified at the
    /// destination, with the reason on its row.
    func test_build_cardNotReread_fileVerified_withNote() async throws {
        var (result, config, _) = try await runBackup()
        result.destinationResults[0].sourceNotRereadFiles = ["A.mov"]
        let report = BackupReport.build(result: result, config: config, appVersion: "1.0")
        let a = try XCTUnwrap(report.rolls[0].clips.first { $0.relPath == "A.mov" })
        XCTAssertEqual(a.status, .verifiedThisRun)
        XCTAssertEqual(a.note, BackupReport.noteCardNotReread)
        XCTAssertNil(report.rolls[0].clips.first { $0.relPath == "B.wav" }?.note)
    }

    func test_destinationWarning_namesFilesTheCardCouldNotReread() {
        var dr = DestResult(destinationPath: "/d1", displayName: "d1")
        XCTAssertNil(TransferViewModel.destinationWarning(dr))
        dr.sourceNotRereadFiles = ["A001/a.mov"]
        let w = TransferViewModel.destinationWarning(dr) ?? ""
        XCTAssertTrue(w.contains("A001/a.mov"), w)
        XCTAssertTrue(w.contains("could not be read a second time"), w)
    }

    func test_build_fillsChecksumsFromLatestManifest() async throws {
        let (result, config, _) = try await runBackup()
        let report = BackupReport.build(result: result, config: config, appVersion: "1.0")
        let hex = try NSRegularExpression(pattern: "^[0-9a-f]{32}$")
        for clip in report.rolls[0].clips {
            let sum = try XCTUnwrap(clip.checksum, "no checksum for \(clip.relPath)")
            XCTAssertNotNil(hex.firstMatch(in: sum, range: NSRange(sum.startIndex..., in: sum)))
        }
    }

    private func sampleReport(clipCount: Int) -> BackupReport {
        let clips = (1...clipCount).map { i in
            BackupReport.Clip(relPath: "clip-\(String(format: "%03d", i)).mov",
                              absolutePath: "/nonexistent/clip-\(i).mov", size: Int64(i) * 1_000_000,
                              checksum: String(repeating: "ab", count: 16), checksumAlgorithm: "xxh128",
                              isVideo: true, isAudio: false)
        }
        return BackupReport(
            projectName: "Sample Project", episode: "EP1", day: "Day2", unit: "MU",
            destinationPath: "/Volumes/SSD", destinationVolumeName: "SSD",
            startedAt: Date(), endedAt: Date().addingTimeInterval(120), success: true, verified: true,
            warning: nil,
            rolls: [BackupReport.Roll(name: "A001", folderPath: "/Volumes/SSD/A001",
                                      mediaKind: .camera, clips: clips)],
            appVersion: "1.0")
    }

    func test_render_producesReadablePDFWithClipNames() throws {
        let url = tmpDir.appendingPathComponent("r.pdf")
        try BackupReportWriter.render(sampleReport(clipCount: 3), thumbnails: [:], durations: [:], to: url)
        let doc = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertGreaterThanOrEqual(doc.pageCount, 1)
        let text = doc.string ?? ""
        for n in ["clip-001.mov", "clip-002.mov", "clip-003.mov", "Sample Project"] {
            XCTAssertTrue(text.contains(n), "missing \(n)")
        }
    }

    /// A long card-history note is wrapped over several lines, never cut.
    func test_render_longWarning_wrapsWhole() throws {
        let words = (0..<60).map { "NOTEWORD\($0)" }
        var report = sampleReport(clipCount: 1)
        report.warning = words.joined(separator: " ")
        XCTAssertGreaterThan(BackupReportWriter.wrappedHeight(report.warning!, width: 500, size: 9),
                             3 * BackupReportWriter.wrappedHeight("x", width: 500, size: 9),
                             "measured over several lines")
        let url = tmpDir.appendingPathComponent("w.pdf")
        try BackupReportWriter.render(report, thumbnails: [:], durations: [:], to: url)
        let text = (try XCTUnwrap(PDFDocument(url: url)).string ?? "")
            .replacingOccurrences(of: "\n", with: " ")
        for w in words { XCTAssertTrue(text.contains(w + " ") || text.hasSuffix(w) || text.contains(w + "\r"), "\(w) cut") }
        XCTAssertTrue(text.contains("clip-001.mov"), "the rest of the report follows")
    }

    func test_render_paginates() throws {
        let url = tmpDir.appendingPathComponent("r.pdf")
        try BackupReportWriter.render(sampleReport(clipCount: 40), thumbnails: [:], durations: [:], to: url)
        let doc = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertGreaterThanOrEqual(doc.pageCount, 2)
        XCTAssertTrue(doc.page(at: 1)?.string?.contains("(cont.)") ?? false)
    }

    func test_thumbnail_nonVideo_returnsIconQuickly() async throws {
        let f = tmpDir.appendingPathComponent("x.xml")
        try Data("<a/>".utf8).write(to: f)
        let start = Date()
        let stills = await BackupReportWriter.stills(for: f.path, isVideo: false, isAudio: false)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
        XCTAssertEqual(stills.count, 1)
        XCTAssertGreaterThan(stills[0].size.width, 0)
    }

    func test_clipKinds_sidecarIsNotMedia() {
        func clip(_ rel: String, video: Bool = false, audio: Bool = false) -> BackupReport.Clip {
            BackupReport.Clip(relPath: rel, absolutePath: "/x/" + rel, size: 1, checksum: nil,
                              checksumAlgorithm: nil, isVideo: video, isAudio: audio)
        }
        XCTAssertTrue(clip("A.MXF", video: true).isMedia)
        XCTAssertTrue(clip("A.wav", audio: true).isMedia)
        XCTAssertTrue(clip("A.jpg").isMedia)
        XCTAssertTrue(clip("A.dng").isMedia)
        XCTAssertFalse(clip("A.XML").isMedia)
        XCTAssertFalse(clip("A.BIM").isMedia)
        XCTAssertFalse(clip("noext").isMedia)
    }

}
