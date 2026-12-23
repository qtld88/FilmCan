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

    /// The PDF and the notification name a worn card: the text log says it too.
    func test_writeCustomLog_writesTheCardHealthLine() throws {
        let log = NSTemporaryDirectory() + "log-\(UUID().uuidString).log"
        defer { try? FileManager.default.removeItem(atPath: log) }
        var result = TransferResult(configurationName: "M", destination: "/d", startTime: Date(), endTime: Date(), success: true)
        func lines() throws -> [String] {
            XCTAssertNil(BackupLogWriter.writeCustomLog(result: result, logFile: log, sources: ["/Volumes/A001"], destination: "/d"))
            return try String(contentsOfFile: log, encoding: .utf8).components(separatedBy: "\n")
        }
        XCTAssertFalse(try lines().contains { $0.hasPrefix("Card health:") }, "nothing to say about a good card")

        var worn = SourceHealth()
        worn.slowReads = 85
        result.sourceHealth = ["/Volumes/A001": worn]
        let sentence = try XCTUnwrap(SourceHealthNotice.messageLine(for: result.sourceHealth))
        XCTAssertTrue(sentence.contains("A001"), sentence)
        let written = try lines()
        XCTAssertTrue(written.contains("Card health: " + sentence), written.joined(separator: "\n"))
    }

    func test_ensureWritableLogPath_createsParentAndIsWritable() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let path = dir.appendingPathComponent("logs/run.log").path
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(BackupLogWriter.ensureWritableLogPath(path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("logs").path))
    }

    /// The user went on without unreadable items: the log never reads as a plain success (PDF-01).
    func test_PDF01_writeCustomLog_listsWhatWasNotCopied() throws {
        let log = NSTemporaryDirectory() + "log-\(UUID().uuidString).log"
        defer { try? FileManager.default.removeItem(atPath: log) }
        let result = TransferResult(configurationName: "M", destination: "/d", startTime: Date(), endTime: Date(), success: true)
        XCTAssertNil(BackupLogWriter.writeCustomLog(result: result, logFile: log, sources: ["/c/A001"],
                                                    destination: "/d", notCopied: ["/c/A001/LOCKED"]))
        let text = try String(contentsOfFile: log)
        XCTAssertTrue(text.contains("Status: SUCCESS, but 1 unreadable item left out\n"), text)
        XCTAssertTrue(text.contains("Not copied, could not be read:\n  /c/A001/LOCKED\n"), text)
        XCTAssertNil(BackupLogWriter.writeCustomLog(result: result, logFile: log, sources: [], destination: "/d"))
        XCTAssertTrue(try String(contentsOfFile: log).contains("Status: SUCCESS\n"))
    }
}
