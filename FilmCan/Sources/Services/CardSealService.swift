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
                     destinationVolumes: [String: String] = [:],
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
            destinationVolumes: destinationVolumes.isEmpty ? nil : destinationVolumes,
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
            unwritten.set(seal, for: source.path, because: UnwrittenReason(error))
            throw error
        }
    }

    /// What kept the mark off the card.
    enum UnwrittenReason: CaseIterable {
        case locked, full, other

        init(_ error: Error) {
            let error = error as NSError
            switch (error.domain, error.code) {
            case (NSCocoaErrorDomain, CocoaError.fileWriteOutOfSpace.rawValue),
                 (NSPOSIXErrorDomain, Int(ENOSPC)), (NSPOSIXErrorDomain, Int(EDQUOT)):
                self = .full
            case (NSCocoaErrorDomain, CocoaError.fileWriteVolumeReadOnly.rawValue),
                 (NSCocoaErrorDomain, CocoaError.fileWriteNoPermission.rawValue),
                 (NSPOSIXErrorDomain, Int(EROFS)), (NSPOSIXErrorDomain, Int(EACCES)), (NSPOSIXErrorDomain, Int(EPERM)):
                self = .locked
            default:
                self = (error.userInfo[NSUnderlyingErrorKey] as? Error).map(UnwrittenReason.init) ?? .other
            }
        }

        var sentence: String {
            switch self {
            case .locked: return L("The card is locked, so FilmCan could not write its backup mark on it.")
            case .full: return L("The card is full, so FilmCan could not write its backup mark on it.")
            case .other: return L("FilmCan could not write its backup mark on the card.")
            }
        }
    }

    /// Seals a locked or read-only card refused, kept until FilmCan quits: the backup is
    /// complete all the same, and the badge and the eject warning must not deny it.
    private final class Unwritten: @unchecked Sendable {
        private let lock = NSLock()
        private var seals: [String: CardSeal] = [:]
        private var reasons: [String: UnwrittenReason] = [:]
        func get(_ path: String) -> CardSeal? { lock.withLock { seals[path] } }
        func reason(_ path: String) -> UnwrittenReason? { lock.withLock { seals[path] == nil ? nil : reasons[path] } }
        func set(_ seal: CardSeal?, for path: String, because reason: UnwrittenReason? = nil) {
            lock.withLock { seals[path] = seal; reasons[path] = reason }
        }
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
    static func withdraw(source: URL, holding entries: [MHLEntry], destination: String,
                         defaults: UserDefaults = .standard) {
        let damaged = entries.map {
            PendingSealWithdrawals.Damaged(relPath: $0.relPath, size: $0.size, mtime: $0.mtime)
        }
        let removed = remove(source: source) { covers($0, destination: destination, damaged: damaged) }
        if removed.isEmpty { note(damaged, against: source, on: destination, defaults: defaults) }
    }

    /// A card found failing keeps no mark from an earlier backup. Blocking.
    static func withdrawFailing(source: URL, entries: [CardSeal.Entry] = [],
                                defaults: UserDefaults = .standard) {
        let damaged = entries.map {
            PendingSealWithdrawals.Damaged(relPath: $0.relPath, size: $0.size, mtime: $0.modified)
        }
        let removed = remove(source: source) { _ in true }
        // The mark removed may be the one of another card, now at that path.
        if !removed.contains(where: { covers($0, destination: nil, damaged: damaged) }) {
            note(damaged, against: source, on: nil, defaults: defaults)
        }
    }

    /// No mark of that card was there to remove (not plugged in, or another card at its
    /// path): it is taken back when the card is read again.
    private static func note(_ damaged: [PendingSealWithdrawals.Damaged], against source: URL,
                             on destination: String?, defaults: UserDefaults) {
        guard !damaged.isEmpty else { return }
        PendingSealWithdrawals(defaults: defaults).add(
            .init(source: standardized(source.path), destination: destination,
                  date: Date(), damaged: damaged))
    }

    private static func covers(_ seal: CardSeal, destination: String?,
                               damaged: [PendingSealWithdrawals.Damaged]) -> Bool {
        if let destination, !seal.destinationsVerified.contains(destination) { return false }
        let sealed = Dictionary(seal.entries.map { ($0.relPath, $0) }, uniquingKeysWith: { a, _ in a })
        return damaged.contains { e in
            guard let s = sealed[e.relPath], e.size <= 0 || e.size == s.size else { return false }
            guard let then = e.mtime else { return true }
            let apart = abs(then - s.modified)
            return apart % 3600 == 0 && apart <= 14 * 3600
        }
    }

    /// Removes the seals of `source` that match, in memory and on the card. Returns those
    /// that are gone: a locked card keeps its file.
    private static func remove(source: URL, where matches: (CardSeal) -> Bool) -> [CardSeal] {
        var changed = false
        var removed: [CardSeal] = []
        if let kept = unwritten.get(source.path), matches(kept) {
            unwritten.set(nil, for: source.path)
            changed = true
            removed.append(kept)
        }
        let marker = markerURL(for: source)
        if let onCard = readSeal(at: marker), matches(onCard) {
            changed = true
            if removeMarker(marker, of: onCard, source: source) {
                removed.append(onCard)
            } else {
                removed.removeAll()
            }
        }
        if changed {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .filmCanCardSealChanged, object: nil)
            }
        }
        return removed
    }

    private static func removeMarker(_ marker: URL, of seal: CardSeal, source: URL) -> Bool {
        do {
            try FileManager.default.removeItem(at: marker)
            return true
        } catch {
            withdrawn.set(seal.sealDate, for: source.path)
            DebugLog.warn("Seal not removed from \(source.path): \(error)")
            return false
        }
    }

    private static func readSeal(at marker: URL) -> CardSeal? {
        (try? Data(contentsOf: marker)).flatMap { try? JSONDecoder().decode(CardSeal.self, from: $0) }
    }

    static func sealIsOnlyInMemory(source: URL) -> Bool { unwritten.get(source.path) != nil }
    static func whySealIsOnlyInMemory(source: URL) -> UnwrittenReason? { unwritten.reason(source.path) }

    /// Current seal status of a source. Never throws; unreadable → `.none`.
    /// `requiring`: the drives this backup should be on; a seal that lacks one is `.elsewhere`.
    static func evaluate(source: URL, requiring: [String] = [],
                         defaults: UserDefaults = .standard) async -> SealState {
        let (state, seal) = await answering(source: source, defaults: defaults)
        guard state == .sealed, let seal else { return state }
        let verified = Set(seal.destinationsVerified.map(standardized))
        let onAnotherDrive = await Task.detached { namesakes(of: seal, among: requiring) }.value
        let missing = requiring.filter {
            !verified.contains(standardized($0)) || onAnotherDrive.contains(standardized($0))
        }
        guard !missing.isEmpty else { return state }
        let on = seal.destinationsVerified.filter { !onAnotherDrive.contains(standardized($0)) }
        return on.isEmpty ? .none : .elsewhere(on: on, missing: missing)
    }

    /// The paths where another drive than the sealed one is mounted now. Blocking.
    private static func namesakes(of seal: CardSeal, among paths: [String]) -> Set<String> {
        let sealed = Dictionary((seal.destinationVolumes ?? [:]).map { (standardized($0.key), $0.value) },
                                uniquingKeysWith: { a, _ in a })
        return Set(paths.map(standardized).filter { path in
            guard let was = sealed[path], let now = DriveUtilities.volumeUUID(for: path) else { return false }
            return was != now
        })
    }

    /// The seal that speaks for this card, on it or kept in memory, and what it says.
    private static func answering(source: URL, defaults: UserDefaults) async -> (SealState, CardSeal?) {
        applyPendingWithdrawals(to: source, defaults: defaults)
        var onCard = readSeal(at: markerURL(for: source))
        if let seal = onCard, seal.sealDate == withdrawn.get(source.path) { onCard = nil }
        let state = await evaluate(onCard, source: source)
        guard let kept = unwritten.get(source.path) else { return (state, onCard) }
        if state == .sealed,
           Set(kept.destinationsVerified).isSubset(of: onCard?.destinationsVerified ?? []) {
            // The seal on the card is the good one: the kept one belongs to an older state.
            unwritten.set(nil, for: source.path)
            return (state, onCard)
        }
        // Another card of the same name may be mounted there now: its own seal answers
        // unless the kept one really describes what is on it.
        let keptState = await evaluate(kept, source: source)
        if state == .sealed, keptState != .sealed { return (state, onCard) }
        return keptState.describesCard || onCard == nil ? (keptState, kept) : (state, onCard)
    }

    /// Takes back the seals older than a data check made while the card was away.
    private static func applyPendingWithdrawals(to source: URL, defaults: UserDefaults) {
        let store = PendingSealWithdrawals(defaults: defaults)
        let path = standardized(source.path)
        for note in store.load() where note.source == path {
            func outdated(_ seal: CardSeal) -> Bool {
                seal.sealDate < note.date
                    && covers(seal, destination: note.destination, damaged: note.damaged)
            }
            var used = false
            if let kept = unwritten.get(source.path), outdated(kept) {
                unwritten.set(nil, for: source.path)
                used = true
            }
            let marker = markerURL(for: source)
            if let onCard = readSeal(at: marker), outdated(onCard) {
                // A locked card keeps its file: the note stays for the next launch.
                used = removeMarker(marker, of: onCard, source: source)
            }
            if used { store.remove(note) }
        }
    }

    /// Drives an earlier seal of these same files vouches for: sealing again keeps them.
    static func earlierDestinations(source: URL, covering entries: [CardSeal.Entry],
                                    defaults: UserDefaults = .standard) async -> EarlierDrives {
        let (state, seal) = await answering(source: source, defaults: defaults)
        guard state == .sealed, let seal else { return EarlierDrives() }
        let sealed = seal.entries.filter { !isRootHistory($0.relPath) && !isIndexingMarker($0) }
        let planned = entries.filter { !isIndexingMarker($0) }
        let sealedSizes = Dictionary(sealed.map { ($0.relPath, $0.size) }, uniquingKeysWith: { a, _ in a })
        let plannedSizes = Dictionary(planned.map { ($0.relPath, $0.size) }, uniquingKeysWith: { a, _ in a })
        guard sealedSizes == plannedSizes else { return EarlierDrives() }
        return EarlierDrives(paths: seal.destinationsVerified, volumes: seal.destinationVolumes ?? [:])
    }

    struct EarlierDrives {
        var paths: [String] = []
        /// Volume UUID per path, where the seal knew it.
        var volumes: [String: String] = [:]
    }

    /// Names of the drives these folders are on, for the badge and the eject question.
    /// Reads the drives: call off the main thread.
    /// Two folders of one drive go by their folder names.
    static func driveLists(on: [String], missing: [String]) -> (on: String, missing: String) {
        let names = (on: DestinationSpaceCheck.driveNames(on), missing: DestinationSpaceCheck.driveNames(missing))
        let shared = !Set(names.on).isDisjoint(with: names.missing)
        func list(_ paths: [String], _ drives: [String]) -> String {
            (shared ? paths.map { ($0 as NSString).lastPathComponent } : drives).joined(separator: listSeparator)
        }
        return (list(on, names.on), list(missing, names.missing))
    }

    private static func standardized(_ path: String) -> String {
        // macOS drops "/private" only from a path that exists: the card may be away.
        let out = URL(fileURLWithPath: path).standardizedFileURL.path
        return out.hasPrefix("/private/") ? String(out.dropFirst("/private".count)) : out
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
        let failing = isFailing(source: source, results: results)
        let alert = hasAlert(source: source, results: results)
        let disconnected = health(of: source, in: results).contains { $0.disconnected }
        let card = (source as NSString).lastPathComponent
        if failing { return LF("%@ is not sealed: the card is failing (do not format it)", String(describing: card)) }
        if disconnected { return LF("%@ is not sealed: the card was disconnected during the copy", String(describing: card)) }
        if alert { return LF("%@ is not sealed: its files do not match an earlier record of them", String(describing: card)) }
        return nil
    }

    /// A red alert about this card: its own history, or an earlier copy, says otherwise.
    static func hasAlert(source: String, results: [TransferResult]) -> Bool {
        results.contains { $0.destinationResults.contains { $0.historyErrorRoots.contains(source) } }
    }

    static func isFailing(source: String, results: [TransferResult]) -> Bool {
        health(of: source, in: results).contains { $0.verdict == .unreliable }
    }

    private static func health(of source: String, in results: [TransferResult]) -> [SourceHealth] {
        let wanted = URL(fileURLWithPath: source).resolvingSymlinksInPath().standardizedFileURL.path
        return results.flatMap { result in
            result.sourceHealth.filter { root, _ in
                root == source
                    || URL(fileURLWithPath: root).resolvingSymlinksInPath().standardizedFileURL.path == wanted
            }.map(\.value)
        }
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
