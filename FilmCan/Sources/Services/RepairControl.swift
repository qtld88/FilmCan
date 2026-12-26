import Foundation

/// One repair under way: how far it is, and the Stop asked for it. Read and written from
/// the copy's thread.
final class RepairControl: @unchecked Sendable {
    struct Progress: Equatable, Sendable {
        var bytesDone: Int64 = 0
        var bytesTotal: Int64 = 0
        var file = ""
        var fraction: Double { bytesTotal > 0 ? min(1, Double(bytesDone) / Double(bytesTotal)) : 0 }
    }

    let destination: String
    private let lock = NSLock()
    private var progress = Progress()
    private var stopped = false
    private var stopWork: (() -> Void)?
    private var lastShown = Date.distantPast
    private let show: @Sendable (Progress) -> Void

    init(destination: String, show: @escaping @Sendable (Progress) -> Void = { _ in }) {
        self.destination = destination
        self.show = show
    }

    var isStopped: Bool { lock.withLock { stopped } }

    func stop() {
        let work: (() -> Void)? = lock.withLock {
            stopped = true
            return stopWork
        }
        work?()
    }

    /// What ends the work now running, when it does not look at `isStopped` itself.
    func onStop(_ work: @escaping () -> Void) {
        let already: Bool = lock.withLock {
            stopWork = work
            return stopped
        }
        if already { work() }
    }

    func checkStop() throws {
        if isStopped { throw CancellationError() }
    }

    func start(totalBytes: Int64) { set { $0.bytesTotal = totalBytes } }
    func add(_ bytes: Int64, of file: String) { set { $0.bytesDone += bytes; $0.file = file } }
    func report(done: Int64, total: Int64, file: String) {
        set { $0 = Progress(bytesDone: done, bytesTotal: total, file: file) }
    }

    /// At most four times a second: this is called at every chunk.
    private func set(_ change: (inout Progress) -> Void) {
        let due: Progress? = lock.withLock {
            change(&progress)
            guard Date().timeIntervalSince(lastShown) >= 0.25 else { return nil }
            lastShown = Date()
            return progress
        }
        if let due { show(due) }
    }
}
