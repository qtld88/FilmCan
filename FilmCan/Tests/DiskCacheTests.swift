import XCTest
@testable import FilmCan

/// What the Mac still holds in memory for a file, read with `mincore`: proof that a
/// verification reads the drive and that a copy is flushed before it gets its name.
final class DiskCacheTests: XCTestCase {

    private var dir: URL!
    /// The short first piece keeps the second off page boundaries: macOS then holds the
    /// data in memory until the flush, instead of sending it straight to the drive.
    private let pieces = [100, 1 << 20]
    private var size: Int { pieces.reduce(0, +) }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("disk-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func randomData(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        arc4random_buf(&bytes, count)
        return Data(bytes)
    }

    /// Pages of the file held in memory, and those not yet written to the drive.
    private func pages(_ url: URL) throws -> (inMemory: Int, unwritten: Int) {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw POSIXError(.ENOENT) }
        defer { close(fd) }
        let map = try XCTUnwrap(mmap(nil, size, PROT_READ, MAP_SHARED, fd, 0))
        guard map != MAP_FAILED else { throw POSIXError(.ENOMEM) }
        defer { munmap(map, size) }
        let page = Int(getpagesize())
        var state = [CChar](repeating: 0, count: (size + page - 1) / page)
        guard mincore(map, size, &state) == 0 else { throw POSIXError(.EINVAL) }
        let modified = CChar(MINCORE_MODIFIED | MINCORE_MODIFIED_OTHER)
        return (state.filter { $0 & CChar(MINCORE_INCORE) != 0 }.count, state.filter { $0 & modified != 0 }.count)
    }

    /// A file on the drive only, nothing of it in memory.
    private func writeUncached(_ name: String, flush: Bool = true) throws -> URL {
        let url = dir.appendingPathComponent(name)
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        let h = try FileHandle(forWritingTo: url)
        _ = fcntl(h.fileDescriptor, F_NOCACHE, 1)
        for n in pieces { try h.write(contentsOf: randomData(n)) }
        if flush { try h.synchronize() }
        try h.close()
        return url
    }

    func test_verificationReread_leavesNothingInMemory() async throws {
        let control = try writeUncached("control.mov")
        _ = try FileHandle(forReadingFrom: control).readToEnd()
        try XCTSkipUnless(try pages(control).inMemory > 0, "this volume does not show its file cache")

        let clip = try writeUncached("clip.mov")
        XCTAssertEqual(try pages(clip).inMemory, 0)
        _ = try await FanOutCopier.rereadHashDetached(url: clip, chunkSz: 64 * 1024, dropCache: false)
        XCTAssertEqual(try pages(clip).inMemory, 0,
                       "the re-read must come from the drive, not go through the memory of the Mac")
    }

    func test_finalizedFile_isFlushedToTheDrive() async throws {
        let control = try writeUncached("control.mov", flush: false)
        try XCTSkipUnless(try pages(control).unwritten > 0, "this volume does not show unwritten data")

        // Several files: macOS may push one out on its own just before we look.
        for i in 0..<24 {
            let full = i % 4 == 3
            let url = dir.appendingPathComponent("clip-\(i).mov")
            let writer = try await DestWriter(destPath: url.path, displayName: "d", verifyMode: .fast,
                                              requiresFullFsync: full)
            for n in pieces { try await writer.write(data: randomData(n)) }
            _ = try await writer.finalize(fileHash: "", sourceSize: Int64(size))
            XCTAssertEqual(try pages(url).unwritten, 0,
                           "a file gets its final name only once its data is on the drive (full flush: \(full))")
        }
    }
}
