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

            var text: String {
                switch self {
                case .verifiedThisRun: return L("Verified this run")
                case .copiedNotVerified: return L("Copied, not verified")
                case .fromEarlierBackup: return L("From an earlier backup, checksum list")
                case .noProof: return L("No checksum")
                }
            }
        }

        var name: String { (relPath as NSString).lastPathComponent }
        var isImage: Bool {
            let ext = (relPath as NSString).pathExtension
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
        var totalBytes: Int64 { clips.reduce(0) { $0 + $1.size } }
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
    var rolls: [Roll]
    var appVersion: String
    /// Set when the report was created after the backup, from what is on the drive.
    var recreated: Recreated? = nil

    /// What a report created after the fact must say about itself.
    struct Recreated: Equatable {
        struct Recheck: Equatable {
            var checked: Int
            var mismatched: Int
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

        var hasProblems: Bool {
            !missingFiles.isEmpty || sizeChanged > 0 || (recheck?.mismatched ?? 0) > 0 || unreadableLists > 0
        }

        /// Every file on the drive was re-read and matches the list, and nothing is unaccounted for.
        var isFullyRechecked: Bool {
            hasChecksumList && recheck != nil && !hasProblems && notListed == 0
        }

        /// The status line. Never says "verified": only a backup's own check does.
        var statusText: String {
            var notes: [String] = []
            if !missingFiles.isEmpty { notes.append(LF("%@ missing", String(describing: missingFiles.count))) }
            if sizeChanged > 0 { notes.append(LF("%@ changed size", String(describing: sizeChanged))) }
            if let recheck, recheck.mismatched > 0 { notes.append(LF("%@ do not match", String(describing: recheck.mismatched))) }
            if notListed > 0 { notes.append(LF("%@ not in the list", String(describing: notListed))) }
            if unreadableLists > 0 { notes.append(LFPlural(unreadableLists, "%lld checksum list could not be read", "%lld checksum lists could not be read")) }
            guard hasChecksumList else {
                return ([L("No ASC MHL checksum list on this drive: files listed without checksums, nothing re-read")]
                        + notes.filter { $0.contains(L("could not be read")) }).joined(separator: sentenceSeparator)
            }
            let lead: String
            if let recheck {
                lead = LF("Re-checked: %@ of %@ listed files match the checksum list", String(describing: recheck.checked - recheck.mismatched), String(describing: recheck.checked))
            } else {
                lead = L("Checksums from the backup's list. Files were not re-read")
            }
            return notes.isEmpty ? lead : lead + sentenceSeparator + notes.joined(separator: clauseSeparator)
        }
    }

    static let noteWrittenUnchecked = L("Written with Verification Off: never checked")

    static let videoExtensions: Set<String> = ["mov", "mp4", "m4v", "mxf", "avi", "mts", "m2ts", "braw", "r3d", "crm", "ari", "insv", "lrv"]
    static let audioExtensions: Set<String> = ["wav", "bwf", "aif", "aiff", "mp3", "m4a"]

    /// Builds the report for ONE destination result. Lists every file in each roll folder
    /// (what is on the drive, not only this run's copies), skipping hidden components and
    /// the `ascmhl/` directory, sorted by relative path. Each file gets its own status;
    /// a checksum is shown only when the checksum list proves it (xxh128, same size).
    static func build(result: TransferResult, config: BackupConfiguration,
                      appVersion: String) -> BackupReport {
        let dest = result.destinationResults.first
        let rollFolders = dest?.rollFolders ?? [:]
        let destPath = dest?.destinationPath ?? result.destination
        let checked = (dest?.verifyMode ?? .off) != .off
        let copiedThisRun = Set(dest?.transferredFileNames ?? [])

        let rolls: [Roll] = rollFolders
            .sorted { $0.value < $1.value }
            .map { rootPath, folder in
                Roll(name: (rootPath as NSString).lastPathComponent,
                     folderPath: folder,
                     mediaKind: config.sourceMediaKinds[rootPath] ?? .camera,
                     clips: clips(inRollFolder: folder, only: dest?.flatRollFiles[rootPath],
                                  copiedThisRun: copiedThisRun, checked: checked))
            }
        let allClips = rolls.flatMap(\.clips)
        let everyFileProved = !allClips.isEmpty && allClips.allSatisfy {
            $0.status == .verifiedThisRun || $0.status == .fromEarlierBackup
        }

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
            verified: result.success && everyFileProved,
            warning: result.warningMessage,
            rolls: rolls,
            appVersion: appVersion)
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
        let lead = !success ? L("Failed") : verified ? L("Verified ✓") : L("Not everything is verified")
        return detail.isEmpty ? lead : "\(lead) — \(detail)"
    }

    /// `only`: the card's own paths when its roll folder is shared (flat roll); the
    /// folder is then not walked.
    private static func clips(inRollFolder folder: String, only: [String]? = nil,
                              copiedThisRun: Set<String>, checked: Bool) -> [Clip] {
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
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            let ext = url.pathExtension.lowercased()
            let size = Int64(values?.fileSize ?? 0)
            var clip = Clip(relPath: rel, absolutePath: std, size: size,
                            checksum: nil, checksumAlgorithm: nil,
                            isVideo: videoExtensions.contains(ext),
                            isAudio: audioExtensions.contains(ext))
            if unverified.contains(rel) {
                clip.note = noteWrittenUnchecked
            } else if let entry = listed[rel] {
                if entry.size == size {
                    clip.checksum = entry.hash
                    clip.checksumAlgorithm = "xxh128"
                } else {
                    clip.note = ReportRecreation.noteSizeChanged
                }
            } else {
                clip.note = ReportRecreation.noteNotListed
            }
            let proved = clip.checksum != nil
            if copiedThisRun.contains(rel) {
                clip.status = proved && checked ? .verifiedThisRun : .copiedNotVerified
            } else {
                clip.status = proved ? .fromEarlierBackup : .noProof
            }
            out.append(clip)
        }
        return out.sorted { $0.relPath < $1.relPath }
    }
}
