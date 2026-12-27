import Foundation

/// PDF reports still being written after their run ended. A report reads the destination
/// (and runs RAW tools on it) for minutes: while one runs, its destination stays leased in
/// `VolumesInUse` (no eject), the quit prompt counts it as busy, and a quick-copy launch
/// does not auto-quit before it is done.
@MainActor
final class ReportJobs {
    static let shared = ReportJobs()

    private(set) var running = 0
    /// Per job, the lease of each destination whose report is not written yet.
    private var leases: [UUID: [String: UUID]] = [:]
    private var pictures: [UUID: [String: () -> Void]] = [:]
    /// Called each time the last running report ends.
    var onIdle: (() -> Void)?

    func begin(destinations: [String]) -> UUID {
        let token = UUID()
        leases[token] = Dictionary(uniqueKeysWithValues: Set(destinations).map {
            ($0, VolumesInUse.shared.acquire(paths: [$0], forReport: true))
        })
        PowerAssertion.shared.acquire(reason: "FilmCan backup report in progress")
        running += 1
        return token
    }

    /// Writes the report of one destination, then lets go of that drive only.
    func write<T: Sendable>(_ destination: String, of token: UUID,
                            _ work: @escaping @Sendable () async -> T) async -> T {
        let task = Task.detached(priority: .utility, operation: work)
        pictures[token, default: [:]][destination] = { task.cancel() }
        let written = await task.value
        pictures[token]?[destination] = nil
        if let lease = leases[token]?.removeValue(forKey: destination) { VolumesInUse.shared.release(lease) }
        return written
    }

    /// The reports of these volumes end with the pictures they already have.
    func finishWithoutPictures(on roots: [String]) {
        for (destination, stop) in pictures.values.flatMap({ $0 })
        where VolumesInUse.volumeRoot(for: destination).map(roots.contains) ?? false { stop() }
    }

    func end(_ token: UUID) {
        guard let left = leases.removeValue(forKey: token) else { return }
        pictures[token] = nil
        left.values.forEach(VolumesInUse.shared.release)
        PowerAssertion.shared.release()
        running -= 1
        if running == 0 { onIdle?() }
    }
}

/// Long work on a drive outside a run: "Check data", "Verify data", Retry, a report made
/// later. Like a run, it holds its drives (no eject), keeps the Mac awake and makes Quit ask.
@MainActor
final class DriveWork {
    static let shared = DriveWork()
    private(set) var running = 0

    func hold<T>(_ paths: [String], _ work: () async -> T) async -> T {
        let lease = VolumesInUse.shared.acquire(paths: paths)
        PowerAssertion.shared.acquire(reason: "FilmCan is checking a backup")
        running += 1
        defer {
            running -= 1
            PowerAssertion.shared.release()
            VolumesInUse.shared.release(lease)
        }
        return await work()
    }
}
