import XCTest
import Darwin
@testable import FilmCan

/// Field report: FilmCan passed 40 GB of memory a few minutes into a card copy to one
/// fast SSD (autoreleased chunks kept alive by the async source loop). The engine now
/// reads through `SourceReads.readChunk` (pread into its own buffer); this reads the
/// same 32 MB file 40 times (1.28 GB) so a leak would show in full.
final class SourceReadMemoryTests: XCTestCase {

    private func footprintBytes() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }

    private func makeFile(megabytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("readmem-\(UUID().uuidString).bin")
        let mb = Data((0..<(1024 * 1024)).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let h = try FileHandle(forWritingTo: url)
        for _ in 0..<megabytes { try h.write(contentsOf: mb) }
        try h.close()
        return url
    }

    /// The engine's retrying source read (pread into its own buffer) frees each chunk
    /// as soon as it is dropped.
    func test_sourceReads_readChunk_doesNotKeepChunksAlive() async throws {
        let url = try makeFile(megabytes: 32)
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let reads = SourceReads(policy: SourceReadPolicy(), shouldCancel: nil)
        let chunk = 4 * 1024 * 1024
        let before = footprintBytes()
        var total = 0
        for _ in 0..<40 {
            var offset: Int64 = 0
            while let data = try await reads.readChunk(
                fd: handle.fileDescriptor, path: url.path, root: url.path, offset: offset, count: chunk) {
                total += data.count
                offset += Int64(data.count)
            }
        }
        let grown = footprintBytes() - before
        XCTAssertEqual(total, 40 * 32 * 1024 * 1024)
        XCTAssertLessThan(grown, 256 * 1_000_000,
                          "reading 1.28 GB in chunks must not keep the chunks in memory")
        XCTAssertEqual(reads.snapshot[url.path] ?? SourceHealth(), SourceHealth())
    }
}
