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
}
