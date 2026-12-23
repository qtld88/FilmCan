import Foundation

/// PDF reports still being written after their run ended. A report reads the destination
/// (and runs RAW tools on it) for minutes: while one runs, its destination stays leased in
/// `VolumesInUse` (no eject), the quit prompt counts it as busy, and a quick-copy launch
/// does not auto-quit before it is done.
@MainActor
final class ReportJobs {
    static let shared = ReportJobs()

    private(set) var running = 0
    private var leases: [UUID: UUID] = [:]
    /// Called each time the last running report ends.
    var onIdle: (() -> Void)?

    func begin(destinations: [String]) -> UUID {
        let token = UUID()
        leases[token] = VolumesInUse.shared.acquire(paths: destinations)
        running += 1
        return token
    }

    func end(_ token: UUID) {
        guard let lease = leases.removeValue(forKey: token) else { return }
        VolumesInUse.shared.release(lease)
        running -= 1
        if running == 0 { onIdle?() }
    }
}
