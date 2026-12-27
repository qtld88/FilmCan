import Foundation

/// Builds a backup report after the fact, for a roll of the catalog whose drive is
/// connected. Checksums come from the checksum list already on the drive: they are
/// not recomputed unless the user asks for a re-check, and a file that is not in the
/// list, or whose size no longer matches it, never shows one.
enum ReportRecreation {

    struct Listed: Equatable {
        var hash: String
        var size: Int64
    }

    struct Checksums: Equatable {
        /// Keyed by path relative to the roll folder.
        var byRelPath: [String: Listed] = [:]
        /// Checksum lists in the roll's `ascmhl` folder that could not be read.
        var unreadableLists = 0
        /// A usable checksum list was found on the drive.
        var found: Bool { !byRelPath.isEmpty }
    }

    // MARK: - Where the roll is now

    /// The roll folder as it is reachable now: the drive may be mounted under another
    /// name than at copy time, so the drive is found by its id. Nil when not reachable.
    static func currentRollFolder(copy: CatalogCopy, mountedRootsByUUID: [String: String],
                                  exists: (String) -> Bool) -> String? {
        guard let uuid = copy.destVolumeUUID else {
            return exists(copy.rollFolderPath) ? copy.rollFolderPath : nil
        }
        guard let root = mountedRootsByUUID[uuid] else { return nil }
        let oldRoot = CatalogCopy.volumeRoot(of: copy.rollFolderPath)
        var candidate = copy.rollFolderPath
        if oldRoot != "/", root != oldRoot, candidate == oldRoot || candidate.hasPrefix(oldRoot + "/") {
            candidate = root + String(candidate.dropFirst(oldRoot.count))
        }
        return exists(candidate) ? candidate : nil
    }

    static func mountedRootsByUUID() -> [String: String] {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeUUIDStringKey], options: []) ?? []
        var out: [String: String] = [:]
        for url in urls {
            if let uuid = try? url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString {
                out[uuid] = url.standardizedFileURL.path
            }
        }
        return out
    }

    // MARK: - Checksum list on the drive

    /// Every ASC MHL generation in the roll's `ascmhl/` folder, oldest first (a later
    /// generation wins for the same file). Only entries that can be stood behind are
    /// kept: an xxh128 checksum with a recorded size. The simple hidden list is not
    /// used: it records no size and is shared by rolls of the same name, so it cannot
    /// prove which file a checksum belongs to.
    static func checksums(rollFolder: String) -> Checksums {
        var out = Checksums()
        let ascDir = FanOutCopier.ascMHLDir(rollFolder: rollFolder)
        func mtime(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        // Only FilmCan's own generations above any other tool's: a card's continued
        // history is not proof. An unreadable one is still counted.
        let floor = ASCMHLChain.proofFloor(ascmhlDir: ascDir)
        let generations = ASCMHLChain.manifestFilesOnDisk(ascmhlDir: ascDir)
            .filter { $0.seq > floor }
            .sorted { $0.seq != $1.seq ? $0.seq < $1.seq : mtime($0.url) < mtime($1.url) }
        for generation in generations {
            // Another tool's list is not read at all; one naming no tool is read only
            // to count it when it is damaged.
            let tool = ASCMHLChain.creatorTool(url: generation.url)
            if let tool, tool != ASCMHLChain.filmCanTool { continue }
            guard let entries = try? ASCMHLReader.read(url: generation.url) else {
                out.unreadableLists += 1
                continue
            }
            guard tool == ASCMHLChain.filmCanTool else { continue }
            for entry in entries {
                guard entry.algorithm == "xxh128", let size = entry.size else {
                    // A later entry we cannot use still replaces an earlier one for that file.
                    out.byRelPath.removeValue(forKey: entry.relPath)
                    continue
                }
                out.byRelPath[entry.relPath] = Listed(hash: entry.hash, size: size)
            }
        }
        return out
    }

    // MARK: - The report (pure)

    static let noteNotListed = L("Not in the checksum list")
    static let noteSizeChanged = L("Size changed since the backup")
    static let noteMismatch = L("Does not match the checksum list")
    static let noteUnread = L("Could not be read")

    /// `rechecked`: for a re-check, the checksum read back from each file (relative
    /// path → checksum, nil when the file could not be read). Nil: no re-check.
    /// `existsOnDrive`: for a listed path that is not in `filesOnDisk` (which leaves
    /// hidden files out), whether it is on the drive after all.
    /// `unverified`: files a Verification-Off run wrote; read from the roll when nil.
    static func build(roll: CatalogRoll, copy: CatalogCopy, rollFolder: String,
                      filesOnDisk: [CatalogFile], checksums: Checksums,
                      rechecked: [String: String?]? = nil,
                      existsOnDrive: (String) -> Bool = { _ in false },
                      unverified: UnverifiedLedger? = nil,
                      now: Date, appVersion: String) -> BackupReport {
        var clips: [BackupReport.Clip] = []
        var sizeChanged = 0, notListed = 0, checked = 0, mismatched = 0, unread = 0
        var neverChecked = 0
        let onDisk = Set(filesOnDisk.map(\.relPath))
        // A Verification-Off write was never checked: its list entry proves nothing.
        let unverified = unverified ?? UnverifiedLedger.load(rollFolder: rollFolder)

        for file in filesOnDisk.sorted(by: { $0.relPath < $1.relPath }) {
            let ext = (file.relPath as NSString).pathExtension.lowercased()
            var clip = BackupReport.Clip(
                relPath: file.relPath,
                absolutePath: (rollFolder as NSString).appendingPathComponent(file.relPath),
                size: file.size, checksum: nil, checksumAlgorithm: nil,
                isVideo: BackupReport.videoExtensions.contains(ext),
                isAudio: BackupReport.audioExtensions.contains(ext))
            // A file written with Verification Off is compared like the others, but a match
            // only says it still equals what was written: it shows no checksum.
            let writtenUnchecked = unverified.contains(file.relPath)
            if let listed = checksums.byRelPath[file.relPath] {
                if listed.size != file.size {
                    sizeChanged += 1
                    clip.note = noteSizeChanged
                } else if let rechecked, !writtenUnchecked || rechecked.index(forKey: file.relPath) != nil {
                    checked += 1
                    let actual = rechecked[file.relPath] ?? nil
                    if actual == nil {
                        unread += 1
                        clip.note = noteUnread
                    } else if actual?.lowercased() != listed.hash.lowercased() {
                        mismatched += 1
                        clip.note = noteMismatch
                    } else if writtenUnchecked {
                        neverChecked += 1
                        clip.note = BackupReport.noteWrittenUnchecked
                    } else {
                        clip.checksum = listed.hash
                    }
                } else if writtenUnchecked {
                    neverChecked += 1
                    clip.note = BackupReport.noteWrittenUnchecked
                } else {
                    clip.checksum = listed.hash
                }
            } else if writtenUnchecked {
                neverChecked += 1
                clip.note = BackupReport.noteWrittenUnchecked
            } else if checksums.found {
                notListed += 1
                clip.note = noteNotListed
            }
            if clip.checksum != nil { clip.checksumAlgorithm = "xxh128" }
            clips.append(clip)
        }

        // A shared folder's list also names the clips of other cards.
        let own = copy.flatRollFiles.map(Set.init)
        let missing = checksums.byRelPath.keys
            .filter { own?.contains($0) ?? true }
            .filter { !onDisk.contains($0) && !existsOnDrive($0) }.sorted()
        // Clips the card got later that no run brought to this drive: in no list of it.
        // One whose name an older take still holds here is missing all the same.
        let sizesHere = Dictionary(filesOnDisk.map { ($0.relPath, $0.size) }, uniquingKeysWith: { a, _ in a })
        let sizesOfRoll = Dictionary(roll.files.map { ($0.relPath, $0.size) }, uniquingKeysWith: { a, _ in a })
        func isHere(_ rel: String) -> Bool {
            guard let here = sizesHere[rel] else { return existsOnDrive(rel) }
            return sizesOfRoll[rel].map { $0 == here } ?? true
        }
        let lacking = (copy.missingFiles ?? []).filter { !isHere($0) && !missing.contains($0) }.sorted()
        let recreated = BackupReport.Recreated(
            createdAt: now, hasChecksumList: checksums.found, missingFiles: missing,
            sizeChanged: sizeChanged, notListed: notListed,
            recheck: rechecked == nil ? nil : .init(checked: checked, mismatched: mismatched, unread: unread),
            unreadableLists: checksums.unreadableLists,
            neverChecked: neverChecked, lacking: lacking, originalUnproven: !copy.verified)

        return BackupReport(
            projectName: roll.projectName, episode: "", day: roll.shootDay, unit: "",
            destinationPath: rollFolder, destinationVolumeName: copy.destVolumeName,
            startedAt: copy.date, endedAt: copy.date,
            success: !recreated.hasProblems,
            // Never "verified": this report was not produced by the backup's own check.
            verified: false,
            warning: nil,
            rolls: [BackupReport.Roll(name: roll.rollName, folderPath: rollFolder,
                                      mediaKind: roll.mediaKind,
                                      clips: BackupReport.oneVideoRowPerFrameFolder(clips))],
            appVersion: appVersion,
            recreated: recreated)
    }

    /// Re-reads every file that is in the list with an unchanged size. Slow.
    static func recheck(rollFolder: String, filesOnDisk: [CatalogFile], checksums: Checksums) -> [String: String?] {
        var out: [String: String?] = [:]
        for file in filesOnDisk {
            guard let listed = checksums.byRelPath[file.relPath], listed.size == file.size else { continue }
            let url = URL(fileURLWithPath: rollFolder).appendingPathComponent(file.relPath)
            out[file.relPath] = .some(Hashing.hash(for: url, algorithm: .xxh128))
        }
        return out
    }

    // MARK: - Where the PDF goes

    /// In the reports folder on this Mac, next to the copies of the other reports:
    /// `<base>/<film>/<day>/<drive>/<roll>_report_recreated.pdf`.
    static func outputURL(roll: CatalogRoll, copy: CatalogCopy, base: URL) -> URL {
        ReportArchive.folder(base: base, film: roll.projectName, day: roll.shootDay,
                             date: copy.date, drive: copy.destVolumeName)
            .appendingPathComponent(ReportArchive.safeName(roll.rollName, fallback: "roll") + "_report_recreated.pdf")
    }
}
