import XCTest
@testable import FilmCan

final class ASCMHLReaderTests: XCTestCase {
    func testRoundTripWithWriter() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("rt-\(UUID().uuidString)/ascmhl")
        let w = try ASCMHLWriter(ascmhlDir: dir, rollName: "A001")
        try await w.append(relPath: "Clips/A001C001.mov", size: 42, hash: "0ea03b369a463d9d2ad5f8e0c1b4a9f3", mtime: nil)
        try await w.append(relPath: "Sidecar.txt", size: 7, hash: "ffffffffffffffffffffffffffffffff", mtime: nil)
        try await w.seal()

        let entries = try ASCMHLReader.read(url: URL(fileURLWithPath: w.manifestPath))
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].relPath, "Clips/A001C001.mov")
        XCTAssertEqual(entries[0].size, 42)
        XCTAssertEqual(entries[0].hash, "0ea03b369a463d9d2ad5f8e0c1b4a9f3")
        XCTAssertEqual(entries[1].relPath, "Sidecar.txt")
    }

    func test_standardDate_readsTheSameAsTheFormatter() {
        let formatter = ISO8601DateFormatter()
        for text in ["2026-12-26T14:03:09Z", "2024-02-29T23:59:59+01:00", "2025-06-30T00:00:00-09:30",
                     "1970-01-01T00:00:00Z", "1969-12-31T23:59:59Z", "1980-01-01T00:00:00+14:00"] {
            XCTAssertEqual(ASCMHLReader.standardDate(text), formatter.date(from: text).map { Int64($0.timeIntervalSince1970) }, text)
        }
        for other in ["2025-02-31T10:00:00Z", "2025-13-01T10:00:00Z", "2025-01-01T10:00:00.250Z",
                      "2025-01-01T10:00:00", "2025-01-01 10:00:00Z", "2025-01-01T10:00:00+0100", ""] {
            XCTAssertNil(ASCMHLReader.standardDate(other), other)
        }
    }
}
