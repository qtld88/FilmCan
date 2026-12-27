import Foundation

// Source read retry, read timing and the per-source health verdict are ported
// from AlphaReplica (GPL-3.0, like FilmCan): `SourceReads.read` in
// Sources/ReplicaEngine/FileIO.swift and `SourceHealth` in CopyModel.swift.

/// How a source behaved while this run read it. One value per source root.
struct SourceHealth: Codable, Equatable, Sendable {
    enum Verdict: String, Codable, Sendable {
        /// Nothing unusual.
        case good
        /// Reads needed a retry or were very slow, but every read worked in the end.
        case suspect
        /// A read never worked, or the source returned different data for the same bytes.
        case unreliable
    }

    /// Reads that failed, then worked when tried again.
    var retriedReads = 0
    /// Reads that took longer than `SourceReadPolicy.slowReadSeconds`.
    var slowReads = 0
    /// Of those, reads longer than `SourceReadPolicy.verySlowReadSeconds`.
    var verySlowReads = 0
    /// Reads that failed every attempt.
    var failedReads = 0
    /// Pieces read twice that differed (filled by the spot check).
    var spotMismatches = 0
    /// Files whose second full read differed from the first (filled by escalation).
    var filesReadDifferently = 0
    /// The card was pulled or the drive went away. Kept out of `verdict`: a pulled
    /// card says nothing about its health, but must never be shown as good.
    var disconnected = false
    /// Files (relative to the source root) behind the counts above, sorted, at most
    /// `maxListedFiles`.
    var files: [String] = []
    /// More files were concerned than `files` lists.
    var moreFiles = false

    static let maxListedFiles = 10

    var verdict: Verdict {
        if failedReads > 0 || spotMismatches > 0 || filesReadDifferently > 0 { return .unreliable }
        // One slow read is a drive that was asleep.
        if retriedReads > 0 || slowReads >= 3 || verySlowReads > 0 { return .suspect }
        return .good
    }

    mutating func note(file: String) {
        guard !files.contains(file) else { return }
        guard files.count < Self.maxListedFiles else { moreFiles = true; return }
        files.append(file)
        files.sort()
    }

    /// Adds what another reading of the same source saw.
    mutating func add(_ other: SourceHealth) {
        retriedReads += other.retriedReads
        slowReads += other.slowReads
        verySlowReads += other.verySlowReads
        failedReads += other.failedReads
        spotMismatches += other.spotMismatches
        filesReadDifferently += other.filesReadDifferently
        disconnected = disconnected || other.disconnected
        other.files.forEach { note(file: $0) }
        moreFiles = moreFiles || other.moreFiles
    }

    /// `path` relative to `root`; the file name when it is not inside it.
    static func relative(_ path: String, root: String) -> String {
        let prefix = root.hasSuffix("/") ? root : root + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : (path as NSString).lastPathComponent
    }
}

extension SourceHealth {
    private enum CodingKeys: String, CodingKey {
        case retriedReads, slowReads, verySlowReads, failedReads, spotMismatches, filesReadDifferently
        case disconnected, files, moreFiles
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        retriedReads = try c.decodeIfPresent(Int.self, forKey: .retriedReads) ?? 0
        slowReads = try c.decodeIfPresent(Int.self, forKey: .slowReads) ?? 0
        verySlowReads = try c.decodeIfPresent(Int.self, forKey: .verySlowReads) ?? 0
        failedReads = try c.decodeIfPresent(Int.self, forKey: .failedReads) ?? 0
        spotMismatches = try c.decodeIfPresent(Int.self, forKey: .spotMismatches) ?? 0
        filesReadDifferently = try c.decodeIfPresent(Int.self, forKey: .filesReadDifferently) ?? 0
        disconnected = try c.decodeIfPresent(Bool.self, forKey: .disconnected) ?? false
        files = try c.decodeIfPresent([String].self, forKey: .files) ?? []
        moreFiles = try c.decodeIfPresent(Bool.self, forKey: .moreFiles) ?? false
    }
}

/// Retry and timing limits for source reads. Not a user setting.
struct SourceReadPolicy: Sendable {
    /// Pause before attempt 2, 3, 4 and 5. A card controller that hiccups usually
    /// answers again within a second (a USB reset takes about that long); 1.85 s in
    /// total stays short enough that one bad read never stalls a healthy run.
    static let defaultPauses: [TimeInterval] = [0.1, 0.25, 0.5, 1.0]
    /// A card read slower than this is worth reporting (AlphaReplica's limit for cards).
    static let defaultSlowReadSeconds: TimeInterval = 5

    var pauses: [TimeInterval] = defaultPauses
    var slowReadSeconds: TimeInterval = defaultSlowReadSeconds
    /// Longer than any drive takes to wake up.
    var verySlowReadSeconds: TimeInterval = 30

    var attempts: Int { pauses.count + 1 }
}

/// Every read of a source goes through here: timed, tried again when it fails (a
/// failing card often succeeds the next time), and recorded in its root's
/// `SourceHealth`. Reads use `pread` at an explicit offset, so a retry reads the
/// same bytes and the caller only ever gets a complete, successful chunk.
final class SourceReads: @unchecked Sendable {
    /// Called before each attempt; throwing makes that attempt fail. Test seam.
    typealias AttemptHook = @Sendable (_ path: String, _ offset: Int64, _ attempt: Int) throws -> Void
    /// Called after a successful read with the bytes read; may change them, as a
    /// failing card returning wrong data would. Test seam.
    typealias ReadMutator = @Sendable (_ path: String, _ offset: Int64, _ bytes: UnsafeMutableRawBufferPointer) -> Void

    let policy: SourceReadPolicy
    private let attemptHook: AttemptHook?
    private let readMutator: ReadMutator?
    private let shouldCancel: (@Sendable () -> Bool)?
    private let lock = NSLock()
    private var health: [String: SourceHealth] = [:]
    /// Files with a retried, slow or failed read this run: their whole source is
    /// read again in Fast (a per-root count cannot say which file it was).
    private var anomalousPaths: Set<String> = []
    /// What sat at each root when the run started, and the roots since replaced.
    private var identities: [String: SourceRootIdentity] = [:]
    private var replacedRoots: Set<String> = []
    #if DEBUG
    private var bytesByPath: [String: Int64] = [:]
    #endif

    init(policy: SourceReadPolicy, shouldCancel: (@Sendable () -> Bool)?,
         attemptHook: AttemptHook? = nil, readMutator: ReadMutator? = nil) {
        self.policy = policy
        self.shouldCancel = shouldCancel
        self.attemptHook = attemptHook
        self.readMutator = readMutator
    }

    /// Forgets every count; each root starts `good`.
    func reset(roots: [String]) {
        let found = roots.compactMap { root in SourceRootIdentity.of(root: root).map { (root, $0) } }
        lock.lock(); defer { lock.unlock() }
        identities = Dictionary(found, uniquingKeysWith: { a, _ in a })
        replacedRoots.removeAll()
        health = Dictionary(roots.map { ($0, SourceHealth()) }, uniquingKeysWith: { a, _ in a })
        anomalousPaths.removeAll()
        #if DEBUG
        bytesByPath.removeAll()
        #endif
    }

    /// True once a read of `path` needed a retry, was slow, or failed every attempt.
    func hadAnomaly(path: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return anomalousPaths.contains(path)
    }

    #if DEBUG
    /// Bytes successfully read per file path this run (tests count extra reads).
    var bytesReadByPath: [String: Int64] {
        lock.lock(); defer { lock.unlock() }
        return bytesByPath
    }
    #endif

    var snapshot: [String: SourceHealth] {
        lock.lock(); defer { lock.unlock() }
        return health
    }

    /// Updates one root's health (also the entry point for spot checks).
    func record(root: String, _ body: (inout SourceHealth) -> Void) {
        lock.lock(); defer { lock.unlock() }
        body(&health[root, default: SourceHealth()])
    }

    /// True when another card or folder now sits at `root` (false when it is gone or was
    /// never seen). The root then counts as disconnected. Ask only on a doubt.
    func rootWasReplaced(_ root: String) -> Bool {
        lock.lock()
        let known = replacedRoots.contains(root)
        let recorded = identities[root]
        lock.unlock()
        if known { return true }
        guard let recorded, let now = SourceRootIdentity.of(root: root), recorded.isReplaced(by: now) else {
            return false
        }
        lock.lock(); replacedRoots.insert(root); lock.unlock()
        record(root: root) { $0.disconnected = true }
        return true
    }

    /// True for the errors a pulled card or unplugged drive gives, or when the
    /// source root is gone: retrying cannot help and says nothing about health.
    func isDisconnected(_ error: Swift.Error, root: String) -> Bool {
        if let posix = error as? POSIXError, [.ENXIO, .ENODEV].contains(posix.code) { return true }
        return !root.isEmpty && (!FileManager.default.fileExists(atPath: root) || rootWasReplaced(root))
    }

    /// Reads up to `count` bytes of `fd` at `offset`; nil at end of file.
    ///
    /// Throws the last read error once every attempt failed (counted as a failed
    /// read), the read error at once when the source is disconnected (not counted),
    /// or `CancellationError` when the user stops during a pause (not counted).
    /// Only the user's Stop (`shouldCancel`) cancels; a cancelled task does not.
    func readChunk(fd: Int32, path: String, root: String, offset: Int64, count: Int) async throws -> Data? {
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: count, alignment: 16)
        var handedOff = false
        defer { if !handedOff { buffer.deallocate() } }

        let attempts = policy.attempts
        var lastError: Swift.Error = POSIXError(.EIO)
        for attempt in 1...attempts {
            if attempt > 1 {
                try await pause(policy.pauses[attempt - 2])
            }
            let started = DispatchTime.now().uptimeNanoseconds
            do {
                try attemptHook?(path, offset, attempt)
                let n = try Self.preadFully(fd, buffer, count, offset)
                let seconds = Double(DispatchTime.now().uptimeNanoseconds &- started) / 1e9
                if n > 0 { readMutator?(path, offset, UnsafeMutableRawBufferPointer(start: buffer, count: n)) }
                #if DEBUG
                lock.lock(); bytesByPath[path, default: 0] += Int64(n); lock.unlock()
                #endif
                if seconds > policy.slowReadSeconds || attempt > 1 {
                    record(root: root) { h in
                        if seconds > policy.slowReadSeconds { h.slowReads += 1 }
                        if seconds > policy.verySlowReadSeconds { h.verySlowReads += 1 }
                        if attempt > 1 { h.retriedReads += 1 }
                        h.note(file: SourceHealth.relative(path, root: root))
                    }
                    lock.lock(); anomalousPaths.insert(path); lock.unlock()
                    if attempt > 1 {
                        DebugLog.warn("FanOutCopier: source read of \(path) at \(offset) worked at attempt \(attempt) after: \(lastError.localizedDescription)")
                    }
                }
                guard n > 0 else { return nil }
                handedOff = true
                return Data(bytesNoCopy: buffer, count: n, deallocator: .custom { p, _ in p.deallocate() })
            } catch {
                if isDisconnected(error, root: root) {
                    record(root: root) { $0.disconnected = true }
                    throw error
                }
                lastError = error
            }
        }
        record(root: root) { h in
            h.failedReads += 1
            h.note(file: SourceHealth.relative(path, root: root))
        }
        lock.lock(); anomalousPaths.insert(path); lock.unlock()
        DebugLog.error("FanOutCopier: source read of \(path) at \(offset) failed \(attempts) attempts, last: \(lastError.localizedDescription)")
        throw lastError
    }

    /// A file the user may not read, or that is gone since the plan.
    static func saysNothingOfTheCard(_ error: Swift.Error) -> Bool {
        [CocoaError.Code.fileReadNoPermission, .fileReadNoSuchFile, .fileNoSuchFile].contains((error as? CocoaError)?.code)
    }

    /// The card is there but refuses to open one of its files.
    func recordRefusedOpen(path: String, root: String) {
        record(root: root) { h in
            h.failedReads += 1
            h.note(file: SourceHealth.relative(path, root: root))
        }
        lock.lock(); anomalousPaths.insert(path); lock.unlock()
    }

    /// Sleeps in short slices so Stop is honoured within ~50 ms. Throws
    /// `CancellationError` only when the user stopped (checked before and after).
    /// A cancelled Swift task without a Stop is not a reason to give up on a read:
    /// its sleeps return at once, so the attempts still run, just without pauses,
    /// and the outcome is a real read result, never a failed read or a mismatch.
    private func pause(_ seconds: TimeInterval) async throws {
        if shouldCancel?() == true { throw CancellationError() }
        var remaining = seconds
        while remaining > 0 {
            let slice = min(remaining, 0.05)
            try? await Task.sleep(nanoseconds: UInt64(slice * 1e9))
            remaining -= slice
            if shouldCancel?() == true { throw CancellationError() }
        }
    }

    /// `pread` until `count` bytes or end of file; EINTR is retried.
    static func preadFully(_ fd: Int32, _ buffer: UnsafeMutableRawPointer, _ count: Int, _ offset: Int64) throws -> Int {
        var done = 0
        while done < count {
            let n = pread(fd, buffer + done, count - done, off_t(offset) + off_t(done))
            if n < 0 {
                let code = errno
                if code == EINTR { continue }
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
            if n == 0 { break }
            done += n
        }
        return done
    }
}
