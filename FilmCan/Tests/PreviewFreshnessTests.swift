import XCTest
@testable import FilmCan

/// The job size follows what lands anywhere on a card, not only in its root folder.
final class PreviewFreshnessTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("fresh-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? fm.removeItem(at: tmp) }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func write(_ rel: String, _ n: Int = 1_000) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: n).write(to: url(rel))
    }
    private func count(bypassCache: Bool = false) -> Int {
        PreviewCalculator.calculateTotalsAndSizes(for: [url("card").path], bypassCache: bypassCache).1
    }

    func test_aClipAddedInASubfolderIsCounted() throws {
        try write("card/DCIM/100/A.MP4")
        XCTAssertEqual(count(), 1, "setup")
        try write("card/DCIM/100/B.MP4")
        XCTAssertEqual(count(), 2)
    }

    func test_aClipLandingInAnEmptyFolderIsCounted() throws {
        try write("card/DCIM/100/A.MP4")
        try fm.createDirectory(at: url("card/DCIM/101"), withIntermediateDirectories: true)
        XCTAssertEqual(count(), 1, "setup")
        try write("card/DCIM/101/B.MP4")
        XCTAssertEqual(count(), 2)
    }

    func test_aClipRemovedFromASubfolderIsNoLongerCounted() throws {
        try write("card/DCIM/100/A.MP4")
        try write("card/DCIM/100/B.MP4")
        XCTAssertEqual(count(), 2, "setup")
        try fm.removeItem(at: url("card/DCIM/100/B.MP4"))
        XCTAssertEqual(count(), 1)
    }

    func test_aFileThatOnlyGrewIsSeenByTheRefreshOfRun() throws {
        try write("card/DCIM/100/A.MP4")
        let before = PreviewCalculator.calculateTotalsAndSizes(for: [url("card").path]).0
        let handle = try FileHandle(forWritingTo: url("card/DCIM/100/A.MP4"))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(repeating: 7, count: 1 << 20))
        try handle.close()
        XCTAssertEqual(PreviewCalculator.calculateTotalsAndSizes(for: [url("card").path]).0, before, "cached")
        XCTAssertGreaterThan(
            PreviewCalculator.calculateTotalsAndSizes(for: [url("card").path], bypassCache: true).0, before)
    }

    func test_validatingALargeCardStaysUnder20Milliseconds() throws {
        for folder in 0..<200 {
            for clip in 0..<25 { try write("card/DCIM/\(folder)/C\(clip).MP4", 1) }
        }
        XCTAssertEqual(count(), 5_000, "setup")
        let times = (0..<5).map { _ -> Double in
            let start = DispatchTime.now().uptimeNanoseconds
            XCTAssertEqual(count(), 5_000)
            return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        }
        print("PreviewCalculator validation, 5000 files in 200 folders: \(times.min()!) ms")
        XCTAssertLessThan(times.min()!, 20)
    }
}
