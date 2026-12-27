import Foundation

enum RollNumberer {
    static func cardKey(volumeUUID: String?, sourcePath: String, volumeRoot: String) -> String {
        var rel = sourcePath
        if sourcePath == volumeRoot {
            rel = ""
        } else {
            let prefix = volumeRoot.hasSuffix("/") ? volumeRoot : volumeRoot + "/"
            if sourcePath.hasPrefix(prefix) { rel = String(sourcePath.dropFirst(prefix.count)) }
        }
        return "\(volumeUUID ?? "nouuid")|\(rel)"
    }

    /// Card key for a real path: reads the volume UUID and volume root from disk.
    static func cardKey(forPath path: String) -> String {
        let volumeRoot = (try? URL(fileURLWithPath: path)
            .resourceValues(forKeys: [.volumeURLKey]))?.volume?.path ?? "/"
        return cardKey(volumeUUID: FanOutCopier.sourceVolumeUUID(path), sourcePath: path, volumeRoot: volumeRoot)
    }

    /// Some cards carry no identifier, or keep it once formatted: true when the movie's rolls
    /// of that name hold none of these clips.
    static func isAnotherCard(clips: [String], rollName: String, movie: UUID, named name: String,
                              rolls: [CatalogRoll]) -> Bool {
        guard !clips.isEmpty else { return false }
        let known = rolls.filter {
            $0.rollName == rollName && $0.belongs(toMovie: movie, named: name) && !($0.clipKeys ?? []).isEmpty
        }
        return !known.isEmpty && known.allSatisfy { CardFingerprint.matchingClipCount($0.clipKeys ?? [], clips) == 0 }
    }

    /// Pure. For each DIRECTORY source (sorted for determinism): reuse an existing assignment
    /// for its card key; else keep an ARRI/RED reel name; else take the next free number.
    /// `isAnotherCard`: (path, name it had) the card there now is not the one that got the name.
    static func assign(sources: [String], isDirectory: (String) -> Bool,
                       kinds: [String: SourceMediaKind], settings: RollNumbering,
                       existing: [String: String], keyFor: (String) -> String,
                       isAnotherCard: (String, String) -> Bool = { _, _ in false },
                       signatureFor: (String) -> CardSignature?)
        -> (names: [String: String], assignments: [String: String])
    {
        var assignments = existing
        var names: [String: String] = [:]
        for path in sources.sorted() where isDirectory(path) {
            let key = keyFor(path)
            if let known = assignments[key] {
                if !isAnotherCard(path, known) {
                    names[path] = known
                    continue
                }
                // That number stays taken: its folder is on the drives.
                assignments[RollNumberingStore.forgottenKeyPrefix + known] = known
            }
            let kind = kinds[path] ?? .camera
            if settings.keepCameraReelNames, kind == .camera,
               let reel = signatureFor(path)?.reelName, !reel.isEmpty {
                assignments[key] = reel
                names[path] = reel
                continue
            }
            let name = nextName(kind: kind, settings: settings, assigned: Array(assignments.values))
            assignments[key] = name
            names[path] = name
        }
        return (names, assignments)
    }

    static func nextName(kind: SourceMediaKind, settings: RollNumbering, assigned: [String]) -> String {
        let prefix = kind == .sound ? settings.soundPrefix : settings.cameraPrefix
        let start = kind == .sound ? settings.soundStart : settings.cameraStart
        let escaped = NSRegularExpression.escapedPattern(for: prefix)
        let regex = try? NSRegularExpression(pattern: "^\(escaped)(\\d+)$")
        var highest = 0
        for value in assigned {
            let range = NSRange(value.startIndex..., in: value)
            if let m = regex?.firstMatch(in: value, range: range),
               let r = Range(m.range(at: 1), in: value), let n = Int(value[r]) {
                highest = max(highest, n)
            }
        }
        let number = max(start, highest + 1)
        let s = String(number)
        let padded = String(repeating: "0", count: max(0, settings.digits - s.count)) + s
        return prefix + padded
    }
}

@MainActor
final class RollNumberingStore: ObservableObject {
    static let shared = RollNumberingStore()

    struct ConfigState: Codable, Equatable {
        var assignments: [String: String] = [:]
        var currentDay: String?
        /// End of the last copy of a card that was new.
        var lastRunDate: Date?
        /// First copy of the shoot day `currentDay`.
        var dayStartedAt: Date?
        /// The user typed `currentDay`, and nothing new was copied since.
        var dayTypedAt: Date?

        mutating func type(_ day: String, at date: Date) {
            currentDay = day
            dayTypedAt = date
        }

        mutating func noteCopy(of day: String, at date: Date) {
            if ShootDayCounter.isNewDay(self, now: date) || dayStartedAt == nil || isTypedDayNew { dayStartedAt = date }
            currentDay = day
            lastRunDate = date
            dayTypedAt = nil
        }

        /// The typed day is one no copy was made for yet.
        private var isTypedDayNew: Bool {
            guard let dayTypedAt else { return false }
            var before = self
            before.dayTypedAt = nil
            return ShootDayCounter.isNewDay(before, now: dayTypedAt)
        }

        /// A name the user chose for a card. The number it had stays taken: a folder of
        /// that name may be on a drive.
        mutating func give(_ name: String, to card: String) {
            if let old = assignments[card], old != name {
                assignments[RollNumberingStore.forgottenKeyPrefix + old] = old
            }
            assignments[card] = name
        }
    }

    private let fileURL: URL
    private var states: [String: ConfigState] = [:]

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            self.fileURL = AppFolders.applicationSupport.appendingPathComponent("FilmCan", isDirectory: true)
                .appendingPathComponent("roll-numbering.json")
        }
        load()
    }

    func state(for configId: UUID) -> ConfigState {
        states[configId.uuidString] ?? ConfigState()
    }

    func update(_ state: ConfigState, for configId: UUID) {
        states[configId.uuidString] = state
        save()
    }

    /// Numbers coming from another Mac or an older export: added to those given here, which
    /// win for a card known on both sides. The most recent shoot day stays.
    func merge(_ imported: ConfigState, for configId: UUID) {
        var state = state(for: configId)
        state.assignments.merge(imported.assignments) { here, _ in here }
        if let day = imported.lastRunDate, day > (state.lastRunDate ?? .distantPast) {
            state.lastRunDate = day
            state.currentDay = imported.currentDay
            state.dayStartedAt = imported.dayStartedAt
            state.dayTypedAt = imported.dayTypedAt
        }
        update(state, for: configId)
    }

    /// Drops everything stored for a film (used by tests to leave no trace).
    func remove(for configId: UUID) { remove(configId: configId) }

    /// Drops everything kept for a movie (its roll names and counters).
    func remove(configId: UUID) {
        guard states.removeValue(forKey: configId.uuidString) != nil else { return }
        save()
    }

    func resetNumbering(for configId: UUID) {
        var s = state(for: configId)
        s.assignments = [:]
        update(s, for: configId)
    }

    /// Every film's state, keyed by the film's id (for the Recognition page).
    var allStates: [String: ConfigState] { states }

    /// Forgets one card of one film: the card gets a new roll name the next time it
    /// is used with that film. The old name stays taken (kept under a key that is not
    /// a card), so it is never given to another card while a roll folder of that name
    /// may be on a drive. Nothing happens if the card no longer holds `rollName`.
    /// `configId` is the stored key, so a film that no longer exists can be cleaned too.
    func forgetAssignment(cardKey: String, rollName: String, configId: String) {
        guard !Self.isForgottenKey(cardKey),
              var state = states[configId], state.assignments[cardKey] == rollName else { return }
        state.assignments.removeValue(forKey: cardKey)
        state.assignments[Self.forgottenKeyPrefix + rollName] = rollName
        states[configId] = state
        save()
    }

    /// A card key starts with a volume id or "nouuid", never with this.
    nonisolated static let forgottenKeyPrefix = "forgotten|"
    nonisolated static func isForgottenKey(_ key: String) -> Bool { key.hasPrefix(forgottenKeyPrefix) }

    /// Why the numbers are not the ones saved last, or could not be saved.
    @Published private(set) var notice: String?
    private var saveFailed = false

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let read = SavedFile.read([String: ConfigState].self, at: fileURL,
                                  what: L("The roll numbers and shoot days"), decoder: decoder)
        states = read.value ?? [:]
        notice = read.notice
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try SavedFile.write(try encoder.encode(states), to: fileURL)
            if saveFailed { notice = nil }
            saveFailed = false
        } catch {
            DebugLog.warn("Roll numbers save failed: \(error)")
            notice = SavedFile.notSavedNotice(L("The roll numbers and shoot days"), error)
            saveFailed = true
        }
    }
}

/// Per-drive correction of the detector, keyed by volume UUID.
enum CardRoleOverrides {
    private static let defaultsKey = "filmcan.cardRoleOverrides"
    /// Drive name and date of each correction, for the Recognition page only: nothing
    /// in detection reads it. Corrections made before it existed have no entry.
    private static let detailsKey = "filmcan.cardRoleOverrideDetails"

    struct Detail: Equatable {
        var name: String?
        var date: Date?
    }

    static func role(forVolumeUUID uuid: String, defaults: UserDefaults = .standard) -> CardRole? {
        let dict = defaults.dictionary(forKey: defaultsKey) as? [String: String]
        return dict?[uuid].flatMap(CardRole.init(rawValue:))
    }

    /// `driveName` is remembered next to the correction so the drive can be named
    /// while it is not connected.
    static func set(_ role: CardRole?, forVolumeUUID uuid: String, driveName: String? = nil,
                    now: Date = Date(), defaults: UserDefaults = .standard) {
        var dict = (defaults.dictionary(forKey: defaultsKey) as? [String: String]) ?? [:]
        var details = (defaults.dictionary(forKey: detailsKey) as? [String: [String: Any]]) ?? [:]
        if let role {
            dict[uuid] = role.rawValue
            var entry: [String: Any] = ["date": now.timeIntervalSince1970]
            if let driveName, !driveName.isEmpty { entry["name"] = driveName }
            details[uuid] = entry
        } else {
            dict.removeValue(forKey: uuid)
            details.removeValue(forKey: uuid)
        }
        defaults.set(dict, forKey: defaultsKey)
        defaults.set(details, forKey: detailsKey)
    }

    /// Every remembered correction; a stored value this version does not know is left out.
    static func all(defaults: UserDefaults = .standard) -> [String: CardRole] {
        let dict = (defaults.dictionary(forKey: defaultsKey) as? [String: String]) ?? [:]
        return dict.compactMapValues(CardRole.init(rawValue:))
    }

    static func details(defaults: UserDefaults = .standard) -> [String: Detail] {
        let stored = (defaults.dictionary(forKey: detailsKey) as? [String: [String: Any]]) ?? [:]
        return stored.mapValues { entry in
            Detail(name: entry["name"] as? String,
                   date: (entry["date"] as? Double).map(Date.init(timeIntervalSince1970:)))
        }
    }
}
