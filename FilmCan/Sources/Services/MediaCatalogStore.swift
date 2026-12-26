import Foundation

@MainActor
final class MediaCatalogStore: ObservableObject {
    static let shared = MediaCatalogStore()
    @Published private(set) var rolls: [CatalogRoll] = []
    private let fileURL: URL

    /// Default: ~/Library/Application Support/FilmCan/catalog.json (same folder as
    /// `ConfigurationStorage`). Tests pass a temp URL.
    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let folder = AppFolders.applicationSupport.appendingPathComponent("FilmCan", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            self.fileURL = folder.appendingPathComponent("catalog.json")
        }
        load()
    }

    func load() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            rolls = []
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            rolls = MediaCatalog.mergingSameCards(
                Self.groupingLegacyQuickCopy(try decoder.decode([CatalogRoll].self, from: data)))
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let quarantine = fileURL.deletingLastPathComponent()
                .appendingPathComponent("catalog.json.corrupt-\(stamp)")
            try? fm.moveItem(at: fileURL, to: quarantine)
            DebugLog.warn("Catalog unreadable, quarantined to \(quarantine.lastPathComponent): \(error)")
            rolls = []
        }
    }

    /// Quick Copy used to file each run as its own project ("Quick Copy — <folder>");
    /// the typed project was not recorded, so those rolls fold into one "Quick Copy".
    nonisolated static func groupingLegacyQuickCopy(_ rolls: [CatalogRoll]) -> [CatalogRoll] {
        rolls.map { roll in
            guard roll.projectName.hasPrefix("Quick Copy — ") else { return roll }
            var grouped = roll
            grouped.projectName = "Quick Copy"
            return grouped
        }
    }

    func save() {
        let fm = FileManager.default
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(rolls)
            if fm.fileExists(atPath: fileURL.path) {
                let bak = fileURL.appendingPathExtension("bak")
                try? fm.removeItem(at: bak)
                try? fm.copyItem(at: fileURL, to: bak)
            }
            try data.write(to: fileURL, options: .atomic)
        } catch {
            DebugLog.warn("Catalog save failed: \(error)")
        }
    }

    func forget(rollId: UUID) {
        rolls.removeAll { $0.id == rollId }
        save()
    }

    /// Removes every roll recorded for one movie (used when the demo is stopped).
    func forget(configId: UUID) {
        guard rolls.contains(where: { $0.configId == configId }) else { return }
        rolls.removeAll { $0.configId == configId }
        save()
    }

    /// Replace the in-memory catalog and persist (used by tests and by `record`).
    func merge(_ roll: CatalogRoll) {
        rolls = MediaCatalog.merge(roll, into: rolls)
    }

    /// What a run knew of a source card, so a repair never reads whatever is mounted there now.
    struct CardIdentity: Sendable {
        let clipKeys: [String]
        let volumeUUID: String?
    }

    /// Record a finished run. Called once per run with the exploded per-destination results.
    /// `plan` is what the engine planned: a copy is marked verified only when its
    /// destination holds a hash-compared copy of every planned file of that source.
    /// `mediaKinds` are the run's effective Camera/Sound tags (including the Sound
    /// auto-detect); without them the config's explicit tags are used.
    /// `repairedCards` (by source path, repairs only): when given, no source is read.
    /// `unplanned`: destinations whose own pass never listed the cards; `plan` proves nothing there.
    /// The device behind a path (a test gives its own).
    var physicalDrive: PhysicalDrive.Lookup = PhysicalDrive.lookup

    func record(config: BackupConfiguration, sources: [String],
                results: [TransferResult], runDate: Date,
                plan: RunPlan? = nil, mediaKinds: [String: SourceMediaKind]? = nil,
                repairedCards: [String: CardIdentity]? = nil,
                unplanned: Set<String> = []) async {
        // sourcePath -> (copies, first successful roll folder)
        var copiesBySource: [String: [CatalogCopy]] = [:]
        var firstFolderBySource: [String: String] = [:]
        var order: [String] = []

        for result in results {
            guard let dr = result.destinationResults.first, dr.failureReason != .timeout else { continue }
            let ownPlan = unplanned.contains(result.destination) ? nil : plan
            // A card already there in full wrote nothing, but this run proved it.
            let alreadyThere = dr.plannedRollFolders.filter {
                dr.rollFolders[$0.key] == nil && Self.isProven(dr, sourcePath: $0.key, plan: ownPlan)
            }
            for (sourcePath, rollFolder) in dr.rollFolders.merging(alreadyThere, uniquingKeysWith: { a, _ in a }) {
                let info = Self.volumeInfo(for: rollFolder)
                let proven = Self.isProven(dr, sourcePath: sourcePath, plan: ownPlan)
                let settled = proven || (result.success && dr.success)
                let drive = physicalDrive
                let (device, onSource) = await Task.detached(priority: .utility) {
                    let key = drive(rollFolder)
                    return (key.flatMap { PhysicalDrive.isLasting($0) ? $0 : nil }, key != nil && key == drive(sourcePath))
                }.value
                let copy = CatalogCopy(
                    destVolumeUUID: info.uuid,
                    destVolumeName: info.name ?? dr.displayName,
                    rollFolderPath: rollFolder,
                    verified: result.success && dr.success && proven,
                    date: runDate,
                    flatRollFiles: dr.flatRollFiles[sourcePath],
                    finished: settled ? true : await Task.detached(priority: .utility) {
                        Self.isFinished(dr, sourcePath: sourcePath, rollFolder: rollFolder, plan: ownPlan)
                    }.value,
                    destDeviceID: device,
                    onSourceDrive: onSource ? true : nil
                )
                if copiesBySource[sourcePath] == nil { order.append(sourcePath) }
                copiesBySource[sourcePath, default: []].append(copy)
                if firstFolderBySource[sourcePath] == nil, result.success {
                    firstFolderBySource[sourcePath] = rollFolder
                }
            }
        }

        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let fallbackDay = dayFormatter.string(from: runDate)

        for sourcePath in order {
            guard let copies = copiesBySource[sourcePath], let first = copies.first else { continue }
            let listFolder = firstFolderBySource[sourcePath] ?? first.rollFolderPath
            let onlyFiles = copies.first(where: { $0.rollFolderPath == listFolder })?.flatRollFiles
            let planned = plan?.files(inRoot: sourcePath) ?? []
            let files = await Task.detached(priority: .utility) {
                Self.cardFiles(among: Self.listFiles(inRollFolder: listFolder, only: onlyFiles), planned: planned)
            }.value
            let standardized = (sourcePath as NSString).standardizingPath
            let clipKeys: [String]
            let sourceVolumeUUID: String?
            if let repairedCards {
                clipKeys = repairedCards[sourcePath]?.clipKeys ?? []
                sourceVolumeUUID = repairedCards[sourcePath]?.volumeUUID
            } else {
                clipKeys = await Task.detached(priority: .utility) {
                    CardFingerprint.keys(forSource: standardized)
                }.value
                sourceVolumeUUID = Self.volumeInfo(for: standardized).uuid
            }
            var roll = CatalogRoll(
                configId: config.id,
                projectName: config.name,
                shootDay: config.day.isEmpty ? fallbackDay : config.day,
                // A flat roll's folder is shared (often the drive itself): name it after the card.
                rollName: onlyFiles == nil ? (listFolder as NSString).lastPathComponent
                                           : (standardized as NSString).lastPathComponent,
                mediaKind: (mediaKinds ?? config.sourceMediaKinds)[sourcePath] ?? .camera,
                sourceVolumeUUID: sourceVolumeUUID,
                sourcePath: standardized,
                firstBackedUp: runDate,
                files: files,
                copies: copies
            )
            roll.clipKeys = clipKeys.isEmpty ? nil : clipKeys
            rolls = MediaCatalog.merge(roll, into: rolls)
        }
        if !order.isEmpty { save() }
    }

    /// In a run that was stopped or failed: whether this card had already got all it was going
    /// to get there. A clip left aside for its name was the user's choice, not a missing one.
    nonisolated static func isFinished(_ dr: DestResult, sourcePath: String, rollFolder: String, plan: RunPlan?) -> Bool {
        let planned = plan?.files(inRoot: sourcePath) ?? []
        guard !planned.isEmpty else { return false }
        let aside = Set(dr.conflictFiles[sourcePath] ?? [])
        // Nothing is compared with Verification Off: a file under its name was copied whole.
        if dr.verifyMode == .off {
            return (dr.plannedRollFiles[sourcePath] ?? planned.map(\.relPath)).allSatisfy {
                aside.contains($0) || FileManager.default.fileExists(atPath: (rollFolder as NSString).appendingPathComponent($0))
            }
        }
        return planned.allSatisfy { aside.contains($0.relPath) || dr.verifiedSourcePaths.contains($0.sourcePath) }
    }

    /// True when `dr` holds a hash-compared copy of every planned file of `sourcePath`,
    /// and nothing unreadable was left out of that source.
    nonisolated static func isProven(_ dr: DestResult, sourcePath: String, plan: RunPlan?) -> Bool {
        guard let plan else { return false }
        let inSource = sourcePath.hasSuffix("/") ? sourcePath : sourcePath + "/"
        guard !plan.ignoredUnreadable.contains(where: { $0 == sourcePath || $0.hasPrefix(inSource) })
        else { return false }
        let needed = Set(plan.files(inRoot: sourcePath).map(\.sourcePath))
        return !needed.isEmpty && needed.isSubset(of: dr.verifiedSourcePaths)
    }

    /// Earlier copies of a card, found by its clips (not its name). The clip keys come
    /// from `CardFingerprint.keys(forSources:)`, read off the main thread.
    func earlierCopies(ofClipKeys clipKeys: [String], mediaKind: SourceMediaKind) -> [CatalogEarlierCopy] {
        MediaCatalog.earlierCopies(ofClipKeys: clipKeys, mediaKind: mediaKind, in: rolls)
    }

    /// Currently mounted volume UUIDs.
    func mountedVolumeUUIDs() -> Set<String> {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeUUIDStringKey], options: []) ?? []
        var set = Set<String>()
        for url in urls {
            if let uuid = try? url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString {
                set.insert(uuid)
            }
        }
        return set
    }

    nonisolated static func volumeInfo(for path: String) -> (uuid: String?, name: String?) {
        let url = URL(fileURLWithPath: path)
        let values = try? url.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeNameKey])
        return (values?.volumeUUIDString, values?.volumeName)
    }

    /// The card's own files among those found in its roll folder. A file of another origin
    /// there is not part of the roll, and no other drive is expected to hold it. A planned
    /// file missing under its name is looked for by size in the same folder ("Add counter").
    /// Without a plan, every file found.
    nonisolated static func cardFiles(among found: [CatalogFile], planned: [PlannedSourceFile]) -> [CatalogFile] {
        guard !planned.isEmpty else { return found }
        let sizes = Dictionary(planned.map { ($0.relPath, $0.size) }, uniquingKeysWith: { first, _ in first })
        var own = found.filter { sizes[$0.relPath] == $0.size }
        let named = Set(own.map(\.relPath))
        func place(_ relPath: String, _ size: Int64) -> String {
            let path = relPath as NSString
            return "\(path.deletingLastPathComponent)|\(path.pathExtension.lowercased())|\(size)"
        }
        var others = Dictionary(grouping: found.filter { !named.contains($0.relPath) }) { place($0.relPath, $0.size) }
        for file in planned where !named.contains(file.relPath) {
            let key = place(file.relPath, file.size)
            guard let match = others[key]?.first else { continue }
            others[key]?.removeFirst()
            own.append(match)
        }
        return own.sorted { $0.relPath < $1.relPath }
    }

    /// `only`: a flat roll's own paths; the shared folder is then not walked.
    nonisolated static func listFiles(inRollFolder folder: String, only: [String]? = nil) -> [CatalogFile] {
        let root = URL(fileURLWithPath: folder, isDirectory: true)
        if let only {
            return only.compactMap { rel -> CatalogFile? in
                let url = root.appendingPathComponent(rel)
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard values?.isRegularFile == true else { return nil }
                return CatalogFile(relPath: rel, size: Int64(values?.fileSize ?? 0))
            }.sorted { $0.relPath < $1.relPath }
        }
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: keys, options: []) else { return [] }
        let rootPath = root.standardizedFileURL.path
        var files: [CatalogFile] = []
        for case let url as URL in enumerator {
            let full = url.standardizedFileURL.path
            guard full.hasPrefix(rootPath + "/") else { continue }
            let rel = String(full.dropFirst(rootPath.count + 1))
            let comps = rel.split(separator: "/")
            if comps.first == "ascmhl" {
                if comps.count == 1 { enumerator.skipDescendants() }
                continue
            }
            if HistoryRecorder.isHiddenPath("/" + rel) {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            if FanOutCopier.isSetAside(rel) { continue }
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true { continue }
            files.append(CatalogFile(relPath: rel, size: Int64(values?.fileSize ?? 0)))
        }
        return files.sorted { $0.relPath < $1.relPath }
    }
}
