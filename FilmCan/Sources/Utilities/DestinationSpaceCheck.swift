import Foundation

/// The editor's "is there room?" check before Run.
///
/// Only checked destinations count, and only those whose drive is mounted: an
/// unchecked drive receives nothing, and an unplugged one has no free space to read
/// (the run reports it as unreachable instead). Destinations on the same drive share
/// its free space, so their needs add up, as in `FanOutCopier`'s own space gate.
enum DestinationSpaceCheck {

    struct Shortfall: Equatable {
        let destination: String
        let needed: Int64
        let available: Int64
        let writableNow: Int64
        /// Of `writableNow`, what other running copies will still take there.
        var promised: Int64 = 0
    }

    /// What a destination's drive says right now.
    struct Probe: Equatable {
        /// Same value for every destination on one drive.
        let volumeKey: String
        let available: Int64?
        let writableNow: Int64?
    }

    /// Destinations that may not fit. `probe` returns nil when the drive is not mounted.
    /// `held`: bytes of this job a destination already holds (a verified earlier run);
    /// only the rest is needed there, so a rerun after the card grew still warns.
    static func shortfalls(destinations: [String],
                           requiredBytes: Int64,
                           probe: (String) -> Probe?,
                           held: [String: Int64] = [:],
                           promised: (_ volumeKey: String) -> Int64 = { _ in 0 }) -> [Shortfall] {
        guard requiredBytes > 0 else { return [] }

        var order: [String] = []
        var byVolume: [String: (paths: [String], probe: Probe)] = [:]
        for dest in destinations where requiredBytes - (held[dest] ?? 0) > 0 {
            guard let p = probe(dest) else { continue }
            // Unknown free space is not a shortfall; the engine checks again.
            guard p.available != nil || p.writableNow != nil else { continue }
            if byVolume[p.volumeKey] == nil {
                order.append(p.volumeKey)
                byVolume[p.volumeKey] = ([dest], p)
            } else {
                byVolume[p.volumeKey]?.paths.append(dest)
            }
        }

        var result: [Shortfall] = []
        for key in order {
            guard let group = byVolume[key] else { continue }
            let needed = group.paths.reduce(Int64(0)) { $0 + max(0, requiredBytes - (held[$1] ?? 0)) }
            let available = group.probe.available ?? 0
            let writableNow = group.probe.writableNow ?? available
            let others = promised(key)
            guard needed > writableNow - others else { continue }
            for path in group.paths {
                result.append(Shortfall(destination: path, needed: needed,
                                        available: available, writableNow: writableNow, promised: others))
            }
        }
        return result
    }

    /// Bytes of the job each unfinished destination already holds verified (a run that
    /// was stopped or lost a drive). The next run only copies the rest there, so the
    /// space check and the capacity bar must not ask for the whole job again.
    /// Destinations that finished are credited in full elsewhere (`heldBytes`).
    static func partialHeld(_ destResults: [DestResult], plan: RunPlan) -> [String: Int64] {
        var sizes: [String: Int64] = [:]
        for file in plan.files { sizes[file.sourcePath] = file.size }
        var held: [String: Int64] = [:]
        for dr in destResults where !dr.success && dr.failureReason != .timeout {
            let bytes = dr.verifiedSourcePaths.reduce(Int64(0)) { $0 + (sizes[$1] ?? 0) }
            if bytes > 0 { held[dr.destinationPath] = bytes }
        }
        return held
    }

    /// A source card as the space check sees it: its size and its clips.
    struct CardToCredit: Equatable {
        let path: String
        let bytes: Int64
        let clipKeys: [String]
        let mediaKind: SourceMediaKind
    }

    /// Bytes of the job each destination already holds according to the Catalog, so
    /// the credit survives a relaunch. A card counts in full at a destination only when
    /// a verified copy of every one of its clips sits in a roll folder under that
    /// destination, on the same drive (volume UUID), and the folder still exists. Any
    /// new clip, other card, other folder (`plannedFolder`) or other drive gives no credit, so the next
    /// day's card on the same movie is still checked.
    static func catalogHeld(cards: [CardToCredit],
                            destinations: [String],
                            rolls: [CatalogRoll],
                            volumeUUID: (String) -> String?,
                            folderExists: (String) -> Bool,
                            plannedFolder: ((_ card: String, _ destination: String) -> String?)? = nil) -> [String: Int64] {
        var held: [String: Int64] = [:]
        for dest in destinations {
            guard let uuid = volumeUUID(dest) else { continue }
            let prefix = (dest as NSString).standardizingPath + "/"
            var bytes: Int64 = 0
            for card in cards where card.bytes > 0 {
                let clips = Set(card.clipKeys).count
                guard clips > 0 else { continue }
                let holds = rolls.contains { roll in
                    guard roll.mediaKind == card.mediaKind,
                          let keys = roll.clipKeys, !keys.isEmpty,
                          CardFingerprint.matchingClipCount(card.clipKeys, keys) == clips
                    else { return false }
                    return roll.copies.contains { copy in
                        let folder = (copy.rollFolderPath as NSString).standardizingPath
                        guard copy.verified, copy.isComplete, copy.erased != true, copy.destVolumeUUID == uuid,
                              folder.hasPrefix(prefix), folderExists(folder) else { return false }
                        // The run writes the card again when it goes to another folder.
                        guard let plannedFolder else { return true }
                        return plannedFolder(card.path, dest).map { ($0 as NSString).standardizingPath } == folder
                    }
                }
                if holds { bytes += card.bytes }
            }
            if bytes > 0 { held[dest] = bytes }
        }
        return held
    }

    /// Where the next run will place each source, as the editor sees it now.
    struct RunPlacement {
        var preset: OrganizationPreset?
        var copyFolderContents = false
        var date = Date()
        var metadata: ShootMetadata = .empty
        var mediaKinds: [String: SourceMediaKind] = [:]
        var rollNames: [String: String] = [:]

        /// The roll folder this run gives a folder source at a destination.
        func rollFolder(of source: String, at destination: String) -> String? {
            let assigned = rollNames[source].flatMap(OrganizationTemplate.rollNameAsWritten)
            return FanOutCopier.resolveRollFolder(
                destRoot: destination, rootName: assigned ?? (source as NSString).lastPathComponent,
                rootPath: source, isDirectoryRoot: true, preset: preset, copyFolderContents: copyFolderContents,
                date: date, metadata: metadata, mediaKind: mediaKinds[source] ?? .camera,
                rollNameIsAssigned: assigned != nil)
        }
    }

    /// Bytes of the job each destination already holds according to the checksum list
    /// on that drive, so a finished backup keeps its credit after a relaunch even when
    /// the card has new clips (QA 2026-12-14). A file counts only where the engine's
    /// resume would skip it: an xxh128 entry under its name in the newest readable
    /// manifest of the roll folder this run resolves to, recorded with the source's
    /// size, the destination file present with the source's byte count, and not in the
    /// roll's unverified ledger. No readable manifest: no credit. Bytes are counted as
    /// `PreviewCalculator` counts the job. Blocking: call off the main thread.
    static func manifestHeld(sources: [String], destinations: [String],
                             placement: RunPlacement) -> [String: Int64] {
        let fm = FileManager.default
        var isDir: [String: Bool] = [:]
        for src in sources {
            var dir: ObjCBool = false
            if fm.fileExists(atPath: src, isDirectory: &dir) { isDir[src] = dir.boolValue }
        }
        let existing = sources.filter { isDir[$0] != nil }
        let dirSources = existing.filter { isDir[$0] == true }
        let names = FanOutCopier.plannedRootNames(directorySources: dirSources,
                                                  rollNames: placement.rollNames)
        var filesBySource: [String: [SourceFile]] = [:]
        var held: [String: Int64] = [:]
        for dest in destinations {
            var bytes: Int64 = 0
            for src in existing {
                let directory = isDir[src] == true
                let rootName = names[src] ?? (src as NSString).lastPathComponent
                let kind = placement.mediaKinds[src] ?? .camera
                let assigned = directory
                    && placement.rollNames[src].flatMap(OrganizationTemplate.rollNameAsWritten) != nil
                let rollFolder = FanOutCopier.resolveRollFolder(
                    destRoot: dest, rootName: rootName, rootPath: src, isDirectoryRoot: directory,
                    preset: placement.preset, copyFolderContents: placement.copyFolderContents,
                    date: placement.date, metadata: placement.metadata, mediaKind: kind,
                    rollNameIsAssigned: assigned)
                let entries = FanOutCopier.loadExistingMHLEntries(
                    destPath: dest, rootName: rootName, rollFolder: rollFolder)
                guard !entries.isEmpty else { continue }
                var recorded: [String: Int64] = [:]
                for e in entries where recorded[e.fileName] == nil { recorded[e.fileName] = e.size }
                let ledger = UnverifiedLedger.load(rollFolder: rollFolder)
                if filesBySource[src] == nil { filesBySource[src] = FileEnumerator.walk(sources: [src], preset: placement.preset).entries.map {
                    SourceFile(relPath: directory ? $0.relativePath : "", logicalSize: $0.logicalSize,
                               countedSize: $0.allocatedSize)
                } }
                for f in filesBySource[src] ?? [] {
                    let name = f.relPath.isEmpty ? (src as NSString).lastPathComponent : f.relPath
                    guard let size = recorded[name], size != 0,
                          size == f.logicalSize || size == f.countedSize,
                          !ledger.contains(name)
                    else { continue }
                    let destPath = FanOutCopier.resolveDestFilePath(
                        destRoot: dest, rootName: rootName, rootPath: src, relPath: f.relPath,
                        preset: placement.preset, copyFolderContents: placement.copyFolderContents,
                        date: placement.date, metadata: placement.metadata, mediaKind: kind,
                        rollNameIsAssigned: assigned)
                    guard FanOutCopier.fileByteCount(atPath: destPath) == f.logicalSize else { continue }
                    bytes += f.countedSize
                }
            }
            if bytes > 0 { held[dest] = bytes }
        }
        return held
    }

    private struct SourceFile {
        let relPath: String
        let logicalSize: Int64
        /// Size as `PreviewCalculator` adds it to the job.
        let countedSize: Int64
    }

    /// The credit shown before a run. A checksum list read just now (`manifest`) says what the
    /// run will skip; without it, what earlier runs and the Catalog know.
    static func credit(manifest: [String: Int64]?, partial: [String: Int64], catalog: [String: Int64]) -> [String: Int64] {
        manifest ?? mergingHeld(partial, catalog)
    }

    /// Two places on one drive each get their own copy.
    struct DriveNeed: Equatable {
        var toCopy: Int64 = 0
        var held: Int64 = 0

        init(requiredBytes: Int64, held: [Int64]) {
            for bytes in held {
                let there = min(max(bytes, 0), requiredBytes)
                self.held += there
                toCopy += requiredBytes - there
            }
        }
    }

    /// Two credits for the same job: the larger one per destination.
    static func mergingHeld(_ a: [String: Int64], _ b: [String: Int64]) -> [String: Int64] {
        a.merging(b) { max($0, $1) }
    }

    /// The nearest existing folder at or above `path`, without leaving its drive.
    /// A destination folder that a run will create still has its drive's space.
    /// Nil when the drive itself is missing: climbing out of `/Volumes/<name>`
    /// would land on the startup disk and report its space instead.
    static func existingFolder(for path: String, fileExists: (String) -> Bool) -> String? {
        var current = (path as NSString).standardizingPath
        while true {
            if fileExists(current) { return current }
            let parent = (current as NSString).deletingLastPathComponent
            if parent == current || parent == "/Volumes" { return nil }
            current = parent
        }
    }

    /// The drive a destination is on, as the user knows it: QA 2026-12-10 saw the
    /// space warning list folder names ("r8, r8") for two drives.
    static func driveName(for path: String, liveVolumeName: (String) -> String? = DestinationSpaceCheck.liveVolumeName) -> String {
        let parts = (path as NSString).standardizingPath.split(separator: "/").map(String.init)
        if parts.count >= 2, parts[0] == "Volumes" { return parts[1] }
        if let name = liveVolumeName(path), !name.isEmpty { return name }
        return (path as NSString).lastPathComponent
    }

    /// Ordered drive names of these destinations, each once.
    static func driveNames(_ destinations: [String], liveVolumeName: (String) -> String? = DestinationSpaceCheck.liveVolumeName) -> [String] {
        var seen = Set<String>()
        return destinations.map { driveName(for: $0, liveVolumeName: liveVolumeName) }
            .filter { seen.insert($0).inserted }
    }

    static func liveVolumeName(_ path: String) -> String? {
        let fm = FileManager.default
        guard let folder = existingFolder(for: path, fileExists: { fm.fileExists(atPath: $0) }) else { return nil }
        return (try? URL(fileURLWithPath: folder).resourceValues(forKeys: [.volumeNameKey]))?.volumeName
    }

    /// What the copies running now have still to write on that drive.
    static func livePromised(_ volumeKey: String) -> Int64 {
        SpacePromises.shared.bytes(onVolume: volumeKey) { liveProbe($0)?.volumeKey }
    }

    /// The real drive, as the editor sees it now.
    static func liveProbe(_ path: String) -> Probe? {
        let fm = FileManager.default
        guard let folder = existingFolder(for: path, fileExists: { fm.fileExists(atPath: $0) })
        else { return nil }
        let volume = (try? URL(fileURLWithPath: folder).resourceValues(forKeys: [.volumeURLKey]))?
            .volume?.path ?? folder
        return Probe(volumeKey: volume,
                     available: DriveUtilities.liveAvailableBytes(for: folder),
                     writableNow: DriveUtilities.immediatelyWritableBytes(for: folder))
    }
}
