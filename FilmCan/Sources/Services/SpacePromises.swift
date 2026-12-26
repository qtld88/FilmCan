import Foundation

/// What the copies running in this app have still to write, by destination: their drives
/// look emptier than they will be.
final class SpacePromises: @unchecked Sendable {
    static let shared = SpacePromises()
    private let lock = NSLock()
    private var left: [UUID: [String: Int64]] = [:]

    func begin(_ bytesByDestination: [String: Int64], run: UUID) {
        lock.lock(); defer { lock.unlock() }
        left[run] = bytesByDestination.filter { $0.value > 0 }
    }

    func landed(_ bytes: Int64, at destination: String, run: UUID) {
        lock.lock(); defer { lock.unlock() }
        guard let now = left[run]?[destination] else { return }
        left[run]?[destination] = max(0, now - bytes)
    }

    func end(_ run: UUID) {
        lock.lock(); defer { lock.unlock() }
        left[run] = nil
    }

    /// Bytes still to come on the drive `volumeKey` names, whichever folders they go to.
    func bytes(onVolume volumeKey: String, keyFor: (String) -> String?) -> Int64 {
        lock.lock(); let all = left.values.flatMap { Array($0) }; lock.unlock()
        return all.reduce(0) { $0 + (keyFor($1.key) == volumeKey ? $1.value : 0) }
    }
}
