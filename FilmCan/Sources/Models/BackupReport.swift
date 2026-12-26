import CryptoKit
import UniformTypeIdentifiers
import Foundation

struct BackupReport: Equatable {
    struct Clip: Equatable {
        var relPath: String
        var absolutePath: String
        var size: Int64
        var checksum: String?
        var checksumAlgorithm: String?
        var isVideo: Bool
        var isAudio: Bool
        /// Why this file shows no checksum.
        var note: String? = nil
        /// What this backup can say about the file (report written by the backup itself).
        var status: Status? = nil
        /// Camera values from the Sony clip XML beside the clip on the drive. Nil without one.
        var camera: SonyClipXML.Metadata? = nil

        enum Status: Equatable {
            /// Copied by this run, checked against the source, in the checksum list.
            case verifiedThisRun
            /// Copied by this run without a check (Verification Off) or with no usable
            /// checksum-list entry.
            case copiedNotVerified
            /// Already on the drive from an earlier backup, in the checksum list.
            case fromEarlierBackup
            /// No checksum the report can stand behind (see `note`).
            case noProof

            var text: String { L(exportText) }

            /// Documented value of the CSV and JSON `status` field: the same in every language.
            var exportText: String {
                switch self {
                case .verifiedThisRun: return "Verified this run"
                case .copiedNotVerified: return "Copied, not verified"
                case .fromEarlierBackup: return "From an earlier backup, checksum list"
                case .noProof: return "No checksum"
                }
            }
        }

        var name: String { (relPath as NSString).lastPathComponent }
        var isImage: Bool {
            let ext = (relPath as NSString).pathExtension
            // ARRIRAW frames are video: see `oneVideoRowPerFrameFolder`.
            guard !["ari", "arx"].contains(ext.lowercased()) else { return false }
            return !ext.isEmpty && (UTType(filenameExtension: ext)?.conforms(to: .image) ?? false)
        }
        /// Video, audio or still image: gets a picture row in the PDF; anything else a compact line.
        var isMedia: Bool { isVideo || isAudio || isImage }
    }

    struct Roll: Equatable {
        var name: String
        var folderPath: String
        var mediaKind: SourceMediaKind
        var clips: [Clip]
        /// The roll's checksum list on the drive, with its SHA-256. Nil when there is none.
        var checksumList: ChecksumList? = nil
        /// What this run did for a card it did not copy in full: "already there",
        /// "not copied" or "3 of 6 files". Nil when the run copied it.
        var outcome: String? = nil
        /// `outcome` in the language of the app, for the PDF. The export keeps the English one.
        var outcomeText: String? = nil
        var totalBytes: Int64 { clips.reduce(0) { $0 + $1.size } }
    }

    /// A checksum list file and the SHA-256 of its bytes, so the list printed in the
    /// report can be told apart from a later edited one (AlphaReplica, GPL-3:
    /// `ReplicaReports/Certificate.swift`).
    struct ChecksumList: Equatable {
        var fileName: String
        var sha256: String

        /// Nil when the file cannot be read.
        static func at(_ url: URL) -> ChecksumList? {
            guard let data = try? Data(contentsOf: url) else { return nil }
            let hex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return ChecksumList(fileName: url.lastPathComponent, sha256: hex)
        }

        /// The checksum list behind a report. An ASC MHL generation that does not parse
        /// gives nil: the checksums then came from an earlier generation, so this file's
        /// hash would vouch for a list the report did not use.
        static func forReport(_ url: URL) -> ChecksumList? {
            if url.deletingLastPathComponent().lastPathComponent == "ascmhl",
               (try? ASCMHLReader.read(url: url)) == nil { return nil }
            return at(url)
        }

        /// The latest ASC MHL generation of a roll folder, when it parses.
        static func latestASCMHL(rollFolder: String) -> ChecksumList? {
            let dir = FanOutCopier.ascMHLDir(rollFolder: rollFolder)
            return ASCMHLChain.latestManifestFileName(ascmhlDir: dir).flatMap { forReport(dir.appendingPathComponent($0)) }
        }
    }

    var projectName: String
    var episode: String
    var day: String
    var unit: String
    var destinationPath: String
    var destinationVolumeName: String
    var startedAt: Date
    var endedAt: Date
    var success: Bool
    /// True only when EVERY file listed is proved: copied and checked this run, or
    /// already on the drive with a matching checksum-list entry. Never a blanket flag.
    var verified: Bool
    var warning: String?
    /// Drawn in red: a card history that disagrees with what FilmCan read.
    var alert: String? = nil
    var rolls: [Roll]
    var appVersion: String
    /// Set when the report was created after the backup, from what is on the drive.
    var recreated: Recreated? = nil
    /// Cards that did not read cleanly during the run ("Failing card", "Worn card").
    var sourceHealthNotices: [SourceHealthNotice] = []
    /// The run's verification mode. Nil for a report made after the fact.
    var verifyMode: VerifyMode? = nil
    /// Source roots of the rolls in this report.
    var sources: [String] = []
    /// Per source root, as the engine measured it. Empty when unknown.
    var sourceHealth: [String: SourceHealth] = [:]

    /// Items the card would not give, left out with the user's consent ("A001/LOCKED").
    var leftOut: [String] = []
    /// A run that did not finish: the planned files that are not on this drive.
    var missingFiles: [String] = []
    /// Planned files this drive holds (read back, when the run checks), and how many were
    /// planned. Nil when the run's plan is unknown.
    var filesDone: Int? = nil
    var filesPlanned: Int? = nil
    /// Why the run failed on this drive.
    var failureReason: String? = nil
    /// The user stopped the run: not a failure.
    var stopped = false
    /// Files the movie's filters left out of the run's cards.
    var filteredOut = 0

    /// What a report created after the fact must say about itself.
    struct Recreated: Equatable {
        struct Recheck: Equatable {
            var checked: Int
            var mismatched: Int
            /// Listed files that could not be read again, counted in `checked`.
            var unread = 0
        }
        var createdAt: Date
        var hasChecksumList: Bool
        /// In the checksum list, no longer on the drive.
        var missingFiles: [String]
        var sizeChanged: Int
        var notListed: Int
        /// Nil: the files were not re-read.
        var recheck: Recheck?
        /// Checksum lists on the drive that could not be read.
        var unreadableLists: Int = 0
        /// Written with Verification Off, and at best equal to what was written.
        var neverChecked: Int = 0
        /// The catalog knows them as part of the roll; this drive never received them.
        var lacking: [String] = []
        /// The backup this copy comes from did not finish or was not verified.
        var originalUnproven: Bool = false

        var hasProblems: Bool {
            !missingFiles.isEmpty || !lacking.isEmpty || sizeChanged > 0 || (recheck?.mismatched ?? 0) > 0
                || (recheck?.unread ?? 0) > 0 || unreadableLists > 0
        }

        /// Every file on the drive was re-read and matches the list, and nothing is unaccounted for.
        var isFullyRechecked: Bool {
            hasChecksumList && recheck != nil && !hasProblems && notListed == 0
                && neverChecked == 0 && !originalUnproven
        }

        /// The status line. Never says "verified": only a backup's own check does.
        var statusText: String {
            var notes: [String] = []
            if !missingFiles.isEmpty { notes.append(LF("%@ missing", String(describing: missingFiles.count))) }
            if sizeChanged > 0 { notes.append(LF("%@ changed size", String(describing: sizeChanged))) }
            if let recheck, recheck.mismatched > 0 { notes.append(LF("%@ do not match", String(describing: recheck.mismatched))) }
            var unread: [String] = []
            if let recheck, recheck.unread > 0 { unread.append(LF("%@ could not be read", String(describing: recheck.unread))) }
            notes += unread
            if notListed > 0 { notes.append(LF("%@ not in the list", String(describing: notListed))) }
            if unreadableLists > 0 { 
                let note = LFPlural(unreadableLists, "%lld checksum list could not be read", "%lld checksum lists could not be read")
                unread.append(note); notes.append(note)
            }
            // Said with or without a checksum list.
            var doubts: [String] = []
            if neverChecked > 0 { doubts.append(LF("%@ written with Verification Off", String(describing: neverChecked))) }
            if !lacking.isEmpty { doubts.append(LF("%@ never copied to this drive", String(describing: lacking.count))) }
            if originalUnproven { doubts.append(L("the original backup did not finish or was not verified")) }
            unread += doubts
            notes += doubts
            guard hasChecksumList else {
                return ([L("No ASC MHL checksum list on this drive: files listed without checksums, nothing re-read")]
                        + unread).joined(separator: sentenceSeparator)
            }
            let lead: String
            if let recheck {
                lead = LF("Re-checked: %@ of %@ listed files match the checksum list", String(describing: recheck.checked - recheck.mismatched - recheck.unread), String(describing: recheck.checked))
            } else {
                lead = L("Checksums from the backup's list. Files were not re-read")
            }
            return notes.isEmpty ? lead : lead + sentenceSeparator + notes.joined(separator: clauseSeparator)
        }
    }

    static let noteWrittenUnchecked = L("Written with Verification Off: never checked")
    /// Fast: the card failed its second read; the destination re-read matched.
    static let noteCardNotReread = L("The card could not be read a second time; the copy matches the checksum read during the copy")

    static let noteNameTaken = L("Not this card's clip: an earlier file with the same name")

    static let videoExtensions: Set<String> = ["mov", "mp4", "m4v", "mxf", "avi", "mts", "m2ts", "braw", "r3d", "crm", "ari", "arx", "insv", "lrv"]
    static let audioExtensions: Set<String> = ["wav", "bwf", "aif", "aiff", "mp3", "m4a"]

    /// Builds the report for ONE destination result. Lists every card the run planned for it,
    /// and every file in each roll folder (what is on the drive, not only this run's copies),
    /// skipping hidden components and the `ascmhl/` directory, sorted by relative path. Each
    /// file gets its own status; a checksum is shown only when the checksum list proves it
    /// (xxh128, same size). `mediaKinds`: the kinds the run used, when they are known.
    static func build(result: TransferResult, config: BackupConfiguration, plan: RunPlan? = nil,
                      mediaKinds: [String: SourceMediaKind]? = nil, appVersion: String) -> BackupReport {
        let dest = result.destinationResults.first
        let rollFolders = (dest?.plannedRollFolders ?? [:])
            .merging(dest?.rollFolders ?? [:]) { _, written in written }
        let destPath = dest?.destinationPath ?? result.destination
        let checked = (dest?.verifyMode ?? .off) != .off
        let byRoot = dest?.transferredByRoot ?? [:]
        let notReread = Set(dest?.sourceNotRereadFiles ?? [])
        let proved = dest?.verifiedSourcePaths ?? []
        let plannedByRoot = Dictionary(grouping: plan?.files ?? [], by: \.rootPath)
        let fm = FileManager.default

        var missing: [String] = []
        var filesDone = 0
        let rolls: [Roll] = rollFolders
            .sorted { ($0.value, $0.key) < ($1.value, $1.key) }
            .map { rootPath, folder in
                let planned = plannedByRoot[rootPath] ?? []
                let isLoose = planned.first?.isDirectoryRoot == false
                let flatFiles = isLoose ? planned.map(\.relPath) : dest?.flatRollFiles[rootPath]
                // A shared folder and a loose file's folder do not carry the card's name.
                let name = ((flatFiles == nil ? folder : rootPath) as NSString).lastPathComponent
                let copied = Set(byRoot.isEmpty ? dest?.transferredFileNames ?? [] : byRoot[rootPath] ?? [])

                // A file of this name that is another clip is not this card's.
                let conflicted = Set(dest?.conflictFiles[rootPath] ?? [])
                // The older file may differ by its case only.
                let takenNames = Set(conflicted.map { $0.lowercased() })
                let nameTaken = L("(another file with this name is already there)")

                func isThere(_ file: PlannedSourceFile) -> Bool {
                    !conflicted.contains(file.relPath) && fm.fileExists(atPath: (folder as NSString).appendingPathComponent(file.relPath))
                }
                let done = planned.filter { checked ? proved.contains($0.sourcePath) : isThere($0) }.count
                filesDone += done
                if !result.success {
                    missing += planned.filter { !isThere($0) }.map {
                        "\(name)/\($0.relPath)" + (conflicted.contains($0.relPath) ? " " + nameTaken : "")
                    }
                }
                var outcome: String?, outcomeText: String?
                if !planned.isEmpty, !result.success, done < planned.count {
                    outcome = done == 0 ? "not copied" : "\(done) of \(planned.count) file\(planned.count == 1 ? "" : "s")"
                    outcomeText = done == 0 ? L("not copied")
                        : LF("%@ of %@", String(describing: done), UIStrings.files(planned.count))
                } else if !planned.isEmpty, copied.isEmpty {
                    outcome = planned.contains(where: isThere) ? "already there" : "not copied"
                    outcomeText = outcome.map(L)
                }

                // The simple list is not read here (no size, shared by rolls of one name):
                // what the engine compared by hash in this run is the proof.
                var readBack: [String: Int64] = [:]
                var allReadBack = false
                if config.hashListStyle == .simpleHidden, checked {
                    for file in planned where proved.contains(file.sourcePath) { readBack[file.relPath] = file.size }
                    allReadBack = !planned.isEmpty && readBack.count == planned.count
                }
                let rows = clips(inRollFolder: folder, only: flatFiles, copiedThisRun: copied,
                                 checked: checked, notReread: notReread,
                                 readBack: readBack, copiesReadBack: allReadBack)
                    .map { clip -> Clip in
                        guard takenNames.contains(clip.relPath.lowercased()) else { return clip }
                        var clip = clip
                        clip.note = noteNameTaken
                        clip.status = .noProof
                        clip.checksum = nil
                        clip.checksumAlgorithm = nil
                        return clip
                    }
                return Roll(name: name, folderPath: folder,
                            mediaKind: (mediaKinds ?? config.sourceMediaKinds)[rootPath] ?? .camera,
                            clips: rows,
                            checksumList: ReportArchive.hashList(
                                rollName: name, rollFolder: folder, destinationPath: destPath,
                                style: config.hashListStyle).flatMap(ChecksumList.forReport),
                            outcome: outcome, outcomeText: outcomeText)
            }
        let allClips = rolls.flatMap(\.clips)
        let everyFileProved = !allClips.isEmpty && allClips.allSatisfy {
            $0.status == .verifiedThisRun || $0.status == .fromEarlierBackup
        }
        let leftOut = leftOutNames(plan, roots: Array(rollFolders.keys))

        let filteredOut = plan?.leftOutByFilters.values.reduce(0, +) ?? 0

        let volumeName = (try? URL(fileURLWithPath: destPath)
            .resourceValues(forKeys: [.volumeNameKey]).volumeName)
            ?? (destPath as NSString).lastPathComponent

        return BackupReport(
            projectName: config.name,
            episode: config.episode, day: config.day, unit: config.unit,
            destinationPath: destPath,
            destinationVolumeName: volumeName,
            startedAt: result.startTime,
            endedAt: result.endTime ?? result.startTime,
            success: result.success,
            verified: result.success && everyFileProved && leftOut.isEmpty && filteredOut == 0
                && !rolls.contains { $0.outcome == "not copied" },
            warning: result.warningMessage,
            alert: result.alertMessage,
            rolls: rolls,
            appVersion: appVersion,
            sourceHealthNotices: SourceHealthNotice.notices(for: result.sourceHealth),
            verifyMode: dest?.verifyMode,
            sources: rollFolders.keys.sorted(),
            sourceHealth: result.sourceHealth,
            leftOut: leftOut,
            missingFiles: missing,
            filesDone: plan == nil ? nil : filesDone,
            filesPlanned: plan?.files.count,
            failureReason: result.success ? nil : result.errorMessage,
            stopped: !result.success && dest?.failureReason == .userCancel,
            filteredOut: filteredOut)
    }

    /// Left-out items named from their card ("A001/LOCKED").
    static func leftOutNames(_ plan: RunPlan?, roots: [String]) -> [String] {
        (plan?.ignoredUnreadable ?? []).map { path in
            let root = roots.first { path == $0 || path.hasPrefix($0 + "/") }
            guard let root else { return path }
            return String(path.dropFirst((root as NSString).deletingLastPathComponent.count)
                .drop { $0 == "/" })
        }
    }

    /// The Sony clip XML beside a video clip, read from the drive (never the card).
    static func cameraMetadata(for clip: Clip) -> SonyClipXML.Metadata? {
        clip.isVideo ? SonyClipXML.info(for: URL(fileURLWithPath: clip.absolutePath)) : nil
    }

    /// What the report says about the files of this run, in one line.
    var statusLine: String {
        let clips = rolls.flatMap(\.clips)
        let count = { (s: Clip.Status) in clips.filter { $0.status == s }.count }
        let verifiedNow = count(.verifiedThisRun), earlier = count(.fromEarlierBackup)
        let notVerified = count(.copiedNotVerified), noProof = count(.noProof)
        var parts: [String] = []
        if verifiedNow > 0 { parts.append(LF("%@ verified this run", String(describing: verifiedNow))) }
        if earlier > 0 { parts.append(LF("%@ from an earlier backup", String(describing: earlier))) }
        if notVerified > 0 { parts.append(LF("%@ copied, not verified", String(describing: notVerified))) }
        if noProof > 0 { parts.append(LF("%@ without checksum", String(describing: noProof))) }
        let detail = parts.joined(separator: " · ")
        var lead: String
        if stopped {
            lead = L("Stopped")
        } else if !success {
            lead = L("Failed") + (failureReason.map { labelSeparator + $0 } ?? "")
        } else if !leftOut.isEmpty {
            lead = LF("Not everything was copied: %@ left out", LeftOutItem.count(leftOut))
        } else if filteredOut > 0 {
            lead = LF("Not everything was copied: %@ left out by the filters", UIStrings.files(filteredOut))
        } else {
            lead = verified ? L("Verified ✓") : L("Not everything is verified")
        }
        if !success, let filesDone, let filesPlanned {
            lead += sentenceSeparator + LF(verifyMode == .off ? "%@ of %@ copied" : "%@ of %@ copied and checked",
                                           String(describing: filesDone), UIStrings.files(filesPlanned))
        }
        return detail.isEmpty ? lead : "\(lead) — \(detail)"
    }

    /// `only`: the card's own paths when its roll folder is shared (flat roll); the
    /// folder is then not walked.
    /// `readBack`: files the engine compared by hash in this run, with their size, for a
    /// roll whose list is not read here; `copiesReadBack` when that is every planned file
    /// (a copy may have been renamed).
    private static func clips(inRollFolder folder: String, only: [String]? = nil,
                              copiedThisRun: Set<String>, checked: Bool,
                              notReread: Set<String> = [],
                              readBack: [String: Int64] = [:], copiesReadBack: Bool = false) -> [Clip] {
        let root = URL(fileURLWithPath: folder)
        let fm = FileManager.default
        let rootPrefix = root.standardizedFileURL.path + "/"

        // Every readable generation, xxh128 with a size only (a damaged newest one
        // falls back to the previous): same proof rule as a report made after the fact.
        let listed = ReportRecreation.checksums(rollFolder: folder).byRelPath
        // Entries written by a Verification-Off run were never checked.
        let unverified = UnverifiedLedger.load(rollFolder: folder)

        let en: FileManager.DirectoryEnumerator?
        let urls: AnySequence<URL>
        if let only {
            en = nil
            urls = AnySequence(only.sorted().map { root.appendingPathComponent($0) })
        } else {
            guard let walker = fm.enumerator(at: root,
                                             includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                             options: [.skipsHiddenFiles]) else { return [] }
            en = walker
            urls = AnySequence(walker.lazy.compactMap { $0 as? URL })
        }
        var out: [Clip] = []
        for url in urls {
            let std = url.standardizedFileURL.path
            guard std.hasPrefix(rootPrefix) else { continue }
            let rel = String(std.dropFirst(rootPrefix.count))
            if rel == "ascmhl" || rel.hasPrefix("ascmhl/") {
                if rel == "ascmhl" { en?.skipDescendants() }
                continue
            }
            // A copy that failed verification, set aside: not a clip of this roll.
            if FanOutCopier.isSetAside(rel) { continue }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            let ext = url.pathExtension.lowercased()
            let size = Int64(values?.fileSize ?? 0)
            var clip = Clip(relPath: rel, absolutePath: std, size: size,
                            checksum: nil, checksumAlgorithm: nil,
                            isVideo: videoExtensions.contains(ext),
                            isAudio: audioExtensions.contains(ext))
            clip.camera = cameraMetadata(for: clip)
            var isReadBack = false
            if unverified.contains(rel) {
                clip.note = noteWrittenUnchecked
            } else if let entry = listed[rel] {
                if entry.size == size {
                    clip.checksum = entry.hash
                    clip.checksumAlgorithm = "xxh128"
                } else {
                    clip.note = ReportRecreation.noteSizeChanged
                }
            } else if readBack[rel].map({ $0 == size }) ?? (copiesReadBack && copiedThisRun.contains(rel)) {
                isReadBack = true
            } else {
                clip.note = readBack[rel] == nil ? ReportRecreation.noteNotListed : ReportRecreation.noteSizeChanged
            }
            let proved = clip.checksum != nil || isReadBack
            if copiedThisRun.contains(rel) {
                clip.status = proved && checked ? .verifiedThisRun : .copiedNotVerified
                if clip.status == .verifiedThisRun, notReread.contains(rel) { clip.note = noteCardNotReread }
            } else {
                clip.status = proved ? .fromEarlierBackup : .noProof
            }
            out.append(clip)
        }
        return oneVideoRowPerFrameFolder(out.sorted { $0.relPath < $1.relPath })
    }

    /// An `.ari`/`.arx` file is one frame and a take is a folder of thousands: only the
    /// first frame of each folder gets a picture row, the others a compact line.
    static func oneVideoRowPerFrameFolder(_ clips: [Clip]) -> [Clip] {
        let isFrame = { (c: Clip) in ["ari", "arx"].contains((c.relPath as NSString).pathExtension.lowercased()) }
        var first: [String: String] = [:]
        for c in clips where isFrame(c) {
            let dir = (c.relPath as NSString).deletingLastPathComponent
            if first[dir].map({ c.relPath < $0 }) ?? true { first[dir] = c.relPath }
        }
        return clips.map { c in
            guard isFrame(c), first[(c.relPath as NSString).deletingLastPathComponent] != c.relPath else { return c }
            var later = c
            later.isVideo = false
            return later
        }
    }

    /// One line of the PDF: a file, or a folder of pictures behind its first one.
    struct Row: Equatable {
        var clip: Clip
        var others: [Clip] = []
        var last: Clip { others.last ?? clip }
    }

    /// Up to this many pictures of a folder keep a row each.
    static let picturesPerFolder = 12

    /// Thousands of stills or frames (`.ari`, DNG) in a folder make one row, not thousands.
    /// Only files that say the same thing are put together: one with another status or
    /// note keeps its own row.
    static func rows(_ clips: [Clip]) -> [Row] {
        struct Key: Hashable { var dir: String; var ext: String; var status: String; var note: String? }
        func key(_ c: Clip) -> Key? {
            let path = c.relPath as NSString, ext = path.pathExtension.lowercased()
            guard c.isImage || ["ari", "arx"].contains(ext) else { return nil }
            return Key(dir: path.deletingLastPathComponent, ext: ext, status: c.status?.text ?? "", note: c.note)
        }
        let keys = clips.map(key)
        var counts: [Key: Int] = [:]
        for case let k? in keys { counts[k, default: 0] += 1 }
        var rowOf: [Key: Int] = [:]
        var rows: [Row] = []
        for (clip, k) in zip(clips, keys) {
            guard let k, counts[k]! > picturesPerFolder else { rows.append(Row(clip: clip)); continue }
            if let i = rowOf[k] {
                rows[i].others.append(clip)
            } else {
                rowOf[k] = rows.count
                rows.append(Row(clip: clip))
            }
        }
        return rows
    }
}
