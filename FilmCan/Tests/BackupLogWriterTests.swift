import XCTest
@testable import FilmCan

final class BackupLogWriterTests: XCTestCase {

    func test_mergeWarning_concatenatesNonEmpty() {
        XCTAssertEqual(BackupLogWriter.mergeWarning(nil, "b"), "b")
        XCTAssertEqual(BackupLogWriter.mergeWarning("a", "b"), "a\nb")
    }

    /// A card history that disagrees is an error on screen and in the PDF: the text
    /// log says it too.
    func test_writeCustomLog_writesTheAlertLine() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("copy.log").path
        var result = TransferResult(configurationName: "Movie", destination: "/Volumes/D", startTime: Date())
        result.success = true
        result.warningMessage = "Some warning"
        result.alertMessage = "A001: the card's checksum list disagrees"

        XCTAssertNil(BackupLogWriter.writeCustomLog(result: result, logFile: log,
                                                    sources: ["/Volumes/A001"], destination: "/Volumes/D"))
        let lines = try String(contentsOfFile: log, encoding: .utf8).components(separatedBy: "\n")
        XCTAssertTrue(lines.contains("Alert: A001: the card's checksum list disagrees"), lines.joined(separator: "\n"))
        XCTAssertTrue(lines.contains("Warning: Some warning"))

        result.alertMessage = nil
        XCTAssertNil(BackupLogWriter.writeCustomLog(result: result, logFile: log,
                                                    sources: ["/Volumes/A001"], destination: "/Volumes/D"))
        XCTAssertFalse(try String(contentsOfFile: log, encoding: .utf8).contains("Alert:"))
    }

    func test_ensureWritableLogPath_createsParentAndIsWritable() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let path = dir.appendingPathComponent("logs/run.log").path
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(BackupLogWriter.ensureWritableLogPath(path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("logs").path))
    }
}
