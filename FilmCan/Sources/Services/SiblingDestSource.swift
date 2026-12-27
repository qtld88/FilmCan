import Foundation
import Darwin

actor SiblingDestSource {
    /// Dates of the repaired files and folders (failures logged once per volume).
    nonisolated let dates = FolderDateLedger()
    enum Error: Swift.Error, LocalizedError {
        case noSiblingFound(String)
        case siblingVerifyFailed(String)
        case readFailed(String)
        case hashMismatch(String, String, String)

        var errorDescription: String? {
            switch self {
            case .noSiblingFound(let s): return LF("No verified sibling found for: %@", String(describing: s))
            case .siblingVerifyFailed(let s): return LF("Sibling verification failed: %@", String(describing: s))
            case .readFailed(let s): return LF("Read from sibling failed: %@", String(describing: s))
            case .hashMismatch(let f, let e, let a):
                return LF("Checksum mismatch on %@: expected %@, actual %@", String(describing: f), String(describing: e), String(describing: a))
            }
        }
    }

    func findVerifiedSibling(fileName: String, in destResults: [DestResult], expectedHash: String) async throws -> String? {
        let verified = destResults.filter { $0.success }
        for result in verified {
            let candidate = (result.destinationPath as NSString).appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: candidate) else { continue }

            let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: candidate))
            defer { try? handle.close() }
            fcntl(handle.fileDescriptor, F_NOCACHE, 1)

            guard let hasher = XXH128StreamingHasher() else {
                throw Error.readFailed(L("XXH128 unavailable"))
            }
            // Drain the autorelease pool per chunk: FileHandle.read returns
            // autoreleased Data that would otherwise accumulate for the whole file
            // (multi-GB), driving system memory pressure — the same hazard the
            // fan-out engine guards against in rereadHashDetached.
            while try autoreleasepool(invoking: {
                guard let data = try handle.read(upToCount: 4 * 1024 * 1024), !data.isEmpty else { return false }
                hasher.update(data: data)
                return true
            }) {}
            let hash = hasher.finalize().hexString
            if hash == expectedHash {
                return candidate
            }
        }
        return nil
    }

    func copyFromSibling(fileName: String, from sourcePath: String, to destPath: String, expectedHash: String, requiresFullFsync: Bool, chunkSize: Int = 4 * 1024 * 1024, control: RepairControl? = nil) async throws {
        // Registered before the file exists, as in `DestWriter`: a run that starts on this
        // drive meanwhile sweeps the unregistered temps of its folders.
        let tempName = DestWriter.tempName(for: (destPath as NSString).lastPathComponent)
        OrphanCleaner.shared.registerActive(tempName)
        do {
            try copy(fileName: fileName, from: sourcePath, to: destPath, tempName: tempName,
                     expectedHash: expectedHash, requiresFullFsync: requiresFullFsync, chunkSize: chunkSize, control: control)
        } catch {
            // Nothing of a failed copy stays on the drive.
            try? FileManager.default.removeItem(
                atPath: ((destPath as NSString).deletingLastPathComponent as NSString).appendingPathComponent(tempName))
            OrphanCleaner.shared.unregisterActive(tempName)
            throw error
        }
        OrphanCleaner.shared.unregisterActive(tempName)
    }

    private func copy(fileName: String, from sourcePath: String, to destPath: String, tempName: String,
                      expectedHash: String, requiresFullFsync: Bool, chunkSize: Int, control: RepairControl?) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourcePath) else {
            throw Error.noSiblingFound(fileName)
        }

        let srcURL = URL(fileURLWithPath: sourcePath)
        let destURL = URL(fileURLWithPath: destPath)
        try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let srcHandle = try FileHandle(forReadingFrom: srcURL)
        defer { try? srcHandle.close() }
        fcntl(srcHandle.fileDescriptor, F_NOCACHE, 1)

        let tempURL = destURL.deletingLastPathComponent().appendingPathComponent(tempName)
        let destHandle = try DestWriter.createFile(atPath: tempURL.path)
        defer { try? destHandle.close() }
        fcntl(destHandle.fileDescriptor, F_NOCACHE, 1)

        guard let hasher = XXH128StreamingHasher() else {
            try? fm.removeItem(at: tempURL)
            throw Error.readFailed(L("XXH128 unavailable"))
        }
        // Per-chunk autorelease drain (see findVerifiedSibling): repairing a
        // multi-hundred-GB clip would otherwise grow resident memory by the full
        // file size and crash under memory pressure.
        while try autoreleasepool(invoking: {
            guard let data = try srcHandle.read(upToCount: chunkSize), !data.isEmpty else { return false }
            try control?.checkStop()
            try destHandle.write(contentsOf: data)
            hasher.update(data: data)
            control?.add(Int64(data.count), of: fileName)
            return true
        }) {}
        // exFAT/USB/SD destinations (often the drive that just failed) don't honor
        // a plain fsync — flush with F_FULLFSYNC there, matching DestWriter.
        if requiresFullFsync {
            if fcntl(destHandle.fileDescriptor, F_FULLFSYNC) == -1 {
                try destHandle.synchronize()
            }
        } else {
            try destHandle.synchronize()
        }

        let actualHash = hasher.finalize().hexString
        guard actualHash == expectedHash else {
            try? fm.removeItem(at: tempURL)
            throw Error.hashMismatch(fileName, expectedHash, actualHash)
        }

        let renamed = tempURL.withUnsafeFileSystemRepresentation { tempPath -> Int32 in
            destURL.withUnsafeFileSystemRepresentation { destPathRep in
                guard let t = tempPath, let d = destPathRep else { return -1 }
                return Darwin.rename(t, d)
            }
        }
        guard renamed == 0 else {
            try? fm.removeItem(at: tempURL)
            throw Error.readFailed(LF("rename(2) failed for %@ (errno=%@)", String(describing: destURL.path), String(describing: errno)))
        }

        // The streamed hash only proves the bytes we handed to the drive. Read the
        // repaired copy back from disk (no cache) before calling it repaired; a copy
        // that does not read back identical is removed.
        try Self.checkOnDisk(path: destURL.path, fileName: fileName, expectedHash: expectedHash,
                             chunkSize: chunkSize)
        dates.copyDates(from: sourcePath, to: destURL.path)
    }

    /// Re-reads `path` with caching off and throws unless its xxh128 is `expectedHash`.
    /// A file that does not match (or cannot be read) is removed.
    static func checkOnDisk(path: String, fileName: String, expectedHash: String,
                            chunkSize: Int = 4 * 1024 * 1024) throws {
        let fm = FileManager.default
        let actual: String
        do {
            let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
            defer { try? handle.close() }
            fcntl(handle.fileDescriptor, F_NOCACHE, 1)
            guard let hasher = XXH128StreamingHasher() else { throw Error.readFailed(L("XXH128 unavailable")) }
            while try autoreleasepool(invoking: {
                guard let data = try handle.read(upToCount: chunkSize), !data.isEmpty else { return false }
                hasher.update(data: data)
                return true
            }) {}
            actual = hasher.finalize().hexString
        } catch {
            try? fm.removeItem(atPath: path)
            throw Error.readFailed(LF("Read-back of %@ failed: %@", String(describing: fileName), String(describing: error.localizedDescription)))
        }
        guard actual.lowercased() == expectedHash.lowercased() else {
            try? fm.removeItem(atPath: path)
            throw Error.hashMismatch(fileName, expectedHash, actual)
        }
    }
}
