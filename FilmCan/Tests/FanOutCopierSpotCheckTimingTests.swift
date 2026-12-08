import XCTest
@testable import FilmCan

/// Fast wall time with and without the spot check, on ~1 GiB of temp files: a few
/// large clips, then two thousand small ones (one open + re-read per file is where a
/// regression would show). Opt-in, it writes ~12 GiB:
/// `TEST_RUNNER_FILMCAN_TIMING=1 xcodebuild test … -only-testing:FilmCanTests/FanOutCopierSpotCheckTimingTests`
final class FanOutCopierSpotCheckTimingTests: XCTestCase {

    private let fm = FileManager.default
    private var tmpDir: URL!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["FILMCAN_TIMING"] == "1",
                          "timing comparison is opt-in (FILMCAN_TIMING=1)")
        tmpDir = fm.temporaryDirectory.appendingPathComponent("spot-timing-\(UUID().uuidString)")
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tmpDir { try? fm.removeItem(at: tmpDir) }
    }

    private func makeCard(_ name: String, files: Int, bytesEach: Int) throws -> URL {
        let card = tmpDir.appendingPathComponent(name)
        try fm.createDirectory(at: card, withIntermediateDirectories: true)
        var block = [UInt8](repeating: 0, count: min(bytesEach, 8 << 20))
        for i in 0..<files {
            let url = card.appendingPathComponent(String(format: "C%04d.MOV", i))
            fm.createFile(atPath: url.path, contents: nil)
            let h = try FileHandle(forWritingTo: url)
            var left = bytesEach
            while left > 0 {
                let n = min(left, block.count)
                block.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
                try h.write(contentsOf: block[0..<n])
                left -= n
            }
            try h.close()
        }
        return card
    }

    private func timedRun(card: URL, spot: Bool) async throws -> TimeInterval {
        let dest = tmpDir.appendingPathComponent("dest")
        try? fm.removeItem(at: dest)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        var cfg = FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "dest",
                                             verifyMode: .fast, requiresFullFsync: false, chunkSize: nil)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg._testSpotCheckSource = spot
        let started = Date()
        let results = try await FanOutCopier(config: cfg).run()
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertTrue(results.allSatisfy(\.success))
        try? fm.removeItem(at: dest)
        return elapsed
    }

    private func compare(_ label: String, card: URL, rounds: Int = 3) async throws {
        _ = try await timedRun(card: card, spot: false)   // warm-up
        var off: [TimeInterval] = [], on: [TimeInterval] = []
        for _ in 0..<rounds {
            off.append(try await timedRun(card: card, spot: false))
            on.append(try await timedRun(card: card, spot: true))
        }
        func median(_ v: [TimeInterval]) -> TimeInterval { v.sorted()[v.count / 2] }
        let mOff = median(off), mOn = median(on)
        print(String(format: "SPOT-TIMING %@: off median %.3f s %@, on median %.3f s %@, delta %+.1f%%",
                     label, mOff, off.map { String(format: "%.3f", $0) }.description,
                     mOn, on.map { String(format: "%.3f", $0) }.description, (mOn / mOff - 1) * 100))
    }

    func test_fastWallTime_largeClips() async throws {
        let card = try makeCard("LARGE", files: 4, bytesEach: 256 << 20)
        try await compare("4 x 256 MiB", card: card)
    }

    func test_fastWallTime_smallFiles() async throws {
        let card = try makeCard("SMALL", files: 2000, bytesEach: 512 << 10)
        try await compare("2000 x 512 KiB", card: card)
    }
}
