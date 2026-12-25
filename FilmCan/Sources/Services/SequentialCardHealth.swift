import Foundation

/// One drive after the other: each pass has its own engine, so a card that starts failing
/// in one pass says nothing by itself about the files the other passes accepted on one
/// read. This joins what the passes saw; those files are read again by the next run
/// (`NotRereadLedger`), like in a copy to all drives at once.
struct SequentialCardHealth {
    /// By source root, then roll folder.
    typealias Accepted = [String: [String: Set<String>]]

    private var failing: Set<String> = []
    private var accepted: Accepted = [:]

    /// The names to list now, by roll folder: each is returned once.
    mutating func afterPass(health: [String: SourceHealth], accepted new: Accepted) -> [String: Set<String>] {
        for (root, state) in health where state.verdict == .unreliable { failing.insert(root) }
        for (root, folders) in new {
            accepted[root, default: [:]].merge(folders) { $0.union($1) }
        }
        var unproven: [String: Set<String>] = [:]
        for root in failing {
            unproven.merge(accepted.removeValue(forKey: root) ?? [:]) { $0.union($1) }
        }
        return unproven
    }

    /// Blocking. Best-effort.
    static func list(_ namesByRollFolder: [String: Set<String>]) {
        for (folder, names) in namesByRollFolder {
            do {
                try NotRereadLedger.add(names, rollFolder: folder)
            } catch {
                DebugLog.warn("Not-reread ledger not updated for \(folder): \(error)")
            }
        }
    }
}
