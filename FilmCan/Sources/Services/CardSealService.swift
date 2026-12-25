import Foundation

/// Reads and writes the on-card backup seal. Signal-only: never blocks or mutates
/// card data beyond writing its own marker under `.filmcan/`.
enum CardSealService {

    static func markerURL(for source: URL) -> URL {
        source
            .appendingPathComponent(FilmCanPaths.hidden, isDirectory: true)
            .appendingPathComponent("seal.json")
    }

    /// Entries of one source from the plan the engine copied and checked — the list
    /// the seal covers. The card is never walked again after the copy.
    static func entries(of plan: RunPlan, source: String) -> [CardSeal.Entry] {
        plan.files(inRoot: source).map {
            CardSeal.Entry(relPath: $0.relPath, size: $0.size, modified: $0.modified)
        }
    }

    /// Write a seal for a fully-verified source. Best-effort: throws only on write
    /// failure so the caller can log and continue — it must never fail a backup.
    static func seal(source: URL,
                     entries: [CardSeal.Entry],
                     preset: OrganizationPreset?,
                     destinationsVerified: [String],
                     mhlRef: String?) async throws {
        let seal = CardSeal(
            schemaVersion: CardSeal.currentSchemaVersion,
            volumeUUID: volumeUUID(for: source) ?? "",
            sealDate: Date(),
            appVersion: appVersion(),
            entries: entries.sorted { $0.relPath < $1.relPath },
            includePatterns: preset?.includePatterns ?? [],
            excludePatterns: preset?.excludePatterns ?? [],
            copyOnlyPatterns: preset?.copyOnlyPatterns ?? [],
            destinationsVerified: destinationsVerified,
            mhlRef: mhlRef
        )
        defer { NotificationCenter.default.post(name: .filmCanCardSealChanged, object: nil) }
        let marker = markerURL(for: source)
        do {
            try FileManager.default.createDirectory(
                at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(seal)
            try data.write(to: marker, options: .atomic)
            unwritten.set(nil, for: source.path)
            withdrawn.set(nil, for: source.path)
        } catch {
            withdrawn.set(nil, for: source.path)
            unwritten.set(seal, for: source.path)
            throw error
        }
    }

    /// Seals a locked or read-only card refused, kept until FilmCan quits: the backup is
    /// complete all the same, and the badge and the eject warning must not deny it.
    private final class Unwritten: @unchecked Sendable {
        private let lock = NSLock()
        private var seals: [String: CardSeal] = [:]
        func get(_ path: String) -> CardSeal? { lock.withLock { seals[path] } }
        func set(_ seal: CardSeal?, for path: String) { lock.withLock { seals[path] = seal } }
    }
    private static let unwritten = Unwritten()

    /// Dates of the withdrawn seals a locked or read-only card would not give up.
    private final class Withdrawn: @unchecked Sendable {
        private let lock = NSLock()
        private var dates: [String: Date] = [:]
        func get(_ path: String) -> Date? { lock.withLock { dates[path] } }
        func set(_ date: Date?, for path: String) { lock.withLock { dates[path] = date } }
    }
    private static let withdrawn = Withdrawn()

    /// Takes back the seal of `source` when a data check found `destination` missing or
    /// holding other bytes for a file the seal covers. Removes FilmCan's own seal file
    /// and nothing else. Blocking: call off the main thread.
    static func withdraw(source: URL, holding entries: [MHLEntry], destination: String) {
        func covers(_ seal: CardSeal) -> Bool {
            guard seal.destinationsVerified.contains(destination) else { return false }
            let sealed = Dictionary(seal.entries.map { ($0.relPath, $0) }, uniquingKeysWith: { a, _ in a })
            return entries.contains { e in
                guard let s = sealed[e.relPath], e.size <= 0 || e.size == s.size else { return false }
                guard let then = e.mtime else { return true }
                let apart = abs(then - s.modified)
                return apart % 3600 == 0 && apart <= 14 * 3600
            }
        }
        var changed = false
        if let kept = unwritten.get(source.path), covers(kept) {
            unwritten.set(nil, for: source.path)
            changed = true
        }
        let marker = markerURL(for: source)
        if let onCard = readSeal(at: marker), covers(onCard) {
            changed = true
            do {
                try FileManager.default.removeItem(at: marker)
            } catch {
                withdrawn.set(onCard.sealDate, for: source.path)
                DebugLog.warn("Seal not removed from \(source.path): \(error)")
            }
        }
        if changed {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .filmCanCardSealChanged, object: nil)
            }
        }
    }

    private static func readSeal(at marker: URL) -> CardSeal? {
        (try? Data(contentsOf: marker)).flatMap { try? JSONDecoder().decode(CardSeal.self, from: $0) }
    }

    static func sealIsOnlyInMemory(source: URL) -> Bool { unwritten.get(source.path) != nil }

    /// Current seal status of a source. Never throws; unreadable → `.none`.
    static func evaluate(source: URL) async -> SealState {
        var onCard = readSeal(at: markerURL(for: source))
        if let seal = onCard, seal.sealDate == withdrawn.get(source.path) { onCard = nil }
        let state = await evaluate(onCard, source: source)
        guard state != .sealed, let kept = unwritten.get(source.path) else {
            // The seal on the card is the good one: the kept one belongs to an older state.
            unwritten.set(nil, for: source.path)
            return state
        }
        // Another card of the same name may be mounted there now: its own seal answers
        // unless the kept one really describes what is on it.
        let keptState = await evaluate(kept, source: source)
        return keptState.describesCard || onCard == nil ? keptState : state
    }

    private static func evaluate(_ seal: CardSeal?, source: URL) async -> SealState {
        guard let seal, seal.schemaVersion == CardSeal.currentSchemaVersion else { return .none }

        // Reject a marker physically copied onto a different card.
        if let current = volumeUUID(for: source),
           !current.isEmpty, !seal.volumeUUID.isEmpty,
           current != seal.volumeUUID {
            return .none
        }

        // Rebuild the exact backup-time filter so enumeration matches.
        var filter = OrganizationPreset()
        filter.includePatterns = seal.includePatterns
        filter.excludePatterns = seal.excludePatterns
        filter.copyOnlyPatterns = seal.copyOnlyPatterns

        let found = await FileEnumerator.enumerateFiles(sources: [source.path], preset: filter)
        let current = found.entries.map {
            CardSeal.Entry(relPath: $0.relativePath, size: $0.logicalSize, modified: $0.modified)
        }
        struct Stamp { let size: Int64; let modified: Int64 }
        let currentByRel = Dictionary(current.filter { !isIndexingMarker($0) }.map { ($0.relPath, Stamp(size: $0.size, modified: $0.modified)) },
                                      uniquingKeysWith: { a, _ in a })
        // A seal written before the root's own ascmhl/ stopped being media lists it;
        // the walk no longer does. That history is not the card's media, nor is the empty
        // marker FilmCan leaves on the card, which older seals list too.
        let sealEntries = seal.entries.filter { !isRootHistory($0.relPath) && !isIndexingMarker($0) }
        let sealByRel = Dictionary(sealEntries.map { ($0.relPath, Stamp(size: $0.size, modified: $0.modified)) },
                                   uniquingKeysWith: { a, _ in a })

        // FAT and exFAT keep local time: after a time-zone or clock change every date of the
        // card reads shifted by the same hours.
        let shift = CardFingerprint.cardClockShift(currentByRel.compactMap { rel, now in
            guard let then = sealByRel[rel], then.size == now.size else { return nil }
            return (then.modified, now.modified)
        })
        func unchanged(_ then: Stamp, _ now: Stamp) -> Bool {
            then.size == now.size && (now.modified == then.modified || now.modified - then.modified == shift)
        }

        // A run asks before it goes on without a link, and then never seals.
        let prefix = source.path.hasSuffix("/") ? source.path : source.path + "/"
        var added = found.unreadable.filter { LeftOutItem.isLink($0) && $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count).dropLast(LeftOutItem.linkMark.count)) }
        var missing: [String] = []
        var modified: [String] = []
        for (rel, stamp) in currentByRel {
            if let old = sealByRel[rel] {
                if !unchanged(old, stamp) { modified.append(rel) }
            } else {
                added.append(rel)
            }
        }
        var leftOut = found.leftOutByFilters[source.path] ?? 0
        for (rel, stamp) in sealByRel where currentByRel[rel] == nil {
            // Sealed when its folder pattern ("*/PROXIES/") still skipped nothing: the file
            // was backed up, and it counts as long as it is there unchanged.
            let url = source.appendingPathComponent(rel)
            if let v = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
               let size = v.fileSize, let date = v.contentModificationDate,
               unchanged(stamp, Stamp(size: Int64(size), modified: Int64(date.timeIntervalSince1970))) {
                // The walk counted it as left out, but the seal covers it.
                if !FileEnumerator.isSystemClutter(rel) { leftOut -= 1 }
                continue
            }
            missing.append(rel)
        }

        if added.isEmpty, missing.isEmpty, modified.isEmpty {
            return leftOut > 0 ? .partial(leftOut: leftOut) : .sealed
        }
        return .broken(added: added.sorted(), missing: missing.sorted(), modified: modified.sorted())
    }

    /// A card is safe to seal only if the run saw the whole card and every planned
    /// destination holds a hash-compared copy of EVERY file the engine planned:
    /// checked this run (Fast or Paranoid), or already there and re-hashed or recorded
    /// by an earlier checked run. Verification Off proves nothing, so it never seals.
    /// A run that ignored unreadable items never seals either.
    static func shouldSeal(plannedDestinations: [String], results: [TransferResult],
                           plan: RunPlan?) -> Bool {
        guard let plan, plan.ignoredUnreadable.isEmpty,
              !plan.files.isEmpty, !plannedDestinations.isEmpty else { return false }
        return Set(plannedDestinations).isSubset(of: provenDestinations(results, plan: plan))
    }

    /// Why a card whose reads went wrong this run is not sealed, nil when it may be.
    /// A failing card ("Do not format this card") or a disconnected one is never
    /// declared backed up, whatever the destinations prove. A worn card still seals.
    static func healthRefusal(source: String, results: [TransferResult]) -> String? {
        let wanted = URL(fileURLWithPath: source).resolvingSymlinksInPath().standardizedFileURL.path
        var failing = false, disconnected = false
        for result in results {
            for (root, h) in result.sourceHealth
            where root == source
                || URL(fileURLWithPath: root).resolvingSymlinksInPath().standardizedFileURL.path == wanted {
                if h.verdict == .unreliable { failing = true }
                if h.disconnected { disconnected = true }
            }
        }
        let card = (source as NSString).lastPathComponent
        if failing { return LF("%@ is not sealed: the card is failing (do not format it)", String(describing: card)) }
        if disconnected { return LF("%@ is not sealed: the card was disconnected during the copy", String(describing: card)) }
        return nil
    }

    /// Destinations whose successful result proves every planned file.
    static func provenDestinations(_ results: [TransferResult], plan: RunPlan) -> Set<String> {
        let needed = Set(plan.files.map(\.sourcePath))
        var proven: [String: Set<String>] = [:]
        for result in results where result.success {
            for dr in result.destinationResults where dr.success {
                proven[dr.destinationPath, default: []].formUnion(dr.verifiedSourcePaths)
            }
        }
        return Set(proven.filter { needed.isSubset(of: $0.value) }.keys)
    }

    /// The demo movie is a normal movie the user may add a real card to; its cards are
    /// made-up folders. Never seal anything for it.
    static func isSealable(configId: UUID, defaults: UserDefaults = .standard) -> Bool {
        !DemoSession.isDemo(configId, defaults: defaults)
    }

    // MARK: - Helpers

    private static func isRootHistory(_ relPath: String) -> Bool {
        relPath.split(separator: "/").first?.lowercased() == CardHistory.folderName
            && relPath.contains("/")
    }

    private static func isIndexingMarker(_ entry: CardSeal.Entry) -> Bool {
        entry.relPath == SpotlightIndexing.markerName && entry.size == 0
    }

    private static func volumeUUID(for url: URL) -> String? {
        (try? url.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
    }

    private static func appVersion() -> String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }
}
