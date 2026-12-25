import Foundation

/// Keeps, per movie, the verified bytes a run that did not finish left on each
/// destination, so the credit survives a relaunch. Without it the next Run asks for
/// the whole job again and warns "Insufficient Space" on a drive that has room for
/// what is left. The engine's own pre-flight still checks the real bytes before any
/// write, so a stale entry (files deleted since) can only make the warning milder.
struct PartialHeldStore {
    struct Entry: Codable, Equatable {
        var bytes: Int64
        /// Volume UUID of the drive the bytes were verified on; a different drive
        /// mounted at the same path gets no credit.
        var volumeId: String?
        /// The cards the bytes came from; an entry without them gives no credit.
        var witness: CardWitness? = nil
    }

    static let key = "partialHeldBytesByConfig.v1"
    static let standard = PartialHeldStore(defaults: .standard)

    let defaults: UserDefaults

    func load() -> [UUID: [String: Entry]] {
        guard let data = defaults.data(forKey: Self.key),
              let raw = try? JSONDecoder().decode([String: [String: Entry]].self, from: data)
        else { return [:] }
        var out: [UUID: [String: Entry]] = [:]
        for (key, map) in raw { if let id = UUID(uuidString: key), !map.isEmpty { out[id] = map } }
        return out
    }

    /// Replaces one movie's entries (nil or empty removes them), keeping the others.
    func save(_ map: [String: Entry]?, for configId: UUID) {
        var all = load()
        all[configId] = (map?.isEmpty ?? true) ? nil : map
        let raw = Dictionary(uniqueKeysWithValues: all.map { ($0.key.uuidString, $0.value) })
        if raw.isEmpty { defaults.removeObject(forKey: Self.key); return }
        if let data = try? JSONEncoder().encode(raw) { defaults.set(data, forKey: Self.key) }
    }
}
