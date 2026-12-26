import Foundation

struct CatalogFile: Codable, Equatable {
    var relPath: String      // relative to the roll folder
    var size: Int64
}

struct CatalogCopy: Codable, Equatable {
    var destVolumeUUID: String?   // nil for network shares / unknown
    var destVolumeName: String
    var rollFolderPath: String    // absolute path at the time of the copy
    var verified: Bool            // paranoid verify passed
    var date: Date
    /// The card's own paths when it was copied with "Copy folder contents only": its
    /// roll folder is shared with other content, so only these are listed. Nil otherwise.
    var flatRollFiles: [String]? = nil
    /// Files of the roll (relPath) this drive does not hold: the card got new clips and a
    /// later run did not reach this drive. Nil when it holds them all.
    var missingFiles: [String]? = nil
    /// The run ended there without a stop or a failure, whatever the verification. Nil:
    /// recorded before this was kept.
    var finished: Bool? = nil
    /// The device, when it can be known again later: two partitions of it are one drive.
    var destDeviceID: String? = nil
    /// The copy sits on the card's own device: it protects nothing.
    var onSourceDrive: Bool? = nil
    /// Its drive was connected and files of the roll were gone from it.
    var erased: Bool? = nil

    var isComplete: Bool { missingFiles?.isEmpty ?? true }

    /// Two copies are the same drive when their UUIDs match; without UUIDs fall back to
    /// the volume root of the path. Never compare by volume name ("Untitled" × 2).
    var driveKey: String { destVolumeUUID ?? CatalogCopy.volumeRoot(of: rollFolderPath) }

    /// What fails together: the device, or the volume when the device is not known.
    var deviceKey: String { destDeviceID ?? driveKey }

    static func volumeRoot(of path: String) -> String {
        let comps = (path as NSString).pathComponents
        if comps.count >= 3, comps[1] == "Volumes" { return "/Volumes/" + comps[2] }
        return "/"
    }
}

enum CatalogCoverage: Equatable {
    case safe(drives: Int)    // >= 2 distinct verified drives
    case single               // exactly 1 verified drive
    case unverified           // copies exist but none verified
}

struct CatalogRoll: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var configId: UUID?
    var projectName: String        // BackupConfiguration.name at record time
    var shootDay: String           // config.day if non-empty, else "yyyy-MM-dd" of the run
    var rollName: String           // last path component of the roll folder
    var mediaKind: SourceMediaKind
    var sourceVolumeUUID: String?
    var sourcePath: String         // standardized
    var firstBackedUp: Date
    var files: [CatalogFile]
    var copies: [CatalogCopy]
    /// `CardFingerprint` keys of the source card's clips, sorted. Nil for rolls recorded
    /// before they existed (old catalog.json entries decode without them).
    var clipKeys: [String]? = nil

    /// Identity used to merge a new run into an existing roll.
    var identityKey: String {
        "\(configId?.uuidString ?? projectName)|\(rollName)|\(sourceKey)"
    }

    /// The volume plus the folder on it: two folders of one shuttle drive are two sources.
    /// The volume's own name is left out, so a card mounted as "CARD 1" is still the card.
    private var sourceKey: String {
        guard let sourceVolumeUUID else { return sourcePath }
        let root = CatalogCopy.volumeRoot(of: sourcePath)
        let folder = root == "/" ? sourcePath : String(sourcePath.dropFirst(root.count))
        return "\(sourceVolumeUUID)|\(folder)"
    }

    /// Number of drives holding a verified copy of every file of the roll. A file that
    /// reached fewer drives than the others sets the count.
    var verifiedDriveCount: Int {
        let verified = copies.filter { $0.verified && $0.onSourceDrive != true && $0.erased != true }
        let drives = Set(verified.map(\.deviceKey))
        let lacking = Set(verified.flatMap { $0.missingFiles ?? [] })
        guard !lacking.isEmpty else { return drives.count }
        let missingByCopy = verified.map { ($0.deviceKey, Set($0.missingFiles ?? [])) }
        return lacking.map { path in
            Set(missingByCopy.filter { !$0.1.contains(path) }.map(\.0)).count
        }.min() ?? drives.count
    }

    var coverage: CatalogCoverage {
        let n = verifiedDriveCount
        if n >= 2 { return .safe(drives: n) }
        if n == 1 { return .single }
        return .unverified
    }

    var totalBytes: Int64 { files.reduce(0) { $0 + $1.size } }

    /// Name and size of each large file, for rolls without clip keys.
    var legacyClipKeys: Set<String> {
        Set(files.filter { $0.size >= CardFingerprint.minimumClipBytes }
            .map { CardFingerprint.legacyKey(relPath: $0.relPath, size: $0.size) })
    }

    /// Same film (same config, else same project name).
    func isSameProject(as other: CatalogRoll) -> Bool {
        if let a = configId, let b = other.configId { return a == b }
        return projectName == other.projectName
    }
    /// True when this roll belongs to the movie `configId` (named `name` today).
    /// Rolls recorded before the config id was stored fall back to the name.
    func belongs(toMovie configId: UUID, named name: String) -> Bool {
        if let own = self.configId { return own == configId }
        return projectName == name
    }
}

/// The movie the Catalog is limited to: the selected movie tab.
struct CatalogScope: Equatable {
    var configId: UUID
    var movieName: String

    func rolls(in rolls: [CatalogRoll]) -> [CatalogRoll] {
        rolls.filter { $0.belongs(toMovie: configId, named: movieName) }
    }
}

/// An earlier roll holding some of a card's clips.
struct CatalogEarlierCopy: Equatable {
    var roll: CatalogRoll
    var matchingClips: Int
    var cardClips: Int
}

struct CatalogClipHit: Identifiable, Equatable {
    var id: String { "\(rollId.uuidString)|\(file.relPath)" }
    var rollId: UUID
    var rollName: String
    var projectName: String
    var shootDay: String
    var file: CatalogFile
    var copies: [CatalogCopy]
}

enum MediaCatalog {
    /// Merge `incoming` into `rolls`. Same `identityKey`, unless no clip is common (a card
    /// formatted and filled again) ⇒ union files (by relPath, newest
    /// size wins) and upsert copies by `driveKey` (newest wins). Otherwise append.
    /// A roll of the same project holding the very same clips (another roll name, another
    /// drive, folder or content copy) is the same card and merges too.
    static func merge(_ incoming: CatalogRoll, into rolls: [CatalogRoll]) -> [CatalogRoll] {
        var result = rolls
        guard let idx = result.lastIndex(where: { $0.identityKey == incoming.identityKey && !sharesNoClip($0, incoming) })
                ?? result.firstIndex(where: { $0.isSameProject(as: incoming) && sameCard($0, incoming) })
        else {
            result.append(incoming)
            return result
        }
        var roll = result[idx]
        let sameClips = sameCard(roll, incoming)
        roll.clipKeys = mergedClipKeys(roll.clipKeys, incoming.clipKeys)
        let before = roll
        var byPath: [String: CatalogFile] = [:]
        for f in roll.files { byPath[f.relPath] = f }
        for f in incoming.files { byPath[f.relPath] = f }
        roll.files = byPath.values.sorted { $0.relPath < $1.relPath }
        for copy in incoming.copies {
            // Recorded while the drive was gone, so without its identifier: same place, now back.
            if copy.destVolumeUUID != nil {
                roll.copies.removeAll {
                    $0.destVolumeUUID == nil && !$0.verified && $0.rollFolderPath == copy.rollFolderPath
                }
            }
            if let ci = roll.copies.firstIndex(where: { $0.driveKey == copy.driveKey }) {
                roll.copies[ci] = copy
            } else {
                roll.copies.append(copy)
            }
        }
        for i in roll.copies.indices {
            roll.copies[i].missingFiles = missingFiles(
                onDrive: roll.copies[i].driveKey, of: roll.files,
                before: before, incoming: incoming, sameClips: sameClips)
        }
        roll.firstBackedUp = min(roll.firstBackedUp, incoming.firstBackedUp)
        result[idx] = roll
        return result
    }

    private static func sharesNoClip(_ a: CatalogRoll, _ b: CatalogRoll) -> Bool {
        guard let ka = a.clipKeys, let kb = b.clipKeys, !ka.isEmpty, !kb.isEmpty else { return false }
        return CardFingerprint.matchingClipCount(ka, kb) == 0
    }

    /// The files of the merged roll that neither side recorded on that drive. When both
    /// runs hold the same clips, a file under another name (rename settings) or a small
    /// index file the camera rewrote still counts as held.
    private static func missingFiles(onDrive drive: String, of files: [CatalogFile],
                                     before: CatalogRoll, incoming: CatalogRoll,
                                     sameClips: Bool) -> [String]? {
        var held: [CatalogFile] = []
        let current = incoming.copies.first { $0.driveKey == drive }
        for (roll, isPast) in [(before, true), (incoming, false)] {
            guard let copy = roll.copies.first(where: { $0.driveKey == drive }) else { continue }
            // A failed copy replaced by a verified one proved nothing on its own.
            if isPast, !copy.verified, current?.verified == true { continue }
            // A list that could not be read back (drive gone): the same clips are enough.
            if roll.files.isEmpty, sameClips { return nil }
            let missing = Set(copy.missingFiles ?? [])
            held += roll.files.filter { !missing.contains($0.relPath) }
        }
        let sizeByPath = Dictionary(held.map { ($0.relPath, Set([$0.size])) },
                                    uniquingKeysWith: { $0.union($1) })
        let sizes = sameClips ? Set(held.map(\.size)) : []
        let missing = files.filter { file in
            if let known = sizeByPath[file.relPath], sameClips || known.contains(file.size) { return false }
            return !sizes.contains(file.size)
        }.map(\.relPath)
        return missing.isEmpty ? nil : missing
    }

    /// The clips of both runs. When one run holds all the clips of the other (dates may be
    /// shifted by whole hours), its keys are kept as they are.
    private static func mergedClipKeys(_ old: [String]?, _ new: [String]?) -> [String]? {
        guard let old, !old.isEmpty else { return new }
        guard let new, !new.isEmpty else { return old }
        let common = CardFingerprint.matchingClipCount(old, new)
        if common == Set(old).count { return new }
        if common == Set(new).count { return old }
        return Set(old).union(new).sorted()
    }

    /// The same card: the same clips (dates equal, or all shifted by one whole number
    /// of hours: `CardFingerprint.matchingClipCount`), or — when either roll predates
    /// clip keys — identical names and sizes of at least two large files. A formatted
    /// and refilled card never matches: its clips differ in size and modification time.
    static func sameCard(_ a: CatalogRoll, _ b: CatalogRoll) -> Bool {
        guard a.mediaKind == b.mediaKind else { return false }
        if let ka = a.clipKeys, let kb = b.clipKeys, !ka.isEmpty, !kb.isEmpty {
            let clips = Set(ka).count
            return clips == Set(kb).count && CardFingerprint.matchingClipCount(ka, kb) == clips
        }
        let la = a.legacyClipKeys
        return la.count >= 2 && la == b.legacyClipKeys
    }

    /// Folds rolls already split in the catalog (same card, different roll names) into
    /// the oldest one. Applied on load, so earlier runs count right away.
    static func mergingSameCards(_ rolls: [CatalogRoll]) -> [CatalogRoll] {
        var result: [CatalogRoll] = []
        for roll in rolls.sorted(by: { $0.firstBackedUp < $1.firstBackedUp }) {
            result = merge(roll, into: result)
        }
        // Keep the original order of the rolls that remain.
        let kept = Set(result.map(\.id))
        let order = rolls.map(\.id).filter { kept.contains($0) }
        let byId = Dictionary(uniqueKeysWithValues: result.map { ($0.id, $0) })
        return order.compactMap { byId[$0] }
    }

    /// Earlier rolls (any project) holding clips of the card with `clipKeys`, most
    /// matching clips first. Legacy rolls count only on a whole-set name+size match.
    static func earlierCopies(ofClipKeys clipKeys: [String], mediaKind: SourceMediaKind,
                              in rolls: [CatalogRoll]) -> [CatalogEarlierCopy] {
        let card = Set(clipKeys)
        guard !card.isEmpty else { return [] }
        let cardLegacy = Set(clipKeys.compactMap { key -> String? in
            let parts = key.split(separator: "|", omittingEmptySubsequences: false)
            guard parts.count == 3 else { return nil }
            return "\(parts[0])|\(parts[1])"
        })
        var hits: [CatalogEarlierCopy] = []
        // Only verified copies count: a failed run whose files were removed holds
        // nothing on any drive (QA 2026-12-11, owner: no warning for it).
        for var roll in rolls where roll.mediaKind == mediaKind {
            roll.copies = roll.copies.filter { $0.verified && $0.erased != true }
            guard !roll.copies.isEmpty else { continue }
            // A drive that lacks the newest clips is not named as holding the card.
            let complete = roll.copies.filter(\.isComplete)
            if !complete.isEmpty { roll.copies = complete }
            let matching: Int
            if let keys = roll.clipKeys, !keys.isEmpty {
                matching = CardFingerprint.matchingClipCount(clipKeys, keys)
            } else {
                let legacy = roll.legacyClipKeys
                matching = (legacy.count >= 2 && legacy == cardLegacy) ? legacy.count : 0
            }
            if matching > 0 {
                hits.append(CatalogEarlierCopy(roll: roll, matchingClips: matching, cardClips: card.count))
            }
        }
        return hits.sorted { $0.matchingClips > $1.matchingClips }
    }

    /// Case-insensitive substring match on the file's basename. Results sorted by
    /// projectName, shootDay, rollName, relPath. Capped at `limit`.
    static func search(_ query: String, in rolls: [CatalogRoll], limit: Int = 200) -> [CatalogClipHit] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var hits: [CatalogClipHit] = []
        for roll in rolls {
            for file in roll.files {
                let base = (file.relPath as NSString).lastPathComponent
                if base.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                    hits.append(CatalogClipHit(rollId: roll.id, rollName: roll.rollName,
                                               projectName: roll.projectName, shootDay: roll.shootDay,
                                               file: file,
                                               copies: roll.copies.filter {
                                                   !($0.missingFiles ?? []).contains(file.relPath)
                                               }))
                }
            }
        }
        hits.sort {
            ($0.projectName, $0.shootDay, $0.rollName, $0.file.relPath)
                < ($1.projectName, $1.shootDay, $1.rollName, $1.file.relPath)
        }
        return Array(hits.prefix(limit))
    }

    /// The Catalog's orange notes: rolls on one drive, then rolls no drive holds verified.
    static func notes(for rolls: [CatalogRoll]) -> [String] {
        let single = rolls.filter { $0.coverage == .single }.count
        let unverified = rolls.filter { $0.coverage == .unverified }.count
        var lines: [String] = []
        if single > 0 {
            lines.append(LFPlural(single,
                                  "%lld roll is on one drive only. Copy it to a second drive before formatting the card.",
                                  "%lld rolls are on one drive only. Copy them to a second drive before formatting the card."))
        }
        if unverified > 0 {
            lines.append(LFPlural(unverified,
                                  "%lld roll is not fully verified. Run the backup again with verification on before formatting the card.",
                                  "%lld rolls are not fully verified. Run the backup again with verification on before formatting the card."))
        }
        return lines
    }

    /// Rolls with coverage != .safe, newest first.
    static func atRisk(_ rolls: [CatalogRoll]) -> [CatalogRoll] {
        rolls.filter { if case .safe = $0.coverage { return false } else { return true } }
            .sorted { $0.firstBackedUp > $1.firstBackedUp }
    }
}
