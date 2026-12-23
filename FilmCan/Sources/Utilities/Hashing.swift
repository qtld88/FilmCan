import Foundation

enum Hashing {
    static func hash(for url: URL, algorithm: FilmCanHashAlgorithm) -> String? {
        guard let data = hashData(for: url, algorithm: algorithm) else { return nil }
        return data.hexString
    }

    static func hashData(for url: URL, algorithm: FilmCanHashAlgorithm) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        let bufferSize = DriveUtilities.isExFAT(path: url.path) ? (4 * 1024 * 1024) : (1024 * 1024)
        return hashData(handle: handle, bufferSize: bufferSize, algorithm: algorithm)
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
