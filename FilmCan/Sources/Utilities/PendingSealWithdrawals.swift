import Foundation

/// What was found against a card while it was not plugged in: damaged clips on a drive,
/// or a failing card. Each note takes that card's mark back when it is read again.
struct PendingSealWithdrawals {
    struct Damaged: Codable, Equatable {
        let relPath: String
        let size: Int64
        let mtime: Int64?
    }

    struct Note: Codable, Equatable {
        let source: String
        /// nil: whichever drives the mark names (a failing card).
        let destination: String?
        let date: Date
        let damaged: [Damaged]
    }

    static let key = "pendingSealWithdrawals.v1"
    static let maxNotes = 200
    static let maxDamaged = 20
    private static let lock = NSLock()

    let defaults: UserDefaults

    func load() -> [Note] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([Note].self, from: data)) ?? []
    }

    func add(_ note: Note) {
        let capped = Note(source: note.source, destination: note.destination, date: note.date,
                          damaged: Array(note.damaged.prefix(Self.maxDamaged)))
        Self.lock.withLock {
            let others = load().filter {
                $0.source != capped.source || $0.destination != capped.destination || $0.damaged != capped.damaged
            }
            save(Array((others + [capped]).suffix(Self.maxNotes)))
        }
    }

    func remove(_ note: Note) {
        Self.lock.withLock { save(load().filter { $0 != note }) }
    }

    private func save(_ notes: [Note]) {
        if notes.isEmpty { defaults.removeObject(forKey: Self.key); return }
        if let data = try? JSONEncoder().encode(notes) { defaults.set(data, forKey: Self.key) }
    }
}
