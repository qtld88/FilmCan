import Foundation

/// Times the system call in progress on each destination of a run. A drive that went
/// silent (NAS off the network, stuck enclosure) keeps `write` or `read` waiting in the
/// kernel, where nothing can interrupt it: the call is left behind and the run goes on
/// without that drive. Silent once is silent for the whole run.
final class DriveWatch: @unchecked Sendable {

    struct Silent: Swift.Error {}

    struct Limits: Sendable {
        /// One read, write, open or rename.
        var call = Constants.silentDestTimeoutSec
        /// The flush at the end of a file: the drive may still have a lot to put down.
        var flush = Constants.silentDestFlushTimeoutSec
        /// Once the user pressed Stop.
        var callAfterStop: TimeInterval = 15
        var flushAfterStop: TimeInterval = 30
        /// The card then says that the drive is being waited for.
        var notice: TimeInterval = 10
    }

    /// One user of a drive: a writer, or the re-read of one file.
    final class Call: @unchecked Sendable {
        fileprivate let id: Int
        fileprivate let watch: DriveWatch
        fileprivate init(id: Int, watch: DriveWatch) { self.id = id; self.watch = watch }

        /// A system call starts (or the previous one ended and the next one starts).
        func begin(flush: Bool = false) { watch.begin(id, flush: flush) }
        func end() { watch.end(id) }
        deinit { watch.forget(id) }
    }

    private struct Entry {
        let dest: String
        var since: TimeInterval?
        var flush = false
        var noticed = false
    }

    private let lock = NSLock()
    private var entries: [Int: Entry] = [:]
    private var silent: Set<String> = []
    private var handlers: [Int: (dest: String, run: @Sendable () -> Void)] = [:]
    private var nextId = 0
    private var stopSeenAt: TimeInterval?
    private var timer: DispatchSourceTimer?

    private let limits: Limits
    private let shouldStop: @Sendable () -> Bool
    private let onWaiting: @Sendable (_ dest: String) -> Void
    private let onSilent: @Sendable (_ dest: String) -> Void

    init(limits: Limits = Limits(), shouldStop: @escaping @Sendable () -> Bool,
         onWaiting: @escaping @Sendable (_ dest: String) -> Void,
         onSilent: @escaping @Sendable (_ dest: String) -> Void) {
        self.limits = limits
        self.shouldStop = shouldStop
        self.onWaiting = onWaiting
        self.onSilent = onSilent
    }

    deinit { timer?.cancel() }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        let period = min(1, limits.call / 4)
        timer.schedule(deadline: .now() + period, repeating: period)
        timer.setEventHandler { [weak self] in self?.check() }
        lock.withLock { self.timer?.cancel(); self.timer = timer }
        timer.resume()
    }

    func stop() {
        lock.withLock { timer?.cancel(); timer = nil }
    }

    func isSilent(_ dest: String) -> Bool { lock.withLock { silent.contains(dest) } }

    func call(on dest: String) -> Call {
        lock.withLock {
            nextId += 1
            entries[nextId] = Entry(dest: dest)
            return Call(id: nextId, watch: self)
        }
    }

    /// The result of `work`, or `Silent` as soon as the drive is declared silent; `work` is
    /// then left behind and must not touch the drive's files under their final names.
    func race<T: Sendable>(_ dest: String, _ work: @escaping @Sendable (Call) async throws -> T) async throws -> T {
        if isSilent(dest) { throw Silent() }
        let call = self.call(on: dest)
        return try await withCheckedThrowingContinuation { (done: CheckedContinuation<T, any Swift.Error>) in
            let once = Once(done)
            let handler = whenSilent(dest) { once.resume(with: .failure(Silent())) }
            Task {
                let result: Result<T, any Swift.Error>
                do { result = .success(try await work(call)) } catch { result = .failure(error) }
                call.end()
                self.removeHandler(handler)
                once.resume(with: result)
            }
        }
    }

    private func whenSilent(_ dest: String, _ run: @escaping @Sendable () -> Void) -> Int? {
        let id: Int? = lock.withLock {
            guard !silent.contains(dest) else { return nil }
            nextId += 1
            handlers[nextId] = (dest, run)
            return nextId
        }
        if id == nil { run() }
        return id
    }

    private func removeHandler(_ id: Int?) {
        guard let id else { return }
        lock.withLock { _ = handlers.removeValue(forKey: id) }
    }

    private func begin(_ id: Int, flush: Bool) {
        let now = Self.now
        lock.withLock {
            entries[id]?.since = now
            entries[id]?.flush = flush
            entries[id]?.noticed = false
        }
    }

    private func end(_ id: Int) { lock.withLock { entries[id]?.since = nil } }

    private func forget(_ id: Int) { lock.withLock { _ = entries.removeValue(forKey: id) } }

    private func check() {
        let now = Self.now
        let stopping = shouldStop()
        var waiting: Set<String> = []
        var lost: Set<String> = []
        var toRun: [@Sendable () -> Void] = []
        lock.withLock {
            if stopping, stopSeenAt == nil { stopSeenAt = now }
            for (id, entry) in entries where !silent.contains(entry.dest) {
                guard let since = entry.since else { continue }
                let elapsed = now - since
                let afterStop = stopSeenAt.map { now - max($0, since) }
                if elapsed > (entry.flush ? limits.flush : limits.call)
                    || afterStop.map({ $0 > (entry.flush ? limits.flushAfterStop : limits.callAfterStop) }) == true {
                    lost.insert(entry.dest)
                } else if elapsed > limits.notice, !entry.noticed {
                    entries[id]?.noticed = true
                    waiting.insert(entry.dest)
                }
            }
            silent.formUnion(lost)
            for (id, handler) in handlers where lost.contains(handler.dest) {
                toRun.append(handler.run)
                handlers.removeValue(forKey: id)
            }
        }
        for dest in lost {
            DebugLog.error("Destination no longer answers, the run goes on without it: \(dest)")
            onSilent(dest)
        }
        toRun.forEach { $0() }
        waiting.subtracting(lost).forEach(onWaiting)
    }

    private final class Once<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var done: CheckedContinuation<T, any Swift.Error>?
        init(_ done: CheckedContinuation<T, any Swift.Error>) { self.done = done }
        func resume(with result: Result<T, any Swift.Error>) {
            let waiting = lock.withLock { () -> CheckedContinuation<T, any Swift.Error>? in
                defer { done = nil }
                return done
            }
            waiting?.resume(with: result)
        }
    }
}

/// The last row shown for each destination, so that a drive being waited for keeps its
/// figures. Once a drive is silent, nothing its abandoned calls still say is shown.
final class DestinationRows: @unchecked Sendable {
    private let lock = NSLock()
    private var last: [String: DestProgress] = [:]
    private var closed: Set<String> = []
    private let show: @Sendable (DestProgress) -> Void

    init(show: @escaping @Sendable (DestProgress) -> Void) { self.show = show }

    func send(_ row: DestProgress) {
        let open = lock.withLock { () -> Bool in
            guard !closed.contains(row.id) else { return false }
            last[row.id] = row
            return true
        }
        if open { show(row) }
    }

    func waiting(_ dest: String) {
        guard var row = lock.withLock({ closed.contains(dest) ? nil : last[dest] }), row.status == .active else { return }
        row.currentFile = L("Waiting for the drive to answer…")
        row.speedBytesPerSecond = 0
        row.estimatedTimeRemaining = nil
        show(row)
    }

    func silent(_ dest: String) {
        var row = lock.withLock { () -> DestProgress in
            closed.insert(dest)
            return last[dest] ?? DestProgress(id: dest, displayName: (dest as NSString).lastPathComponent)
        }
        row.status = .failed(.timeout)
        row.speedBytesPerSecond = 0
        row.estimatedTimeRemaining = nil
        show(row)
    }
}
