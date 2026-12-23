import Foundation

/// Roll folders a run of this app is writing to. Two runs in one folder ("Copy folder
/// contents only" from the main window and from Quick Copy) would take the same checksum
/// list number and rewrite each other's ledgers. Two folders of one drive do not concern
/// each other.
final class RollFoldersInUse: @unchecked Sendable {
    static let shared = RollFoldersInUse()

    private let lock = NSLock()
    private var owners: [String: UUID] = [:]

    /// All of `folders` or none: returns the first one another run holds, nil once claimed.
    func claim(_ folders: Set<String>, for run: UUID) -> String? {
        let keys = folders.map { (path: $0, key: Self.key($0)) }.sorted { $0.path < $1.path }
        return lock.withLock {
            if let busy = keys.first(where: { owners[$0.key].map { $0 != run } ?? false }) { return busy.path }
            for k in keys { owners[k.key] = run }
            return nil
        }
    }

    func release(_ run: UUID) {
        lock.withLock { owners = owners.filter { $0.value != run } }
    }

    /// One key per folder on disk: links resolved (the folder itself may not exist yet),
    /// upper and lower case and accents spelled one way, as most drives do.
    private static func key(_ path: String) -> String {
        var existing = (path as NSString).standardizingPath
        var rest: [String] = []
        while existing != "/", !existing.isEmpty {
            if let real = FileEnumerator.canonicalPath(existing) { existing = real; break }
            rest.insert((existing as NSString).lastPathComponent, at: 0)
            existing = (existing as NSString).deletingLastPathComponent
        }
        return NSString.path(withComponents: [existing] + rest).lowercased().precomposedStringWithCanonicalMapping
    }
}
