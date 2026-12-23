import Foundation

enum Hashing {
    static func hash(for url: URL, algorithm: FilmCanHashAlgorithm) -> String? {
        guard let data = hashData(for: url, algorithm: algorithm) else { return nil }
        return data.hexString
    }

    static func hashData(for url: URL, algorithm: FilmCanHashAlgorithm) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        let size = readPastCache(handle.fileDescriptor)
        // Without the cache there is no read-ahead: big reads keep the drive's pace.
        return hashData(handle: handle, bufferSize: min(max(size, 1), 8 * 1024 * 1024), algorithm: algorithm)
    }

    /// The next reads of `fd` come from the drive. `F_NOCACHE` alone still serves the pages
    /// another app left in memory: they are dropped first (written out if still pending).
    /// Best effort. Returns the file's byte count.
    @discardableResult
    static func readPastCache(_ fd: Int32) -> Int {
        _ = fcntl(fd, F_NOCACHE, 1)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_size > 0 else { return 0 }
        let size = Int(info.st_size)
        if let map = mmap(nil, size, PROT_READ, MAP_SHARED, fd, 0), map != MAP_FAILED {
            _ = msync(map, size, MS_SYNC | MS_INVALIDATE)
            munmap(map, size)
        }
        return size
    }

    /// Nil when a read fails (bad sector, pulled drive).
    static func hashData(handle: FileHandle, bufferSize: Int, algorithm: FilmCanHashAlgorithm) -> Data? {
        guard let hasher = makeHasher(algorithm: algorithm) else { return nil }
        do {
            // `read(upToCount:)`, never `readData(ofLength:)`: that one reports a read
            // error as an Objective-C exception, which Swift cannot catch.
            while try autoreleasepool(invoking: {
                guard let data = try handle.read(upToCount: bufferSize), !data.isEmpty else { return false }
                hasher.update(data: data)
                return true
            }) {}
        } catch {
            DebugLog.warn("Read error while hashing: \(error.localizedDescription)")
            return nil
        }

        return hasher.finalize()
    }

    private static func makeHasher(algorithm: FilmCanHashAlgorithm) -> StreamingHasher? {
        switch algorithm {
        case .xxh128:
            return XXH128StreamingHasher()
        }
    }

    
}
