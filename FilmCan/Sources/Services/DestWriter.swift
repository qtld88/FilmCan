import Foundation
import Darwin
import os

/// Destination names a counter must not take although they may not be on disk yet: every
/// path this run plans to write, and every counter name already given out. Compared case-
/// and normalization-insensitively, as on APFS and exFAT by default.
final class TakenNames: @unchecked Sendable {
    private let lock = NSLock()
    private var keys: Set<String>

    init(_ paths: [String] = []) { keys = Set(paths.map(Self.key)) }

    /// Takes `path`; false when it is already taken.
    func claim(_ path: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return keys.insert(Self.key(path)).inserted
    }

    static func key(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping.lowercased()
    }
}

/// Receives chunks via actor-safe methods, writes to a temp file,
/// then atomically renames to the final destination on finalize.
actor DestWriter {
    enum WriterError: Swift.Error, LocalizedError {
        case createFailed(errno: Int32)
        case writeFailed(String)
        case finalizeFailed(errno: Int32)
        case sizeMismatch(written: Int64, expected: Int64)

        var errorDescription: String? {
            switch self {
            case .createFailed(let code): return LF("could not be created (%@)", String(describing: Self.text(code)))
            case .writeFailed(let s): return LF("Write failed: %@", String(describing: s))
            case .finalizeFailed(let code):
                return code == EPERM || code == EACCES
                    ? L("could not be put in place: the file already there may be locked")
                    : LF("could not be put in place (%@)", String(describing: Self.text(code)))
            case .sizeMismatch(let written, let expected):
                return LF("Incomplete file: %@ bytes written, %@ expected", String(describing: written), String(describing: expected))
            }
        }

        private static func text(_ code: Int32) -> String { String(cString: strerror(code)) }
    }

    /// The POSIX code behind an error, however Foundation wrapped it.
    static func posixCode(_ error: any Swift.Error) -> Int32? {
        switch error {
        case WriterError.createFailed(let code), WriterError.finalizeFailed(let code): return code
        default: break
        }
        var next: NSError? = error as NSError
        while let e = next {
            if e.domain == NSPOSIXErrorDomain { return Int32(e.code) }
            next = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return nil
    }

    /// The temp name of a file being written. Cut to the 255 bytes a name can have, or a
    /// long name that is valid on the card could never be created.
    static func tempName(for fileName: String) -> String {
        var name = ".filmcan-\(UUID().uuidString)-\(fileName)"
        while name.utf8.count > 255 { name.removeLast() }
        return name
    }

    /// Creates a new file, under its own name from the start. `FileManager.createFile`
    /// goes through a helper file (`<name>.sb-…`) that nothing registers: a run starting
    /// on the same drive swept it, and the creation failed.
    static func createFile(atPath path: String, replacing: Bool = false) throws -> FileHandle {
        let fd = open(path, O_WRONLY | O_CREAT | O_CLOEXEC | (replacing ? 0 : O_EXCL), 0o666)
        guard fd >= 0 else { throw WriterError.createFailed(errno: errno) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    /// Thrown from `finalize` when `conflictPolicy == .skip` and the destination
    /// file already exists. Caller should treat the file as skipped, not failed.
    struct SkippedDueToConflict: Swift.Error {}

    struct Config {
        var destPath: String
        var displayName: String
        var verifyMode: VerifyMode
        var requiresFullFsync: Bool
        var chunkSize: Int?
    }

    private let destPath: String
    private let displayName: String
    private let verifyMode: VerifyMode
    private let requiresFullFsync: Bool

    private var tempFileURL: URL?
    private var tempName: String?
    private var writeHandle: FileHandle?
    private var finalized = false
    /// Bytes appended to the temp file so far; `finalize` refuses to rename the
    /// temp into place unless this matches the expected size.
    private var bytesWritten: Int64 = 0
    /// Where the file `finalize` replaced was set aside (`keepReplaced`). The caller settles
    /// it, then unregisters its name from `OrphanCleaner`.
    private(set) var replacedCopyPath: String?

    private let fm = FileManager.default

    /// Writes one file. Hash lists are recorded by the verify lane in `FanOutCopier`,
    /// not here.
    init(
        destPath: String,
        displayName: String,
        verifyMode: VerifyMode,
        requiresFullFsync: Bool
    ) async throws {
        self.destPath = destPath
        self.displayName = displayName
        self.verifyMode = verifyMode
        self.requiresFullFsync = requiresFullFsync

        try await setupTempFile()
    }

    private func setupTempFile() async throws {
        let destURL = URL(fileURLWithPath: destPath)
        let parent = destURL.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        let tempName = Self.tempName(for: destURL.lastPathComponent)
        let tempURL = parent.appendingPathComponent(tempName)

        // Register the name BEFORE the file exists on disk, so a concurrent run's
        // OrphanCleaner can never see this temp un-registered and delete it
        // mid-write (TOCTOU). Unregister on the create-failure path.
        OrphanCleaner.shared.registerActive(tempName)
        let handle: FileHandle
        do {
            handle = try IOPerfProbe.shared.measure(.tempCreate, key: displayName) {
                try Self.createFile(atPath: tempURL.path)
            }
        } catch {
            OrphanCleaner.shared.unregisterActive(tempName)
            throw error
        }
        tempFileURL = tempURL
        self.tempName = tempName
        // F_NOCACHE: backup writes are write-once and not re-read on this path
        // (the paranoid verify opens its own handle). Without it, writing a
        // multi-hundred-GB destination fills the unified buffer cache and, with
        // the equally-large source read, drives the system into memory pressure
        // (observed >30 GB, crash). Large sequential writes stay fast; durability
        // is still ensured by F_FULLFSYNC / synchronize() in finalize().
        _ = fcntl(handle.fileDescriptor, F_NOCACHE, 1)
        writeHandle = handle
    }

    /// Append a data chunk to the temp file.
    func write(data: Data) throws {
        guard let handle = writeHandle else {
            throw WriterError.writeFailed(L("No write handle (already finalized?)"))
        }
        // Own pool: called from an async loop that may not suspend between chunks,
        // so anything the write bridges or autoreleases must not pile up for the run.
        try IOPerfProbe.shared.measure(.destWrite, key: displayName, bytes: Int64(data.count)) {
            try autoreleasepool { try handle.write(contentsOf: data) }
        }
        bytesWritten += Int64(data.count)
    }

    /// Close and delete the temp file without renaming it. Used when the file
    /// must not land under its final name (e.g. the source read failed).
    func discard() {
        guard !finalized, let tempURL = tempFileURL else { return }
        finalized = true
        try? writeHandle?.close()
        writeHandle = nil
        try? fm.removeItem(at: tempURL)
        tempFileURL = nil
        if let n = tempName { OrphanCleaner.shared.unregisterActive(n) }
    }

    /// Flush, fsync, close, then atomically rename temp → final destination.
    /// - `sourceSize`: the source's byte count (logical size). When the bytes
    ///   written differ, the temp is deleted and `WriterError.sizeMismatch` is
    ///   thrown — an incomplete file never lands under its final name.
    /// - `conflictPolicy`: when `.skip` and dest exists, throws `SkippedDueToConflict`.
    ///   When `.increment`, finds an unused name using `counterTemplate` (e.g. `"_001"`);
    ///   when every name is taken, throws `SkippedDueToConflict` too.
    /// - `keepReplaced`: a file this write replaces is renamed aside, not overwritten
    ///   (`replacedCopyPath`).
    /// - `mayLand`: asked last, before the rename. False when the run gave this drive up
    ///   while it was flushing: the temp is deleted.
    @discardableResult
    func finalize(
        fileHash: String, sourceSize: Int64,
        conflictPolicy: OrganizationPreset.DuplicatePolicy = .overwrite,
        counterTemplate: String = "_001",
        takenNames: TakenNames = TakenNames(),
        keepReplaced: Bool = false,
        mayLand: @Sendable () -> Bool = { true }
    ) async throws -> String {
        guard !finalized, let tempURL = tempFileURL, let handle = writeHandle else { return destPath }

        if bytesWritten != sourceSize {
            let written = bytesWritten
            discard()
            throw WriterError.sizeMismatch(written: written, expected: sourceSize)
        }

        let destURL = URL(fileURLWithPath: destPath)

        if conflictPolicy == .skip && fm.fileExists(atPath: destURL.path) {
            finalized = true
            try? handle.close()
            writeHandle = nil
            try? fm.removeItem(at: tempURL)
            tempFileURL = nil
            if let n = tempName { OrphanCleaner.shared.unregisterActive(n) }
            throw SkippedDueToConflict()
        }

        let effectiveDestURL: URL
        if conflictPolicy == .increment && fm.fileExists(atPath: destURL.path) {
            guard let free = Self.findUnusedPath(
                base: destURL, template: counterTemplate, taken: takenNames) else {
                // No free name: the existing files stay, and the caller reports a conflict.
                abandonTemp(tempURL)
                throw SkippedDueToConflict()
            }
            effectiveDestURL = free
        } else {
            effectiveDestURL = destURL
        }

        var aside: URL?
        if keepReplaced, conflictPolicy == .overwrite, Self.isNonDirectory(effectiveDestURL.path) {
            let url = URL(fileURLWithPath: effectiveDestURL.path + FanOutCopier.replacedSuffix)
            // Before the first rename: a run starting on this drive would "recover" it.
            OrphanCleaner.shared.registerActive(url.lastPathComponent)
            aside = url
        }

        // Any failure from here on (flush, close, rename) must not leave the temp
        // behind: it is removed and unregistered before the error propagates.
        // `finalized` is set only once the file is under its final name.
        do {
            try flushCloseAndRename(handle: handle, tempURL: tempURL, to: effectiveDestURL, aside: aside, mayLand: mayLand)
        } catch {
            abandonTemp(tempURL)
            if let aside { OrphanCleaner.shared.unregisterActive(aside.lastPathComponent) }
            throw error
        }
        replacedCopyPath = aside?.path
        finalized = true
        tempFileURL = nil

        if let n = tempName { OrphanCleaner.shared.unregisterActive(n) }
        return effectiveDestURL.path
    }

    private func abandonTemp(_ tempURL: URL) {
        finalized = true
        try? writeHandle?.close()
        writeHandle = nil
        try? fm.removeItem(at: tempURL)
        tempFileURL = nil
        if let n = tempName { OrphanCleaner.shared.unregisterActive(n) }
    }

    private static func isNonDirectory(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 && (st.st_mode & S_IFMT) != S_IFDIR
    }

    /// A drive without a flush of its own is no error; one that could not keep the bytes is.
    static func settle(_ result: Int32, _ code: Int32) throws {
        guard result != 0, ![ENOTSUP, EOPNOTSUPP, EINVAL, ENOTTY].contains(code) else { return }
        throw WriterError.finalizeFailed(errno: code)
    }

    private func flushCloseAndRename(handle: FileHandle, tempURL: URL, to effectiveDestURL: URL,
                                     aside: URL?, mayLand: () -> Bool) throws {
        try IOPerfProbe.shared.measure(.flush, key: displayName) {
            if requiresFullFsync {
                let fd = handle.fileDescriptor
                if fcntl(fd, F_FULLFSYNC) == -1 {
                    os_log(
                        "F_FULLFSYNC not honored on %{public}@ (errno=%d), falling back to fsync — drive cache flush not guaranteed",
                        log: OSLog(subsystem: "com.filmcan.app", category: "DestWriter"),
                        type: .error,
                        destPath,
                        errno
                    )
                    try Self.settle(fsync(fd), errno)
                }
            } else {
                try handle.synchronize()
            }
        }

        try handle.close()
        writeHandle = nil
        guard mayLand() else { throw WriterError.finalizeFailed(errno: ETIMEDOUT) }

        // POSIX rename(2) — atomic within the same volume
        let failure: Int32? = IOPerfProbe.shared.measure(.rename, key: displayName) {
            // An aside left by an earlier run is the older copy: it is not replaced.
            var movedAside = false
            if let aside, !Self.isNonDirectory(aside.path) {
                if let code = Self.rename(effectiveDestURL, aside) { return code }
                movedAside = true
            }
            let code = Self.rename(tempURL, effectiveDestURL)
            if code != nil, movedAside, let aside, Self.rename(aside, effectiveDestURL) != nil {
                DebugLog.error("Earlier copy not put back: it is at \(aside.path)")
            }
            return code
        }
        if let failure { throw WriterError.finalizeFailed(errno: failure) }
    }

    /// Nil on success, else errno.
    private static func rename(_ from: URL, _ to: URL) -> Int32? {
        from.withUnsafeFileSystemRepresentation { fRep in
            to.withUnsafeFileSystemRepresentation { tRep in
                guard let f = fRep, let t = tRep else { return EINVAL }
                return Darwin.rename(f, t) == 0 ? nil : errno
            }
        }
    }

    /// The first free name for `base` in the counter style, nil when all 999 are taken:
    /// a name on disk or in `taken` is never returned. A style without `001` has no number to
    /// raise, so it is tried as it is, then with `_002`, `_003`… added ("-v1", "-v1_002").
    private static func findUnusedPath(base: URL, template: String, taken: TakenNames) -> URL? {
        let dir = base.deletingLastPathComponent()
        let ext = base.pathExtension
        let stem = base.deletingPathExtension().lastPathComponent
        for counter in 1...999 {
            let suffix = counterSuffix(template: template, counter: counter)
            let candidate = dir.appendingPathComponent(ext.isEmpty ? stem + suffix : "\(stem)\(suffix).\(ext)")
            if !FileManager.default.fileExists(atPath: candidate.path), taken.claim(candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private static func counterSuffix(template: String, counter: Int) -> String {
        let style = template.trimmingCharacters(in: .whitespaces).isEmpty ? "_001" : template
        let number = String(format: "%03d", counter)
        return style.contains("001")
            ? style.replacingOccurrences(of: "001", with: number)
            : (counter == 1 ? style : "\(style)_\(number)")
    }

    /// `name` is what `findUnusedPath` can make of `original` in one of `styles`.
    static func isCounterName(_ name: String, of original: String, styles: [String]) -> Bool {
        let a = name as NSString, b = original as NSString
        let stem = (b.deletingPathExtension as NSString).lastPathComponent
        let numbered = (a.deletingPathExtension as NSString).lastPathComponent
        guard a.pathExtension == b.pathExtension, numbered.count > stem.count, numbered.hasPrefix(stem),
              a.deletingLastPathComponent == b.deletingLastPathComponent else { return false }
        let suffix = String(numbered.dropFirst(stem.count))
        return styles.contains { style in
            (1...999).contains { counterSuffix(template: style, counter: $0) == suffix }
        }
    }

    deinit {
        if !finalized, let tempURL = tempFileURL {
            try? writeHandle?.close()
            try? fm.removeItem(at: tempURL)
        }
        if let n = tempName {
            OrphanCleaner.shared.unregisterActive(n)
        }
    }
}
