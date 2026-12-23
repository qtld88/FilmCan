import Foundation

/// The last step of a run: forces what was written on a drive (renames, checksum lists,
/// chain, folder dates, ledgers, card seal) down to the platter or the chips. The copied
/// bytes were flushed file by file before; without this, a drive unplugged right after
/// "done" could still lose the last names and the list. Best effort: a refused flush is
/// logged and never fails a backup.
enum VolumeFlush {

    #if DEBUG
    /// Replaces the real flush in tests. Returns an errno, 0 for success.
    static var _testFlush: (@Sendable (_ path: String) -> Int32)? {
        get { testLock.withLock { testFlush } }
        set { testLock.withLock { testFlush = newValue } }
    }
    private static let testLock = NSLock()
    private static var testFlush: (@Sendable (String) -> Int32)?
    #endif

    /// Once per volume, however many of `paths` it holds, all volumes at once. A path that
    /// is gone is skipped. Never waits longer than `timeout`: a drive that stopped
    /// answering must not hold up the end of the run.
    static func flush(volumesOf paths: [String], timeout: TimeInterval = Constants.localDestTimeoutSec) async {
        var flushOne: @Sendable (String) -> Int32 = fullSync
        #if DEBUG
        if let test = _testFlush { flushOne = test }
        #endif
        let flushVolume = flushOne
        await withTaskGroup(of: Void.self) { group in
            for path in paths {
                group.addTask { await flushOnce(path, among: paths, timeout: timeout, using: flushVolume) }
            }
        }
    }

    private static func flushOnce(_ path: String, among paths: [String], timeout: TimeInterval,
                                  using flushVolume: @escaping @Sendable (String) -> Int32) async {
        let once = Once()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            // Threads of their own: a call into a dead drive may never return.
            DispatchQueue.global(qos: .utility).async {
                defer { if once.first() { done.resume() } }
                // The first path of each volume speaks for it.
                guard let volume = device(path), paths.first(where: { device($0) == volume }) == path else { return }
                let code = IOPerfProbe.shared.measure(.flush, key: "volume of \(path)") { flushVolume(path) }
                if code != 0 {
                    DebugLog.warn("Final flush of the drive at \(path) refused: \(String(cString: strerror(code)))")
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                guard once.first() else { return }
                DebugLog.warn("Final flush of the drive at \(path) not finished after \(Int(timeout)) s: not waited for")
                done.resume()
            }
        }
    }

    private static func device(_ path: String) -> dev_t? {
        var info = stat()
        return stat(path, &info) == 0 ? info.st_dev : nil
    }

    /// The whole volume first: `F_FULLFSYNC` on one folder leaves the other folders and
    /// lists of the volume behind (measured on exFAT and APFS). Then the drive's own cache.
    static func fullSync(_ path: String) -> Int32 {
        let synced = sync_volume_np(path, SYNC_VOLUME_FULLSYNC | SYNC_VOLUME_WAIT) == 0 ? 0 : errno
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return errno }
        defer { close(fd) }
        guard fcntl(fd, F_FULLFSYNC) == -1 else { return synced }
        return errno
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false
        func first() -> Bool { lock.withLock { defer { used = true }; return !used } }
    }
}
