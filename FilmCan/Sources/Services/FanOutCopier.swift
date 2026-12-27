import Foundation

// MARK: - Channel payload

struct Chunk: Sendable {
    let data: Data
}

// MARK: - Per-writer result (one per source × destination)

struct DestWriterResult: Sendable {
    let destPath: String
    let displayName: String
    let success: Bool
    let bytesTransferred: Int64
    let filesTransferred: Int
    let durationSec: TimeInterval
    let mhlPath: String?
    let failureReason: DestFailureReason?
    let verifyMode: VerifyMode
    let destHashFromStream: String?
    /// The exact path the file was written to (accounts for organization presets).
    let writtenFilePath: String
    /// The manifest-relative name of the file copied this run (nil unless success).
    /// Used to build a truthful "transferred items" list independent of the
    /// (cumulative) hash list.
    var transferredRelPath: String? = nil
    /// Source root and the roll folder it was written into. Directory roots only
    /// (a flat-file root has no roll folder of its own).
    var rootPath: String? = nil
    var rollFolder: String? = nil
    /// The file was already at the destination (Skip policy, identical content)
    /// and kept as-is: this run did not write it, so it must never delete it.
    var adoptedExisting: Bool = false

    /// When the file was renamed into place (flushed, closed), as
    /// `ProcessInfo.systemUptime` (monotonic: a wall-clock change cannot shorten the
    /// settle). Nil when this run did not write it. The Paranoid settle counts from here.
    var finalizedAt: TimeInterval? = nil

    /// The earlier copy this write replaced, set aside until the new one is proven.
    var replacedCopyPath: String? = nil

    /// The failure is about this file only (locked, folder without write access…): the
    /// destination still takes the other files.
    var destinationStillUsable: Bool = false

    /// The planned file a `.conflict` refused: another one holds its name.
    var conflictedFile: (root: String, relPath: String)? = nil

    /// True only for a file this run actually wrote to disk.
    var wroteFileThisRun: Bool { success && filesTransferred > 0 && !adoptedExisting }
}

// MARK: - Accumulator across sources for one destination

struct DestResultBuilder {
    let destPath: String
    let displayName: String
    let verifyMode: VerifyMode
    var totalBytes: Int64 = 0
    /// Bytes this destination needed this run (after resume), for "X of Y" in logs.
    var bytesPlanned: Int64 = 0
    var totalFiles: Int = 0
    var success: Bool = true
    var failures: [DestFailureReason] = []
    var mhlPaths: [String] = []
    /// One manifest per roll this destination holds in this run (set once the hash
    /// lists are finalized). Every roll, including one whose files were all skipped.
    var rollManifestPaths: [String] = []
    var totalDuration: TimeInterval = 0
    var verificationFailed: Bool = false
    /// Set when seal() failed after a clean copy+verify — surfaces as a non-fatal
    /// warning, never flips `success`.
    var manifestUnsealedReason: String? = nil
    /// Names of files actually copied this run (for a truthful transferred-items list).
    var transferredNames: [String] = []
    var transferredByRoot: [String: [String]] = [:]
    /// See `DestResult.adoptedFileNames`.
    var adoptedNames: [String] = []
    var rollFolders: [String: String] = [:]
    var plannedRollFolders: [String: String] = [:]
    var plannedLooseFolders: [String: String] = [:]
    var flatRollFiles: [String: [String]] = [:]
    /// See `DestResult.plannedRollFiles`.
    var plannedRollFiles: [String: [String]] = [:]
    /// Source files whose bytes at this destination were compared by hash this run.
    var verifiedSourcePaths: Set<String> = []
    /// A source root's own ASC MHL history that was not continued here, and why.
    var historyNotes: [String] = []
    /// See `DestResult.historyErrors`.
    var historyErrors: [String] = []
    var historyErrorRoots: Set<String> = []
    /// See `DestResult.sourceNotRereadFiles`.
    var sourceNotRereadFiles: [String] = []
    /// See `DestResult.keptUnverifiedFiles`.
    var keptUnverifiedFiles: [String] = []
    var provedLaterFiles: [String] = []
    /// See `DestResult.conflictFiles`.
    var conflictFiles: [String: [String]] = [:]
    /// See `DestResult.mismatchedFiles`.
    var mismatchedFiles: [String] = []
    /// Files that failed, whatever the cause: each counts once.
    var failedFiles = 0

    mutating func replaceManifestPath(_ old: String, with new: String) {
        mhlPaths = mhlPaths.map { $0 == old ? new : $0 }
    }

    mutating func addHistoryNote(_ note: String) {
        if !historyNotes.contains(note) { historyNotes.append(note) }
    }

    mutating func addHistoryError(_ note: String, root: String) {
        historyErrorRoots.insert(root)
        if !historyErrors.contains(note) { historyErrors.append(note) }
    }

    /// The lists name files as they are on this drive: a clip kept under a counter name
    /// ("C1_001.MOV") replaces its planned name.
    mutating func recordHeldName(_ held: String, insteadOf planned: String, root: String) {
        guard held != planned else { return }
        if let i = plannedRollFiles[root]?.firstIndex(of: planned) { plannedRollFiles[root]?[i] = held }
        if let i = flatRollFiles[root]?.firstIndex(of: planned) { flatRollFiles[root]?[i] = held }
    }

    /// `rejected`: the copy did not pass the check, and is no longer there under its name.
    mutating func incorporate(_ result: DestWriterResult, rejected: Bool = false) {
        if result.success, let root = result.rootPath, let folder = result.rollFolder {
            rollFolders[root] = folder
        }
        totalDuration += result.durationSec
        if !rejected {
            totalBytes += result.bytesTransferred
            totalFiles += result.filesTransferred
        }
        if !result.success {
            success = false
            if result.failureReason != nil, result.failureReason != .userCancel { failedFiles += 1 }
            if result.failureReason == .conflict, let file = result.conflictedFile {
                conflictFiles[file.root, default: []].append(file.relPath)
            }
            if let reason = result.failureReason {
                // What stopped the destination is the cause to read, before any file
                // that only failed itself.
                if case .ioError = reason, !result.destinationStillUsable {
                    failures.insert(reason, at: 0)
                } else {
                    failures.append(reason)
                }
            }
        }
        if let mhl = result.mhlPath, !mhl.isEmpty, !mhlPaths.contains(mhl) {
            mhlPaths.append(mhl)
        }
        if result.success, !rejected, let name = result.transferredRelPath {
            transferredNames.append(name)
            if result.adoptedExisting { adoptedNames.append(name) }
            if let root = result.rootPath { transferredByRoot[root, default: []].append(name) }
        }
    }

    /// The cause the user reads. A lost drive or an I/O error is the cause; the
    /// verify re-read that failed after it is only a symptom.
    static func failureCause(failures: [DestFailureReason], verificationFailed: Bool,
                             destPath: String,
                             exists: (String) -> Bool = { DriveUtilities.volumeIsMounted($0) })
        -> DestFailureReason? {
        if let drive = DriveUtilities.disconnectedDriveName(for: destPath, exists: exists) {
            return .driveDisconnected(drive)
        }
        if let concrete = failures.first(where: { $0 != .verify }) { return concrete }
        return verificationFailed ? .verify : failures.first
    }

    mutating func markVerificationFailed(_ name: String? = nil, reason: DestFailureReason? = nil) {
        success = false
        verificationFailed = true
        failedFiles += 1
        if let name { mismatchedFiles.append(name) }
        if let reason { failures.append(reason) }
    }

    /// The copies are good, but no list names them: the run cannot vouch for this drive.
    mutating func markListNotWritten(_ why: String) {
        success = false
        failedFiles += 1
        if !failures.contains(where: { if case .listNotWritten = $0 { return true }; return false }) {
            failures.append(.listNotWritten(why))
        }
    }

    /// The card could not be read again: the copy stays, unverified. Not a mismatch.
    mutating func markKeptUnverified(_ name: String) {
        success = false
        failedFiles += 1
        keptUnverifiedFiles.append(name)
        if !failures.contains(.sourceUnavailable) { failures.append(.sourceUnavailable) }
    }

    /// The drive stopped answering: it is not looked at again, not even to name the cause.
    mutating func markSilent() {
        success = false
        failures.removeAll { $0 == .timeout }
        failures.insert(.timeout, at: 0)
    }

    mutating func markCancelled() {
        success = false
        if !failures.contains(.userCancel) { failures.append(.userCancel) }
    }

    /// Manifest seal failed after a clean copy+verify. Records the reason WITHOUT
    /// touching `success` — the footage is intact, only the deliverable is missing.
    mutating func markManifestUnsealed(_ reason: String) {
        if manifestUnsealedReason == nil { manifestUnsealedReason = reason }
    }

    func build(skipped: Int = 0) -> DestResult {
        let ok = success && !verificationFailed
        return DestResult(
            destinationPath: destPath,
            displayName: displayName,
            success: ok,
            filesTransferred: totalFiles,
            filesSkipped: skipped,
            filesFailedAfterCopy: failures.contains(.timeout) ? max(1, failedFiles) : failedFiles,
            bytesTransferred: totalBytes,
            failureReason: ok ? nil : failures.first == .timeout ? .timeout : Self.failureCause(failures: failures,
                                                       verificationFailed: verificationFailed,
                                                       destPath: destPath),
            mhlPath: mhlPaths.first,
            mhlPaths: rollManifestPaths.isEmpty ? mhlPaths : rollManifestPaths,
            // "Copied and verified, only the manifest is missing" is only true of a
            // destination that succeeded.
            manifestUnsealedReason: ok ? manifestUnsealedReason : nil,
            durationSec: totalDuration,
            verifyMode: verifyMode,
            transferredFileNames: transferredNames,
            adoptedFileNames: adoptedNames,
            rollFolders: rollFolders,
            plannedRollFolders: plannedRollFolders,
            plannedLooseFolders: plannedLooseFolders,
            transferredByRoot: transferredByRoot,
            flatRollFiles: flatRollFiles,
            plannedRollFiles: plannedRollFiles,
            verifiedSourcePaths: verifiedSourcePaths,
            bytesPlanned: bytesPlanned,
            historyNotes: historyNotes,
            historyErrors: historyErrors,
            historyErrorRoots: historyErrorRoots,
            sourceNotRereadFiles: sourceNotRereadFiles.sorted(),
            keptUnverifiedFiles: keptUnverifiedFiles.sorted(),
            provedLaterFiles: provedLaterFiles,
            mismatchedFiles: mismatchedFiles.sorted(),
            conflictFiles: conflictFiles
        )
    }
}

// MARK: - Per-source outcome (returned from concurrent worker)

struct PerSourceOutcome: Sendable {
    let sourcePath: String
    let writerResults: [DestWriterResult]
    let verifyFailedDestPaths: Set<String>
    let sourceCorrupted: Bool
    /// Why the clip failed on every drive, when the card or the clip is to blame.
    var clipFailure: String? = nil
    /// Destinations whose verification never happened because the user stopped the
    /// run. A cancellation, never a verification failure.
    var cancelledDestPaths: Set<String> = []
    /// Fast: the card failed the second read (read error or gone) with no sign of
    /// different data; the destinations whose re-read matched keep the file, with a note.
    var sourceNotReread = false
    /// Paranoid: of `verifyFailedDestPaths`, those where the only trouble is that the card
    /// could not be read again. The copy stays, unverified.
    var keptUnverifiedDestPaths: Set<String> = []
    /// Drives that stopped answering before this file was checked and listed there.
    var silentDestPaths: Set<String> = []
    /// Of `verifyFailedDestPaths`, those whose copy is good but could not be listed, and why.
    var listFailedDestPaths: [String: String] = [:]
}

/// Result of the copy phase for one source file, handed to the verify lane so
/// verification of file N can run while file N+1 is still being copied.
struct CopyResult: Sendable {
    let sourcePath: String
    let sourceURL: URL
    let sourceName: String
    let chunkSz: Int
    let writerResults: [DestWriterResult]
    let verifiedSourceHash: String
    let cumulativeBytesBeforeSource: Int64
    let sourceSize: Int64
    let sourceLogicalSize: Int64
    let sourceIndex: Int
    let totalSources: Int
    let totalBytesAllSources: Int64
    /// Per-destination totals/skip counts, since each destination copies its own
    /// resume subset. The verify lane reads these for correct per-dest progress.
    let bytesTotalByDest: [String: Int64]
    let filesTotalByDest: [String: Int]
    let skippedByDest: [String: Int]
    /// When the run really started (speed and ETA), whatever its `runDate`.
    let clockStart: Date
    /// The source root name (for MHL writer lookup in the verify lane).
    let rootName: String
    /// The source root path (the `SourceHealth` key for the Paranoid re-read).
    var rootPath: String = ""
    /// Source mtime at copy time; carried to the verify lane for MHL entries.
    let srcMtime: Int64?
    /// Set when reading the source failed mid-file. No destination finalized the
    /// file (each writer result is a failure); the verify lane skips it and the
    /// failure is per file, never a run-level throw.
    var sourceReadError: String? = nil
    /// Fast mode: pieces hashed during the copy, read again by the verify lane.
    var spotWindows: [SpotWindow] = []
    /// Size and mtime when the copy opened the source (tells "changed during copy").
    var stampAtOpen: SourceFileStamp? = nil
}

/// Set by the source reader BEFORE it finishes the writer channels, read by each
/// writer after its channel ends: a writer must never finalize a file whose
/// source read failed (the channel ending looks like a normal end of file).
final class SourceReadFailure: @unchecked Sendable {
    private let lock = NSLock()
    private var message: String?
    func set(_ m: String) { lock.lock(); if message == nil { message = m }; lock.unlock() }
    var value: String? { lock.lock(); defer { lock.unlock() }; return message }
}

// MARK: - FanOutCopier

actor FanOutCopier {

    struct Configuration: Sendable {
        var sources: [String]
        var destinations: [DestWriter.Config]
        var verifyMode: VerifyMode
        var mhlBasePath: String?
        var dryRun: Bool
        var progressHandler: (@Sendable (DestProgress) -> Void)?
        var organizationPreset: OrganizationPreset?
        var copyFolderContents: Bool = false
        /// Per-shoot metadata for the Netflix folder tokens.
        var shootMetadata: ShootMetadata = .empty
        /// Camera/Sound tag per source ROOT path; absent ⇒ camera. Routes a source
        /// under Camera_Media/ or Sound_Media/ (Netflix preset).
        var sourceMediaKinds: [String: SourceMediaKind] = [:]
        /// Assigned roll name per directory source ROOT path (automatic roll numbering).
        /// Replaces the folder basename as the roll folder name. Empty ⇒ unchanged behaviour.
        var rollNames: [String: String] = [:]
        /// Which hash-list format to write. The Netflix Ingest preset always forces
        /// ASC MHL regardless of this value.
        var hashListStyle: HashListStyle = .ascMHL
        /// Ignore prior hash lists and re-copy every file (disables resume skip).
        var forceRecopy: Bool = false
        /// The date every folder and rename token takes, so that the passes of one run
        /// (one per drive, a repair) share their folder names. Nil ⇒ when `run()` starts.
        var runDate: Date? = nil
        /// Polled cooperatively to abort the run when the user hits Stop.
        var shouldCancel: (@Sendable () -> Bool)?
        /// When true, resume re-hashes the current source and each copy already there, and
        /// compares them to the recorded manifest hash before skipping — cryptographic
        /// certainty at the cost of a full re-read. When false (default), resume trusts a size and date match.
        var reVerifyExistingOnResume: Bool = false
        var duplicatePolicy: OrganizationPreset.DuplicatePolicy = .overwrite
        var duplicateCounterTemplate: String = "_001"
        /// Asked once with every pre-flight conflict. Returns one decision per conflict,
        /// keyed by `Conflict.resolvedPath`; a conflict left out is skipped.
        var duplicateResolver: (@Sendable ([ConflictScanner.Conflict]) async -> [String: ConflictDecision])?
        /// Called when enumeration finds unreadable items. Receives the list of unreadable paths.
        /// Return true to continue (skipping those items), false to abort.
        /// When nil and unreadable items exist, run throws `Error.sourceReadFailed`.
        var unreadableHandler: (@Sendable ([String]) async -> Bool)? = nil
        /// Called when a same-named roll already exists at a destination from a prior
        /// run. Receives the detected situation + recommendation; return true to RESUME
        /// into the existing roll (same card), false to save this source as a fresh
        /// "-N" roll (different card). When nil, the recommendation is applied silently.
        var rollIdentityHandler: (@Sendable (RollIdentityQuery) async -> Bool)? = nil
        /// Stop Now: the second press after Stop. Stop (`shouldCancel`) stops copying
        /// but lets the verify lane finish the files already copied; this abandons
        /// that lane at once, even mid re-read. Abandoned files are never quarantined.
        var shouldAbandonVerify: (@Sendable () -> Bool)? = nil
        /// Retry pauses and slow-read limit for source reads (not a user setting).
        var sourceReadPolicy = SourceReadPolicy()
        #if DEBUG
        /// Fast mode re-reads a few pieces of each source file (`SpotCheck`). Tests
        /// only: off to time the engine without it. Always on in release builds.
        var _testSpotCheckSource = true
        /// Called before every source read attempt; throwing fails that attempt.
        var _testSourceReadAttempt: SourceReads.AttemptHook? = nil
        /// Called after every successful source read; may change the bytes read.
        var _testSourceReadMutate: SourceReads.ReadMutator? = nil
        var _testForceDestReadHashNil: Bool = false
        /// Called when a destination re-read starts (after any settle), with the time
        /// the file was written. Lets tests prove the settle guarantee.
        var _testOnDestReread: (@Sendable (_ destPath: String, _ finalizedAt: TimeInterval?, _ startedAt: TimeInterval) -> Void)? = nil
        var _testForceMHLAppendFailure: Bool = false
        /// How long a silent destination is waited for.
        var _testDriveLimits = DriveWatch.Limits()
        /// Every file and folder date write fails (best effort: logged, never fatal).
        var _testForceDateFailure: Bool = false
        /// Source files (by last path component) whose copy-time read throws EIO
        /// once the first chunk has been sent to the writers.
        var _testSourceReadFailsFileNames: Set<String> = []
        /// Source files whose paranoid source re-read yields no hash.
        var _testNilSourceRereadFileNames: Set<String> = []
        /// Source files whose paranoid source re-read yields a different hash.
        var _testCorruptSourceRereadFileNames: Set<String> = []
        /// Files (by last path component) whose every destination write throws EIO,
        /// as when the destination drive disappears mid-file.
        var _testDestWriteFailsFileNames: Set<String> = []
        #endif
    }

    /// The user's answer for one pre-flight conflict.
    struct ConflictDecision: Sendable, Equatable {
        var policy: OrganizationPreset.DuplicatePolicy
        /// Counter style for `.increment`; nil ⇒ the run's template.
        var counterTemplate: String? = nil
    }

    /// Describes a cross-run roll-name clash for the UI prompt: a roll with this name
    /// already exists at a destination, and the engine has a recommendation for whether
    /// the current source is the same card (resume) or a different one (new "-N" roll).
    struct RollIdentityQuery: Sendable {
        let rollName: String
        let recommendation: RollIdentityRecommendation
        let sourceVolumeName: String
        let recordedVolumeName: String?
        let recordedLastSeen: Date?
        /// The name the source would take if treated as a different card (e.g. "DJI-2").
        let proposedNewName: String
    }

    enum Error: Swift.Error, LocalizedError {
        case sourceNotFound(String)
        case sourceReadFailed(String)
        /// The file was rewritten on the source while it was copied.
        case sourceChanged(String)
        /// Another card or folder now sits at this source root.
        case sourceReplaced(String)
        /// The include and exclude patterns leave out every file of these sources.
        case filtersKeepNothing([String])
        case noDestinations
        case insufficientSpace(destPath: String, available: Int64, required: Int64)
        case destinationUnwritable(String)
        case duplicateSourceNames([String])
        case duplicateTargetPaths([String])
        case sourceInHashListFolder([String])
        /// These files would be "copied" onto themselves: no second copy would exist.
        case sourceAlreadyAtDestination([String])
        case destinationInsideSource(destPath: String, sourcePath: String)
        /// Another run of this app is writing into this roll folder.
        case rollFolderBusy(String)
        /// The user pressed Stop Now during a verification re-read.
        case verifyAbandoned

        var errorDescription: String? {
            switch self {
            case .sourceNotFound(let s): return LF("Source not found: %@", String(describing: s))
            case .sourceReadFailed(let s): return LF("Failed to read source: %@", String(describing: s))
            case .sourceChanged(let name):
                return LF("%@ changed on the source while it was copied. Copy it again once it is finished", name)
            case .sourceReplaced(let root):
                return LF("%@ is no longer the same card: another one is mounted in its place", (root as NSString).lastPathComponent)
            case .filtersKeepNothing(let names):
                return LF("The include and exclude patterns leave out every file of %@. Nothing was copied. Check the patterns in the movie settings.", names.joined(separator: listSeparator))
            case .noDestinations: return L("No destinations configured")
            case .insufficientSpace(let path, let available, let required):
                // Name the drive: two destinations often share a folder name ("m16").
                let drive = DriveUtilities.volumeRootPath(for: path)
                    .map { ($0 as NSString).lastPathComponent } ?? (path as NSString).lastPathComponent
                let av = FilmCanFormatters.bytes(available, style: .file)
                let req = FilmCanFormatters.bytes(required, style: .file)
                return LF("Not enough space on \"%@\": needs %@, only %@ free. Nothing was copied. Free some space or pick another drive.", drive, req, av)
            case .destinationUnwritable(let path):
                if let driveName = DriveUtilities.disconnectedDriveName(for: path) {
                    return DriveUtilities.driveNotConnectedMessage(driveName: driveName)
                }
                return LF("Cannot write to \"%@\". Check the drive is connected and not read-only.", String(describing: (path as NSString).lastPathComponent))
            case .duplicateSourceNames(let names):
                return LF("Two or more sources resolve to the same destination folder: %@. Rename one so each lands in its own folder.", String(describing: names.joined(separator: listSeparator)))
            case .duplicateTargetPaths(let names):
                return LF("Two or more files would be copied to the same place: %@. Nothing was copied.", String(describing: names.joined(separator: listSeparator)))
            case .sourceInHashListFolder(let names):
                return LF("These files would land in the folder where FilmCan keeps its checksum lists: %@. Put the \"ascmhl\" folder inside another folder and pick that one. Nothing was copied.", names.joined(separator: listSeparator))
            case .sourceAlreadyAtDestination(let names):
                let more = names.count > 5 ? LF(" and %@ more", String(describing: names.count - 5)) : ""
                return LF("The source is already in this destination: the copy would land on the original files (%@). Nothing was copied. Pick another drive or folder.", names.prefix(5).joined(separator: listSeparator) + more)
            case .destinationInsideSource(let dest, let source):
                return LF("The destination \"%@\" is inside the source \"%@\". Nothing was copied. Pick another drive or folder.", (dest as NSString).lastPathComponent, (source as NSString).lastPathComponent)
            case .rollFolderBusy(let folder):
                return LF("Another backup is copying into the same folder right now: %@. Nothing was copied. Run this one again when the other one is done.", String(describing: folder))
            case .verifyAbandoned:
                return L("Verification stopped by the user.")
            }
        }
    }

    /// One file to copy. `rootPath` is the original source entry the user picked
    /// (file or directory). `relPath` is "" for a flat-file source; otherwise it's
    /// the path inside the root tree, including subdirs.
    private struct PlannedFile {
        let rootPath: String
        let rootName: String
        /// Normalized absolute source path — unique per source root, used as map key.
        let rootId: String
        let absPath: String
        let relPath: String
        /// Allocated size — progress totals, space preflight, resume comparison.
        let size: Int64
        /// Byte count — the value recorded in the manifest.
        let logicalSize: Int64
        /// Source date in seconds, as enumerated.
        let modified: Int64
    }

    /// The pre-flight sweep saw a set-aside doubtful copy: a proven one removes it.
    private var sawDoubtfulCopy = false

    /// Pre-flight conflicts and what to do with each, keyed by resolved destination
    /// path. A path absent from the map is not a conflict.
    private var conflictDecisionByPath: [String: ConflictDecision] = [:]

    /// The names "Add counter" must avoid. Filled only when a conflict was answered so.
    private var takenNames = TakenNames()
    /// Copies already listed at a destination that this run copies again (damaged, or a
    /// forced re-copy): there at the pre-flight, and not a conflict.
    private var replaceableCopies: Set<String> = []
    private var spacePromise: UUID?
    /// The hash the destination's list records for each of `replaceableCopies`.
    private var listedHashByPath: [String: String] = [:]

    /// What this run enumerated and which unreadable items the user chose to ignore.
    /// Read by the caller after `run()` — the card seal covers exactly this list.
    private(set) var runPlan = RunPlan()

    /// Per destination: each folder this run wrote a file into that has a source
    /// counterpart, mapped to that source folder. Dated at the end of the run.
    nonisolated let folderDates = FolderDateLedger()

    /// Every source read of the run goes through this; it keeps each root's health.
    nonisolated let sourceReads: SourceReads

    /// Health of each source root (keyed by the path in `config.sources`), read by
    /// the caller after `run()`. Every root starts `good`.
    nonisolated var sourceHealth: [String: SourceHealth] { sourceReads.snapshot }

    /// Roll folder per destination and root name (resume, ledger and proof lookups).
    private var rollFolderByDestRoot: [String: [String: String]] = [:]
    /// The unverified ledger of each roll folder as it stood when the run began.
    private var ledgerAtStart: [String: UnverifiedLedger] = [:]
    /// Roll folders that got the Off-run wildcard marker at start (rewritten at the end).
    private var wildcardedRollFolders: Set<String> = []
    /// "Force re-copy": names listed as unverified before the first byte, until their copy starts.
    private var untouchedByRollFolder: [String: Set<String>] = [:]
    /// Manifest names written this run without a hash comparison (Verification Off).
    private var offNamesByRollFolder: [String: Set<String>] = [:]
    /// Manifest names written this run after a hash comparison.
    private var verifiedNamesByRollFolder: [String: Set<String>] = [:]
    /// Resumed manifest names that were listed as unverified and re-hashed this run.
    private var rehashedNamesByRollFolder: [String: Set<String>] = [:]
    /// Copies kept this run although the card could not be read again (Paranoid).
    private var keptUnverifiedByRollFolder: [String: Set<String>] = [:]
    /// The not-reread ledger of each roll folder as it stood when the run began.
    private var notRereadAtStart: [String: NotRereadLedger] = [:]
    /// Names kept this run although the card failed its second read.
    private var notRereadAddedByRollFolder: [String: Set<String>] = [:]
    /// Listed names read again from the card this run and found matching the manifest.
    private var notRereadClearedByRollFolder: [String: Set<String>] = [:]
    /// Listed names the card still could not confirm this run (read failure or mismatch).
    private var notRereadFailedByRollFolder: [String: Set<String>] = [:]
    /// See `SampledLedger`: as it stood when the run began.
    private var sampledByRollFolder: [String: Set<String>] = [:]
    /// What the drive lists now, with the files this run planned to copy.
    private var sampledOnDisk: [String: Set<String>] = [:]
    /// Rolls whose sampled list could not be read: every name they list counts.
    private var sampledUnreadable: Set<String> = []
    /// Names this run left checked on samples / read in full from the card a second time.
    private var sampledNowByRollFolder: [String: Set<String>] = [:]
    private var readInFullByRollFolder: [String: Set<String>] = [:]
    /// Card files Fast read in full a second time after all (a read went wrong, a piece differed).
    private var escalatedSources: Set<String> = []
    /// Files a Paranoid run skipped although Fast only sampled them, by destination and card file.
    private var sampledSkipsByDest: [String: [String: (rollFolder: String, name: String, hash: String)]] = [:]
    /// Files accepted this run without a full second card read, per source root: listed
    /// as not read again if that card turns out to be failing (see `listUnprovenOfFailingCards`).
    private var acceptedOnOneReadByRoot: [String: [AcceptedOnOneRead]] = [:]
    private struct AcceptedOnOneRead { let destPath: String, rootName: String, name: String }

    /// Files inscribed in a hash list this run, per destination and root name. A roll
    /// is complete at a destination when this equals the files it needed there.
    private var inscribedByDestRoot: [String: [String: Int]] = [:]

    private var completedFilesByDest: [String: Int] = [:]
    private var verifiedFilesByDest: [String: Int] = [:]
    private var verifiedBytesByDest: [String: Int64] = [:]
    /// Bytes of the CURRENT file's verify re-read streamed so far at each dest.
    /// Smooths the verify signal: `verifiedBytesByDest` (confirmed) only grows one
    /// whole file at a time, so the combined-throughput ETA used to swing. The
    /// estimator and green bar read `confirmed + in-flight`; in-flight resets to 0
    /// the instant the confirmed total absorbs the file (no double-count, no dip).
    private var verifyInFlightByDest: [String: Int64] = [:]
    /// Bytes FINALIZED (written, fsync'd and renamed to their final path) at each
    /// destination so far — i.e. what Finder shows. The copy bar reports this plus
    /// the in-flight bytes of the *current* file only, so it never overstates by the
    /// sum of every concurrently in-flight temp file, and reconciles to the on-disk
    /// total once a file completes or the run stops.
    private var finalizedBytesByDest: [String: Int64] = [:]

    private func recordFileCompletion(destPath: String, totalFiles: Int) -> Bool {
        let next = (completedFilesByDest[destPath] ?? 0) + 1
        completedFilesByDest[destPath] = next
        return next >= totalFiles
    }

    private func completedFilesForDest(_ destPath: String) -> Int {
        completedFilesByDest[destPath] ?? 0
    }

    /// Copied files waiting for (or in) the verify lane. Falls during a drained Stop.
    private var pendingVerifyFiles = 0

    private func addPendingVerify(_ delta: Int) {
        pendingVerifyFiles = max(0, pendingVerifyFiles + delta)
    }

    private func pendingVerifyCount() -> Int { pendingVerifyFiles }

    /// True when this copied file goes through the verify lane's checks (and so
    /// counts in `pendingVerifyFiles`).
    nonisolated static func awaitsVerification(_ c: CopyResult, verifyMode: VerifyMode) -> Bool {
        verifyMode != .off && c.sourceReadError == nil
            && c.writerResults.contains { $0.success && $0.filesTransferred > 0 && $0.verifyMode != .off }
    }

    /// Stop or Stop Now: no new copy starts. Stop Now always implies Stop.
    nonisolated var stopRequested: Bool {
        config.shouldCancel?() == true || abandonRequested
    }

    nonisolated var abandonRequested: Bool { config.shouldAbandonVerify?() == true }

    /// True in the verify lane, where Stop drains: a source read tried again there
    /// gives up its pauses on Stop Now only. Everywhere else Stop ends them.
    @TaskLocal static var inVerifyLane = false

    private func recordVerifyCompletion(destPath: String, totalFiles: Int) -> Bool {
        let next = (verifiedFilesByDest[destPath] ?? 0) + 1
        verifiedFilesByDest[destPath] = next
        return next >= totalFiles
    }

    /// Adds `bytes` to the per-dest cumulative verified total and returns the new value.
    private func recordVerifyBytes(destPath: String, adding bytes: Int64) -> Int64 {
        let next = (verifiedBytesByDest[destPath] ?? 0) + bytes
        verifiedBytesByDest[destPath] = next
        return next
    }

    private func verifiedBytesForDest(_ destPath: String) -> Int64 {
        verifiedBytesByDest[destPath] ?? 0
    }

    /// Sets the current file's in-flight verify bytes for `destPath` and returns
    /// the combined confirmed + in-flight total (what the green bar / ETA show).
    private func recordVerifyInFlight(destPath: String, bytesThisFile: Int64) -> Int64 {
        verifyInFlightByDest[destPath] = bytesThisFile
        return (verifiedBytesByDest[destPath] ?? 0) + bytesThisFile
    }

    /// Copy-phase emits must use this too, or they pull the green bar back while
    /// the verify lane is mid-file.
    private func verifyShownForDest(_ destPath: String) -> Int64 {
        (verifiedBytesByDest[destPath] ?? 0) + (verifyInFlightByDest[destPath] ?? 0)
    }

    /// Resets in-flight verify bytes for `destPath` to 0 (call as the file's
    /// confirmed bytes are recorded, or when its verify ends in failure).
    private func clearVerifyInFlight(destPath: String) {
        verifyInFlightByDest[destPath] = 0
    }

    /// Adds `bytes` to the per-dest finalized total (called once a file is renamed
    /// into place) and returns the new value.
    private func recordFinalizedBytes(destPath: String, adding bytes: Int64) -> Int64 {
        let next = (finalizedBytesByDest[destPath] ?? 0) + bytes
        finalizedBytesByDest[destPath] = next
        if let spacePromise { SpacePromises.shared.landed(bytes, at: destPath, run: spacePromise) }
        return next
    }

    private func finalizedBytesForDest(_ destPath: String) -> Int64 {
        finalizedBytesByDest[destPath] ?? 0
    }

    /// A path the pre-flight did not settle may still hold a file by the time the copy is
    /// ready: one that landed there since is not ours to replace without an Overwrite policy.
    /// Only a listed copy that this run copies again is replaced as planned.
    func conflictDecision(path: String) -> (decision: ConflictDecision, takenNames: TakenNames) {
        let unsettled = ConflictDecision(
            policy: replaceableCopies.contains(path) ? .overwrite : Self.effectivePolicy(config.duplicatePolicy))
        return (conflictDecisionByPath[path] ?? unsettled, takenNames)
    }

    nonisolated var simulateDateFailure: Bool {
        #if DEBUG
        return config._testForceDateFailure
        #else
        return false
        #endif
    }

    /// Dates every folder recorded so far. Called once the run's last write into
    /// those folders is done (manifests finalized), on success and on abort.
    private func applyRecordedFolderDates() {
        folderDates.applyFolderDates(
            simulateFailure: simulateDateFailure,
            except: config.destinations.map(\.destPath).filter(driveWatch.isSilent))
    }

    /// After the run's very last write at the destinations, before "done" is said.
    private func flushDestinations() async {
        await VolumeFlush.flush(volumesOf: config.destinations.map(\.destPath).filter { !driveWatch.isSilent($0) })
    }

    /// File operations at a destination that may stop answering; not done once it is silent.
    nonisolated private func onDrive(_ dest: String, _ work: @escaping @Sendable () -> Void) async {
        try? await driveWatch.race(dest) { call in
            call.begin()
            work()
        }
    }

    /// Closing a hash list: the writer of a drive that goes silent is never asked again.
    nonisolated private func closingList<T: Sendable>(
        _ dest: String, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await driveWatch.race(dest) { call in
            call.begin(flush: true)
            return try await work()
        }
    }

    /// Records the folders of a written file that match a source folder. The roll
    /// folder itself counts only when it is a folder of its own (not a template
    /// folder the contents were poured into: `isFlat`). A folder already recorded is skipped.
    nonisolated func recordFolderDates(plannedFilePath: String, rootPath: String,
                                       relPath: String, rollFolder: String, isFlat: Bool) {
        guard !relPath.isEmpty, plannedFilePath.hasSuffix("/" + relPath),
              !folderDates.covers((plannedFilePath as NSString).deletingLastPathComponent)
        else { return }
        let destTop = String(plannedFilePath.dropLast(relPath.count + 1))
        folderDates.record(FileDates.folderPairs(
            sourceTop: rootPath, destTop: destTop,
            relDir: (relPath as NSString).deletingLastPathComponent,
            includeTop: destTop == rollFolder && !isFlat))
    }

    /// Only an explicit Overwrite or Add-counter answer may touch an existing file.
    /// `.ask`/`.verify` left unanswered mean the user decided nothing: keep the
    /// existing file (Skip still adopts an identical one).
    nonisolated static func effectivePolicy(_ p: OrganizationPreset.DuplicatePolicy) -> OrganizationPreset.DuplicatePolicy {
        switch p {
        case .ask, .verify: return .skip
        case .skip, .overwrite, .increment: return p
        }
    }

    /// The exact path a planned file is written to at a destination, accounting
    /// for the organization preset and copy-folder-contents. Pure (no I/O); the
    /// caller creates the parent directory when actually writing.
    /// Map each distinct source root path to a unique roll-folder name. Roots whose
    /// basename is unique keep it; colliding basenames (e.g. two cards both named
    /// "DJI") get a deterministic "-N" suffix assigned in sorted-path order, so the
    /// same card always resolves to the same folder across runs (resume-safe). The
    /// suffix is collision-checked against names already taken, so a literal root
    /// named "DJI-2" never gets double-assigned. Names compare as folders do on APFS and
    /// exFAT: "CARD" and "Card" are one folder there.
    nonisolated static func disambiguatedRootNames(
        sourceRoots: [String], overrides: [String: String] = [:]
    ) -> [String: String] {
        var result: [String: String] = [:]
        var used = Set<String>()
        for root in Array(Set(sourceRoots)).sorted() {
            let base = overrides[root] ?? (root as NSString).lastPathComponent
            var name = base
            var n = 2
            while !used.insert(TakenNames.key(name)).inserted {
                name = "\(base)-\(n)"
                n += 1
            }
            result[root] = name
        }
        return result
    }

    /// The roll name the engine gives each DIRECTORY source in one run: the assigned
    /// name (as written on disk) or the folder name, made unique within the run. Same
    /// rule as `run()`, before any cross-run "-N" decision.
    nonisolated static func plannedRootNames(directorySources: [String],
                                             rollNames: [String: String]) -> [String: String] {
        disambiguatedRootNames(
            sourceRoots: directorySources,
            overrides: rollNames.compactMapValues(OrganizationTemplate.rollNameAsWritten))
    }

    /// The source volume's stable UUID, or nil if the filesystem doesn't expose one.
    nonisolated static func sourceVolumeUUID(_ path: String) -> String? {
        (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
    }

    /// The source volume's display name, falling back to the path's basename.
    nonisolated static func sourceVolumeName(_ path: String) -> String {
        (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeNameKey]))?.volumeName
            ?? (path as NSString).lastPathComponent
    }

    /// True if a roll folder already holds a prior FilmCan backup (has an `ascmhl/` dir
    /// or a roll identity sidecar) — i.e. a cross-run resume candidate, not a fresh path.
    nonisolated static func rollFolderHasPriorBackup(_ rollFolder: String) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: rollFolder, isDirectory: &isDir), isDir.boolValue else { return false }
        if fm.fileExists(atPath: ascMHLDir(rollFolder: rollFolder).path) { return true }
        if fm.fileExists(atPath: RollIdentityStore.sidecarURL(rollFolder: rollFolder).path) { return true }
        return false
    }

    /// Next free "base-N" (N ≥ 2) not already taken in this run.
    nonisolated static func nextFreeName(base: String, avoiding: Set<String>) -> String {
        let taken = Set(avoiding.map(TakenNames.key))
        var n = 2
        while taken.contains(TakenNames.key("\(base)-\(n)")) { n += 1 }
        return "\(base)-\(n)"
    }

    /// The first "base-N" no destination holds for another card, or for this card before it
    /// was emptied: the question then names the folder the clips really go to.
    nonisolated static func nextRollName(base: String, src: String, currentUUID: String?, avoiding: Set<String>,
                                         destinations: [String], placement: DestinationSpaceCheck.RunPlacement,
                                         checkingClips: Bool) -> String {
        var avoiding = avoiding
        while true {
            let name = nextFreeName(base: base, avoiding: avoiding)
            let held = deciding(existingRolls(name: name, src: src, currentUUID: currentUUID, destinations: destinations,
                                              placement: placement, checkingClips: checkingClips))?.recommendation
            guard held == .newCard || held == .reusedCard else { return name }
            avoiding.insert(name)
        }
    }

    typealias ExistingRoll = (recommendation: RollIdentityRecommendation, recorded: RollIdentity?)

    /// What each destination already holds under the roll name `name` (resolved for
    /// `src`). A destination without a prior backup of that name is left out.
    nonisolated static func existingRolls(name: String, src: String, currentUUID: String?, destinations: [String],
                                          placement: DestinationSpaceCheck.RunPlacement,
                                          checkingClips: Bool = false) -> [ExistingRoll] {
        destinations.compactMap { dest in
            let rf = resolveRollFolder(
                destRoot: dest, rootName: name, rootPath: src,
                isDirectoryRoot: true, preset: placement.preset,
                copyFolderContents: placement.copyFolderContents, date: placement.date,
                metadata: placement.metadata, mediaKind: placement.mediaKinds[src] ?? .camera,
                rollNameIsAssigned: placement.rollNames[src] != nil)
            guard rollFolderHasPriorBackup(rf) else { return nil }
            let recorded = RollIdentityStore.read(rollFolder: rf)
            var recommendation = RollIdentityResolver.recommend(
                recorded: recorded, currentUUID: currentUUID, currentPath: (src as NSString).standardizingPath)
            if checkingClips, recommendation != .newCard,
               !isFlatRoll(rootName: name, rootPath: src, copyFolderContents: placement.copyFolderContents,
                           rollNameIsAssigned: placement.rollNames[src] != nil),
               cardWasEmptied(src: src, rollFolder: rf, destPath: dest, rootName: name) {
                recommendation = .reusedCard
            }
            return (recommendation, recorded)
        }
    }

    /// True when the roll lists clips and the card holds none of them. Reads the card itself,
    /// never the run's file list: a changed filter must not look like an emptied card.
    nonisolated static func cardWasEmptied(src: String, rollFolder: String,
                                           destPath: String, rootName: String) -> Bool {
        // A simple list records no size: the saved copy gives it.
        let entries = loadManifestEntries(destPath: destPath, rootName: rootName, rollFolder: rollFolder).map { e in
            (relPath: e.relPath, mtime: e.mtime, listed: e.size != 0, size: e.size != 0 ? e.size
                : fileByteCount(atPath: (rollFolder as NSString).appendingPathComponent(e.relPath)) ?? 0)
        }
        func atLeast(_ bytes: Int64) -> [(relPath: String, mtime: Int64?, listed: Bool, size: Int64)] {
            entries.filter { $0.size >= bytes }
        }
        let clips = [atLeast(CardFingerprint.minimumClipBytes), atLeast(CardFingerprint.shortTakeMinimumBytes),
                     atLeast(1)].first { !$0.isEmpty } ?? entries
        guard !clips.isEmpty else { return false }
        return !clips.contains { clip in
            var st = stat()
            guard lstat((src as NSString).appendingPathComponent(clip.relPath), &st) == 0,
                  st.st_mode & S_IFMT == S_IFREG else { return false }
            // Older lists record the allocated size. A copy may be cut off: its own length
            // counts only when the list gives no date either.
            guard clip.size == 0 || (!clip.listed && clip.mtime != nil) || clip.size == Int64(st.st_size) || clip.size == Int64(st.st_blocks) * 512
            else { return false }
            guard let then = clip.mtime else { return true }
            return CardFingerprint.clockShift(from: then, to: Int64(st.st_mtimespec.tv_sec)) != nil
        }
    }

    /// The name is shared by every destination, so the least favourable one decides:
    /// another card anywhere, else an emptied card, else an unknown roll, else the same card everywhere.
    private nonisolated static func deciding(_ found: [ExistingRoll]) -> ExistingRoll? {
        found.first { $0.recommendation == .newCard }
            ?? found.first { $0.recommendation == .reusedCard }
            ?? found.first { $0.recommendation == .unknown }
            ?? found.first
    }

    /// The "base-N" folder an earlier run gave this very card because `candidate` holds
    /// another one. Nil when no destination has it, when a "base-N" is not surely this
    /// card's everywhere, or when a destination has this card under `candidate` (going on
    /// under "base-N" would copy it there a second time).
    nonisolated static func ownNumberedName(base: String, candidate: String, src: String, avoiding: Set<String>,
                                            destinations: [String],
                                            placement: DestinationSpaceCheck.RunPlacement,
                                            checkingClips: Bool = false) -> String? {
        guard let uuid = sourceVolumeUUID(src) else { return nil }
        func found(_ name: String) -> [ExistingRoll] {
            existingRolls(name: name, src: src, currentUUID: uuid, destinations: destinations, placement: placement,
                          checkingClips: checkingClips)
        }
        let under = found(candidate)
        guard !under.isEmpty, !under.contains(where: { $0.recommendation == .resumeSameCard }) else { return nil }
        let taken = Set(avoiding.map(TakenNames.key))
        var n = 2
        while true {
            let name = "\(base)-\(n)"
            n += 1
            if taken.contains(TakenNames.key(name)) { continue }
            let rolls = found(name)
            if rolls.isEmpty { return nil }
            if rolls.allSatisfy({ $0.recommendation == .resumeSameCard }) { return name }
        }
    }

    /// Cards the next run will put back in their own "base-N" folder (`ownNumberedName`),
    /// by source path. Reads the destinations: call off the main thread.
    nonisolated static func recognizedRollNames(sources: [String], destinations: [String],
                                                placement: DestinationSpaceCheck.RunPlacement,
                                                checkingClips: Bool = false) -> [String: String] {
        let cards = sources.filter {
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0, isDirectory: &isDir) && isDir.boolValue
        }
        let names = plannedRootNames(directorySources: cards, rollNames: placement.rollNames)
        var own: [String: String] = [:]
        for src in cards.sorted() {
            guard let candidate = names[src] else { continue }
            own[src] = ownNumberedName(
                base: placement.rollNames[src] ?? (src as NSString).lastPathComponent, candidate: candidate, src: src,
                avoiding: Set(names.values).union(own.values), destinations: destinations, placement: placement,
                checkingClips: checkingClips)
        }
        return own
    }

    /// Adjust in-run roll names for cross-run collisions. For each directory source, if a
    /// same-named roll already exists at any destination, decide resume-vs-new-card via the
    /// source volume UUID (confirmed by the handler when present, else the recommendation
    /// is applied). A "new card" verdict bumps to the next free "-N" name and re-checks.
    private func resolveCrossRunRollNames(
        inRunNames: [String: String],
        dirSourceRoots: [String],
        jobStartTime: Date
    ) async -> [String: String] {
        var assigned: [String: String] = [:]
        var takenInRun = Set(inRunNames.values)
        let destinations = config.destinations.map(\.destPath)
        let placement = DestinationSpaceCheck.RunPlacement(
            preset: config.organizationPreset, copyFolderContents: config.copyFolderContents, date: jobStartTime,
            metadata: config.shootMetadata, mediaKinds: config.sourceMediaKinds, rollNames: config.rollNames)
        for src in dirSourceRoots.sorted() {
            let base = config.rollNames[src] ?? (src as NSString).lastPathComponent
            let curUUID = Self.sourceVolumeUUID(src)
            var candidate = inRunNames[src] ?? base
            // A flat roll has no folder of its own to collide with: same-named files are
            // handled per file (manifest conflicts, duplicate policy), never by a "-N" roll.
            if Self.isFlatRoll(rootName: candidate, rootPath: src,
                               copyFolderContents: config.copyFolderContents,
                               rollNameIsAssigned: isAssignedRoll(src)) {
                assigned[src] = candidate
                takenInRun.insert(candidate)
                continue
            }
            // Every other choice keeps the earlier clips; Overwrite would replace them unasked.
            let checkingClips = config.duplicatePolicy == .overwrite
            while let existing = Self.deciding(Self.existingRolls(
                name: candidate, src: src, currentUUID: curUUID, destinations: destinations, placement: placement,
                checkingClips: checkingClips)) {
                let reco = existing.recommendation
                if reco != .resumeSameCard, let own = Self.ownNumberedName(
                    base: base, candidate: candidate, src: src, avoiding: takenInRun,
                    destinations: destinations, placement: placement, checkingClips: checkingClips) {
                    candidate = own
                    break
                }
                let proposed = Self.nextRollName(
                    base: base, src: src, currentUUID: curUUID, avoiding: takenInRun,
                    destinations: destinations, placement: placement, checkingClips: checkingClips)
                let isResume: Bool
                // A confident same-card verdict resumes silently — the common cancel/finish
                // and daily-incremental re-runs must not interrupt with a sheet. Only ask
                // the handler when the engine is unsure (.unknown) or sees a different card.
                if let handler = config.rollIdentityHandler, reco != .resumeSameCard {
                    isResume = await handler(RollIdentityQuery(
                        rollName: candidate,
                        recommendation: reco,
                        sourceVolumeName: Self.sourceVolumeName(src),
                        recordedVolumeName: existing.recorded?.volumeName,
                        recordedLastSeen: existing.recorded?.lastSeen,
                        proposedNewName: proposed))
                } else {
                    isResume = RollIdentityResolver.defaultDecisionIsResume(reco)
                }
                if isResume { break }
                candidate = proposed
                takenInRun.insert(candidate)
            }
            assigned[src] = candidate
            takenInRun.insert(candidate)
        }
        return assigned
    }

    nonisolated static func resolveDestFilePath(
        destRoot: String, rootName: String, rootPath: String, relPath: String,
        preset: OrganizationPreset?, copyFolderContents: Bool, date: Date,
        metadata: ShootMetadata = .empty, mediaKind: SourceMediaKind = .camera,
        rollNameIsAssigned: Bool = false
    ) -> String {
        // A directory root's basename was disambiguated when two cards shared a name
        // (e.g. two "DJI" → "DJI", "DJI-2"). `disambiguationSuffix` is the "-N" tail that
        // was appended; empty when there was no collision. Only directory roots are
        // disambiguated, so a flat-file root's renamed file name is never affected.
        let sourceBase = (rootPath as NSString).lastPathComponent
        let isDisambiguated = rootName != sourceBase
        let isFlat = isFlatRoll(rootName: rootName, rootPath: rootPath,
                                copyFolderContents: copyFolderContents,
                                rollNameIsAssigned: rollNameIsAssigned)
        let disambiguationSuffix = (isDisambiguated && rootName.hasPrefix(sourceBase))
            ? String(rootName.dropFirst(sourceBase.count)) : ""
        if let preset {
            let resolved = OrganizationTemplate.resolve(
                preset: preset, sourcePath: rootPath, destinationRoot: destRoot,
                counter: 0, date: date, metadata: metadata, mediaKind: mediaKind)
            let folderBase = resolved.folderPath.isEmpty
                ? destRoot
                : (destRoot as NSString).appendingPathComponent(resolved.folderPath)
            // Preserve the rename template for a disambiguated duplicate: apply the
            // template, then append the "-N" tail ("DJI_2026-07-12" → "DJI_2026-07-12-2")
            // rather than dropping the template for a bare "DJI-2". Not disambiguated ⇒
            // rename behavior unchanged.
            let rollSegment: String
            if rollNameIsAssigned {
                // Automatic roll name: used verbatim, the rename template does not apply.
                rollSegment = OrganizationTemplate.rollNameInUse(rootName, under: folderBase)
            } else if !isDisambiguated {
                rollSegment = resolved.renamedItem
            } else if !disambiguationSuffix.isEmpty {
                rollSegment = resolved.renamedItem + disambiguationSuffix
            } else {
                rollSegment = rootName
            }
            if relPath.isEmpty {
                return (folderBase as NSString).appendingPathComponent(rollSegment)
            } else if isFlat {
                return (folderBase as NSString).appendingPathComponent(relPath)
            } else {
                // copyFolderContents normally dumps contents flat (no roll folder), but a
                // disambiguated duplicate MUST keep its own folder or the two same-named
                // cards merge — fold it under its unique name rather than force a rename.
                let named = (folderBase as NSString).appendingPathComponent(rollSegment)
                return (named as NSString).appendingPathComponent(relPath)
            }
        }
        let folderName = rollNameIsAssigned
            ? OrganizationTemplate.rollNameInUse(rootName, under: destRoot) : rootName
        if relPath.isEmpty {
            return (destRoot as NSString).appendingPathComponent(folderName)
        } else if isFlat {
            return (destRoot as NSString).appendingPathComponent(relPath)
        } else {
            let named = (destRoot as NSString).appendingPathComponent(folderName)
            return (named as NSString).appendingPathComponent(relPath)
        }
    }

    /// True when a directory root's contents are dumped straight into the destination
    /// (or preset) folder with no folder of its own: "Copy folder contents only", unless
    /// the roll name was assigned or disambiguated (those keep their own folder).
    nonisolated static func isFlatRoll(
        rootName: String, rootPath: String, copyFolderContents: Bool, rollNameIsAssigned: Bool
    ) -> Bool {
        let isDisambiguated = rootName != (rootPath as NSString).lastPathComponent
        return copyFolderContents && !(isDisambiguated || rollNameIsAssigned)
    }

    /// The destination folder that holds one source root's files (the "roll folder").
    /// The roll's ASC MHL lives at <rollFolder>/ascmhl/0001_<rootName>.mhl, so the roll
    /// folder is the directory directly above ascmhl/ (Netflix "reel = folder above MHL").
    /// For a directory root the resolved root path IS the folder; for a flat-file root
    /// it's a file, so we take its parent directory. A flat roll ("Copy folder contents
    /// only") has no folder of its own: its files, and so its ascmhl/, sit in the folder
    /// that would have held the roll folder (ASC MHL paths are relative to that folder).
    nonisolated static func resolveRollFolder(
        destRoot: String, rootName: String, rootPath: String,
        isDirectoryRoot: Bool, preset: OrganizationPreset?,
        copyFolderContents: Bool, date: Date, metadata: ShootMetadata = .empty,
        mediaKind: SourceMediaKind = .camera, rollNameIsAssigned: Bool = false
    ) -> String {
        let resolvedRoot = resolveDestFilePath(
            destRoot: destRoot, rootName: rootName, rootPath: rootPath,
            relPath: "", preset: preset, copyFolderContents: copyFolderContents,
            date: date, metadata: metadata, mediaKind: mediaKind,
            rollNameIsAssigned: rollNameIsAssigned)
        let flat = isDirectoryRoot && isFlatRoll(
            rootName: rootName, rootPath: rootPath,
            copyFolderContents: copyFolderContents, rollNameIsAssigned: rollNameIsAssigned)
        return isDirectoryRoot && !flat ? resolvedRoot : (resolvedRoot as NSString).deletingLastPathComponent
    }

    /// Camera/Sound tag for a source root (defaults to camera).
    nonisolated func mediaKind(forRoot rootPath: String) -> SourceMediaKind {
        config.sourceMediaKinds[rootPath] ?? .camera
    }

    /// True when automatic roll numbering assigned this root's folder name.
    nonisolated func isAssignedRoll(_ rootPath: String) -> Bool {
        config.rollNames[rootPath] != nil
    }

    /// The roll's `ascmhl/` folder (holds the generation manifests + chain index).
    nonisolated static func ascMHLDir(rollFolder: String) -> URL {
        URL(fileURLWithPath: rollFolder).appendingPathComponent("ascmhl")
    }

    /// Create Netflix's required sibling folders (`Reports/`, `Sound_Media/`) under the
    /// shoot-day root (the first path component of the roll folder beneath the dest),
    /// so the delivered structure is complete even when only camera media was copied.
    nonisolated static func scaffoldNetflixSiblings(destRoot: String, rollFolder: String) {
        let rel = rollFolder.hasPrefix(destRoot) ? String(rollFolder.dropFirst(destRoot.count)) : rollFolder
        guard let firstComp = rel.split(separator: "/").first.map(String.init), !firstComp.isEmpty else { return }
        let dayRoot = (destRoot as NSString).appendingPathComponent(firstComp)
        for sub in ["Reports", "Sound_Media"] {
            try? FileManager.default.createDirectory(
                at: URL(fileURLWithPath: dayRoot).appendingPathComponent(sub),
                withIntermediateDirectories: true)
        }
    }

    /// (fileName, hash) pairs already recorded for one root at one dest, for resume-skip.
    /// Prefers the ASC MHL at the roll root; falls back to the legacy hidden manifest so
    /// pre-1.3 backups still resume once. `fileName` == the path recorded in the manifest
    /// (relPath for directory roots, basename for flat-file roots).
    ///
    /// Only xxh128 entries count: FilmCan compares xxh128, so an md5/xxh64 entry from
    /// another tool proves nothing and the file is handled as unmanifested.
    nonisolated static func loadExistingMHLEntries(
        destPath: String, rootName: String, rollFolder: String, ignoring cardGenerations: Set<String> = []
    ) -> [(fileName: String, hash: String, size: Int64, mtime: Int64?)] {
        resumeEntries(loadManifestEntries(destPath: destPath, rootName: rootName, rollFolder: rollFolder,
                                          ignoring: cardGenerations))
    }

    /// The resume view of a manifest: xxh128 entries only.
    nonisolated static func resumeEntries(
        _ entries: [MHLEntry]
    ) -> [(fileName: String, hash: String, size: Int64, mtime: Int64?)] {
        entries.filter { $0.algorithm == MHLEntry.xxh128 }
            .map { (fileName: $0.relPath, hash: $0.hash, size: $0.size, mtime: $0.mtime) }
    }

    /// Every entry of the latest READABLE manifest for one root at one dest, whatever
    /// its algorithm, as carried writer seeds. Generations are tried newest first (sealed
    /// or partial, so a run resumes after a cancelled one); a damaged generation is
    /// skipped for the previous one rather than losing the whole resume state.
    /// `cardGenerations`: the names of the source root's own `ascmhl/` generations. A
    /// destination generation of that name is the card's history, continued: FilmCan
    /// never compared those hashes, so it is never proof (nor carried). Neither is a
    /// generation another tool wrote, nor one numbered below it (`filmCanProofFilter`).
    nonisolated static func loadManifestEntries(
        destPath: String, rootName: String, rollFolder: String,
        legacyFlatRollFolder: String? = nil, ignoring cardGenerations: Set<String> = []
    ) -> [MHLEntry] {
        // `legacyFlatRollFolder`: where a "Copy folder contents only" roll kept its
        // ascmhl/ before the fix. Its entry paths are relative to the files' folder
        // (`rollFolder`), so they apply as they are. Read only when the new place has none.
        var newestASCDate = Date.distantPast
        func modified(_ url: URL) -> Date {
            ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date) ?? .distantPast
        }
        func newestReadable(_ ascDir: URL) -> [MHLEntry]? {
            let isProof = ASCMHLChain.filmCanProofFilter(ascmhlDir: ascDir)
            for url in ASCMHLChain.manifestFilesNewestFirst(ascmhlDir: ascDir)
            where !cardGenerations.contains(url.lastPathComponent) && isProof(url) {
                if let entries = try? ASCMHLReader.read(url: url) {
                    newestASCDate = max(newestASCDate, modified(url))
                    return entries.map(\.carried)
                }
                DebugLog.error("Unreadable hash list \(url.path); falling back to the previous generation")
            }
            return nil
        }
        func simpleEntries(_ folder: String) -> [MHLEntry]? {
            let list = SimpleMHLWriter.listURL(destRoot: destPath, rollFolder: folder, rollName: rootName)
            guard FileManager.default.fileExists(atPath: list.path),
                  let entries = try? SimpleMHLReader.read(url: list) else { return nil }
            return entries.map { e in var c = e; c.isCarried = true; return c }
        }
        // The movie's list style can change between two runs: the roll then has both lists.
        // Only the roll's own simple list counts here, never the one older versions kept at
        // the destination for every card of that name.
        func withSimpleList(_ asc: [MHLEntry]) -> [MHLEntry] {
            guard let simple = simpleEntries(rollFolder), !simple.isEmpty else { return asc }
            let list = SimpleMHLWriter.listURL(destRoot: destPath, rollFolder: rollFolder, rollName: rootName)
            let simpleIsNewer = modified(list) > newestASCDate
            let byPath = Dictionary(simple.map { ($0.relPath, $0) }, uniquingKeysWith: { a, _ in a })
            let known = Set(asc.map(\.relPath))
            // Same checksum: the ASC MHL entry says more (size, date of the hash).
            return asc.map { e in
                guard simpleIsNewer, let other = byPath[e.relPath],
                      other.hash.lowercased() != e.hash.lowercased() else { return e }
                return other
            } + simple.filter { !known.contains($0.relPath) }
        }
        let current = newestReadable(ascMHLDir(rollFolder: rollFolder))
        // The old place is read even when the folder already has a new ascmhl/ (another
        // card copied there since): its entries count where the new list has none.
        if let legacyFlatRollFolder, let legacy = newestReadable(ascMHLDir(rollFolder: legacyFlatRollFolder)) {
            let known = Set((current ?? []).map(\.relPath))
            return withSimpleList((current ?? []) + legacy.filter { !known.contains($0.relPath) })
        }
        if let current { return withSimpleList(current) }
        // The roll's own simple list, else the one older versions kept at the destination.
        return simpleEntries(rollFolder) ?? simpleEntries(destPath) ?? []
    }

    /// ASC MHL for this run? Netflix delivery always needs it; otherwise the config style.
    private nonisolated var writesASCMHL: Bool {
        config.organizationPreset?.name == OrganizationPreset.netflixIngestName
            || config.hashListStyle == .ascMHL
    }

    /// One writer per roll to write to, at each destination. `closingByDest`: rolls with
    /// nothing to copy whose list is still open, at that destination only.
    private func buildSharedMHLs(
        forRootNames rootNames: Set<String>,
        directoryRoots: Set<String>,
        rootPaths: [String: String],
        jobStartTime: Date,
        cardHistoryByRoot: [String: CardHistory] = [:],
        plannedRelPathsByRoot: [String: Set<String>] = [:],
        closingByDest: [String: Set<String>] = [:]
    ) throws -> (writers: [String: [String: any MHLWriting]], notes: [String: [String]], alarms: [String: [(root: String, text: String)]]) {
        var notes: [String: [String]] = [:]
        var alarms: [String: [(root: String, text: String)]] = [:]
        func addAlarm(_ destPath: String, _ root: String, _ history: CardHistory) {
            alarms[destPath, default: []] += CardHistoryPlanner.failedClipsAlarm(root: root, history: history)
                .map { (root, $0) }
        }
        // Netflix delivery always needs ASC MHL; otherwise honor the config style.
        let isNetflix = config.organizationPreset?.name == OrganizationPreset.netflixIngestName
        let style: HashListStyle = writesASCMHL ? .ascMHL : .simpleHidden
        var result: [String: [String: any MHLWriting]] = [:]
        for destCfg in config.destinations {
            var byRoot: [String: any MHLWriting] = [:]
            // Several flat rolls ("Copy folder contents only") can land in one folder:
            // they share its ascmhl/, so they share one writer (one generation).
            var ascWriterByFolder: [String: any MHLWriting] = [:]
            for rootName in rootNames.union(closingByDest[destCfg.destPath] ?? []).sorted() {
                let src = rootPaths[rootName] ?? rootName
                let rollFolder = Self.resolveRollFolder(
                    destRoot: destCfg.destPath, rootName: rootName, rootPath: src,
                    isDirectoryRoot: directoryRoots.contains(rootName),
                    preset: config.organizationPreset,
                    copyFolderContents: config.copyFolderContents, date: jobStartTime,
                    metadata: config.shootMetadata, mediaKind: mediaKind(forRoot: src), rollNameIsAssigned: isAssignedRoll(src))
                // Stamp the source volume identity so a later run can distinguish a
                // same-card resume from a different card that shares this roll name.
                // Only directory roots own a roll folder; a flat-file root's "rollFolder"
                // is the dest root, so stamping there would drop a stray sidecar.
                if directoryRoots.contains(rootName) {
                    RollIdentityStore.write(
                        RollIdentity(volumeUUID: Self.sourceVolumeUUID(src),
                                     volumeName: Self.sourceVolumeName(src),
                                     sourcePath: (src as NSString).standardizingPath,
                                     lastSeen: Date()),
                        rollFolder: rollFolder)
                }
                let writer: any MHLWriting
                let unverifiedReason = Self.isVerifying(destCfg, config) ? nil : Self.offManifestNote
                switch style {
                case .ascMHL:
                    if isNetflix {
                        Self.scaffoldNetflixSiblings(destRoot: destCfg.destPath, rollFolder: rollFolder)
                    }
                    // Planned for every root, before the shared-writer lookup: a card whose
                    // history is not continued is always told so. Only flat rolls and loose
                    // files share a writer, and neither ever continues a history.
                    var cardImport: CardHistoryImport?
                    if directoryRoots.contains(rootName), let history = cardHistoryByRoot[src] {
                        switch cardHistoryPlan(history: history, rootName: rootName, rootPath: src,
                                               destRoot: destCfg.destPath, rollFolder: rollFolder,
                                               style: style, jobStartTime: jobStartTime,
                                               plannedRelPaths: plannedRelPathsByRoot[rootName] ?? []) {
                        case .success(let plan): cardImport = plan
                        case .failure(let refusal):
                            notes[destCfg.destPath, default: []].append(CardHistoryPlanner.note(root: src, reason: refusal.reason))
                            addAlarm(destCfg.destPath, src, history)
                        }
                    }
                    if let shared = ascWriterByFolder[rollFolder] {
                        writer = shared
                    } else {
                        let ascDir = Self.ascMHLDir(rollFolder: rollFolder)
                        writer = try ASCMHLWriter(ascmhlDir: ascDir, rollName: rootName,
                                                  unverifiedReason: unverifiedReason, cardHistory: cardImport)
                        ascWriterByFolder[rollFolder] = writer
                    }
                case .simpleHidden:
                    if directoryRoots.contains(rootName), let history = cardHistoryByRoot[src] {
                        notes[destCfg.destPath, default: []].append(CardHistoryPlanner.note(
                            root: src, reason: L("this backup writes the simple hidden hash list, not ASC MHL")))
                        addAlarm(destCfg.destPath, src, history)
                    }
                    writer = try SimpleMHLWriter(destRoot: destCfg.destPath, rollFolder: rollFolder, rollName: rootName,
                                                 unverifiedReason: unverifiedReason)
                }
                byRoot[rootName] = writer
            }
            result[destCfg.destPath] = byRoot
        }
        return (result, notes, alarms)
    }

    /// `cardHistoryImport` for one destination roll, with the layout computed: every
    /// planned file of the root must land at `rollFolder/relPath`.
    private func cardHistoryPlan(
        history: CardHistory, rootName: String, rootPath: String, destRoot: String,
        rollFolder: String, style: HashListStyle, jobStartTime: Date, plannedRelPaths: Set<String>
    ) -> Result<CardHistoryImport, CardHistoryRefusal> {
        let probes = plannedRelPaths.isEmpty ? ["probe"] : Array(plannedRelPaths)
        // A flat roll's folder also holds other cards and their shared hash list: one
        // card's history never becomes that folder's history.
        let isFlat = Self.isFlatRoll(
            rootName: rootName, rootPath: rootPath, copyFolderContents: config.copyFolderContents,
            rollNameIsAssigned: isAssignedRoll(rootPath))
        let isOneToOne = !isFlat && probes.allSatisfy { rel in
            Self.resolveDestFilePath(
                destRoot: destRoot, rootName: rootName, rootPath: rootPath, relPath: rel,
                preset: config.organizationPreset, copyFolderContents: config.copyFolderContents,
                date: jobStartTime, metadata: config.shootMetadata,
                mediaKind: mediaKind(forRoot: rootPath), rollNameIsAssigned: isAssignedRoll(rootPath))
                == (rollFolder as NSString).appendingPathComponent(rel)
        }
        return CardHistoryPlanner.importPlan(
            history: history, ascmhlDir: Self.ascMHLDir(rollFolder: rollFolder), style: style,
            isOneToOne: isOneToOne, plannedRelPaths: plannedRelPaths)
    }

    nonisolated let config: Configuration
    nonisolated let driveWatch: DriveWatch
    nonisolated var silentDestinations: Set<String> {
        Set(config.destinations.map(\.destPath).filter(driveWatch.isSilent))
    }

    init(config: Configuration) {
        // A roll name becomes one path component: never "..", never a "/".
        var config = config
        config.rollNames = config.rollNames.compactMapValues(OrganizationTemplate.rollNameAsWritten)
        let rows = config.progressHandler.map { DestinationRows(show: $0) }
        config.progressHandler = rows.map { rows in { @Sendable in rows.send($0) } }
        self.config = config
        #if DEBUG
        let driveLimits = config._testDriveLimits
        #else
        let driveLimits = DriveWatch.Limits()
        #endif
        #if DEBUG
        let attemptHook = config._testSourceReadAttempt
        let readMutator = config._testSourceReadMutate
        #else
        let attemptHook: SourceReads.AttemptHook? = nil
        let readMutator: SourceReads.ReadMutator? = nil
        #endif
        let stop = config.shouldCancel
        let stopNow = config.shouldAbandonVerify
        self.driveWatch = DriveWatch(
            limits: driveLimits,
            shouldStop: { stop?() == true || stopNow?() == true },
            onWaiting: { rows?.waiting($0) }, onSilent: { rows?.silent($0) })
        self.sourceReads = SourceReads(
            policy: config.sourceReadPolicy,
            shouldCancel: { stopNow?() == true || (!Self.inVerifyLane && stop?() == true) },
            attemptHook: attemptHook, readMutator: readMutator)
    }

    /// Room a file takes on its drive; nil when nothing is there.
    nonisolated static func bytesOnDisk(atPath path: String) -> Int64? {
        var st = stat()
        guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return nil }
        return Int64(st.st_blocks) * 512
    }

    /// Pure space check: sums each volume's demand across the destinations that
    /// share it, then compares to that volume's available bytes. Returns the first
    /// shortfall, or nil when every volume fits.
    nonisolated static func spaceShortfall(
        neededByDest: [String: Int64],
        volumeKeyByDest: [String: String],
        availableByDest: [String: Int64]
    ) -> (destPath: String, available: Int64, required: Int64)? {
        var neededByVolume: [String: Int64] = [:]
        for (dest, need) in neededByDest where need > 0 {
            neededByVolume[volumeKeyByDest[dest] ?? dest, default: 0] += need
        }
        for dest in neededByDest.keys.sorted() {
            guard (neededByDest[dest] ?? 0) > 0 else { continue }
            let key = volumeKeyByDest[dest] ?? dest
            guard let required = neededByVolume[key] else { continue }
            let available = availableByDest[dest] ?? 0
            if available < required { return (dest, available, required) }
        }
        return nil
    }

    /// A Stop during the preparation ends the run before it writes into a roll folder.
    /// Loose files have none: they end as a stopped copy.
    private func throwIfStopped(rollRoots: [String]) throws {
        if stopRequested, !rollRoots.isEmpty { throw CancellationError() }
    }

    /// Run the fan-out copy. Every source is expanded into one ordered list of
    /// files; the copy task group keeps up to one file in flight per distinct
    /// source drive (`distinctSourceDriveCount`), each file read once and
    /// broadcast to the destinations that need it. A single serial verify lane
    /// checks file N while file N+1 copies.
    func run() async throws -> [DestResult] {
        guard !config.destinations.isEmpty else { throw Error.noDestinations }
        guard !config.sources.isEmpty else { throw Error.sourceNotFound("(empty)") }
        driveWatch.start()
        defer { driveWatch.stop() }
        let promise = UUID()
        spacePromise = promise
        defer { SpacePromises.shared.end(promise) }

        runPlan = RunPlan()
        folderDates.reset()
        sourceReads.reset(roots: config.sources)
        rollFolderByDestRoot.removeAll()
        ledgerAtStart.removeAll()
        wildcardedRollFolders.removeAll()
        untouchedByRollFolder.removeAll()
        offNamesByRollFolder.removeAll()
        verifiedNamesByRollFolder.removeAll()
        rehashedNamesByRollFolder.removeAll()
        keptUnverifiedByRollFolder.removeAll()
        notRereadAtStart.removeAll()
        notRereadAddedByRollFolder.removeAll()
        notRereadClearedByRollFolder.removeAll()
        notRereadFailedByRollFolder.removeAll()
        sampledByRollFolder.removeAll()
        sampledUnreadable.removeAll()
        sampledNowByRollFolder.removeAll()
        readInFullByRollFolder.removeAll()
        sampledSkipsByDest.removeAll()
        sampledOnDisk.removeAll()
        escalatedSources.removeAll()
        acceptedOnOneReadByRoot.removeAll()
        sawDoubtfulCopy = false
        // Also when the run throws before the verify lane.
        defer { listUnprovenOfFailingCards() }
        inscribedByDestRoot.removeAll()
        completedFilesByDest.removeAll()
        verifiedFilesByDest.removeAll()
        verifiedBytesByDest.removeAll()
        verifyInFlightByDest.removeAll()
        finalizedBytesByDest.removeAll()
        copyDoneByDest.removeAll()
        combinedSamplesByDest.removeAll()
        copySamplesByDest.removeAll()
        etaEmitByDest.removeAll()
        etaSmoothedThroughputByDest.removeAll()

        IOPerfProbe.shared.begin()
        defer { IOPerfProbe.shared.logSummary() }

        // Held for the whole run, including the verify tail. `defer` so a cancel, a
        // throw, or an early return cannot strand the assertion and leave the Mac
        // permanently awake.
        PowerAssertion.shared.acquire()
        defer { PowerAssertion.shared.release() }

        let destURLs = config.destinations.map { URL(fileURLWithPath: $0.destPath) }

        let destInfos = config.destinations.map { DriveSpeedClassifier.info(for: $0.destPath) }
        let slowest = DriveSpeedClassifier.slowestDestClass(destInfos)
        let chunkSz = Constants.chunkBytes(forSlowestDest: slowest)
        let ringCapBytes = Constants.ringCapBytesPerDest()
        let channelCapacity = max(2, ringCapBytes / max(1, chunkSz))

        // Validate roots up-front so caller gets a clear sourceNotFound error.
        let fmPre = FileManager.default
        for path in config.sources {
            guard fmPre.fileExists(atPath: path) else {
                sourceReads.record(root: path) { $0.disconnected = true }
                throw Error.sourceNotFound(path)
            }
        }

        // A destination inside a source folder would back the card up onto itself.
        for path in config.sources {
            if let dest = config.destinations.first(where: {
                SelfCopyValidator.isInside($0.destPath, sourceFolder: path)
            }) {
                throw Error.destinationInsideSource(destPath: dest.destPath, sourcePath: path)
            }
        }

        // Expand every source root into its constituent files. A flat-file root
        // yields one PlannedFile with relPath == "" and rootName == basename.
        // A directory root yields one PlannedFile per regular file under it.
        let enumResult = await FileEnumerator.enumerateFiles(sources: config.sources, preset: config.organizationPreset)
        let entries = enumResult.entries

        if !enumResult.unreadable.isEmpty {
            if let handler = config.unreadableHandler {
                guard await handler(enumResult.unreadable) else { throw CancellationError() }
            } else {
                let listed = enumResult.unreadable.prefix(5).joined(separator: listSeparator)
                for path in config.sources where !fmPre.fileExists(atPath: path) {
                    sourceReads.record(root: path) { $0.disconnected = true }
                }
                throw Error.sourceReadFailed(
                    LF("Cannot copy %@: %@", LeftOutItem.count(enumResult.unreadable), listed))
            }
        }

        guard !entries.isEmpty else {
            if !enumResult.filteredOutSources.isEmpty {
                throw Error.filtersKeepNothing(enumResult.filteredOutSources.map { ($0 as NSString).lastPathComponent })
            }
            throw Error.sourceReadFailed(config.sources.first ?? "")
        }
        // A card that gave no file would be announced as backed up with the others.
        let cardsWithFiles = Set(entries.map(\.sourceRoot))
        var emptyCards: [String] = []
        for path in config.sources
        where !cardsWithFiles.contains(path) && !enumResult.filteredOutSources.contains(path) {
            let unreadable = enumResult.unreadable.contains { item in
                // A link is judged by the folder it sits in, not by where it leads.
                let place = LeftOutItem.isLink(item)
                    ? (String(item.dropLast(LeftOutItem.linkMark.count)) as NSString).deletingLastPathComponent
                    : item
                return SelfCopyValidator.isInside(place, sourceFolder: path)
            }
            if unreadable { continue }
            guard fmPre.fileExists(atPath: path) else {
                sourceReads.record(root: path) { $0.disconnected = true }
                throw Error.sourceNotFound(path)
            }
            emptyCards.append((path as NSString).lastPathComponent)
        }
        // Reaching here with unreadable items means the user chose to go on without
        // them: the card is then not fully covered, and the run can never seal it.
        runPlan = RunPlan(
            files: entries.map {
                PlannedSourceFile(
                    sourcePath: PlannedSourceFile.proofKey($0.sourcePath),
                    rootPath: $0.sourceRoot, relPath: $0.relativePath,
                    size: $0.logicalSize, modified: $0.modified,
                    isDirectoryRoot: $0.sourceIsDirectory)
            },
            ignoredUnreadable: enumResult.unreadable,
            leftOutByFilters: enumResult.leftOutByFilters)

        // Wall-clock start: speed and ETA.
        let clockStart = Date()
        // The date used for organization-template path resolution, one for the whole run
        // so the resume presence-check and the actual copy agree.
        let jobStartTime = config.runDate ?? clockStart

        // Distinct DIRECTORY roots that share a basename would otherwise collapse to one
        // roll folder + one ascmhl/ (two cards conflated). Assign a unique name per such
        // root. Flat-file roots keep their basename — disambiguation is folder-only, so
        // file names are never mangled (same-named flat files are handled by dup detection).
        let dirSourceRoots = Array(Set(entries.filter { $0.sourceIsDirectory }.map { $0.sourceRoot }))
        let inRunRollNames = Self.disambiguatedRootNames(sourceRoots: dirSourceRoots, overrides: config.rollNames)
        // Cross-run: when a same-named roll already exists at a destination from a prior
        // run, decide resume (same card) vs a fresh "-N" roll (different card) using the
        // source volume UUID, optionally confirmed by the rollIdentityHandler.
        let rollNameByRoot = await resolveCrossRunRollNames(
            inRunNames: inRunRollNames, dirSourceRoots: dirSourceRoots, jobStartTime: jobStartTime)
        try throwIfStopped(rollRoots: dirSourceRoots)
        let allPlannedFiles: [PlannedFile] = entries.map { entry in
            let base = (entry.sourceRoot as NSString).lastPathComponent
            let rootName = entry.sourceIsDirectory ? (rollNameByRoot[entry.sourceRoot] ?? base) : base
            return PlannedFile(
                rootPath: entry.sourceRoot,
                rootName: rootName,
                rootId: (entry.sourceRoot as NSString).standardizingPath,
                absPath: entry.sourcePath,
                relPath: entry.sourceIsDirectory ? entry.relativePath : "",
                size: entry.allocatedSize,
                logicalSize: entry.logicalSize,
                modified: entry.modified
            )
        }

        // Self-copy preflight: a folder already sitting in the destination resolves to its
        // own path there. Skip would then "verify" each file against itself and announce a
        // copy that does not exist. Before anything touches the roll folder: it is the source.
        let firstFileByRoot = Dictionary(allPlannedFiles.map { ($0.rootPath, $0) }, uniquingKeysWith: { a, _ in a })
        for dest in config.destinations {
            func target(_ f: PlannedFile) -> String {
                Self.resolveDestFilePath(
                    destRoot: dest.destPath, rootName: f.rootName, rootPath: f.rootPath,
                    relPath: f.relPath, preset: config.organizationPreset,
                    copyFolderContents: config.copyFolderContents, date: jobStartTime,
                    metadata: config.shootMetadata, mediaKind: mediaKind(forRoot: f.rootPath),
                    rollNameIsAssigned: isAssignedRoll(f.rootPath))
            }
            let overlapping = Set(firstFileByRoot.values.filter { f in
                let t = target(f)
                let top = f.relPath.isEmpty ? t : String(t.dropLast(f.relPath.count + 1))
                return SelfCopyValidator.treesOverlap(top, sources: config.sources)
            }.map(\.rootPath))
            guard !overlapping.isEmpty else { continue }
            let clashes = SelfCopyValidator.filesOntoASource(
                targets: allPlannedFiles.filter { overlapping.contains($0.rootPath) }.map(target),
                sourceFiles: allPlannedFiles.map(\.absPath), destRoot: dest.destPath)
            if !clashes.isEmpty { throw Error.sourceAlreadyAtDestination(clashes) }
        }

        var flatRollFiles: [String: [String]] = [:]
        var plannedRollFiles: [String: [String]] = [:]
        var planBySource: [String: (root: String, name: String)] = [:]
        for f in allPlannedFiles {
            let name = f.relPath.isEmpty ? (f.absPath as NSString).lastPathComponent : f.relPath
            plannedRollFiles[f.rootPath, default: []].append(name)
            planBySource[f.absPath] = (f.rootPath, name)
        }
        for f in allPlannedFiles where !f.relPath.isEmpty && Self.isFlatRoll(
            rootName: f.rootName, rootPath: f.rootPath,
            copyFolderContents: config.copyFolderContents, rollNameIsAssigned: isAssignedRoll(f.rootPath)) {
            flatRollFiles[f.rootPath, default: []].append(f.relPath)
        }
        let leftOutCards = enumResult.filteredOutSources.filter {
            var isDir: ObjCBool = false
            return fmPre.fileExists(atPath: $0, isDirectory: &isDir) && isDir.boolValue
        }.map { ($0 as NSString).lastPathComponent }
        var builders: [String: DestResultBuilder] = [:]
        for dest in config.destinations {
            builders[dest.destPath] = DestResultBuilder(
                destPath: dest.destPath,
                displayName: dest.displayName,
                verifyMode: dest.verifyMode
            )
            builders[dest.destPath]?.flatRollFiles = flatRollFiles
            builders[dest.destPath]?.plannedRollFiles = plannedRollFiles
            for card in emptyCards {
                builders[dest.destPath]?.addHistoryNote(
                    LF("No file was found on %@: nothing of it was backed up. If it should hold clips, check the card before you format it.", String(describing: card)))
            }
            for card in leftOutCards {
                builders[dest.destPath]?.addHistoryNote(
                    LF("Nothing of %@ was copied: the include and exclude patterns leave out all its files.", String(describing: card)))
            }
        }

        // A directory root's own ASC MHL history (never planned as media, see
        // FileEnumerator): loaded once, continued at seal where it can be trusted.
        var cardHistoryByRoot: [String: CardHistory] = [:]
        var cardHistoryRefusedRoots: Set<String> = []
        var cardGenerationNamesByRoot: [String: Set<String>] = [:]
        for root in dirSourceRoots {
            let url = URL(fileURLWithPath: root)
            cardGenerationNamesByRoot[root] = CardHistory.generationNames(sourceRoot: url)
            switch CardHistory.load(sourceRoot: url) {
            case .none: break
            case .loaded(let history): cardHistoryByRoot[root] = history
            case .refused(let reason):
                cardHistoryRefusedRoots.insert(root)
                let note = CardHistoryPlanner.note(root: root, reason: reason)
                DebugLog.warn(note)
                for dest in config.destinations { builders[dest.destPath]?.addHistoryNote(note) }
            }
        }

        // Resume skip: a file already recorded in EVERY destination's hash list
        // AND still present on disk there is not recopied (see `loadManifestEntries`).
        // The presence check re-copies a file that was recorded but is
        // missing (e.g. deleted by the user). `forceRecopy` skips all of this.
        let allRootNames = Set(allPlannedFiles.map { $0.rootName })
        let directoryRoots: Set<String> = Set(allPlannedFiles.filter { !$0.relPath.isEmpty }.map { $0.rootName })
        func rootPath(for rootName: String) -> String {
            allPlannedFiles.first(where: { $0.rootName == rootName })?.rootPath ?? rootName
        }
        func rollFolder(of root: String, at dest: DestWriter.Config) -> String {
            let path = rootPath(for: root)
            return Self.resolveRollFolder(
                destRoot: dest.destPath, rootName: root, rootPath: path,
                isDirectoryRoot: directoryRoots.contains(root),
                preset: config.organizationPreset, copyFolderContents: config.copyFolderContents,
                date: jobStartTime, metadata: config.shootMetadata,
                mediaKind: mediaKind(forRoot: path), rollNameIsAssigned: isAssignedRoll(path))
        }
        // Before the lists are read: another run may be adding to them.
        let claim = UUID()
        let rollFolders = Set(config.destinations.flatMap { dest in allRootNames.map { rollFolder(of: $0, at: dest) } })
        if let busy = RollFoldersInUse.shared.claim(rollFolders, for: claim) { throw Error.rollFolderBusy(busy) }
        defer { RollFoldersInUse.shared.release(claim) }

        var existingMHLByDest: [String: [String: [(fileName: String, hash: String, size: Int64, mtime: Int64?)]]] = [:]
        // Every entry of the same manifests (any algorithm), carried into the new one.
        var carriedMHLByDest: [String: [String: [MHLEntry]]] = [:]
        // Directory roll folders get a recursive sweep (copy writes temps into their
        // subtrees). A flat-file root's "roll folder" is the dest root (or a dated preset
        // folder), so recursing it would re-walk the whole volume — the exact cost this
        // scoping removed. Give those a shallow pass alongside the dest roots instead.
        var recursiveRollFolders = Set<String>()
        var shallowFolders = Set<String>()
        for dest in config.destinations {
            var byRoot: [String: [(fileName: String, hash: String, size: Int64, mtime: Int64?)]] = [:]
            for root in allRootNames {
                let rf = rollFolder(of: root, at: dest)
                let rp = rootPath(for: root)
                let flat = directoryRoots.contains(root) && Self.isFlatRoll(
                    rootName: root, rootPath: rp, copyFolderContents: config.copyFolderContents,
                    rollNameIsAssigned: isAssignedRoll(rp))
                if flat {
                    // A flat roll's folder is the destination (or preset) folder: sweep
                    // only the top-level folders this card writes into, not the volume.
                    shallowFolders.insert(rf)
                    for f in allPlannedFiles where f.rootName == root {
                        let comps = f.relPath.split(separator: "/", maxSplits: 1)
                        if comps.count == 2 {
                            recursiveRollFolders.insert((rf as NSString).appendingPathComponent(String(comps[0])))
                        }
                    }
                } else if directoryRoots.contains(root) {
                    recursiveRollFolders.insert(rf)
                } else {
                    shallowFolders.insert(rf)
                }
                // Before the fix, a flat roll's ascmhl/ sat one folder too deep, in the
                // roll folder it never had: read it (never move it) so that roll resumes.
                let legacyFlat: String? = flat ? Self.resolveDestFilePath(
                    destRoot: dest.destPath, rootName: root, rootPath: rp, relPath: "",
                    preset: config.organizationPreset, copyFolderContents: config.copyFolderContents,
                    date: jobStartTime, metadata: config.shootMetadata,
                    mediaKind: mediaKind(forRoot: rp), rollNameIsAssigned: isAssignedRoll(rp)) : nil
                let manifest = Self.loadManifestEntries(
                    destPath: dest.destPath, rootName: root, rollFolder: rf, legacyFlatRollFolder: legacyFlat,
                    ignoring: directoryRoots.contains(root) ? (cardGenerationNamesByRoot[rp] ?? []) : [])
                carriedMHLByDest[dest.destPath, default: [:]][root] = manifest
                byRoot[root] = Self.resumeEntries(manifest)
                rollFolderByDestRoot[dest.destPath, default: [:]][root] = rf
                if ledgerAtStart[rf] == nil { ledgerAtStart[rf] = UnverifiedLedger.load(rollFolder: rf) }
                if notRereadAtStart[rf] == nil { notRereadAtStart[rf] = NotRereadLedger.load(rollFolder: rf) }
                if sampledByRollFolder[rf] == nil {
                    let listed = SampledLedger.load(rollFolder: rf)
                    sampledByRollFolder[rf] = listed ?? []
                    if listed == nil { sampledUnreadable.insert(rf) }
                }
                if sampledUnreadable.contains(rf) {
                    sampledByRollFolder[rf]?.formUnion((byRoot[root] ?? []).map(\.fileName))
                }
                if let legacyFlat {
                    // Files a Verification-Off run wrote stay untrusted, wherever the old
                    // roll kept its ledger (carried into the new one at the end of the run).
                    let old = UnverifiedLedger.load(rollFolder: legacyFlat)
                    ledgerAtStart[rf]?.names.formUnion(old.names)
                    ledgerAtStart[rf]?.damaged.formUnion(old.damaged)
                    if old.allUnverified { ledgerAtStart[rf]?.allUnverified = true }
                    // Same for the files kept without a second card read.
                    let oldNotReread = NotRereadLedger.load(rollFolder: legacyFlat)
                    notRereadAtStart[rf]?.names.formUnion(oldNotReread.names)
                    if oldNotReread.all { notRereadAtStart[rf]?.all = true }
                }
            }
            existingMHLByDest[dest.destPath] = byRoot
            let planned = rollFolderByDestRoot[dest.destPath] ?? [:]
            builders[dest.destPath]?.plannedRollFolders = rollNameByRoot.compactMapValues { planned[$0] }
            for f in allPlannedFiles where f.relPath.isEmpty {
                builders[dest.destPath]?.plannedLooseFolders[f.rootPath] = planned[f.rootName]
            }
        }

        // Remove crash-leftover temp files now that roll folders are known. Scoped to
        // this job's directory roll folders (recursive) + a shallow pass on each dest root
        // and flat-file parent — not a full-volume walk, which on a populated SSD
        // dominated the "Preparing" phase.
        sawDoubtfulCopy = await OrphanCleaner.shared.cleanOrphans(
            rollFolders: recursiveRollFolders.map { URL(fileURLWithPath: $0) },
            destRoots: destURLs + shallowFolders.map { URL(fileURLWithPath: $0) })
        func plannedSourceName(_ f: PlannedFile) -> String {
            f.relPath.isEmpty ? (f.absPath as NSString).lastPathComponent : f.relPath
        }
        // Per-destination resume: a file already recorded AND present at a given
        // destination is skipped FOR THAT DESTINATION only; it is still copied to any
        // destination missing it. `forceRecopy` needs everything everywhere.
        // A skip needs: the manifest entry; the destination file present with the
        // source's byte count; the recorded size and date matching the source. A file with
        // another date is hashed on the card: same hash → skip, other
        // hash → conflict. One same whole-hour shift for the whole card is not another date
        // (`CardFingerprint.cardClockShift`). `reVerifyExistingOnResume` adds a full
        // re-hash of the source and of each copy: a damaged copy is copied again. A file a Verification-Off run wrote is listed in the
        // unverified ledger: a verified run re-hashes it at the destination against the
        // manifest and recopies it on a mismatch, so a skip never rests on a hash nobody
        // compared. Skipped files that pass count as proven in this run's result.
        var trustedSkipPathsByDest: [String: Set<String>] = [:]
        // Manifested destination files the source no longer matches (other size or
        // other hash): rewriting them would destroy the backed-up file, so they go to
        // the conflict pre-flight like an unmanifested homonym. A reused card whose
        // clips restart at C0001 lands here.
        var changedManifestedPaths = Set<String>()
        // Flat rolls ("Copy folder contents only") of different cards share one folder
        // and one manifest, so an entry with this path and size may be another card's
        // clip. It proves THIS card's file when the source keeps the recorded
        // modification date; otherwise (no date, other date: other card, or the same
        // card after a time-zone shift on FAT/exFAT) the source is hashed: same hash →
        // skip as usual, other hash → conflict, never proved on the wrong bytes.
        let sourceMtimeByPath: [String: Int64] = Dictionary(
            entries.map { ($0.sourcePath, $0.modified) }, uniquingKeysWith: { a, _ in a })
        func isFlat(_ f: PlannedFile) -> Bool {
            !f.relPath.isEmpty && Self.isFlatRoll(
                rootName: f.rootName, rootPath: f.rootPath,
                copyFolderContents: config.copyFolderContents,
                rollNameIsAssigned: isAssignedRoll(f.rootPath))
        }
        // For clips copied beside another file under a counter name: the styles to look for,
        // and the names that belong to a clip of this run (never a numbered copy).
        let counterStyles = [config.duplicateCounterTemplate, "_001"]
        let plannedNames = Set(allPlannedFiles.map { TakenNames.key(plannedSourceName($0)) })
        // A Stop during one of these reads ends the run as cancelled: a file nobody finished
        // checking is neither "already there" nor to be copied. Nil: the file cannot be read.
        let isStopped: @Sendable () -> Bool = { [config] in
            config.shouldCancel?() == true || config.shouldAbandonVerify?() == true
        }
        @Sendable func resumeHash(_ path: String, _ perfKey: String, sourceRoot: String? = nil) async throws -> String? {
            do {
                return try await Self.rereadHashDetached(
                    url: URL(fileURLWithPath: path), chunkSz: 8 * 1024 * 1024, dropCache: true, perfKey: perfKey,
                    sourceReads: sourceRoot == nil ? nil : sourceReads, sourceRoot: sourceRoot ?? "",
                    shouldCancel: isStopped)
            } catch is CancellationError where isStopped() {
                throw CancellationError()
            } catch {
                return nil
            }
        }
        @Sendable func copyHash(_ path: String) async throws -> String? {
            try await resumeHash(path, "resume re-verify copy")
        }
        func copyPath(of f: PlannedFile, at dest: DestWriter.Config) -> String {
            Self.resolveDestFilePath(
                destRoot: dest.destPath, rootName: f.rootName, rootPath: f.rootPath,
                relPath: f.relPath, preset: config.organizationPreset,
                copyFolderContents: config.copyFolderContents, date: jobStartTime,
                metadata: config.shootMetadata, mediaKind: mediaKind(forRoot: f.rootPath),
                rollNameIsAssigned: isAssignedRoll(f.rootPath))
        }
        typealias Recorded = (fileName: String, hash: String, size: Int64, mtime: Int64?)
        // By name: an image sequence has thousands of files to look up.
        var recordedByName: [String: [String: [String: Recorded]]] = [:]
        // Entries no planned file has the name of, where a numbered copy may be.
        var otherEntries: [String: [String: [Recorded]]] = [:]
        for (destPath, byRoot) in existingMHLByDest {
            for (rootName, entries) in byRoot {
                recordedByName[destPath, default: [:]][rootName] = Dictionary(
                    entries.map { ($0.fileName, $0) }, uniquingKeysWith: { a, _ in a })
            }
        }
        var clockShiftByDestRoot: [String: [String: Int64]] = [:]
        let filesByRoot = Dictionary(grouping: allPlannedFiles, by: \.rootPath)
        for dest in config.destinations {
            for (root, files) in filesByRoot {
                let recorded = recordedByName[dest.destPath]?[files[0].rootName] ?? [:]
                clockShiftByDestRoot[dest.destPath, default: [:]][root] = CardFingerprint.cardClockShift(
                    files.compactMap { f in
                        guard let e = recorded[plannedSourceName(f)], let then = e.mtime,
                              let now = sourceMtimeByPath[f.absPath],
                              e.size == 0 || e.size == f.logicalSize || e.size == f.size else { return nil }
                        return (then, now)
                    })
            }
        }
        func destsNeeding(_ f: PlannedFile) async throws -> [DestWriter.Config] {
            try throwIfStopped(rollRoots: dirSourceRoots)
            let name = plannedSourceName(f)
            var sourceHashForReverify: String?
            var sourceUnreadable = false
            /// Is the source file the clip that `recorded` lists for the copy at `path`?
            /// The card is read, once for all destinations, only when size and date do not say.
            func isRecordedClip(_ recorded: (fileName: String, hash: String, size: Int64, mtime: Int64?),
                                at path: String, dest: DestWriter.Config) async throws -> Bool {
                if let then = recorded.mtime, let now = sourceMtimeByPath[f.absPath],
                   now == then || now - then == clockShiftByDestRoot[dest.destPath]?[f.rootPath] {
                    if recorded.size != 0, recorded.size == f.logicalSize || recorded.size == f.size { return true }
                    // A simple list records no size: the copy on disk gives it.
                    if recorded.size == 0, Self.fileByteCount(atPath: path) == f.logicalSize { return true }
                }
                if sourceHashForReverify == nil, !sourceUnreadable {
                    sourceHashForReverify = try await resumeHash(
                        f.absPath, "replaced clip check", sourceRoot: f.rootPath)
                    sourceUnreadable = sourceHashForReverify == nil
                }
                return sourceHashForReverify?.lowercased() == recorded.hash.lowercased()
            }
            if config.forceRecopy {
                // Re-copy everything, but a backed-up file that is another clip is still
                // not ours to replace without asking.
                for dest in config.destinations {
                    guard let recorded = recordedByName[dest.destPath]?[f.rootName]?[name] else { continue }
                    let target = copyPath(of: f, at: dest)
                    guard FileManager.default.fileExists(atPath: target) else { continue }
                    if recorded.size == 0 || recorded.size == f.logicalSize || recorded.size == f.size,
                       try await isRecordedClip(recorded, at: target, dest: dest) { continue }
                    changedManifestedPaths.insert(target)
                }
                return config.destinations
            }
            let proofKey = PlannedSourceFile.proofKey(f.absPath)
            var copyHashByPath: [String: String?] = [:]
            if config.reVerifyExistingOnResume {
                // The card and every copy at once: they are on different drives.
                let copies = config.destinations.compactMap { dest -> String? in
                    guard recordedByName[dest.destPath]?[f.rootName]?[name] != nil
                    else { return nil }
                    let path = copyPath(of: f, at: dest)
                    return Self.fileByteCount(atPath: path) == f.logicalSize ? path : nil
                }
                try await withThrowingTaskGroup(of: (String?, String?).self) { group in
                    group.addTask { (nil, try await resumeHash(f.absPath, "resume re-verify", sourceRoot: f.rootPath)) }
                    for path in copies { group.addTask { (path, try await copyHash(path)) } }
                    for try await (path, hash) in group {
                        // Unchanged resume semantics: an unreadable source has no hash
                        // and is therefore re-copied.
                        if let path { copyHashByPath[path] = .some(hash) } else { sourceHashForReverify = hash }
                    }
                }
            }
            // A file Fast kept while the card failed its second read: read it from the
            // card once (for every destination) before trusting the skip.
            var cardReread: String?? = nil
            var needed: [DestWriter.Config] = []
            // Skipped as trusted although the card was not read (unless a later
            // destination has it read below).
            var trustedUnread: [AcceptedOnOneRead] = []
            var sampled: [(destPath: String, rollFolder: String, name: String, hash: String)] = []
            for dest in config.destinations {
                let target = copyPath(of: f, at: dest)

                /// Is `path`, recorded as `recorded`, this source file's backup?
                /// `checkDate`: the entry may be another clip's, so its name and size are
                /// not enough (flat roll, numbered name).
                func compare(_ recorded: (fileName: String, hash: String, size: Int64, mtime: Int64?),
                             at path: String, checkDate: Bool) async throws -> RecordedCopy {
                    // Missing → copy.
                    guard let destSize = Self.fileByteCount(atPath: path) else { return .copyAgain }
                    // A manifest written before FilmCan recorded logical sizes holds the ALLOCATED
                    // size. Accept either so an upgrade does not trigger a full re-copy.
                    if recorded.size != 0, recorded.size != f.logicalSize, recorded.size != f.size {
                        return .otherContent
                    }
                    if checkDate, recorded.mtime == nil || recorded.mtime != sourceMtimeByPath[f.absPath] {
                        // No hash to read for a numbered file that has another length.
                        if destSize != f.logicalSize, path != target { return .copyAgain }
                        if sourceHashForReverify == nil {
                            sourceHashForReverify = try await resumeHash(
                                f.absPath, "flat roll identity check", sourceRoot: f.rootPath)
                        }
                        // Unreadable source: maybe other content, so never over the listed
                        // file without asking.
                        guard let sourceHash = sourceHashForReverify else {
                            return path == target ? .otherContent : .copyAgain
                        }
                        if sourceHash.lowercased() != recorded.hash.lowercased() { return .otherContent }
                    }
                    // The destination file must be as long as the source (also covers a
                    // simple hash list, which records no size). A truncated or padded file
                    // is recopied, not skipped on its name alone.
                    if destSize != f.logicalSize {
                        // A numbered copy is never written over: nothing to check.
                        guard path == target else { return .copyAgain }
                        // Only a cut-off copy of the clip the list recorded is replaced unasked:
                        // any other content under that name was changed there.
                        guard try await isRecordedClip(recorded, at: path, dest: dest),
                              destSize < f.logicalSize,
                              try await Self.isBeginning(of: f.absPath, copy: path, sourceReads: sourceReads,
                                                         sourceRoot: f.rootPath, shouldCancel: isStopped)
                        else { return .otherContent }
                        return .copyAgain
                    }
                    let sameDate: Bool = {
                        // Lists written before 1.3.1 record no date: nothing to compare.
                        guard let then = recorded.mtime, let now = sourceMtimeByPath[f.absPath] else { return true }
                        return now == then || now - then == clockShiftByDestRoot[dest.destPath]?[f.rootPath]
                    }()
                    if !checkDate, !sameDate, sourceHashForReverify == nil {
                        sourceHashForReverify = try await resumeHash(
                            f.absPath, "resume other date", sourceRoot: f.rootPath)
                    }
                    if config.reVerifyExistingOnResume || (!checkDate && !sameDate),
                       sourceHashForReverify?.lowercased() != recorded.hash.lowercased() {
                        // The source no longer hashes to what was backed up. With another
                        // date it may not, and unreadable does not mean unchanged: ask.
                        return sourceHashForReverify != nil || !sameDate ? .otherContent : .copyAgain
                    }
                    if config.reVerifyExistingOnResume {
                        if copyHashByPath[path] == nil { copyHashByPath[path] = .some(try await copyHash(path)) }
                        if (copyHashByPath[path] ?? nil)?.lowercased() != recorded.hash.lowercased() {
                            DebugLog.warn("\(path) is damaged or unreadable: copied again")
                            return .copyAgain
                        }
                    }
                    return .same
                }

                let verifying = Self.isVerifying(dest, config)
                let rollFolder = rollFolderByDestRoot[dest.destPath]?[f.rootName] ?? ""
                /// Listed as unverified or damaged: its list entry is not trusted unread.
                /// A copy found damaged is re-hashed even with Verification Off.
                func mustRehash(_ entry: (fileName: String, hash: String, size: Int64, mtime: Int64?)) -> Bool {
                    guard let ledger = ledgerAtStart[rollFolder] else { return false }
                    return verifying ? ledger.contains(entry.fileName) : ledger.damaged.contains(entry.fileName)
                }
                func matchesList(_ entry: (fileName: String, hash: String, size: Int64, mtime: Int64?),
                                 at path: String) async throws -> Bool {
                    if copyHashByPath[path] == nil { copyHashByPath[path] = .some(try await resumeHash(path, "resume re-hash")) }
                    return (copyHashByPath[path] ?? nil)?.lowercased() == entry.hash.lowercased()
                }

                var found: (entry: (fileName: String, hash: String, size: Int64, mtime: Int64?), path: String)?
                let own = recordedByName[dest.destPath]?[f.rootName]?[name]
                var verdict = RecordedCopy.otherContent   // not recorded under its own name
                if let own {
                    verdict = try await compare(own, at: target, checkDate: isFlat(f))
                    if verdict == .same { found = (own, target) }
                }
                // Another file holds the clip's name there: an earlier run may have put the
                // clip beside it under a counter name ("C1_001.MOV").
                if verdict == .otherContent, existingMHLByDest[dest.destPath]?[f.rootName]?.isEmpty == false,
                   FileManager.default.fileExists(atPath: target) {
                    if otherEntries[dest.destPath]?[f.rootName] == nil {
                        otherEntries[dest.destPath, default: [:]][f.rootName] = existingMHLByDest[dest.destPath]?[f.rootName]?
                            .filter { !plannedNames.contains(TakenNames.key($0.fileName)) } ?? []
                    }
                    let folder = (target as NSString).deletingLastPathComponent
                    for entry in otherEntries[dest.destPath]?[f.rootName] ?? []
                    where DestWriter.isCounterName(entry.fileName, of: name, styles: counterStyles) {
                        let path = (folder as NSString).appendingPathComponent(
                            (entry.fileName as NSString).lastPathComponent)
                        guard try await compare(entry, at: path, checkDate: true) == .same else { continue }
                        // A damaged one is not the clip: the file that holds the clip's own
                        // name stays another clip, never written over without asking.
                        if mustRehash(entry), try await !matchesList(entry, at: path) { continue }
                        found = (entry, path); break
                    }
                }
                guard let (recorded, path) = found else {
                    if own != nil, verdict == .otherContent { changedManifestedPaths.insert(target) }
                    needed.append(dest); continue
                }
                builders[dest.destPath]?.recordHeldName(recorded.fileName, insteadOf: name, root: f.rootPath)
                if mustRehash(recorded) {
                    // Unreadable → no hash → recopied (resume semantics unchanged).
                    guard try await matchesList(recorded, at: path) else { needed.append(dest); continue }
                    rehashedNamesByRollFolder[rollFolder, default: []].insert(recorded.fileName)
                }
                if verifying {
                    var clearedByReread = false
                    // Written unchecked: the card was read once, and a copy matching its
                    // list says nothing about that read.
                    let readOnce = ledgerAtStart[rollFolder].map {
                        $0.allUnverified || $0.names.contains(recorded.fileName)
                    } ?? false
                    if readOnce || notRereadAtStart[rollFolder]?.contains(recorded.fileName) == true {
                        if cardReread == nil {
                            if let sourceHashForReverify {
                                cardReread = .some(sourceHashForReverify)
                            } else {
                                cardReread = .some(try await resumeHash(
                                    f.absPath, "card re-read", sourceRoot: f.rootPath))
                            }
                        }
                        let again = cardReread ?? nil
                        guard let again, again.lowercased() == recorded.hash.lowercased() else {
                            // Skipped (the copy matches its manifest), never proven.
                            notRereadFailedByRollFolder[rollFolder, default: []].insert(recorded.fileName)
                            // This run clears the unverified mark: list it for the next one now.
                            if readOnce {
                                recordNotReread(destPath: dest.destPath, rootName: f.rootName,
                                                name: recorded.fileName)
                            }
                            if again == nil {
                                builders[dest.destPath]?.sourceNotRereadFiles.append(name)
                            } else {
                                let note = LF("%@ reads differently on the card than the backed-up copy: the card is not sealed. To copy it again, turn on “Force re-copy” and run the backup again.", String(describing: name))
                                DebugLog.error(note)
                                builders[dest.destPath]?.addHistoryError(note, root: f.rootPath)
                            }
                            continue
                        }
                        notRereadClearedByRollFolder[rollFolder, default: []].insert(recorded.fileName)
                        readInFullByRollFolder[rollFolder, default: []].insert(recorded.fileName)
                        clearedByReread = true
                    }
                    trustedSkipPathsByDest[dest.destPath, default: []].insert(proofKey)
                    if !clearedByReread {
                        trustedUnread.append(AcceptedOnOneRead(
                            destPath: dest.destPath, rootName: f.rootName, name: recorded.fileName))
                        if sampledByRollFolder[rollFolder]?.contains(recorded.fileName) == true {
                            sampled.append((dest.destPath, rollFolder, recorded.fileName, recorded.hash.lowercased()))
                        }
                    }
                }
            }
            if !sampled.isEmpty {
                // Read in full just now for another reason: that is the second read.
                let cardHash = (sourceHashForReverify ?? (cardReread ?? nil))?.lowercased()
                for s in sampled {
                    if cardHash == s.hash {
                        readInFullByRollFolder[s.rollFolder, default: []].insert(s.name)
                    } else if config.verifyMode == .paranoid {
                        sampledSkipsByDest[s.destPath, default: [:]][proofKey] = (s.rollFolder, s.name, s.hash)
                    }
                }
            }
            if sourceHashForReverify == nil, !trustedUnread.isEmpty {
                acceptedOnOneReadByRoot[f.rootPath, default: []] += trustedUnread
            }
            return needed
        }

        // Duplicate-source preflight: two DIRECTORY sources that STILL resolve to the
        // same destination roll folder after disambiguation would merge their contents.
        // Basename collisions (two cards named "DJI") are auto-resolved above — including
        // in `copyFolderContents` mode, where a disambiguated duplicate is folded under
        // its unique name instead of dumped flat — so this only fires for genuinely
        // unresolvable merges (e.g. a preset folder template that collapses two
        // distinct-basename sources to one path). Flat-file sources are excluded.
        // The card's own path, not its roll folder: flat rolls ("Copy folder contents
        // only") share one roll folder by design; their files collide per path instead.
        let resolvedRootsForCollision = rollNameByRoot.map { (src, name) in
            Self.resolveDestFilePath(
                destRoot: config.destinations.first?.destPath ?? "",
                rootName: name, rootPath: src, relPath: "",
                preset: config.organizationPreset,
                copyFolderContents: config.copyFolderContents,
                date: jobStartTime, metadata: config.shootMetadata,
                mediaKind: mediaKind(forRoot: src), rollNameIsAssigned: isAssignedRoll(src))
        }
        let nameCollisions = SourceCollisionValidator.collisions(resolvedRoots: resolvedRootsForCollision)
        if !nameCollisions.isEmpty { throw Error.duplicateSourceNames(nameCollisions) }

        // Target-path preflight: every planned file must land on its own path at every
        // destination. Two sources in "copy folder contents" mode with a common relative
        // path, or two loose files with one name, would otherwise write the same file
        // twice — the second over the first, after its verification.
        for dest in config.destinations {
            let targets = allPlannedFiles.map { f in
                (source: f.absPath, target: Self.resolveDestFilePath(
                    destRoot: dest.destPath, rootName: f.rootName, rootPath: f.rootPath,
                    relPath: f.relPath, preset: config.organizationPreset,
                    copyFolderContents: config.copyFolderContents, date: jobStartTime,
                    metadata: config.shootMetadata, mediaKind: mediaKind(forRoot: f.rootPath),
                    rollNameIsAssigned: isAssignedRoll(f.rootPath)))
            }
            let clashes = TargetPathValidator.collisions(targets: targets, destRoot: dest.destPath)
            if !clashes.isEmpty { throw Error.duplicateTargetPaths(clashes) }

            guard writesASCMHL else { continue }
            var rollFolderByRoot: [String: String] = [:]
            let placed = zip(allPlannedFiles, targets).map { (f, t) -> (target: String, rollFolder: String) in
                let rf = rollFolderByRoot[f.rootPath] ?? Self.resolveRollFolder(
                    destRoot: dest.destPath, rootName: f.rootName, rootPath: f.rootPath,
                    isDirectoryRoot: !f.relPath.isEmpty,
                    preset: config.organizationPreset, copyFolderContents: config.copyFolderContents,
                    date: jobStartTime, metadata: config.shootMetadata,
                    mediaKind: mediaKind(forRoot: f.rootPath), rollNameIsAssigned: isAssignedRoll(f.rootPath))
                rollFolderByRoot[f.rootPath] = rf
                return (t.target, rf)
            }
            let inHashDir = TargetPathValidator.hashListFolderCollisions(targets: placed, destRoot: dest.destPath)
            if !inHashDir.isEmpty { throw Error.sourceInHashListFolder(inHashDir) }
        }

        // Writability preflight: a destination that can't be written (disconnected
        // or read-only) aborts the whole run before any data is copied, with a clear
        // error — distinct from a drive that drops out mid-copy (handled per-dest).
        for dest in config.destinations {
            guard Self.canWrite(to: dest.destPath) else {
                throw Error.destinationUnwritable(dest.destPath)
            }
        }

        var skippedByDest: [String: Int] = [:]
        var skippedBytesByDest: [String: Int64] = [:]
        var neededBytesByDest: [String: Int64] = [:]
        var plannedFiles: [PlannedFile] = []
        var neededDestsByPlan: [[DestWriter.Config]] = []
        var neededCountByDestRoot: [String: [String: Int]] = [:]
        for (index, f) in allPlannedFiles.enumerated() {
            let needed: [DestWriter.Config]
            do {
                needed = try await destsNeeding(f)
            } catch {
                // Stopped here: the files not looked at yet are not cleared either, should
                // the card turn out to be failing (`listUnprovenOfFailingCards`).
                for dest in config.destinations where Self.isVerifying(dest, config) {
                    let listed = (existingMHLByDest[dest.destPath] ?? [:]).mapValues { Set($0.map(\.fileName)) }
                    for file in allPlannedFiles[index...] {
                        let name = plannedSourceName(file)
                        guard listed[file.rootName]?.contains(name) == true else { continue }
                        acceptedOnOneReadByRoot[file.rootPath, default: []].append(AcceptedOnOneRead(
                            destPath: dest.destPath, rootName: file.rootName, name: name))
                    }
                }
                throw error
            }
            let neededSet = Set(needed.map { $0.destPath })
            for dest in config.destinations {
                if neededSet.contains(dest.destPath) {
                    neededBytesByDest[dest.destPath, default: 0] += f.size
                    neededCountByDestRoot[dest.destPath, default: [:]][f.rootName, default: 0] += 1
                } else {
                    skippedByDest[dest.destPath, default: 0] += 1
                    skippedBytesByDest[dest.destPath, default: 0] += f.size
                }
            }
            guard !needed.isEmpty else { continue }   // already on every destination
            plannedFiles.append(f)
            neededDestsByPlan.append(needed)
        }

        for dest in config.destinations {
            builders[dest.destPath]?.verifiedSourcePaths.formUnion(trustedSkipPathsByDest[dest.destPath] ?? [])
        }

        // Progress bars span the WHOLE job (already-present + this run), so a resume
        // reads e.g. 30/500 GB rather than 0/470 GB. Each destination's bar starts at
        // what it already has and counts up to the full total — seed the live copy,
        // verify and file counters with the resumed portion.
        let fullJobBytes = allPlannedFiles.reduce(Int64(0)) { $0 + $1.size }
        let fullJobFiles = allPlannedFiles.count
        var bytesTotalByDest: [String: Int64] = [:]
        var filesTotalByDest: [String: Int] = [:]
        for dest in config.destinations {
            bytesTotalByDest[dest.destPath] = fullJobBytes
            filesTotalByDest[dest.destPath] = fullJobFiles
            builders[dest.destPath]?.bytesPlanned = neededBytesByDest[dest.destPath] ?? 0
            let sBytes = skippedBytesByDest[dest.destPath] ?? 0
            let sFiles = skippedByDest[dest.destPath] ?? 0
            finalizedBytesByDest[dest.destPath] = sBytes
            verifiedBytesByDest[dest.destPath] = sBytes
            completedFilesByDest[dest.destPath] = sFiles
            verifiedFilesByDest[dest.destPath] = sFiles
        }

        // Emit an initial state for EVERY destination up front so none shows a blank
        // card: a destination with nothing to copy reads Complete/Up-to-date, and a
        // destination that has some files already but more to copy shows its bar
        // already sitting at the resumed position ("N already here") even before its
        // first needed file starts (e.g. while another destination catches up).
        for dest in config.destinations {
            let sBytes = skippedBytesByDest[dest.destPath] ?? 0
            let sFiles = skippedByDest[dest.destPath] ?? 0
            let needs = (neededBytesByDest[dest.destPath] ?? 0) > 0
            var prog = DestProgress(
                id: dest.destPath, displayName: dest.displayName,
                status: needs ? .active : .complete,
                bytesTotal: fullJobBytes, filesTotal: fullJobFiles, verifyMode: dest.verifyMode)
            prog.bytesCompleted = sBytes
            prog.filesCompleted = sFiles
            prog.verifyBytesTotal = dest.verifyMode == .off ? 0 : fullJobBytes
            prog.verifyBytesCompleted = sBytes
            prog.filesSkipped = sFiles
            config.progressHandler?(prog)
        }

        try throwIfStopped(rollRoots: dirSourceRoots)
        // Rolls already complete at a destination whose latest list was never closed: a
        // stopped or failed run left it partial, or the chain could not be written. Nothing
        // is copied, so only this run can close it: a complete list joins the chain here, a
        // partial one is sealed below, with the entries it carries.
        var closingByDest: [String: Set<String>] = [:]
        if writesASCMHL {
            for dest in config.destinations {
                var isOpenByFolder: [String: Bool] = [:]
                for (rootName, rollFolder) in rollFolderByDestRoot[dest.destPath] ?? [:]
                where (neededCountByDestRoot[dest.destPath]?[rootName] ?? 0) == 0 {
                    if isOpenByFolder[rollFolder] == nil {
                        do {
                            isOpenByFolder[rollFolder] = try ASCMHLChain.closeOpenList(
                                ascmhlDir: Self.ascMHLDir(rollFolder: rollFolder))
                        } catch {
                            isOpenByFolder[rollFolder] = false
                            DebugLog.error("MHL chain not written for \(rollFolder): \(error.localizedDescription)")
                            builders[dest.destPath]?.markManifestUnsealed(error.localizedDescription)
                        }
                    }
                    // The movie switched from the simple list: nothing is written again for files
                    // already there, and the delivery would miss its list without a word.
                    if ASCMHLChain.manifestFilesOnDisk(ascmhlDir: Self.ascMHLDir(rollFolder: rollFolder)).isEmpty,
                       !HashListVerifier.simpleLists(rollName: rootName, rollFolder: rollFolder,
                                                     destination: dest.destPath).isEmpty {
                        builders[dest.destPath]?.addHistoryNote(LF("No ASC MHL list was written for %@: every file was already there, recorded in FilmCan's own list. To get the ASC MHL list, turn on “Force re-copy” and run the backup again.", rootName))
                    }
                    if isOpenByFolder[rollFolder] == true {
                        closingByDest[dest.destPath, default: []].insert(rootName)
                    }
                }
            }
        }

        // Nothing to copy to any destination, no list to close.
        guard !plannedFiles.isEmpty || !closingByDest.isEmpty else {
            persistUnverifiedLedgers(existingMHLByDest: existingMHLByDest)
            listUnprovenOfFailingCards()
            for dest in config.destinations where Self.isVerifying(dest, config) {
                builders[dest.destPath]?.provedLaterFiles = provedLater(at: dest)
            }
            persistNotRereadLedgers()
            for (dest, note) in sampledSkipNotes { builders[dest]?.addHistoryNote(note) }
            persistSampledLedgers()
            await flushDestinations()
            return config.destinations.compactMap { builders[$0.destPath]?.build(skipped: skippedByDest[$0.destPath] ?? 0) }
        }

        let totalBytesAllSources = fullJobBytes

        // Pre-flight: ensure each destination has room for the bytes it STILL needs.
        // Space pre-flight. Gate on the optimistic, Finder-matching figure
        // (includes purgeable: snapshots/caches macOS reclaims on demand) so we
        // behave like Finder and don't false-block a drive that only LOOKS full.
        // We do NOT thin snapshots here — Finder doesn't, and a real copy makes
        // the kernel reclaim purgeable as it writes. Only block if even the
        // optimistic figure can't fit (the drive is genuinely out of room). If a
        // write still hits ENOSPC mid-copy (purgeable couldn't be freed fast
        // enough), the dest fails fast and clean (see the copy loop's dead-dest
        // handling) rather than churning. The editor surfaces a softer,
        // overridable "purgeable space" warning before the run.
        let mb = { (b: Int64) in b / (1024 * 1024) }
        var volumeKeyByDest: [String: String] = [:]
        var availableByDest: [String: Int64] = [:]
        for dest in config.destinations {
            let need = neededBytesByDest[dest.destPath] ?? 0
            guard need > 0 else { continue }
            let writableNow = DriveUtilities.immediatelyWritableBytes(for: dest.destPath) ?? 0
            let available = DriveUtilities.liveAvailableBytes(for: dest.destPath) ?? writableNow
            availableByDest[dest.destPath] = available
            // Destinations sharing a volume share its free space — key by volume UUID so
            // their demands are summed, falling back to the path when no UUID is exposed.
            volumeKeyByDest[dest.destPath] = DriveSpeedClassifier.info(for: dest.destPath).volumeUUID
                ?? DriveUtilities.volumeRootPath(for: dest.destPath)
                ?? dest.destPath
            DebugLog.info("FanOutCopier preflight \(dest.destPath): need \(mb(need)) MB, immediately-writable \(mb(writableNow)) MB, Finder/optimistic \(mb(available)) MB")
        }
        // What the run adds to each drive: a file that takes the place of another, or that is
        // there already, only needs its own room until it is checked. `decided`: the
        // answers for the files that are in the way are known.
        func bytesReallyNeeded(decided: Bool) -> [String: Int64] {
            var out: [String: Int64] = [:]
            for dest in config.destinations {
                var needed: Int64 = 0
                var passing: [Int64] = []
                for (f, dests) in zip(plannedFiles, neededDestsByPlan)
                where dests.contains(where: { $0.destPath == dest.destPath }) {
                    let target = copyPath(of: f, at: dest)
                    guard let old = Self.bytesOnDisk(atPath: target) else { needed += f.size; continue }
                    let isOurs = recordedByName[dest.destPath]?[f.rootName]?[plannedSourceName(f)] != nil
                        && !changedManifestedPaths.contains(target)
                    let policy = isOurs ? .overwrite
                        : decided ? conflictDecision(path: target).decision.policy
                        : config.duplicateResolver != nil ? .skip : Self.effectivePolicy(config.duplicatePolicy)
                    switch policy {
                    case .overwrite:
                        needed += max(0, f.size - old)
                        passing.append(min(f.size, old))
                    case .increment:
                        needed += f.size
                    default:
                        passing.append(f.size)
                    }
                }
                // Being copied, waiting to be checked, being checked.
                out[dest.destPath] = needed + passing.sorted(by: >)
                    .prefix(3 + distinctSourceDriveCount(forPaths: config.sources)).reduce(0, +)
            }
            return out
        }
        func throwIfShort(_ needed: [String: Int64]) throws {
            guard let short = Self.spaceShortfall(
                neededByDest: needed, volumeKeyByDest: volumeKeyByDest, availableByDest: availableByDest) else { return }
            throw Error.insufficientSpace(
                destPath: short.destPath, available: short.available, required: short.required)
        }
        let isTight = Self.spaceShortfall(
            neededByDest: neededBytesByDest, volumeKeyByDest: volumeKeyByDest,
            availableByDest: availableByDest) != nil
        if isTight { try throwIfShort(bytesReallyNeeded(decided: false)) }

        if let spacePromise {
            SpacePromises.shared.begin(isTight ? bytesReallyNeeded(decided: false) : neededBytesByDest, run: spacePromise)
        }

        // Pre-compute cumulative bytes before each planned file.
        var cumulativeBeforeFile: [Int64] = []
        cumulativeBeforeFile.reserveCapacity(plannedFiles.count)
        var runningBytes: Int64 = 0
        for f in plannedFiles {
            cumulativeBeforeFile.append(runningBytes)
            runningBytes += f.size
        }
        let totalFiles = plannedFiles.count

        // Build all shared MHL writers upfront, grouped by dest and rootName.
        // Seed each with the destination's existing entries so a resumed run
        // appends to its hash list instead of truncating already-recorded files.
        let uniqueRootNames = Set(plannedFiles.map { $0.rootName })
        var rootPathsByName: [String: String] = [:]
        for f in allPlannedFiles where rootPathsByName[f.rootName] == nil { rootPathsByName[f.rootName] = f.rootPath }
        var plannedRelPathsByRoot: [String: Set<String>] = [:]
        for f in allPlannedFiles where !f.relPath.isEmpty {
            plannedRelPathsByRoot[f.rootName, default: []].insert(f.relPath)
        }
        // Building the writers stamps each roll folder with its card's identity.
        try throwIfStopped(rollRoots: dirSourceRoots)
        let (sharedMHLsByDest, planNotes, planAlarms) = try buildSharedMHLs(
            forRootNames: uniqueRootNames,
            directoryRoots: directoryRoots,
            rootPaths: rootPathsByName,
            jobStartTime: jobStartTime,
            cardHistoryByRoot: cardHistoryByRoot,
            plannedRelPathsByRoot: plannedRelPathsByRoot,
            closingByDest: closingByDest)
        for (destPath, notes) in planNotes {
            for note in notes { DebugLog.warn(note); builders[destPath]?.addHistoryNote(note) }
        }
        for (destPath, alarms) in planAlarms {
            for alarm in alarms {
                DebugLog.error(alarm.text)
                builders[destPath]?.addHistoryError(alarm.text, root: alarm.root)
            }
        }
        // Seed each writer with the destination's prior entries so a resumed run
        // appends rather than truncating. Carry the real file size (not 0), and
        // only carry forward an entry whose file STILL EXISTS at the destination —
        // a file deleted out-of-band must not stay certified in the manifest. Entry paths
        // are relative to the roll folder, for a loose file too (its list is the folder's).
        var isOnDisk: [String: Bool] = [:]   // loose files share one list: look once per file
        for (destPath, byRoot) in sharedMHLsByDest {
            for (rootName, writer) in byRoot {
                guard let existing = carriedMHLByDest[destPath]?[rootName], !existing.isEmpty,
                      let rollFolder = rollFolderByDestRoot[destPath]?[rootName] else { continue }
                let isDir = directoryRoots.contains(rootName)
                let present = existing.filter { entry in
                    // A legacy run copied the card's ascmhl/ as media: never carry it.
                    if isDir, entry.relPath.split(separator: "/").first?.lowercased() == CardHistory.folderName {
                        return false
                    }
                    let destFile = (rollFolder as NSString).appendingPathComponent(entry.relPath)
                    if let known = isOnDisk[destFile] { return known }
                    let found = FileManager.default.fileExists(atPath: destFile)
                    isOnDisk[destFile] = found
                    return found
                }
                if !present.isEmpty {
                    await writer.seed(present)
                }
            }
        }

        // A destination running with Verification Off writes manifest entries nobody
        // compares. Say so on disk before the first byte (the precise list replaces this
        // marker at the end): a crash in between can then only make a later verified run
        // re-hash more, never trust an entry it should not.
        for dest in config.destinations where !Self.isVerifying(dest, config) {
            for rootName in uniqueRootNames {
                guard let rollFolder = rollFolderByDestRoot[dest.destPath]?[rootName] else { continue }
                var marker = ledgerAtStart[rollFolder] ?? UnverifiedLedger()
                marker.allUnverified = true
                do {
                    try UnverifiedLedger.save(marker, rollFolder: rollFolder)
                    wildcardedRollFolders.insert(rollFolder)
                } catch {
                    DebugLog.warn("Unverified ledger not written for \(rollFolder): \(error)")
                }
            }
        }

        // A file about to be written again over one an earlier list names ("Force re-copy",
        // a damaged copy) is listed as unverified before the first byte: until this run has
        // read it back, that list proves nothing about it, even after a Stop or a crash.
        for dest in config.destinations where Self.isVerifying(dest, config) {
            for (rootName, entries) in existingMHLByDest[dest.destPath] ?? [:] {
                guard let rollFolder = rollFolderByDestRoot[dest.destPath]?[rootName] else { continue }
                let recorded = Set(entries.map(\.fileName))
                let replaced = zip(plannedFiles, neededDestsByPlan)
                    .filter { f, needed in f.rootName == rootName && needed.contains { $0.destPath == dest.destPath } }
                    .map { plannedSourceName($0.0) }
                    .filter(recorded.contains)
                var ledger = ledgerAtStart[rollFolder] ?? UnverifiedLedger()
                guard !ledger.allUnverified, !ledger.names.isSuperset(of: replaced) else { continue }
                if config.forceRecopy {
                    untouchedByRollFolder[rollFolder, default: []].formUnion(Set(replaced).subtracting(ledger.names))
                }
                ledger.names.formUnion(replaced)
                ledgerAtStart[rollFolder] = ledger
                do {
                    try UnverifiedLedger.save(ledger, rollFolder: rollFolder)
                } catch {
                    DebugLog.warn("Unverified ledger not written for \(rollFolder): \(error)")
                }
            }
        }

        // ConflictScanner: detect unmanifested destination files that would be silently
        // overwritten. Resolved once before copy starts; policy stored in actor state so
        // DestWriter can honor it per-file without a mid-copy prompt.
        let plannedTargets: [ConflictScanner.Target] = zip(plannedFiles, neededDestsByPlan).flatMap { f, needed in
            needed.map { dest in
                let resolved = Self.resolveDestFilePath(
                    destRoot: dest.destPath, rootName: f.rootName, rootPath: f.rootPath,
                    relPath: f.relPath, preset: config.organizationPreset,
                    copyFolderContents: config.copyFolderContents, date: jobStartTime,
                    metadata: config.shootMetadata, mediaKind: mediaKind(forRoot: f.rootPath), rollNameIsAssigned: isAssignedRoll(f.rootPath))
                return ConflictScanner.Target(
                    destPath: dest.destPath, rootName: f.rootName,
                    fileName: plannedSourceName(f), resolvedPath: resolved)
            }
        }
        var manifestedRelPathsByDestRoot: [String: Set<String>] = [:]
        for (destPath, byRoot) in existingMHLByDest {
            for (rootName, entries) in byRoot {
                let key = ConflictScanner.key(destPath: destPath, rootName: rootName)
                manifestedRelPathsByDestRoot[key] = Set(entries.map { $0.fileName })
            }
        }
        var conflicts = ConflictScanner.scan(
            plannedTargets: plannedTargets,
            manifestedRelPathsByDestRoot: manifestedRelPathsByDestRoot,
            changedManifestedPaths: changedManifestedPaths)
        conflictDecisionByPath = [:]
        let conflictPaths = Set(conflicts.map(\.resolvedPath))
        replaceableCopies = Set(plannedTargets.filter {
            manifestedRelPathsByDestRoot[ConflictScanner.key(destPath: $0.destPath, rootName: $0.rootName)]?
                .contains($0.fileName) == true
                && !conflictPaths.contains($0.resolvedPath)
                && FileManager.default.fileExists(atPath: $0.resolvedPath)
        }.map(\.resolvedPath))
        listedHashByPath = [:]
        for t in plannedTargets where replaceableCopies.contains(t.resolvedPath) {
            listedHashByPath[t.resolvedPath] = recordedByName[t.destPath]?[t.rootName]?[t.fileName]?.hash.lowercased()
        }
        // A copy an earlier run kept without being able to check it, or landed just before a
        // crash, without a list: this run compares it with the card before asking. Same
        // content: kept, listed. Anything else: a question.
        if !config.forceRecopy, config.duplicatePolicy != .overwrite {
            let plannedByTarget = Dictionary(zip(plannedFiles, neededDestsByPlan).flatMap { f, needed in
                needed.map { (copyPath(of: f, at: $0), f) }
            }, uniquingKeysWith: { a, _ in a })
            var cardHashes: [String: String] = [:]   // the card is read once for all destinations
            for c in conflicts where c.kind == .unmanifested {
                guard let f = plannedByTarget[c.resolvedPath],
                      let rollFolder = rollFolderByDestRoot[c.destPath]?[c.rootName],
                      config.duplicateResolver != nil
                        || ledgerAtStart[rollFolder]?.names.contains(c.fileName) == true,
                      Self.fileByteCount(atPath: c.resolvedPath) == f.logicalSize else { continue }
                async let copyRead = copyHash(c.resolvedPath)
                if cardHashes[f.absPath] == nil {
                    cardHashes[f.absPath] = try await resumeHash(f.absPath, "kept copy check", sourceRoot: f.rootPath)
                }
                guard let copy = try await copyRead, let card = cardHashes[f.absPath], copy.lowercased() == card.lowercased() else { continue }
                conflictDecisionByPath[c.resolvedPath] = ConflictDecision(policy: .skip)
            }
            conflicts.removeAll { conflictDecisionByPath[$0.resolvedPath] != nil }
        }
        if !conflicts.isEmpty {
            // One decision per conflict. Nothing answered for a file ⇒ Skip.
            let answers: [String: ConflictDecision]
            if let resolver = config.duplicateResolver {
                answers = await resolver(conflicts)
            } else {
                answers = Dictionary(conflicts.map { ($0.resolvedPath, ConflictDecision(policy: config.duplicatePolicy)) },
                                     uniquingKeysWith: { first, _ in first })
            }
            for c in conflicts {
                var d = answers[c.resolvedPath] ?? ConflictDecision(policy: .skip)
                d.policy = Self.effectivePolicy(d.policy)
                conflictDecisionByPath[c.resolvedPath] = d
            }
        }
        if isTight { try throwIfShort(bytesReallyNeeded(decided: true)) }
        // The scan above looked at the disk once: a counter name free now may be the name
        // of another clip of this run, which would then replace the numbered one.
        takenNames = TakenNames(config.duplicatePolicy == .increment
            || conflictDecisionByPath.values.contains { $0.policy == .increment }
            ? plannedTargets.map(\.resolvedPath) : [])

        // On the drive before the first byte: a crash cannot lose which files got samples only.
        if config.verifyMode == .fast {
            var planned: [String: Set<String>] = [:]
            for (f, needed) in zip(plannedFiles, neededDestsByPlan) where !SpotCheck.readsAll(size: f.logicalSize) {
                for dest in needed where Self.isVerifying(dest, config) {
                    guard let folder = rollFolderByDestRoot[dest.destPath]?[f.rootName] else { continue }
                    planned[folder, default: []].insert(plannedSourceName(f))
                }
            }
            for (folder, names) in planned where sampledByRollFolder[folder]?.isSuperset(of: names) != true {
                let listed = names.union(sampledByRollFolder[folder] ?? [])
                sampledOnDisk[folder] = listed
                SampledLedger.save(listed, rollFolder: folder)
            }
        }

        // Concurrency: cap by number of distinct source drives so we don't oversubscribe a single bus.
        let sourceConcurrency = max(1, distinctSourceDriveCount(forPaths: config.sources))

        // Pipeline: the copy task group produces CopyResults; a single verify
        // lane (drainVerifies) consumes them, so file N is verified while file
        // N+1 is still copying. The lane is serial → the verify bar stays
        // monotonic.
        let verifyChannel = BoundedChannel<CopyResult>(
            // Little room: earlier copies must go as soon as their replacement is checked.
            capacity: isTight ? 1 : Constants.verifyRunAheadFiles(forSlowestDest: slowest))
        async let verifyOutcomes: [PerSourceOutcome] = drainVerifies(verifyChannel, sharedMHLsByDest: sharedMHLsByDest)

        var copyError: (any Swift.Error)?
        do {
            try await withThrowingTaskGroup(of: CopyResult.self) { group in
                var iter = plannedFiles.enumerated().makeIterator()
                var inFlight = 0
                // Dests that hit a fatal write error (e.g. ENOSPC). Later files are
                // not attempted to them — otherwise every remaining file spawns a
                // writer that fails again, flooding the UI with red flashes for
                // seconds before the run stops. Local to the loop (the task-group
                // body is nonisolated, so this avoids actor-isolation hops).
                var deadDestPaths: Set<String> = []

                func enqueueNext() -> Bool {
                    // Stop starting new files once the user cancels.
                    if stopRequested { return false }
                    // Skip files whose target dests have all fatally failed (e.g.
                    // ran out of space) — don't keep spawning writers that fail.
                    while let (index, file) = iter.next() {
                        let needed = neededDestsByPlan[index].filter {
                            !deadDestPaths.contains($0.destPath)
                        }
                        guard !needed.isEmpty else { continue }
                        let absURL = URL(fileURLWithPath: file.absPath)
                        let cumBefore = cumulativeBeforeFile[index]
                        return enqueueFile(index: index, file: file, absURL: absURL,
                                           cumBefore: cumBefore, needed: needed)
                    }
                    return false
                }

                func enqueueFile(index: Int, file: PlannedFile, absURL: URL,
                                 cumBefore: Int64, needed: [DestWriter.Config]) -> Bool {
                    group.addTask { [self] in
                        await noteCopyStarted(
                            file.relPath.isEmpty ? (file.absPath as NSString).lastPathComponent : file.relPath,
                            rootName: file.rootName, at: needed)
                        return try await copySource(
                            sourceURL: absURL,
                            sourceName: file.relPath.isEmpty ? (file.absPath as NSString).lastPathComponent : file.relPath,
                            sourceSize: file.size,
                            sourceLogicalSize: file.logicalSize,
                            sourceModified: file.modified,
                            cumulativeBytesBeforeSource: cumBefore,
                            totalBytesAllSources: totalBytesAllSources,
                            sourceIndex: index,
                            totalSources: totalFiles,
                            destinations: needed,
                            bytesTotalByDest: bytesTotalByDest,
                            filesTotalByDest: filesTotalByDest,
                            skippedByDest: skippedByDest,
                            channelCapacity: channelCapacity,
                            chunkSz: Constants.chunkBytes(chunkSz, forFileOf: file.logicalSize),
                            rootName: file.rootName,
                            rootPath: file.rootPath,
                            relPath: file.relPath,
                            sharedMHLsByDest: sharedMHLsByDest,
                            jobStartTime: jobStartTime,
                            clockStart: clockStart
                        )
                    }
                    inFlight += 1
                    return true
                }

                for _ in 0..<min(sourceConcurrency, plannedFiles.count) {
                    _ = enqueueNext()
                }

                while inFlight > 0 {
                    guard let copyResult = try await group.next() else { break }
                    inFlight -= 1
                    // A dest that can take nothing more (full, gone, read-only, I/O
                    // error) is dead for the rest of the job — mark it so enqueueNext
                    // stops sending it further files. A file that only fails itself
                    // does not cost the others their copy.
                    // A source read failure is not the destination's fault: keep
                    // sending it the remaining files.
                    for w in copyResult.writerResults
                    where !w.success && !w.destinationStillUsable
                        && w.failureReason != nil && w.failureReason != .conflict {
                        if deadDestPaths.insert(w.destPath).inserted {
                            DebugLog.warn("FanOutCopier: destination fatally failed, skipping remaining files: \(w.destPath)")
                        }
                    }
                    if Self.awaitsVerification(copyResult, verifyMode: config.verifyMode) {
                        addPendingVerify(1)
                    }
                    try? await verifyChannel.send(copyResult)
                    _ = enqueueNext()
                }
            }
        } catch {
            copyError = error
        }

        // Always close the lane and drain it, whether copy succeeded or threw,
        // so the consumer task can't deadlock on a pending receive.
        await verifyChannel.finish()
        let outcomes = await verifyOutcomes

        let listStates = listStates(sharedMHLsByDest, needed: neededCountByDestRoot)
        // A thrown run returns no result to carry a note: a card that brings its own
        // history stays open, and the next run closes it and says what it found.
        let rootsWithHistory = Set(rootPathsByName.filter {
            cardHistoryByRoot[$0.value] != nil || cardHistoryRefusedRoots.contains($0.value)
        }.keys)

        // Run aborts: the rolls already complete are sealed, every other manifest is
        // finalized as PARTIAL so the files verified so far are recorded (resume can
        // trust them) without certifying the interrupted generation in the chain.
        if let copyError {
            await finalizeManifestsOfAbortedRun(
                sharedMHLsByDest, states: listStates, keepOpen: rootsWithHistory, reason: "Run failed: \(copyError.localizedDescription)")
            unlistUntouchedCopies()
            persistNotRereadLedgers()
            persistSampledLedgers()
            applyRecordedFolderDates()
            await flushDestinations()
            throw copyError
        }

        for outcome in outcomes {
            for w in outcome.writerResults {
                builders[w.destPath]?.incorporate(
                    w, rejected: outcome.verifyFailedDestPaths.contains(w.destPath)
                        && !outcome.keptUnverifiedDestPaths.contains(w.destPath)
                        && outcome.listFailedDestPaths[w.destPath] == nil)
                if w.success, let held = w.transferredRelPath, let plan = planBySource[outcome.sourcePath] {
                    builders[w.destPath]?.recordHeldName(held, insteadOf: plan.name, root: plan.root)
                }
                // Proof for the seal: this file was hash-compared at this destination
                // in this run (copied, then checked — never a Verification-Off write).
                if w.success, w.filesTransferred > 0,
                   !outcome.verifyFailedDestPaths.contains(w.destPath),
                   !outcome.cancelledDestPaths.contains(w.destPath),
                   !outcome.silentDestPaths.contains(w.destPath),
                   w.verifyMode != .off, config.verifyMode != .off {
                    builders[w.destPath]?.verifiedSourcePaths.insert(
                        PlannedSourceFile.proofKey(outcome.sourcePath))
                    if outcome.sourceNotReread {
                        builders[w.destPath]?.sourceNotRereadFiles.append(
                            w.transferredRelPath ?? (outcome.sourcePath as NSString).lastPathComponent)
                    }
                }
            }
            for dp in outcome.verifyFailedDestPaths {
                let name = outcome.writerResults.first { $0.destPath == dp }?.transferredRelPath
                    ?? (outcome.sourcePath as NSString).lastPathComponent
                if outcome.keptUnverifiedDestPaths.contains(dp) {
                    builders[dp]?.markKeptUnverified(name)
                } else if let why = outcome.listFailedDestPaths[dp] {
                    builders[dp]?.markListNotWritten(why)
                } else {
                    builders[dp]?.markVerificationFailed(name, reason: outcome.clipFailure.map { .clipFailed($0) })
                }
            }
            for dp in outcome.cancelledDestPaths {
                builders[dp]?.markCancelled()
            }
        }

        // Finalize each shared MHL. A roll whose every file was copied and checked at a
        // destination is sealed and recorded in the chain, whatever happened to the other
        // rolls; an interrupted one gets a PARTIAL manifest (no chain entry).
        // A Stop pressed once every destination had copied its whole plan, whose
        // drain then verified every file, cut nothing: that run completes and seals.
        let planCut = config.destinations.contains {
            (completedFilesByDest[$0.destPath] ?? 0) < (filesTotalByDest[$0.destPath] ?? 0)
        }
        let wasCancelled = stopRequested
            && (planCut || outcomes.contains { !$0.cancelledDestPaths.isEmpty })

        // On cancel, any destination that didn't finish all the files it needed is a
        // failure (not a silent success) — even if the stop landed before its first
        // file was dispatched.
        if wasCancelled {
            for dest in config.destinations {
                let done = completedFilesByDest[dest.destPath] ?? 0
                if done < (filesTotalByDest[dest.destPath] ?? 0) {
                    builders[dest.destPath]?.markCancelled()
                }
            }
        }
        // A refused card history is read from the card once, then kept at each
        // destination that refused it.
        var refusedSnapshots: [String: Result<RefusedCardHistory.Snapshot?, Swift.Error>] = [:]
        func refusedSnapshot(_ rootPath: String) throws -> RefusedCardHistory.Snapshot? {
            if refusedSnapshots[rootPath] == nil {
                refusedSnapshots[rootPath] = Result {
                    try RefusedCardHistory.snapshot(sourceRoot: URL(fileURLWithPath: rootPath))
                }
            }
            return try refusedSnapshots[rootPath]!.get()
        }
        for (destPath, destMHLs) in sharedMHLsByDest {
            let destFailed = builders[destPath].map { !$0.success || $0.verificationFailed } ?? false
            for (rootName, writer) in destMHLs where !driveWatch.isSilent(destPath) {
                // A roll that misses a file here (Stop, failed copy or check, lost drive)
                // never seals: its list would look complete. The other rolls do.
                let state = listStates[ObjectIdentifier(writer)] ?? ListState()
                let partial = !state.complete
                var sealed = false
                do {
                    if partial, state.inscribed == 0 {
                        // Nothing new: the list already on disk says as much. No stray
                        // partial beside a valid chain.
                        if let asc = writer as? ASCMHLWriter,
                           let onDisk = try await closingList(destPath, { asc.newestManifestOnDisk() }) {
                            builders[destPath]?.replaceManifestPath(writer.manifestPath, with: onDisk)
                        }
                    } else if partial {
                        let reason = wasCancelled
                            ? "Run cancelled or failed before completion"
                            : "Destination failed before completion"
                        try await closingList(destPath) { try await writer.finalizeAsPartial(reason: reason) }
                    } else {
                        let pathBeforeSeal = writer.manifestPath
                        defer {
                            // A refused card history moves the generation to its own
                            // number: results recorded during the copy follow it.
                            if writer.manifestPath != pathBeforeSeal {
                                builders[destPath]?.replaceManifestPath(pathBeforeSeal, with: writer.manifestPath)
                            }
                        }
                        try await closingList(destPath) { try await writer.seal() }
                        sealed = true
                        if let asc = writer as? ASCMHLWriter {
                            for name in await asc.unlistableNames() {
                                let note = LF("%@ has an invisible character in its name that a checksum list cannot hold. It was copied, but it is not in the list and the card is not marked as backed up. Rename it, then run the backup again.", MHLEntry.printable(name))
                                DebugLog.warn(note)
                                builders[destPath]?.addHistoryNote(note)
                            }
                        }
                    }
                } catch {
                    // Don't fail the whole run on a manifest-finalize error, but never
                    // swallow it silently — the manifest is the deliverable, so a seal
                    // failure must be diagnosable in release builds AND surfaced to the
                    // operator (the copy verified; only the manifest is missing).
                    DebugLog.error("MHL \(partial ? "partial-finalize" : "seal") failed for \(rootName) at \(destPath): \(error.localizedDescription)")
                    if error is ASCMHLWriter.UnreadableList {
                        for f in allPlannedFiles where f.rootName == rootName {
                            builders[destPath]?.verifiedSourcePaths.remove(PlannedSourceFile.proofKey(f.absPath))
                        }
                    }
                    if !partial {
                        builders[destPath]?.markManifestUnsealed(error.localizedDescription)
                    }
                }
                if driveWatch.isSilent(destPath) { break }
                // Found at seal, whether the seal then succeeded or not.
                if !partial, let asc = writer as? ASCMHLWriter, let problem = await asc.cardHistoryNote() {
                    let note = CardHistoryPlanner.note(root: rootPathsByName[rootName] ?? rootName, problem: problem)
                    if problem.disagrees {
                        DebugLog.error(note)
                        builders[destPath]?.addHistoryError(note, root: rootPathsByName[rootName] ?? rootName)
                    } else {
                        DebugLog.warn(note)
                        builders[destPath]?.addHistoryNote(note)
                    }
                }
                // A card history refused here is kept as it is, never lost (only where
                // this roll is complete: no later run comes back to it).
                if !partial, sealed || !destFailed,
                   let rootPath = rootPathsByName[rootName], directoryRoots.contains(rootName) {
                    let asc = writer as? ASCMHLWriter
                    let continued = sealed ? (await asc?.cardHistoryContinued() ?? false) : false
                    let refused = cardHistoryRefusedRoots.contains(rootPath)
                        || (cardHistoryByRoot[rootPath] != nil && !continued)
                    if refused, let roll = asc?.rollFolder
                        ?? builders[destPath]?.rollFolders[rootPath].map({ URL(fileURLWithPath: $0) }) {
                        do {
                            if let snap = try refusedSnapshot(rootPath) {
                                let kept = try RefusedCardHistory.keep(snap, rollFolder: roll)
                                builders[destPath]?.addHistoryNote(
                                    RefusedCardHistory.note(root: rootPath, kept: kept, rollFolder: roll))
                            }
                        } catch {
                            DebugLog.warn("Card history of \(rootName) not kept at \(destPath): \(error.localizedDescription)")
                            builders[destPath]?.addHistoryNote(
                                RefusedCardHistory.notKeptNote(root: rootPath, error: error))
                        }
                    }
                }
            }
        }

        for (destPath, destMHLs) in sharedMHLsByDest where !driveWatch.isSilent(destPath) {
            builders[destPath]?.rollManifestPaths = Set(destMHLs.values.map { writer -> String in
                let state = listStates[ObjectIdentifier(writer)] ?? ListState()
                guard !state.complete, state.inscribed == 0 else { return writer.manifestPath }
                return (writer as? ASCMHLWriter)?.newestManifestOnDisk() ?? writer.manifestPath
            }).sorted()
        }
        unlistUntouchedCopies()
        if writesASCMHL {
            for f in allPlannedFiles where !MHLEntry.canBeListed(f.relPath) {
                for dest in config.destinations {
                    builders[dest.destPath]?.verifiedSourcePaths.remove(PlannedSourceFile.proofKey(f.absPath))
                }
            }
        }
        persistUnverifiedLedgers(existingMHLByDest: existingMHLByDest)
        for dest in config.destinations where Self.isVerifying(dest, config) {
            builders[dest.destPath]?.provedLaterFiles = provedLater(at: dest)
        }
        persistNotRereadLedgers()
        for (dest, note) in sampledSkipNotes { builders[dest]?.addHistoryNote(note) }
        persistSampledLedgers()
        // Last write into the copied folders (manifests, ledgers, roll.json are done):
        // date them now or a later write would bump them back to today.
        applyRecordedFolderDates()
        await flushDestinations()
        for dest in config.destinations where driveWatch.isSilent(dest.destPath) {
            builders[dest.destPath]?.markSilent()
        }
        let results = config.destinations.compactMap { builders[$0.destPath]?.build(skipped: skippedByDest[$0.destPath] ?? 0) }
        if !wasCancelled {
            emitFinalComplete(results: results, bytesTotalByDest: bytesTotalByDest,
                              filesTotalByDest: filesTotalByDest, skippedByDest: skippedByDest)
        }
        return results
    }

    /// What this run did for one hash list. Rolls that share a list (flat rolls, loose
    /// files) share its state: it is complete only when each of them is.
    private struct ListState {
        var complete = true
        var inscribed = 0
    }

    private func listStates(_ sharedMHLsByDest: [String: [String: any MHLWriting]],
                            needed: [String: [String: Int]]) -> [ObjectIdentifier: ListState] {
        var states: [ObjectIdentifier: ListState] = [:]
        for (destPath, byRoot) in sharedMHLsByDest {
            for (rootName, writer) in byRoot {
                let done = inscribedByDestRoot[destPath]?[rootName] ?? 0
                var state = states[ObjectIdentifier(writer)] ?? ListState()
                state.inscribed += done
                if done < (needed[destPath]?[rootName] ?? 0) { state.complete = false }
                states[ObjectIdentifier(writer)] = state
            }
        }
        return states
    }

    /// Close the hash lists of a run that throws: a complete roll is sealed (unless it
    /// is one of `keepOpen`), any other gets a partial generation (no chain entry).
    /// Errors are logged, never thrown: the caller is already failing the run.
    private func finalizeManifestsOfAbortedRun(
        _ sharedMHLsByDest: [String: [String: any MHLWriting]],
        states: [ObjectIdentifier: ListState], keepOpen: Set<String>, reason: String
    ) async {
        for (destPath, destMHLs) in sharedMHLsByDest {
            for (rootName, writer) in destMHLs where !driveWatch.isSilent(destPath) {
                let state = states[ObjectIdentifier(writer)] ?? ListState()
                do {
                    if state.complete, !keepOpen.contains(rootName) {
                        try await closingList(destPath) { try await writer.seal() }
                    } else if state.inscribed > 0 {
                        try await closingList(destPath) { try await writer.finalizeAsPartial(reason: reason) }
                    }
                } catch {
                    DebugLog.error("MHL finalize failed for \(rootName) at \(destPath): \(error.localizedDescription)")
                }
            }
        }
    }

    /// One authoritative `.complete` per successful destination once everything
    /// (copy, verify, MHL seal) is done. The per-file counters can miss the last
    /// step (e.g. a file skipped on a duplicate conflict never counts), which left
    /// the card at 99% with no Complete state.
    private func emitFinalComplete(results: [DestResult],
                                   bytesTotalByDest: [String: Int64],
                                   filesTotalByDest: [String: Int],
                                   skippedByDest: [String: Int]) {
        for r in results where r.success {
            guard let dest = config.destinations.first(where: { $0.destPath == r.destinationPath }) else { continue }
            let total = bytesTotalByDest[dest.destPath] ?? 0
            let files = filesTotalByDest[dest.destPath] ?? 0
            var prog = DestProgress(
                id: dest.destPath, displayName: dest.displayName,
                status: .complete, bytesTotal: total, filesTotal: files,
                verifyMode: dest.verifyMode)
            prog.bytesCompleted = total
            prog.filesCompleted = files
            prog.verifyBytesTotal = dest.verifyMode == .off ? 0 : total
            prog.verifyBytesCompleted = dest.verifyMode == .off ? 0 : total
            prog.filesSkipped = skippedByDest[dest.destPath] ?? 0
            config.progressHandler?(prog)
        }
    }

    /// Single serial verify lane: pulls copied files in order and verifies each,
    /// running concurrently with the copy of later files.
    private func drainVerifies(
        _ channel: BoundedChannel<CopyResult>,
        sharedMHLsByDest: [String: [String: any MHLWriting]]
    ) async -> [PerSourceOutcome] {
        var out: [PerSourceOutcome] = []
        // Copies Stop Now left unchecked, by destination then roll: listed once, at the end.
        var leftUnchecked: [String: [String: Set<String>]] = [:]
        var it = channel.makeAsyncIterator()
        while let c = try? await it.next() {
            // A card already failing has its whole file read again by the Fast check.
            let wasFailing = sourceReads.snapshot[c.rootPath]?.verdict == .unreliable
            let checked = await Self.$inVerifyLane.withValue(true) { await self.verifySource(c) }
            listUnprovenOfFailingCards()
            // Before anything is recorded: an earlier copy put back changes the outcome.
            var outcome = await settleReplacedCopies(c, checked)
            outcome.silentDestPaths = Set(c.writerResults.map(\.destPath).filter(driveWatch.isSilent))
            if Self.awaitsVerification(c, verifyMode: config.verifyMode) { addPendingVerify(-1) }
            // Append MHL ONLY after verify passes — never before. If the file was
            // deleted (nil hash, hash mismatch, source corruption) no entry is written.
            if !outcome.sourceCorrupted {
                for r in c.writerResults where outcome.keptUnverifiedDestPaths.contains(r.destPath)
                    && !outcome.silentDestPaths.contains(r.destPath) {
                    let name = r.transferredRelPath ?? c.sourceName
                    recordKeptUnverified(destPath: r.destPath, rootName: c.rootName, names: [name])
                    await sharedMHLsByDest[r.destPath]?[c.rootName]?.forget(relPath: name)
                }
                for r in c.writerResults where r.success && r.filesTransferred > 0
                    && outcome.cancelledDestPaths.contains(r.destPath)
                    && !outcome.verifyFailedDestPaths.contains(r.destPath)
                    && !outcome.silentDestPaths.contains(r.destPath)
                    && r.verifyMode != .off && config.verifyMode != .off {
                    leftUnchecked[r.destPath, default: [:]][c.rootName, default: []]
                        .insert(r.transferredRelPath ?? c.sourceName)
                }
                var listFailed: [String: String] = [:]
                var appendFailed = outcome.verifyFailedDestPaths
                for r in c.writerResults where r.success && r.filesTransferred > 0
                    && !appendFailed.contains(r.destPath) && !outcome.cancelledDestPaths.contains(r.destPath)
                    && !outcome.silentDestPaths.contains(r.destPath) {
                    #if DEBUG
                    if config._testForceMHLAppendFailure {
                        appendFailed.insert(r.destPath)
                        listFailed[r.destPath] = "test"
                        emitListNotWritten(c, r, why: "test")
                        continue
                    }
                    #endif
                    if let writer = sharedMHLsByDest[r.destPath]?[c.rootName] {
                        if outcome.sourceNotReread, r.verifyMode != .off, config.verifyMode != .off {
                            recordNotReread(destPath: r.destPath, rootName: c.rootName,
                                            name: r.transferredRelPath ?? c.sourceName)
                        }
                        do {
                            // No per-file flush: `append` saves the list at most every
                            // `Constants.mhlSaveInterval`, and `seal()` writes the
                            // complete manifest at the end. Each save rewrites the whole
                            // list, so saving by number of files cost O(N²) disk writes on
                            // image sequences. A crash costs the files of the last seconds:
                            // checked or copied again on resume, never trusted.
                            let name = r.transferredRelPath ?? c.sourceName
                            let hash = r.destHashFromStream ?? c.verifiedSourceHash
                            try await driveWatch.race(r.destPath) { call in
                                call.begin(flush: true)
                                try await writer.append(relPath: name, size: c.sourceLogicalSize,
                                                        hash: hash, mtime: c.srcMtime)
                            }
                            inscribedByDestRoot[r.destPath, default: [:]][c.rootName, default: 0] += 1
                            noteManifestEntry(
                                destPath: r.destPath, rootName: c.rootName,
                                name: r.transferredRelPath ?? c.sourceName,
                                compared: r.verifyMode != .off && config.verifyMode != .off,
                                readInFull: config.verifyMode == .paranoid
                                    || SpotCheck.readsAll(size: c.sourceLogicalSize)
                                    || escalatedSources.contains(c.sourcePath))
                            if config.verifyMode == .paranoid, r.verifyMode != .off {
                                settleSampledSkips(of: c.sourcePath, hash: c.verifiedSourceHash)
                            }
                            if config.verifyMode == .fast, r.verifyMode != .off, !wasFailing {
                                acceptedOnOneReadByRoot[c.rootPath, default: []].append(AcceptedOnOneRead(
                                    destPath: r.destPath, rootName: c.rootName,
                                    name: r.transferredRelPath ?? c.sourceName))
                            }
                        } catch is DriveWatch.Silent {
                            outcome.silentDestPaths.insert(r.destPath)
                        } catch {
                            DebugLog.error("MHL append failed for \(c.sourceName) at \(r.destPath): \(error.localizedDescription)")
                            appendFailed.insert(r.destPath)
                            listFailed[r.destPath] = error.localizedDescription
                            emitListNotWritten(c, r, why: error.localizedDescription)
                        }
                    }
                }
                if appendFailed != outcome.verifyFailedDestPaths {
                    out.append(PerSourceOutcome(
                        sourcePath: outcome.sourcePath,
                        writerResults: outcome.writerResults,
                        verifyFailedDestPaths: appendFailed,
                        sourceCorrupted: outcome.sourceCorrupted,
                        clipFailure: outcome.clipFailure,
                        cancelledDestPaths: outcome.cancelledDestPaths,
                        sourceNotReread: outcome.sourceNotReread,
                        keptUnverifiedDestPaths: outcome.keptUnverifiedDestPaths,
                        silentDestPaths: outcome.silentDestPaths,
                        listFailedDestPaths: listFailed))
                    continue
                }
            }
            out.append(outcome)
        }
        for (destPath, byRoot) in leftUnchecked where !driveWatch.isSilent(destPath) {
            for (rootName, names) in byRoot {
                recordKeptUnverified(destPath: destPath, rootName: rootName, names: names)
            }
        }
        listUnprovenOfFailingCards()
        return out
    }

    /// The row must not stay green on a drive whose list could not be written.
    private func emitListNotWritten(_ c: CopyResult, _ r: DestWriterResult, why: String) {
        var prog = DestProgress(
            id: r.destPath, displayName: r.displayName, status: .failed(.listNotWritten(why)),
            bytesTotal: c.bytesTotalByDest[r.destPath] ?? c.totalBytesAllSources,
            filesTotal: c.filesTotalByDest[r.destPath] ?? c.totalSources, verifyMode: r.verifyMode)
        prog.bytesCompleted = finalizedBytesForDest(r.destPath)
        prog.filesCompleted = completedFilesForDest(r.destPath)
        prog.verifyBytesTotal = r.verifyMode == .off ? 0 : prog.bytesTotal
        prog.verifyBytesCompleted = verifiedBytesForDest(r.destPath)
        prog.currentFile = c.sourceName
        prog.filesSkipped = c.skippedByDest[r.destPath] ?? 0
        prog.pendingVerifyFiles = pendingVerifyCount()
        config.progressHandler?(prog)
    }

    /// Settles the earlier copies this file's writes set aside: deleted where the new copy
    /// is proven, put back under its name everywhere else. A damaged earlier copy never
    /// takes the place of a new one that is what the list records.
    private func settleReplacedCopies(_ c: CopyResult, _ outcome: PerSourceOutcome) async -> PerSourceOutcome {
        var failed = outcome.verifyFailedDestPaths
        var cancelled = outcome.cancelledDestPaths
        var keptUnverified = outcome.keptUnverifiedDestPaths
        for r in c.writerResults {
            guard let aside = r.replacedCopyPath else { continue }
            let dest = r.destPath
            let isListedClip = listedHashByPath[r.writtenFilePath] == c.verifiedSourceHash.lowercased()
            let shouldAbandon = config.shouldAbandonVerify
            func hash(_ path: String) async throws -> String {
                try await driveWatch.race(dest) { call in
                    try await Self.$inVerifyLane.withValue(true) {
                        try await Self.rereadHashDetached(
                            url: URL(fileURLWithPath: path), chunkSz: c.chunkSz, dropCache: true, perfKey: "earlier copy",
                            driveCall: call, shouldAbandon: shouldAbandon)
                    }
                }
            }
            // A silent drive keeps both copies as they are: the next run settles them.
            if driveWatch.isSilent(dest) {
                OrphanCleaner.shared.unregisterActive((aside as NSString).lastPathComponent)
                continue
            }
            var proven = r.success && !failed.contains(dest) && !cancelled.contains(dest)
                && !outcome.sourceCorrupted
            // The card was read once. The run that made the list read the same data: that is the
            // second read. Without it, the earlier copy holding the same data is.
            if proven, outcome.sourceNotReread, !isListedClip {
                var differs = false
                do {
                    differs = try await hash(aside) != c.verifiedSourceHash
                } catch Error.verifyAbandoned {
                    cancelled.insert(dest)
                    proven = false
                } catch {
                    differs = true
                }
                if differs {
                    failed.insert(dest)
                    proven = false
                    var prog = DestProgress(
                        id: dest, displayName: r.displayName, status: .failed(.verify),
                        bytesTotal: c.bytesTotalByDest[dest] ?? c.totalBytesAllSources,
                        filesTotal: c.filesTotalByDest[dest] ?? c.totalSources, verifyMode: r.verifyMode)
                    prog.bytesCompleted = finalizedBytesForDest(dest)
                    prog.filesCompleted = completedFilesForDest(dest)
                    prog.verifyBytesTotal = prog.bytesTotal
                    prog.verifyBytesCompleted = verifiedBytesForDest(dest)
                    prog.currentFile = "✗ \(c.sourceName)"
                    prog.filesSkipped = c.skippedByDest[dest] ?? 0
                    prog.pendingVerifyFiles = pendingVerifyCount()
                    config.progressHandler?(prog)
                }
            }
            var earlierIsDamaged = false
            if !proven, isListedClip, config.shouldAbandonVerify?() != true,
               FileManager.default.fileExists(atPath: r.writtenFilePath) {
                do { earlierIsDamaged = try await hash(aside) != c.verifiedSourceHash }
                catch Error.verifyAbandoned {} catch { earlierIsDamaged = true }
                if earlierIsDamaged { earlierIsDamaged = (try? await hash(r.writtenFilePath)) == c.verifiedSourceHash }
            }
            if proven || earlierIsDamaged {
                await onDrive(dest) { _ = unlink(aside) }
            } else {
                await onDrive(dest) {
                    if FileManager.default.fileExists(atPath: r.writtenFilePath) {
                        Self.quarantine(r.writtenFilePath)
                    }
                    if Darwin.rename(aside, r.writtenFilePath) != 0 {
                        DebugLog.error("Earlier copy not put back: it is at \(aside)")
                    }
                }
                // The earlier copy is back: its manifest entry must not be forgotten.
                keptUnverified.remove(dest)
            }
            OrphanCleaner.shared.unregisterActive((aside as NSString).lastPathComponent)
        }
        return PerSourceOutcome(
            sourcePath: outcome.sourcePath, writerResults: outcome.writerResults,
            verifyFailedDestPaths: failed, sourceCorrupted: outcome.sourceCorrupted,
            clipFailure: outcome.clipFailure,
            cancelledDestPaths: cancelled, sourceNotReread: outcome.sourceNotReread,
            keptUnverifiedDestPaths: keptUnverified)
    }

    /// True when this destination checks what it writes (Fast or Paranoid).
    /// Written into a Verification Off manifest (ASC MHL and simple list).
    nonisolated static let offManifestNote =
        "Verification Off: hashes computed while copying, files never read back"

    nonisolated static func isVerifying(_ dest: DestWriter.Config, _ config: Configuration) -> Bool {
        dest.verifyMode != .off && config.verifyMode != .off
    }

    nonisolated static func fileByteCount(atPath path: String) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber else { return nil }
        return size.int64Value
    }

    /// Remember a manifest entry written this run, for the unverified ledger.
    private func noteManifestEntry(destPath: String, rootName: String, name: String, compared: Bool, readInFull: Bool) {
        guard let rollFolder = rollFolderByDestRoot[destPath]?[rootName] else { return }
        if compared {
            verifiedNamesByRollFolder[rollFolder, default: []].insert(name)
            if readInFull {
                readInFullByRollFolder[rollFolder, default: []].insert(name)
            } else {
                sampledNowByRollFolder[rollFolder, default: []].insert(name)
            }
        } else {
            offNamesByRollFolder[rollFolder, default: []].insert(name)
        }
    }

    /// Names in every simple list of the folder, other cards' included. Nil when one of
    /// them cannot be read: the names it holds are unknown.
    private nonisolated static func namesInSimpleLists(destPath: String, rollFolder: String, rootName: String) -> Set<String>? {
        var names = Set<String>()
        for url in SimpleMHLWriter.listURLs(destRoot: destPath, rollFolder: rollFolder, rollName: rootName)
        where FileManager.default.fileExists(atPath: url.path) {
            guard let entries = try? SimpleMHLReader.read(url: url) else {
                DebugLog.warn("Hash list \(url.path) not readable: every file of \(rollFolder) stays listed as unverified")
                return nil
            }
            names.formUnion(entries.map(\.relPath))
        }
        return names
    }

    /// Bring each roll's unverified ledger up to date: a verifying destination clears
    /// what it compared (or re-hashed) this run; one running with Verification Off
    /// replaces its start-of-run marker with the precise list. The general mark gives way
    /// to names only once every list of the folder was read: other cards may share it.
    /// Best-effort.
    private func persistUnverifiedLedgers(
        existingMHLByDest: [String: [String: [(fileName: String, hash: String, size: Int64, mtime: Int64?)]]]
    ) {
        for dest in config.destinations where !driveWatch.isSilent(dest.destPath) {
            let verifying = Self.isVerifying(dest, config)
            for (rootName, rollFolder) in rollFolderByDestRoot[dest.destPath] ?? [:] {
                let old = ledgerAtStart[rollFolder] ?? UnverifiedLedger()
                var updated = old
                let damagedMeanwhile = damagedNotedDuringRun(rollFolder)
                if verifying {
                    if old.allUnverified,
                       let others = Self.namesInSimpleLists(destPath: dest.destPath, rollFolder: rollFolder, rootName: rootName) {
                        updated.allUnverified = false
                        for (root, folder) in rollFolderByDestRoot[dest.destPath] ?? [:] where folder == rollFolder {
                            updated.names.formUnion((existingMHLByDest[dest.destPath]?[root] ?? []).map(\.fileName))
                        }
                        updated.names.formUnion(others)
                    }
                    updated.names.subtract(verifiedNamesByRollFolder[rollFolder] ?? [])
                    updated.names.subtract(rehashedNamesByRollFolder[rollFolder] ?? [])
                    updated.damaged.subtract(verifiedNamesByRollFolder[rollFolder] ?? [])
                    updated.damaged.subtract(rehashedNamesByRollFolder[rollFolder] ?? [])
                } else {
                    updated.damaged.subtract(offNamesByRollFolder[rollFolder] ?? [])
                    updated.damaged.subtract(rehashedNamesByRollFolder[rollFolder] ?? [])
                    updated.names.formUnion(offNamesByRollFolder[rollFolder] ?? [])
                }
                updated.names.formUnion(keptUnverifiedByRollFolder[rollFolder] ?? [])
                updated.damaged.formUnion(damagedMeanwhile)
                guard updated != old || wildcardedRollFolders.contains(rollFolder) else { continue }
                do {
                    try UnverifiedLedger.save(updated, rollFolder: rollFolder)
                } catch {
                    DebugLog.warn("Unverified ledger not updated for \(rollFolder): \(error)")
                }
            }
        }
    }

    private func provedLater(at dest: DestWriter.Config) -> [String] {
        Set((rollFolderByDestRoot[dest.destPath] ?? [:]).values).flatMap { folder -> [String] in
            guard let old = ledgerAtStart[folder] else { return [] }
            return (rehashedNamesByRollFolder[folder] ?? []).filter { old.allUnverified || old.names.contains($0) }
        }.sorted()
    }

    private func noteCopyStarted(_ name: String, rootName: String, at dests: [DestWriter.Config]) {
        for dest in dests {
            guard let rollFolder = rollFolderByDestRoot[dest.destPath]?[rootName] else { continue }
            untouchedByRollFolder[rollFolder]?.remove(name)
        }
    }

    /// A "Force re-copy" that ended early: the copies it never came to are as they were, and
    /// their list still proves them. Only for that option: any other listed copy that was
    /// to be written again had been found damaged or different.
    private func unlistUntouchedCopies() {
        for dest in config.destinations where !driveWatch.isSilent(dest.destPath) {
            for rollFolder in Set((rollFolderByDestRoot[dest.destPath] ?? [:]).values) {
                guard let untouched = untouchedByRollFolder.removeValue(forKey: rollFolder), !untouched.isEmpty
                else { continue }
                ledgerAtStart[rollFolder]?.names.subtract(untouched)
                var now = UnverifiedLedger.load(rollFolder: rollFolder)
                now.names.subtract(untouched)
                do {
                    try UnverifiedLedger.save(now, rollFolder: rollFolder)
                } catch {
                    DebugLog.warn("Unverified ledger not updated for \(rollFolder): \(error)")
                }
            }
        }
    }

    /// What a data check found damaged in this roll since the run began.
    private func damagedNotedDuringRun(_ rollFolder: String) -> Set<String> {
        UnverifiedLedger.load(rollFolder: rollFolder).damaged
            .subtracting(ledgerAtStart[rollFolder]?.damaged ?? [])
    }

    /// Copies kept unchecked: the card could not be read again, or Stop Now ended the check.
    /// The next run compares them with the card. An earlier list may name the file one of
    /// them replaced ("Force re-copy"): written at once, so that no later run, even after a
    /// crash, takes that entry as proof of the new copy.
    private func recordKeptUnverified(destPath: String, rootName: String, names: Set<String>) {
        guard let rollFolder = rollFolderByDestRoot[destPath]?[rootName] else { return }
        keptUnverifiedByRollFolder[rollFolder, default: []].formUnion(names)
        var now = ledgerAtStart[rollFolder] ?? UnverifiedLedger()
        guard !now.allUnverified, !wildcardedRollFolders.contains(rollFolder) else { return }
        now.names.formUnion(keptUnverifiedByRollFolder[rollFolder] ?? [])
        now.damaged.formUnion(damagedNotedDuringRun(rollFolder))
        do {
            try UnverifiedLedger.save(now, rollFolder: rollFolder)
        } catch {
            DebugLog.warn("Unverified ledger not updated for \(rollFolder): \(error)")
        }
    }

    /// A file kept without a second card read is listed on disk BEFORE its manifest
    /// entry, which a checkpoint may write at once: a crash can then only cost a re-read
    /// on the next run, never let it trust the single read.
    private func recordNotReread(destPath: String, rootName: String, name: String) {
        guard let rollFolder = rollFolderByDestRoot[destPath]?[rootName] else { return }
        recordNotReread(rollFolder: rollFolder, names: [name])
    }

    /// One save for all the names.
    private func recordNotReread(rollFolder: String, names: Set<String>) {
        notRereadAddedByRollFolder[rollFolder, default: []].formUnion(names)
        let old = notRereadAtStart[rollFolder] ?? NotRereadLedger()
        guard !old.all else { return }   // the unreadable file on disk already lists everything
        let now = NotRereadLedger(names: old.names.union(notRereadAddedByRollFolder[rollFolder] ?? []))
        do {
            try NotRereadLedger.save(now, rollFolder: rollFolder)
        } catch {
            DebugLog.warn("Not-reread ledger not updated for \(rollFolder): \(error)")
        }
    }

    /// What this run accepted from a card it saw no failure on, by source root then roll
    /// folder. In a sequential copy another pass may still find that card failing.
    var acceptedOnOneRead: [String: [String: Set<String>]] {
        acceptedOnOneReadByRoot.mapValues(namesByRollFolder)
    }

    private func namesByRollFolder(_ accepted: [AcceptedOnOneRead]) -> [String: Set<String>] {
        var names: [String: Set<String>] = [:]
        for a in accepted {
            guard let folder = rollFolderByDestRoot[a.destPath]?[a.rootName],
                  !driveWatch.isSilent(a.destPath) else { continue }
            names[folder, default: []].insert(a.name)
        }
        return names
    }

    /// A card that turns out to be failing takes back what was accepted from it on a
    /// sample or unread: those files are read from the card again by the next run.
    /// A worn or merely disconnected card changes nothing.
    private func listUnprovenOfFailingCards() {
        for (root, health) in sourceReads.snapshot where health.verdict == .unreliable {
            guard let accepted = acceptedOnOneReadByRoot.removeValue(forKey: root) else { continue }
            for (folder, names) in namesByRollFolder(accepted) { recordNotReread(rollFolder: folder, names: names) }
        }
    }

    /// Bring each roll's not-reread ledger up to date at a verifying destination: an
    /// entry clears when the card was read again and matched, or when the file was
    /// copied and checked again this run with a good second read; files kept this run
    /// without a second read are added (already on disk, see `recordNotReread`).
    /// Best-effort.
    private func persistNotRereadLedgers() {
        for dest in config.destinations where Self.isVerifying(dest, config) && !driveWatch.isSilent(dest.destPath) {
            for rollFolder in Set((rollFolderByDestRoot[dest.destPath] ?? [:]).values) {
                let old = notRereadAtStart[rollFolder] ?? NotRereadLedger()
                let added = notRereadAddedByRollFolder[rollFolder] ?? []
                var names = old.all ? (notRereadFailedByRollFolder[rollFolder] ?? []) : old.names
                names.subtract(notRereadClearedByRollFolder[rollFolder] ?? [])
                names.subtract(verifiedNamesByRollFolder[rollFolder] ?? [])
                names.formUnion(added)
                let updated = NotRereadLedger(all: false, names: names)
                guard updated != old else { continue }
                do {
                    try NotRereadLedger.save(updated, rollFolder: rollFolder)
                } catch {
                    DebugLog.warn("Not-reread ledger not updated for \(rollFolder): \(error)")
                }
            }
        }
    }

    /// This run read the whole card file twice, for another drive: that settles the drives
    /// that hold the same data and were skipped.
    private func settleSampledSkips(of sourcePath: String, hash: String) {
        let key = PlannedSourceFile.proofKey(sourcePath)
        for (dest, skips) in sampledSkipsByDest {
            guard let s = skips[key], s.hash == hash.lowercased() else { continue }
            sampledSkipsByDest[dest]?[key] = nil
            readInFullByRollFolder[s.rollFolder, default: []].insert(s.name)
        }
    }

    private var sampledSkipNotes: [String: String] {
        sampledSkipsByDest.filter { !$0.value.isEmpty }.mapValues { skips in
            LFPlural(skips.count,
                "%lld file already on this drive was checked in Fast: only samples of it were read a second time on the card, and this Paranoid run did not compare it again. To compare all of it, turn on “Re-verify on resume” and run the backup again.",
                "%lld files already on this drive were checked in Fast: only samples of them were read a second time on the card, and this Paranoid run did not compare them again. To compare all of them, turn on “Re-verify on resume” and run the backup again.")
        }
    }

    private func persistSampledLedgers() {
        for dest in config.destinations where Self.isVerifying(dest, config) && !driveWatch.isSilent(dest.destPath) {
            for folder in Set((rollFolderByDestRoot[dest.destPath] ?? [:]).values) {
                let old = sampledByRollFolder[folder] ?? []
                let names = old.subtracting(readInFullByRollFolder[folder] ?? [])
                    .union(sampledNowByRollFolder[folder] ?? [])
                guard names != sampledOnDisk[folder] ?? old || sampledUnreadable.contains(folder) else { continue }
                SampledLedger.save(names, rollFolder: folder)
            }
        }
    }

    /// What one failed write means: the cause the user reads (it names the file) and
    /// whether the destination can still take the other files. A refused name, folder or
    /// replacement, or a file too big for the drive's format, is that file's own problem,
    /// unless the destination itself takes no file any more. Any other error (full, I/O
    /// error, drive gone) condemns the destination. Runs only after a failure.
    nonisolated static func writeFailure(_ error: any Swift.Error, sourceName: String,
                                         destPath: String) -> (reason: DestFailureReason, usable: Bool) {
        // Everything read was written: the source file is not the size it was when the run
        // was planned (still being recorded). Nothing to do with the destination.
        if case DestWriter.WriterError.sizeMismatch(let written, let expected) = error {
            return (.ioError(LF("%@ changed size on the source during the backup (%@ bytes at the start, %@ now). Copy it again once it is finished",
                                sourceName, String(describing: expected), String(describing: written))), true)
        }
        let fileOnly: Set<Int32> = [EPERM, EACCES, ENAMETOOLONG, EILSEQ, EINVAL, EFBIG,
                                    EISDIR, ENOTDIR, EEXIST, ENOTEMPTY]
        let usable = DestWriter.posixCode(error).map(fileOnly.contains) == true && canWrite(to: destPath)
        DebugLog.error("FanOutCopier: \(sourceName) not written to \(destPath): \(error)")
        let text = error.localizedDescription
        let message = usable ? "\(sourceName): \(text)" : text
        let refused = [EPERM, EACCES].contains(DestWriter.posixCode(error))
        return (refused ? .notAllowed(message) : .ioError(message), usable)
    }

    /// Writes and deletes a small file at the destination.
    private nonisolated static func canWrite(to destPath: String) -> Bool {
        let probe = (destPath as NSString).appendingPathComponent(".filmcan-writeprobe")
        guard (try? DestWriter.createFile(atPath: probe, replacing: true)) != nil else { return false }
        try? FileManager.default.removeItem(atPath: probe)
        return true
    }

    /// Distinguish source paths by their volume UUID (falling back to path)
    /// so files on the same physical drive get the same concurrency slot.
    private nonisolated func distinctSourceDriveCount(forPaths paths: [String]) -> Int {
        var seen: Set<String> = []
        for p in paths {
            let info = DriveSpeedClassifier.info(for: p)
            let key = info.volumeUUID ?? p
            seen.insert(key)
        }
        return max(1, seen.count)
    }

    /// Copy phase for one source file: read sequentially (F_NOCACHE, through the
    /// retrying `SourceReads`), spawn per-dest writer tasks, broadcast chunks
    /// through bounded channels.
    /// Verification is performed separately in `verifySource` so it can overlap
    /// the next file's copy.
    /// cumulativeBytesBeforeSource is the sum of all earlier source sizes for correct progress tracking.
    /// totalBytesAllSources is the sum of ALL source sizes (full job).
    nonisolated private func copySource(
        sourceURL: URL,
        sourceName: String,
        sourceSize: Int64,
        sourceLogicalSize: Int64,
        sourceModified: Int64,
        cumulativeBytesBeforeSource: Int64,
        totalBytesAllSources: Int64,
        sourceIndex: Int,
        totalSources: Int,
        destinations: [DestWriter.Config],
        bytesTotalByDest: [String: Int64],
        filesTotalByDest: [String: Int],
        skippedByDest: [String: Int],
        channelCapacity: Int,
        chunkSz: Int,
        rootName: String,
        rootPath: String,
        relPath: String,
        sharedMHLsByDest: [String: [String: any MHLWriting]],
        jobStartTime: Date,
        clockStart: Date
    ) async throws -> CopyResult {
        let sourcePath = sourceURL.path

        var channels: [String: BoundedChannel<Chunk>] = [:]
        for dest in destinations {
            channels[dest.destPath] = BoundedChannel<Chunk>(capacity: channelCapacity)
        }

        var writerTasks: [Task<DestWriterResult, Never>] = []
        let sourceFailure = SourceReadFailure()

        for destCfg in destinations {
            let channel = channels[destCfg.destPath]!
            let targetPath = Self.resolveDestFilePath(
                destRoot: destCfg.destPath, rootName: rootName, rootPath: rootPath,
                relPath: relPath, preset: config.organizationPreset,
                copyFolderContents: config.copyFolderContents, date: jobStartTime,
                metadata: config.shootMetadata, mediaKind: mediaKind(forRoot: rootPath), rollNameIsAssigned: isAssignedRoll(rootPath))
            let destFileURL = URL(fileURLWithPath: targetPath)
            let progressHandler = config.progressHandler
            // Per-destination totals (this dest copies only its needed subset).
            let destBytesTotal = bytesTotalByDest[destCfg.destPath] ?? totalBytesAllSources
            let destFilesTotal = filesTotalByDest[destCfg.destPath] ?? totalSources
            let destSkipped = skippedByDest[destCfg.destPath] ?? 0

            let work: @Sendable (DriveWatch.Call) async -> DestWriterResult = { [self, driveWatch] call in
                let startTime = Date()
                var totalBytes: Int64 = 0
                var writeFailed: (reason: DestFailureReason, usable: Bool)? = nil
                // Flip this destination's card to a red failed state immediately so a
                // mid-copy failure (e.g. this drive disconnects) is visible while the
                // other destinations keep going.
                func emitFailed(_ reason: DestFailureReason) async {
                    var prog = DestProgress(
                        id: destCfg.destPath, displayName: destCfg.displayName,
                        status: .failed(reason), bytesTotal: destBytesTotal,
                        filesTotal: destFilesTotal, verifyMode: destCfg.verifyMode)
                    prog.bytesCompleted = await self.finalizedBytesForDest(destCfg.destPath)
                    prog.verifyBytesTotal = destCfg.verifyMode == .off ? 0 : destBytesTotal
                    prog.verifyBytesCompleted = await self.verifiedBytesForDest(destCfg.destPath)
                    prog.currentFile = sourceName
                    prog.filesSkipped = destSkipped
                    progressHandler?(prog)
                }
                // Throttle copy-phase progress emits to ~10/s. Emitting per 8MB
                // chunk spawned thousands of progress Tasks per file, flooding the
                // main thread. The per-file copy-done emit below is always sent.
                var lastEmit = Date.distantPast

                guard let destHasher = XXH128StreamingHasher() else {
                    await channel.finish()
                    await emitFailed(.ioError(L("xxhash unavailable")))
                    return DestWriterResult(
                        destPath: destCfg.destPath, displayName: destCfg.displayName,
                        success: false, bytesTransferred: 0, filesTransferred: 0,
                        durationSec: Date().timeIntervalSince(startTime),
                        mhlPath: nil, failureReason: .ioError(L("xxhash unavailable")),
                        verifyMode: destCfg.verifyMode, destHashFromStream: nil,
                        writtenFilePath: destFileURL.path
                    )
                }

                func silentResult() -> DestWriterResult {
                    DestWriterResult(
                        destPath: destCfg.destPath, displayName: destCfg.displayName,
                        success: false, bytesTransferred: 0, filesTransferred: 0, durationSec: 0,
                        mhlPath: nil, failureReason: .timeout, verifyMode: destCfg.verifyMode,
                        destHashFromStream: nil, writtenFilePath: destFileURL.path)
                }

                let writer: DestWriter
                call.begin()
                do {
                    writer = try await DestWriter(
                        destPath: destFileURL.path,
                        displayName: destCfg.displayName,
                        verifyMode: destCfg.verifyMode,
                        requiresFullFsync: destCfg.requiresFullFsync
                    )
                } catch {
                    await channel.finish()
                    let (reason, usable) = Self.writeFailure(error, sourceName: sourceName, destPath: destCfg.destPath)
                    await emitFailed(reason)
                    return DestWriterResult(
                        destPath: destCfg.destPath, displayName: destCfg.displayName,
                        success: false, bytesTransferred: 0, filesTransferred: 0,
                        durationSec: Date().timeIntervalSince(startTime),
                        mhlPath: nil, failureReason: reason,
                        verifyMode: destCfg.verifyMode, destHashFromStream: nil,
                        writtenFilePath: destFileURL.path,
                        destinationStillUsable: usable
                    )
                }

                call.end()

                do {
                    for try await chunk in channel {
                        if writeFailed == nil, !driveWatch.isSilent(destCfg.destPath) {
                            do {
                                #if DEBUG
                                if self.config._testDestWriteFailsFileNames.contains(destFileURL.lastPathComponent) {
                                    throw POSIXError(.EIO)
                                }
                                #endif
                                call.begin()
                                try await writer.write(data: chunk.data)
                                call.end()
                                IOPerfProbe.shared.measure(
                                    .destHash, key: destCfg.displayName,
                                    bytes: Int64(chunk.data.count)
                                ) {
                                    destHasher.update(data: chunk.data)
                                }
                                totalBytes += Int64(chunk.data.count)

                                let now = Date()
                                if now.timeIntervalSince(lastEmit) >= 0.1 {
                                    lastEmit = now
                                    // Finalized-on-disk plus this file's in-flight bytes.
                                    let copiedSoFar = await self.finalizedBytesForDest(destCfg.destPath) + totalBytes
                                    var prog = DestProgress(
                                        id: destCfg.destPath, displayName: destCfg.displayName,
                                        status: .active, bytesTotal: destBytesTotal,
                                        filesTotal: destFilesTotal, verifyMode: destCfg.verifyMode
                                    )
                                    prog.bytesCompleted = copiedSoFar
                                    prog.filesCompleted = await self.completedFilesForDest(destCfg.destPath)
                                    prog.currentFile = sourceName
                                    // Green = bytes whose verification is CONFIRMED by the
                                    // verify lane (re-read + hash compare), so it TRAILS the
                                    // yellow copy bar in both Fast and Paranoid. On a big
                                    // single file, yellow fills first, then green fills behind
                                    // it — a visible two-phase copy→verify progression.
                                    prog.verifyBytesTotal = destCfg.verifyMode == .off ? 0 : destBytesTotal
                                    prog.verifyBytesCompleted = await self.verifyShownForDest(destCfg.destPath)
                                    let se = await self.combinedThroughputETA(
                                        destPath: destCfg.destPath,
                                        copyDoneNow: prog.bytesCompleted,
                                        copyTotal: destBytesTotal,
                                        verifyMode: destCfg.verifyMode,
                                        jobStart: clockStart)
                                    prog.speedBytesPerSecond = se.speed
                                    prog.estimatedTimeRemaining = se.eta
                                    prog.filesSkipped = destSkipped
                                    progressHandler?(prog)
                                }
                            } catch {
                                writeFailed = Self.writeFailure(error, sourceName: sourceName, destPath: destCfg.destPath)
                                DebugLog.error("FanOutCopier: write failed on \(destCfg.destPath) for \(sourceName) after \(totalBytes / (1024 * 1024)) MB: \(error.localizedDescription)")
                                call.end()
                                await channel.finish()
                            }
                        }
                    }
                } catch {
                    // Channel finished — expected termination
                }

                // Given up meanwhile, and awake again: nothing may land any more.
                if driveWatch.isSilent(destCfg.destPath) {
                    await writer.discard()
                    return silentResult()
                }

                // User cancel: return before finalize so the temp file is never
                // renamed to its final path.
                func discardTemp() async {
                    call.begin()
                    await writer.discard()
                    call.end()
                }
                if stopRequested {
                    await discardTemp()
                    return DestWriterResult(
                        destPath: destCfg.destPath, displayName: destCfg.displayName,
                        success: false, bytesTransferred: totalBytes, filesTransferred: 0,
                        durationSec: Date().timeIntervalSince(startTime),
                        mhlPath: nil, failureReason: .userCancel,
                        verifyMode: destCfg.verifyMode, destHashFromStream: nil,
                        writtenFilePath: destFileURL.path
                    )
                }

                // Source read failed mid-file: the channel ended early, so the temp
                // holds a truncated copy. Never finalize it — delete the temp.
                if let message = sourceFailure.value {
                    await discardTemp()
                    let reason = DestFailureReason.ioError(message)
                    await emitFailed(reason)
                    return DestWriterResult(
                        destPath: destCfg.destPath, displayName: destCfg.displayName,
                        success: false, bytesTransferred: totalBytes, filesTransferred: 0,
                        durationSec: Date().timeIntervalSince(startTime),
                        mhlPath: nil, failureReason: reason,
                        verifyMode: destCfg.verifyMode, destHashFromStream: nil,
                        writtenFilePath: destFileURL.path,
                        destinationStillUsable: true
                    )
                }

                if let (reason, usable) = writeFailed {
                    await discardTemp()
                    await emitFailed(reason)
                    return DestWriterResult(
                        destPath: destCfg.destPath, displayName: destCfg.displayName,
                        success: false, bytesTransferred: totalBytes, filesTransferred: 0,
                        durationSec: Date().timeIntervalSince(startTime),
                        mhlPath: nil, failureReason: reason,
                        verifyMode: destCfg.verifyMode, destHashFromStream: nil,
                        writtenFilePath: destFileURL.path,
                        destinationStillUsable: usable
                    )
                }

                let destHash = destHasher.finalize().hexString
                // Conflict: check if this resolved path is a pre-flight conflict and apply policy.
                let (decision, takenNames) = await self.conflictDecision(path: destFileURL.path)
                let conflictPolicy: OrganizationPreset.DuplicatePolicy = decision.policy
                let actualWrittenPath: String
                var adoptedExisting = false
                call.begin(flush: true)
                do {
                    actualWrittenPath = try await writer.finalize(
                        fileHash: destHash, sourceSize: sourceLogicalSize,
                        conflictPolicy: conflictPolicy,
                        counterTemplate: decision.counterTemplate ?? config.duplicateCounterTemplate,
                        takenNames: takenNames,
                        keepReplaced: Self.isVerifying(destCfg, config),
                        mayLand: { !driveWatch.isSilent(destCfg.destPath) })
                    // MHL is appended in the verify lane AFTER paranoid re-read, not here.
                } catch is DestWriter.SkippedDueToConflict {
                    // A file with this name is already there and not in the manifest. The
                    // name is not proof: hash what is on disk against the source. Identical
                    // → keep it and carry on as if written (it gets verified and inscribed
                    // like any other file). Different or unreadable → a real conflict; the
                    // existing file is left alone and the destination does not succeed.
                    // An unreadable existing file is a conflict (nil), never a match.
                    let existingHash: String?
                    do {
                        existingHash = try await Self.rereadHashDetached(
                            url: destFileURL, chunkSz: chunkSz, dropCache: true, perfKey: "skip compare", driveCall: call,
                            shouldCancel: { self.stopRequested })
                    } catch is CancellationError where stopRequested {
                        // Stop before the answer is known: neither a copy nor a conflict.
                        return DestWriterResult(
                            destPath: destCfg.destPath, displayName: destCfg.displayName,
                            success: false, bytesTransferred: totalBytes, filesTransferred: 0,
                            durationSec: Date().timeIntervalSince(startTime),
                            mhlPath: nil, failureReason: .userCancel,
                            verifyMode: destCfg.verifyMode, destHashFromStream: nil,
                            writtenFilePath: destFileURL.path
                        )
                    } catch {
                        existingHash = nil
                    }
                    guard let existingHash, existingHash == destHash else {
                        await emitFailed(.conflict)
                        return DestWriterResult(
                            destPath: destCfg.destPath, displayName: destCfg.displayName,
                            success: false, bytesTransferred: 0, filesTransferred: 0,
                            durationSec: Date().timeIntervalSince(startTime),
                            mhlPath: nil, failureReason: .conflict,
                            verifyMode: destCfg.verifyMode, destHashFromStream: nil,
                            writtenFilePath: destFileURL.path,
                            conflictedFile: (rootPath, relPath)
                        )
                    }
                    actualWrittenPath = destFileURL.path
                    adoptedExisting = true
                } catch {
                    let (reason, usable) = Self.writeFailure(error, sourceName: sourceName, destPath: destCfg.destPath)
                    await emitFailed(reason)
                    return DestWriterResult(
                        destPath: destCfg.destPath, displayName: destCfg.displayName,
                        success: false, bytesTransferred: totalBytes, filesTransferred: 0,
                        durationSec: Date().timeIntervalSince(startTime),
                        mhlPath: nil, failureReason: reason,
                        verifyMode: destCfg.verifyMode, destHashFromStream: destHash,
                        writtenFilePath: destFileURL.path,
                        destinationStillUsable: usable
                    )
                }

                if driveWatch.isSilent(destCfg.destPath) {
                    if let aside = await writer.replacedCopyPath {
                        OrphanCleaner.shared.unregisterActive((aside as NSString).lastPathComponent)
                    }
                    return silentResult()
                }
                let finalizedAt: TimeInterval? = adoptedExisting ? nil : ProcessInfo.processInfo.systemUptime
                let duration = Date().timeIntervalSince(startTime)
                // The file is now finalized (renamed) on disk — fold its planned size
                // into the finalized total (using sourceSize, the same units as the
                // bar's total, so the bar reaches exactly 100%).
                let copiedAtDone = await self.recordFinalizedBytes(
                    destPath: destCfg.destPath, adding: sourceSize)
                let isLastFile = await self.recordFileCompletion(destPath: destCfg.destPath, totalFiles: destFilesTotal)
                // With verify on, the verify lane still re-reads this file — only it
                // may declare the destination complete.
                let copyStatus: DestStatus = (isLastFile && destCfg.verifyMode == .off) ? .complete : .active
                var prog = DestProgress(
                    id: destCfg.destPath, displayName: destCfg.displayName,
                    status: copyStatus, bytesTotal: destBytesTotal,
                    filesTotal: destFilesTotal, verifyMode: destCfg.verifyMode
                )
                prog.bytesCompleted = copiedAtDone
                prog.filesCompleted = await self.completedFilesForDest(destCfg.destPath)
                prog.currentFile = sourceName
                prog.verifyBytesTotal = destCfg.verifyMode == .off ? 0 : destBytesTotal
                prog.verifyBytesCompleted = await self.verifyShownForDest(destCfg.destPath)
                let se = await self.combinedThroughputETA(
                    destPath: destCfg.destPath,
                    copyDoneNow: prog.bytesCompleted,
                    copyTotal: destBytesTotal,
                    verifyMode: destCfg.verifyMode,
                    jobStart: clockStart)
                prog.speedBytesPerSecond = se.speed
                prog.estimatedTimeRemaining = se.eta
                prog.filesSkipped = destSkipped
                progressHandler?(prog)

                let mhlPath = sharedMHLsByDest[destCfg.destPath]?[rootName]?.manifestPath ?? ""

                let rollFolder = Self.resolveRollFolder(
                    destRoot: destCfg.destPath, rootName: rootName, rootPath: rootPath,
                    isDirectoryRoot: !relPath.isEmpty,
                    preset: config.organizationPreset,
                    copyFolderContents: config.copyFolderContents,
                    date: jobStartTime, metadata: config.shootMetadata,
                    mediaKind: self.mediaKind(forRoot: rootPath), rollNameIsAssigned: self.isAssignedRoll(rootPath))
                if !adoptedExisting {
                    self.folderDates.copyDates(from: sourcePath, to: actualWrittenPath,
                                               simulateFailure: self.simulateDateFailure)
                    self.recordFolderDates(
                        plannedFilePath: destFileURL.path,
                        rootPath: rootPath, relPath: relPath, rollFolder: rollFolder,
                        isFlat: Self.isFlatRoll(
                            rootName: rootName, rootPath: rootPath,
                            copyFolderContents: self.config.copyFolderContents,
                            rollNameIsAssigned: self.isAssignedRoll(rootPath)))
                }
                let writtenRelPath = actualWrittenPath.hasPrefix(rollFolder + "/")
                    ? String(actualWrittenPath.dropFirst(rollFolder.count + 1))
                    : sourceName

                let replacedCopyPath = await writer.replacedCopyPath
                return DestWriterResult(
                    destPath: destCfg.destPath, displayName: destCfg.displayName,
                    success: true, bytesTransferred: totalBytes, filesTransferred: 1,
                    durationSec: duration, mhlPath: mhlPath,
                    failureReason: nil, verifyMode: destCfg.verifyMode,
                    destHashFromStream: destHash,
                    writtenFilePath: actualWrittenPath,
                    transferredRelPath: writtenRelPath,
                    rootPath: rootPath,
                    rollFolder: relPath.isEmpty ? nil : rollFolder,
                    adoptedExisting: adoptedExisting,
                    finalizedAt: finalizedAt,
                    replacedCopyPath: replacedCopyPath
                )
            }
            writerTasks.append(Task { [driveWatch] in
                do {
                    return try await driveWatch.race(destCfg.destPath, work)
                } catch {
                    // Wakes the reader: the other destinations go on.
                    await channel.finish()
                    return DestWriterResult(
                        destPath: destCfg.destPath, displayName: destCfg.displayName,
                        success: false, bytesTransferred: 0, filesTransferred: 0, durationSec: 0,
                        mhlPath: nil, failureReason: .timeout, verifyMode: destCfg.verifyMode,
                        destHashFromStream: nil, writtenFilePath: targetPath)
                }
            })
        }

        var sourceHash: String?
        var sourceError: (any Swift.Error)?
        var deadDests: Set<String> = []
        var stampAtOpen: SourceFileStamp?
        // Fast only: Paranoid re-reads the whole source anyway, Off checks nothing.
        // The windows are hashed from the chunks read below, never read separately. A
        // file no bigger than one window is its own window: its copy-time hash is it.
        #if DEBUG
        let spotCheckEnabled = config._testSpotCheckSource
        #else
        let spotCheckEnabled = true
        #endif
        let spotCheck = config.verifyMode == .fast && spotCheckEnabled && sourceLogicalSize > 0
        let wholeFileWindow = spotCheck && sourceLogicalSize <= Int64(SpotCheck.window)
        let sampler: SpotSampler? = (spotCheck && !wholeFileWindow)
            ? SpotSampler(plan: SpotCheck.plan(size: sourceLogicalSize,
                                               seed: SpotCheck.seed(name: sourceName, size: sourceLogicalSize)),
                          size: sourceLogicalSize)
            : nil
        do {
            let sourceHandle: FileHandle
            do {
                sourceHandle = try FileHandle(forReadingFrom: sourceURL)
            } catch {
                if !SourceReads.saysNothingOfTheCard(error), !sourceReads.isDisconnected(error, root: rootPath) {
                    sourceReads.recordRefusedOpen(path: sourcePath, root: rootPath)
                }
                throw error
            }
            // F_NOCACHE: the source is read once and never re-read on this path
            // (paranoid verify uses its own handle), so caching it is pure waste —
            // without this, copying a multi-hundred-GB source fills the unified
            // buffer cache with data we never touch again, driving system memory
            // pressure (observed: >30 GB, system crash). The kernel still does
            // some prefetch on the descriptor; sequential throughput stays high.
            _ = fcntl(sourceHandle.fileDescriptor, F_NOCACHE, 1)
            defer { try? sourceHandle.close() }
            stampAtOpen = SourceFileStamp.of(fd: sourceHandle.fileDescriptor)
            // A file that differs from the planned one may belong to another card.
            if let opened = stampAtOpen,
               opened.size != sourceLogicalSize || opened.mtimeSeconds != sourceModified,
               sourceReads.rootWasReplaced(rootPath) {
                throw Error.sourceReplaced(rootPath)
            }

            guard let sourceHasher = XXH128StreamingHasher() else {
                throw Error.sourceReadFailed(LF("xxhash unavailable for %@", String(describing: sourcePath)))
            }

            #if DEBUG
            var chunksSent = 0
            let failReadAfterFirstChunk = config._testSourceReadFailsFileNames
                .contains(sourceURL.lastPathComponent)
            #endif
            var readOffset: Int64 = 0
            while true {
                // User cancel: stop reading; channels are finished below so the
                // writer tasks drain and abort before finalizing (no partial file).
                if stopRequested { break }
                #if DEBUG
                if failReadAfterFirstChunk && chunksSent >= 1 {
                    throw POSIXError(.EIO)
                }
                chunksSent += 1
                #endif
                let readStart = DispatchTime.now()
                // Retried at the same offset until it works: only a complete,
                // successful chunk is ever hashed and broadcast.
                let readResult: Data?
                do {
                    readResult = try await sourceReads.readChunk(
                        fd: sourceHandle.fileDescriptor, path: sourcePath, root: rootPath,
                        offset: readOffset, count: chunkSz)
                } catch is CancellationError where stopRequested {
                    break   // Stop during a retry pause: same as the cancel check above.
                }
                guard let chunkData = readResult else { break }
                readOffset += Int64(chunkData.count)
                IOPerfProbe.shared.record(
                    .sourceRead, key: "source",
                    nanos: DispatchTime.now().uptimeNanoseconds &- readStart.uptimeNanoseconds,
                    bytes: Int64(chunkData.count))
                IOPerfProbe.shared.measure(
                    .sourceHash, key: "source", bytes: Int64(chunkData.count)
                ) {
                    sourceHasher.update(data: chunkData)
                }
                sampler?.feed(offset: readOffset - Int64(chunkData.count), chunk: chunkData)

                let chunk = Chunk(data: chunkData)
                for (destPath, channel) in channels where !deadDests.contains(destPath) {
                    do {
                        try await channel.send(chunk)
                    } catch {
                        deadDests.insert(destPath)
                    }
                }
                if deadDests.count == channels.count { break }
            }
            // Read to its planned length but rewritten meanwhile: what was read is a mix.
            if !stopRequested, deadDests.count < channels.count, readOffset == sourceLogicalSize,
               let opened = stampAtOpen, let now = SourceFileStamp.of(fd: sourceHandle.fileDescriptor),
               now != opened {
                throw Error.sourceChanged(sourceName)
            }
            sourceHash = sourceHasher.finalize().hexString
        } catch {
            sourceError = error
            // A pulled card is never left looking good next to a failed file.
            if sourceReads.isDisconnected(error, root: rootPath) {
                sourceReads.record(root: rootPath) { $0.disconnected = true }
            }
            // Before finishing the channels: writers check this once their
            // channel ends and then discard instead of finalizing.
            switch error {
            case Error.sourceChanged, Error.sourceReplaced:
                sourceFailure.set(error.localizedDescription)
            default:
                sourceFailure.set(LF("Source read failed for %@: %@", String(describing: sourceName), String(describing: error.localizedDescription)))
            }
        }

        for channel in channels.values { await channel.finish() }

        var writerResults: [DestWriterResult] = []
        for task in writerTasks {
            writerResults.append(await task.value)
        }

        if let sourceError {
            DebugLog.error("FanOutCopier: source read failed for \(sourcePath): \(sourceError.localizedDescription)")
        }
        let readFailure = sourceFailure.value
        let verifiedSourceHash = sourceHash ?? ""

        // The date of what was read: a file rewritten since must not pass for this copy.
        let srcMtime = stampAtOpen?.mtimeSeconds
            ?? ((try? FileManager.default.attributesOfItem(atPath: sourcePath))?[.modificationDate] as? Date)
                .map { Int64($0.timeIntervalSince1970) }

        return CopyResult(
            sourcePath: sourcePath,
            sourceURL: sourceURL,
            sourceName: sourceName,
            chunkSz: chunkSz,
            writerResults: writerResults,
            verifiedSourceHash: verifiedSourceHash,
            cumulativeBytesBeforeSource: cumulativeBytesBeforeSource,
            sourceSize: sourceSize,
            sourceLogicalSize: sourceLogicalSize,
            sourceIndex: sourceIndex,
            totalSources: totalSources,
            totalBytesAllSources: totalBytesAllSources,
            bytesTotalByDest: bytesTotalByDest,
            filesTotalByDest: filesTotalByDest,
            skippedByDest: skippedByDest,
            clockStart: clockStart,
            rootName: rootName,
            rootPath: rootPath,
            srcMtime: srcMtime,
            sourceReadError: readFailure,
            spotWindows: wholeFileWindow
                ? sourceHash.map { [SpotWindow(offset: 0, length: Int(sourceLogicalSize), hash: $0)] } ?? []
                : sampler?.windows ?? [],
            stampAtOpen: stampAtOpen
        )
    }

    /// Verify one already-copied file. Runs on a single serial lane concurrently
    /// with the copy of later files, so paranoid re-reads don't block copying.
    /// Minimum time between a file's write on a drive that may ignore F_FULLFSYNC and
    /// its verification re-read.
    static let fullFsyncSettle: TimeInterval = 1.0

    /// What is left of `fullFsyncSettle` for a file written at `finalizedAt` (both
    /// `systemUptime`). A file this run did not write (kept as identical) needs none.
    static func settleRemaining(finalizedAt: TimeInterval?, now: TimeInterval,
                                settle: TimeInterval = fullFsyncSettle) -> TimeInterval {
        guard let finalizedAt else { return 0 }
        return max(0, settle - (now - finalizedAt))
    }

    /// The live card status of a destination re-read that did not match. A re-read
    /// that could not finish on a drive that is gone is a lost drive, the same cause
    /// history reports; a hash that differs is always a mismatch.
    static func liveVerifyFailure(hashRead: Bool, destPath: String,
                                  exists: (String) -> Bool = { DriveUtilities.volumeIsMounted($0) })
        -> DestFailureReason {
        if hashRead { return .verify }
        return DestResultBuilder.failureCause(failures: [], verificationFailed: true,
                                              destPath: destPath, exists: exists) ?? .verify
    }

    nonisolated func verifySource(_ c: CopyResult) async -> PerSourceOutcome {

        // Emit a terminal failed(.userCancel) for each in-progress destination so
        // the UI shows red crosses and the live pills/ETA stop. Returns the dest
        // set marked as failed so the per-dest result is not a success.
        // Re-emit EVERY destination that was copying this file (whether or not its
        // writer finished), snapping the bar back to the bytes actually finalized on
        // disk — the in-flight file was discarded, so the count drops to what Finder
        // shows rather than leaving the pre-stop in-flight figure on screen.
        let countedAsPending = Self.awaitsVerification(c, verifyMode: config.verifyMode)
        func pendingAfterThisFile() async -> Int {
            max(0, await self.pendingVerifyCount() - (countedAsPending ? 1 : 0))
        }

        func emitCancelled(_ only: Set<String>? = nil) async -> Set<String> {
            for r in c.writerResults where only?.contains(r.destPath) ?? true {
                let dTotal = c.bytesTotalByDest[r.destPath] ?? c.totalBytesAllSources
                var prog = DestProgress(
                    id: r.destPath, displayName: (r.destPath as NSString).lastPathComponent,
                    status: .failed(.userCancel), bytesTotal: dTotal,
                    filesTotal: c.filesTotalByDest[r.destPath] ?? c.totalSources,
                    verifyMode: r.verifyMode
                )
                prog.bytesCompleted = await self.finalizedBytesForDest(r.destPath)
                prog.filesCompleted = await self.completedFilesForDest(r.destPath)
                prog.verifyBytesTotal = r.verifyMode == .off ? 0 : dTotal
                prog.verifyBytesCompleted = await self.verifiedBytesForDest(r.destPath)
                prog.currentFile = "Stopped"
                prog.filesSkipped = c.skippedByDest[r.destPath] ?? 0
                prog.pendingVerifyFiles = await pendingAfterThisFile()
                config.progressHandler?(prog)
            }
            return only ?? Set(c.writerResults.map { $0.destPath })
        }

        // Destinations the Stop caught mid-file: nothing was finalized there. A
        // destination that finalized the file before the Stop is still verified
        // (Stop drains the verify lane; only Stop Now abandons it).
        let stoppedMidFile = Set(c.writerResults.filter { $0.failureReason == .userCancel }.map(\.destPath))
        if abandonRequested || (!stoppedMidFile.isEmpty && !c.writerResults.contains { $0.success }) {
            let cancelled = await emitCancelled()
            return PerSourceOutcome(
                sourcePath: c.sourcePath, writerResults: c.writerResults,
                verifyFailedDestPaths: [], sourceCorrupted: false,
                cancelledDestPaths: cancelled
            )
        }
        if !stoppedMidFile.isEmpty { _ = await emitCancelled(stoppedMidFile) }

        // Source read failed during copy: no destination finalized the file and
        // each writer result already carries the failure. Nothing to verify.
        if c.sourceReadError != nil {
            return PerSourceOutcome(
                sourcePath: c.sourcePath, writerResults: c.writerResults,
                verifyFailedDestPaths: [], sourceCorrupted: false,
                cancelledDestPaths: stoppedMidFile
            )
        }

        // Verification disabled: copy only, no checks.
        if config.verifyMode == .off {
            return PerSourceOutcome(
                sourcePath: c.sourcePath, writerResults: c.writerResults,
                verifyFailedDestPaths: [], sourceCorrupted: false,
                cancelledDestPaths: stoppedMidFile
            )
        }

        // No destination finalized this file: nothing to verify. Once every destination
        // has died the copy stops reading the source, so its hash covers only part of
        // the file and a full re-read would be reported as source corruption.
        if !c.writerResults.contains(where: { $0.success }) {
            return PerSourceOutcome(
                sourcePath: c.sourcePath, writerResults: c.writerResults,
                verifyFailedDestPaths: [], sourceCorrupted: false,
                cancelledDestPaths: stoppedMidFile
            )
        }

        // Fast + paranoid both compare the streamed dest hash to the source.
        var verifyFailed: Set<String> = []
        for r in c.writerResults where r.success {
            if let dh = r.destHashFromStream, dh != c.verifiedSourceHash {
                verifyFailed.insert(r.destPath)
                await onDrive(r.destPath) { Self.quarantine(r.writtenFilePath) }
            }
        }

        // Paranoid only: re-read the SOURCE from disk to catch in-memory corruption.
        // Fast mode trusts the copy-time source hash but still re-reads every
        // destination below (after the same settle as Paranoid).
        var corrupted = false
        var clipFailure: String?
        var keptUnverified: Set<String> = []
        var abandonedDests: Set<String> = []
        // A stream mismatch found before Stop Now stays a verification failure; the
        // rest were stopped, not checked.
        func abandonedOutcome() async -> PerSourceOutcome {
            let cancelled = await emitCancelled()
            return PerSourceOutcome(
                sourcePath: c.sourcePath, writerResults: c.writerResults,
                verifyFailedDestPaths: verifyFailed, sourceCorrupted: false,
                cancelledDestPaths: cancelled.subtracting(verifyFailed)
            )
        }
        if config.verifyMode == .paranoid {
            if abandonRequested { return await abandonedOutcome() }

            @Sendable func emitSourceRereadProgress(read: Int64) async {
                for r in c.writerResults where r.success {
                    let dTotal = c.bytesTotalByDest[r.destPath] ?? c.totalBytesAllSources
                    var prog = DestProgress(
                        id: r.destPath, displayName: (r.destPath as NSString).lastPathComponent,
                        status: .active, bytesTotal: dTotal,
                        filesTotal: c.filesTotalByDest[r.destPath] ?? c.totalSources, verifyMode: r.verifyMode
                    )
                    prog.bytesCompleted = await self.finalizedBytesForDest(r.destPath)
                    prog.filesCompleted = await self.completedFilesForDest(r.destPath)
                    prog.verifyBytesTotal = r.verifyMode == .off ? 0 : dTotal
                    if r.verifyMode == .paranoid {
                        prog.verifyBytesCompleted = await self.recordVerifyInFlight(
                            destPath: r.destPath,
                            bytesThisFile: Self.paranoidVerifyInFlight(
                                pass: .sourceReread, bytesRead: read, fileSize: c.sourceSize))
                    } else {
                        prog.verifyBytesCompleted = await self.verifyShownForDest(r.destPath)
                    }
                    prog.currentFile = "Verifying \(c.sourceName)…"
                    let se = await self.combinedThroughputETA(
                        destPath: r.destPath, copyDoneNow: nil,
                        copyTotal: dTotal, verifyMode: r.verifyMode, jobStart: c.clockStart)
                    prog.speedBytesPerSecond = se.speed
                    prog.estimatedTimeRemaining = se.eta
                    prog.filesSkipped = c.skippedByDest[r.destPath] ?? 0
                    prog.pendingVerifyFiles = await self.pendingVerifyCount()
                    self.config.progressHandler?(prog)
                }
            }

            await emitSourceRereadProgress(read: 0)
            var sourceHashFromDisk: String?
            do {
                sourceHashFromDisk = try await Self.rereadHashDetached(
                    url: c.sourceURL, chunkSz: c.chunkSz, dropCache: true, perfKey: "source re-read",
                    shouldAbandon: config.shouldAbandonVerify,
                    sourceReads: sourceReads, sourceRoot: c.rootPath,
                    onProgress: { read in await emitSourceRereadProgress(read: read) })
            } catch Error.verifyAbandoned {
                for r in c.writerResults { await self.clearVerifyInFlight(destPath: r.destPath) }
                return await abandonedOutcome()
            } catch {
                DebugLog.error("FanOutCopier: paranoid source re-read failed for \(c.sourcePath): \(error.localizedDescription)")
                sourceHashFromDisk = nil
            }
            #if DEBUG
            let seamName = c.sourceURL.lastPathComponent
            if config._testNilSourceRereadFileNames.contains(seamName) { sourceHashFromDisk = nil }
            if config._testCorruptSourceRereadFileNames.contains(seamName) {
                sourceHashFromDisk = String(repeating: "0", count: 32)
            }
            #endif
            // Read from another card: that says nothing about these copies.
            if let diskHash = sourceHashFromDisk, diskHash != c.verifiedSourceHash,
               let now = SourceFileStamp.of(path: c.sourcePath), let opened = c.stampAtOpen, now != opened,
               self.sourceReads.rootWasReplaced(c.rootPath) {
                sourceHashFromDisk = nil
            }
            // Only files this run wrote are ours to move: a pre-existing file kept
            // by the Skip policy (conflict, or adopted because identical) is not.
            if sourceHashFromDisk == nil {
                // The source could not be re-read: Paranoid cannot confirm this
                // file, so it fails (never passes silently). That says nothing against
                // the copy, and on a dying card it may be the last one: it stays, out of
                // the manifest and listed as unverified for the next run.
                for r in c.writerResults where r.success && r.filesTransferred > 0 && !verifyFailed.contains(r.destPath) {
                    verifyFailed.insert(r.destPath)
                    keptUnverified.insert(r.destPath)
                    await self.clearVerifyInFlight(destPath: r.destPath)
                    var prog = DestProgress(
                        id: r.destPath, displayName: (r.destPath as NSString).lastPathComponent,
                        status: .failed(.sourceUnavailable), bytesTotal: c.bytesTotalByDest[r.destPath] ?? c.totalBytesAllSources,
                        filesTotal: c.filesTotalByDest[r.destPath] ?? c.totalSources, verifyMode: .paranoid)
                    prog.bytesCompleted = await self.finalizedBytesForDest(r.destPath)
                    prog.filesCompleted = await self.completedFilesForDest(r.destPath)
                    prog.verifyBytesTotal = c.bytesTotalByDest[r.destPath] ?? c.totalBytesAllSources
                    prog.verifyBytesCompleted = await self.verifiedBytesForDest(r.destPath)
                    prog.currentFile = "Card not readable again: copy kept, not verified"
                    prog.filesSkipped = c.skippedByDest[r.destPath] ?? 0
                    prog.pendingVerifyFiles = await pendingAfterThisFile()
                    config.progressHandler?(prog)
                }
            } else if let diskHash = sourceHashFromDisk, diskHash != c.verifiedSourceHash {
                corrupted = true
                // Counted against the card only when the file did not move since the
                // copy opened it (a stamp that cannot be read is not a move).
                let changed: Bool = {
                    guard let now = SourceFileStamp.of(path: c.sourcePath) else { return false }
                    guard let opened = c.stampAtOpen else { return now.size != c.sourceLogicalSize }
                    return now != opened
                }()
                clipFailure = changed ? Self.changedDuringCopy(c.sourceName) : Self.readsDifferently(c.sourceName)
                if !changed {
                    let file = SourceHealth.relative(c.sourcePath, root: c.rootPath)
                    self.sourceReads.record(root: c.rootPath) { $0.filesReadDifferently += 1; $0.note(file: file) }
                }
                for r in c.writerResults where r.success && r.filesTransferred > 0 {
                    if r.wroteFileThisRun { await setAsideDoubtful(r.writtenFilePath, hash: c.verifiedSourceHash, dest: r.destPath) }
                    verifyFailed.insert(r.destPath)
                    await self.clearVerifyInFlight(destPath: r.destPath)
                    // Flip the card to red now; the other clips go on.
                    var prog = DestProgress(
                        id: r.destPath, displayName: (r.destPath as NSString).lastPathComponent,
                        status: .failed(.verify), bytesTotal: c.bytesTotalByDest[r.destPath] ?? c.totalBytesAllSources,
                        filesTotal: c.filesTotalByDest[r.destPath] ?? c.totalSources, verifyMode: .paranoid)
                    prog.currentFile = "Source read error — retry"
                    prog.filesSkipped = c.skippedByDest[r.destPath] ?? 0
                    prog.pendingVerifyFiles = await pendingAfterThisFile()
                    config.progressHandler?(prog)
                }
            }
        }

        // Fast only: read the spot windows again and, at the first doubt, the whole
        // source file. Runs alongside the destination re-reads (other drives), so the
        // verify lane takes the longer of the two, not their sum; its outcome is
        // applied before any destination result is.
        let spotCheck: Task<FastSourceCheck, Never>? =
            (config.verifyMode == .fast
             && c.writerResults.contains(where: { $0.success && $0.filesTransferred > 0 }))
            ? Task { await self.fastSourceCheck(c) } : nil
        var spotOutcome = FastSourceCheck.ok

        // Re-read every destination from disk (fast AND paranoid) and compare to
        // the copy-time source hash. Fast skips source re-read above but must still
        // verify the written bytes aren't corrupted on disk.
        if !corrupted {
            let writtenPathByDest: [String: String] = Dictionary(
                uniqueKeysWithValues: c.writerResults.map { ($0.destPath, $0.writtenFilePath) }
            )
            // Only a file this run wrote may be moved aside: one it found there and adopted
            // is the user's own.
            let ownPathByDest: [String: String] = Dictionary(
                uniqueKeysWithValues: c.writerResults.filter(\.wroteFileThisRun).map { ($0.destPath, $0.writtenFilePath) }
            )
            // This re-read runs for fast AND paranoid. The green verify bar is
            // shown in both modes (only .off hides it); gate on each dest's real
            // mode so an .off dest stays green-free and the bar never flickers.
            let verifyModeByDest: [String: VerifyMode] = Dictionary(
                uniqueKeysWithValues: c.writerResults.map { ($0.destPath, $0.verifyMode) }
            )
            for r in c.writerResults where !(r.success && r.filesTransferred > 0 && !verifyFailed.contains(r.destPath)) {
                await self.clearVerifyInFlight(destPath: r.destPath)
            }
            // Paranoid only, exactly when it waited before (any destination needs
            // F_FULLFSYNC), and for every destination as before. Fast never waits.
            let needsSettle = config.verifyMode == .paranoid
                && config.destinations.contains { $0.requiresFullFsync }
            let shouldAbandon = config.shouldAbandonVerify
            await withTaskGroup(of: (String, DestReread).self) { group in
                for r in c.writerResults where r.success && r.filesTransferred > 0 && !verifyFailed.contains(r.destPath) {
                    let destFileURL = URL(fileURLWithPath: r.writtenFilePath)
                    let destPath = r.destPath
                    let finalizedAt = r.finalizedAt
                    group.addTask { () -> (String, DestReread) in
                        // Paranoid settle for drives that may not honor F_FULLFSYNC
                        // (exFAT USB, some SD cards): re-read at least
                        // `fullFsyncSettle` after the file was written. It used to be a
                        // fixed 1 s from the moment the verify lane picked the file up,
                        // which is never earlier than its write: the minimum gap is the
                        // same, the wait is never longer, and time the file already
                        // spent queued counts.
                        if needsSettle {
                            let wait = Self.settleRemaining(finalizedAt: finalizedAt,
                                                           now: ProcessInfo.processInfo.systemUptime)
                            if wait > 0 {
                                let abandoned = await IOPerfProbe.shared.measureAsync(.settleSleep, key: "verify") {
                                    await Self.sleep(wait, unlessAbandoned: shouldAbandon)
                                }
                                if abandoned { return (destPath, .abandoned) }
                            }
                        }
                        #if DEBUG
                        self.config._testOnDestReread?(destPath, finalizedAt, ProcessInfo.processInfo.systemUptime)
                        if shouldAbandon?() == true { return (destPath, .abandoned) }
                        if self.config._testForceDestReadHashNil { return (destPath, .unreadable) }
                        #endif
                        let dTotal = c.bytesTotalByDest[destPath] ?? c.totalBytesAllSources
                        let mode = verifyModeByDest[destPath] ?? self.config.verifyMode
                        let filesTotal = c.filesTotalByDest[destPath] ?? c.totalSources
                        do {
                            let watch = self.driveWatch
                            let hash = try await watch.race(destPath) { call in try await Self.rereadHashDetached(
                            url: destFileURL, chunkSz: c.chunkSz,
                            // A file found there and adopted may still be in memory.
                            dropCache: ownPathByDest[destPath] == nil,
                            perfKey: (destPath as NSString).lastPathComponent, driveCall: call,
                            shouldAbandon: { shouldAbandon?() == true || watch.isSilent(destPath) },
                            onProgress: { read in
                                let inFlight = mode == .paranoid
                                    ? Self.paranoidVerifyInFlight(
                                        pass: .destReread, bytesRead: read, fileSize: c.sourceSize)
                                    : read
                                let combined = await self.recordVerifyInFlight(
                                    destPath: destPath, bytesThisFile: inFlight)
                                var prog = DestProgress(
                                    id: destPath,
                                    displayName: (destPath as NSString).lastPathComponent,
                                    status: .active, bytesTotal: dTotal,
                                    filesTotal: filesTotal, verifyMode: mode)
                                prog.bytesCompleted = await self.finalizedBytesForDest(destPath)
                                prog.filesCompleted = await self.completedFilesForDest(destPath)
                                prog.verifyBytesTotal = mode == .off ? 0 : dTotal
                                prog.verifyBytesCompleted = combined
                                prog.currentFile = "Verifying \(c.sourceName)…"
                                let se = await self.combinedThroughputETA(
                                    destPath: destPath, copyDoneNow: nil,
                                    copyTotal: dTotal, verifyMode: mode, jobStart: c.clockStart)
                                prog.speedBytesPerSecond = se.speed
                                prog.estimatedTimeRemaining = se.eta
                                prog.filesSkipped = c.skippedByDest[destPath] ?? 0
                                prog.pendingVerifyFiles = await self.pendingVerifyCount()
                                self.config.progressHandler?(prog)
                            }) }
                            return (destPath, .hashed(hash))
                        } catch is DriveWatch.Silent {
                            return (destPath, .silent)
                        } catch Error.verifyAbandoned {
                            return (destPath, self.driveWatch.isSilent(destPath) ? .silent : .abandoned)
                        } catch {
                            DebugLog.error("FanOutCopier: destination re-read failed for \(destFileURL.path): \(error.localizedDescription)")
                            return (destPath, .unreadable)
                        }
                    }
                }
                if let spotCheck {
                    spotOutcome = await spotCheck.value
                    // A card that only failed to answer the second read says nothing
                    // against the copy: the destination re-reads decide, as before
                    // the spot check existed.
                    if spotOutcome != .ok && spotOutcome != .couldNotReread {
                        // The file fails as a whole below: drop the destination hashes.
                        for await _ in group {}
                        return
                    }
                }
                for await (destPath, reread) in group {
                    // Stop Now: not checked, so neither failed nor passed. The file
                    // keeps its name and stays out of the manifest.
                    let hash: String?
                    switch reread {
                    case .abandoned:
                        abandonedDests.insert(destPath)
                        await self.clearVerifyInFlight(destPath: destPath)
                        continue
                    case .silent:
                        await self.clearVerifyInFlight(destPath: destPath)
                        continue
                    case .unreadable: hash = nil
                    case .hashed(let h): hash = h
                    }
                    let hashMatchesExpected = hash == c.verifiedSourceHash
                    if let h = hash, h != c.verifiedSourceHash {
                        verifyFailed.insert(destPath)
                        if let wp = ownPathByDest[destPath] { await onDrive(destPath) { Self.quarantine(wp) } }
                    } else if hash == nil {
                        // nil hash (read failure, drive gone or test seam): a verify
                        // failure. The file leaves its real name and the manifest.
                        verifyFailed.insert(destPath)
                        if let wp = ownPathByDest[destPath] { await onDrive(destPath) { Self.quarantine(wp) } }
                    } else if let wp = writtenPathByDest[destPath] {
                        await onDrive(destPath) { Self.removeStaleQuarantine(of: wp) }
                        if await self.sawDoubtfulCopy {
                            await self.removeDoubtful(of: wp, hash: c.verifiedSourceHash, dest: destPath)
                        }
                    }
                    let verifyDestStatus: DestStatus
                    let newVerifiedBytes: Int64
                    let dTotal = c.bytesTotalByDest[destPath] ?? c.totalBytesAllSources
                    // The file's verify re-read is done (match, mismatch, or nil):
                    // drop its in-flight bytes. On a match the confirmed total below
                    // absorbs the same sourceSize in the same actor hop — no dip.
                    await self.clearVerifyInFlight(destPath: destPath)
                    if hashMatchesExpected {
                        let isLastVerify = await self.recordVerifyCompletion(
                            destPath: destPath, totalFiles: c.filesTotalByDest[destPath] ?? c.totalSources)
                        newVerifiedBytes = await self.recordVerifyBytes(destPath: destPath, adding: c.sourceSize)
                        verifyDestStatus = isLastVerify ? .complete : .active
                    } else {
                        newVerifiedBytes = await self.verifiedBytesForDest(destPath)
                        verifyDestStatus = .failed(Self.liveVerifyFailure(hashRead: hash != nil,
                                                                          destPath: destPath))
                    }
                    let destVerifyMode = verifyModeByDest[destPath] ?? config.verifyMode
                    var prog = DestProgress(
                        id: destPath, displayName: (destPath as NSString).lastPathComponent,
                        status: verifyDestStatus,
                        bytesTotal: dTotal, filesTotal: c.filesTotalByDest[destPath] ?? c.totalSources,
                        verifyMode: destVerifyMode
                    )
                    prog.bytesCompleted = await self.finalizedBytesForDest(destPath)
                    prog.filesCompleted = await self.completedFilesForDest(destPath)
                    prog.verifyBytesTotal = destVerifyMode == .off ? 0 : dTotal
                    prog.verifyBytesCompleted = newVerifiedBytes
                    prog.currentFile = hashMatchesExpected ? "✓ \(c.sourceName)" : "✗ \(c.sourceName)"
                    let se = await self.combinedThroughputETA(
                        destPath: destPath, copyDoneNow: nil,
                        copyTotal: dTotal, verifyMode: destVerifyMode, jobStart: c.clockStart)
                    prog.speedBytesPerSecond = se.speed
                    prog.estimatedTimeRemaining = se.eta
                    prog.filesSkipped = c.skippedByDest[destPath] ?? 0
                    prog.pendingVerifyFiles = await pendingAfterThisFile()
                    config.progressHandler?(prog)
                }
            }
            if !abandonedDests.isEmpty { _ = await emitCancelled(abandonedDests) }
        }

        var sourceNotReread = false
        switch spotOutcome {
        case .ok:
            break
        case .couldNotReread:
            sourceNotReread = true
            DebugLog.warn("FanOutCopier: \(c.sourcePath): card could not be re-read; copy matches the hash read during the copy")
        case .cancelled:
            for r in c.writerResults { await self.clearVerifyInFlight(destPath: r.destPath) }
            return await abandonedOutcome()
        case .changedDuringCopy:
            // Not the card's fault: the file fails and the next run copies it again.
            DebugLog.warn("FanOutCopier: \(c.sourcePath) changed on the source while it was copied")
            clipFailure = Self.changedDuringCopy(c.sourceName)
            verifyFailed.formUnion(await failSourceFile(
                c, pendingAfter: await pendingAfterThisFile(), message: "Source changed during copy — retry"))
        case .unreadable:
            verifyFailed.formUnion(await failSourceFile(
                c, pendingAfter: await pendingAfterThisFile(), message: "Source re-read failed — retry"))
        case .readDifferently:
            corrupted = true
            clipFailure = Self.readsDifferently(c.sourceName)
            verifyFailed.formUnion(await failSourceFile(
                c, pendingAfter: await pendingAfterThisFile(), message: "Source read error — retry"))
        }

        return PerSourceOutcome(
            sourcePath: c.sourcePath,
            writerResults: c.writerResults,
            verifyFailedDestPaths: verifyFailed,
            sourceCorrupted: corrupted,
            clipFailure: clipFailure,
            cancelledDestPaths: stoppedMidFile.union(abandonedDests),
            sourceNotReread: sourceNotReread,
            keptUnverifiedDestPaths: keptUnverified
        )
    }

    private static func changedDuringCopy(_ name: String) -> String {
        Error.sourceChanged(name).localizedDescription
    }

    private static func readsDifferently(_ name: String) -> String {
        LF("%@ reads differently each time: a problem with the card, the reader or this Mac's memory. What was read first is kept beside the other clips, under a name ending in “.filmcan-doubtful”. Run again, with another reader if you can.", name)
    }

    /// Suffix of a destination file that failed verification: kept for the user,
    /// never inscribed, never swept by `OrphanCleaner` (no `.filmcan-` prefix).
    static let quarantineSuffix = ".filmcan-unverified"

    /// Suffix of a copy set aside while its replacement is not proven. Appended, so that
    /// it never starts a name with ".filmcan-", which `OrphanCleaner` deletes.
    static let replacedSuffix = ".filmcan-previous"

    /// The copy as first read from a card that then read differently: it may be the good
    /// one. Kept apart from `.filmcan-unverified`, whose content is known to be wrong or
    /// unread on the drive.
    static let doubtfulSuffix = ".filmcan-doubtful"

    /// A copy kept beside the clips: never a clip, never listed.
    static func isSetAside(_ name: String) -> Bool {
        [quarantineSuffix, replacedSuffix, doubtfulSuffix].contains { name.hasSuffix($0) }
    }

    /// Names for the readings kept of one clip: a card can read differently at each run, and
    /// a shared folder can receive a clip of that name from another card.
    private static func doubtfulPaths(of path: String) -> [String] {
        [path + doubtfulSuffix] + (2...5).map { "\(path).\($0)\(doubtfulSuffix)" }
    }

    /// `hash`: what was written at `path`. A reading already kept is not kept twice.
    nonisolated private func setAsideDoubtful(_ path: String, hash: String, dest: String) async {
        try? await driveWatch.race(dest) { [self] call in
            for aside in Self.doubtfulPaths(of: path) {
                call.begin()
                if !FileManager.default.fileExists(atPath: aside) {
                    if Darwin.rename(path, aside) == 0 { return }
                    break
                }
                if await holds(aside, hash: hash, sizeOf: path, call: call) { break }
            }
            call.begin()
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    /// Drops the set-aside readings that hold exactly what the proven copy at `path` holds.
    nonisolated private func removeDoubtful(of path: String, hash: String, dest: String) async {
        try? await driveWatch.race(dest) { [self] call in
            for aside in Self.doubtfulPaths(of: path) {
                call.begin()
                guard FileManager.default.fileExists(atPath: aside),
                      await holds(aside, hash: hash, sizeOf: path, call: call) else { continue }
                call.begin()
                _ = unlink(aside)
            }
        }
    }

    nonisolated private func holds(_ aside: String, hash: String, sizeOf path: String,
                                   call: DriveWatch.Call) async -> Bool {
        var a = stat(), b = stat()
        guard lstat(aside, &a) == 0, lstat(path, &b) == 0, a.st_size == b.st_size else { return false }
        let read = try? await Self.rereadHashDetached(
            url: URL(fileURLWithPath: aside), chunkSz: 8 * 1024 * 1024, dropCache: true, perfKey: "doubtful copy",
            driveCall: call,
            shouldCancel: { self.stopRequested })
        return read == hash
    }

    /// Moves a file that failed its destination verification out of its real name.
    /// Best-effort: when the drive is gone or the longer name exceeds NAME_MAX the
    /// rename fails and the file simply stays; it is out of the manifest either way.
    nonisolated static func quarantine(_ path: String) {
        _ = Darwin.rename(path, path + quarantineSuffix)
    }

    /// A verified copy makes an earlier quarantined copy of the same file stale.
    nonisolated static func removeStaleQuarantine(of path: String) {
        _ = unlink(path + quarantineSuffix)
    }

    /// A file listed at a destination, compared with the source file at planning.
    enum RecordedCopy {
        case same
        /// Missing or damaged at the destination, or the source could not be read.
        case copyAgain
        /// The listed file is intact but is not this source file.
        case otherContent
    }

    /// Outcome of one destination re-read in the verify lane.
    enum DestReread: Sendable {
        case hashed(String)
        /// Open/read error, drive gone, or the test seam: a verification failure.
        case unreadable
        /// Stop Now: never a verification failure.
        case abandoned
        /// The drive stopped answering: the file stays as it is, listed nowhere.
        case silent
    }

    /// Sleeps `seconds` in short slices; returns true as soon as Stop Now is pressed.
    nonisolated static func sleep(_ seconds: TimeInterval,
                                  unlessAbandoned shouldAbandon: (@Sendable () -> Bool)?) async -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while true {
            if shouldAbandon?() == true { return true }
            let left = deadline - ProcessInfo.processInfo.systemUptime
            if left <= 0 { return false }
            try? await Task.sleep(for: .seconds(min(left, 0.05)))
        }
    }

    enum FastSourceCheck: Equatable {
        case ok, changedDuringCopy, readDifferently
        /// Stop Now. A plain Stop drains: the check goes on to its result.
        case cancelled
        /// The second read failed after a piece had already read differently.
        case unreadable
        /// The second read failed (read error, card gone) with no sign of different
        /// data. Health is already recorded; the copy stands on its destination re-read.
        case couldNotReread
    }

    /// Fast mode's source check for one copied file. Re-reads the spot windows; then
    /// re-hashes the whole file when a window differed, when a read of this file was
    /// retried, slow or failed, or when the card is already `unreliable`. A file that
    /// read differently twice is source corruption; one whose size or mtime moved
    /// since the copy opened it changed during the copy (not counted against the card).
    nonisolated func fastSourceCheck(_ c: CopyResult) async -> FastSourceCheck {
        // A file that can no longer be stat'ed (dying card, vanished entry) is card
        // trouble, not a change: only a stamp that moved counts as changed.
        func changedSinceOpen() -> Bool {
            guard let now = SourceFileStamp.of(path: c.sourcePath) else { return false }
            guard let opened = c.stampAtOpen else { return now.size != c.sourceLogicalSize }
            return now != opened
        }
        var mismatches = 0
        // What a moved stamp means: the file changed, or the card is no longer there.
        func movedOutcome() -> FastSourceCheck {
            guard sourceReads.rootWasReplaced(c.rootPath) else { return .changedDuringCopy }
            return mismatches > 0 ? .unreadable : .couldNotReread
        }
        if !c.spotWindows.isEmpty {
            let handle: FileHandle
            do {
                handle = try FileHandle(forReadingFrom: c.sourceURL)
            } catch {
                if changedSinceOpen() { return movedOutcome() }
                let file = SourceHealth.relative(c.sourcePath, root: c.rootPath)
                if sourceReads.isDisconnected(error, root: c.rootPath) {
                    sourceReads.record(root: c.rootPath) { $0.disconnected = true }
                } else {
                    sourceReads.record(root: c.rootPath) { $0.failedReads += 1; $0.note(file: file) }
                }
                return .couldNotReread
            }
            defer { try? handle.close() }
            Hashing.readPastCache(handle.fileDescriptor)
            for w in c.spotWindows {
                if abandonRequested { return .cancelled }
                let again: Data?
                do {
                    again = try await sourceReads.readChunk(
                        fd: handle.fileDescriptor, path: c.sourcePath, root: c.rootPath,
                        offset: w.offset, count: w.length)
                } catch is CancellationError where abandonRequested {
                    return .cancelled
                } catch {
                    if changedSinceOpen() { return movedOutcome() }
                    if sourceReads.isDisconnected(error, root: c.rootPath) {
                        return mismatches > 0 ? .unreadable : .couldNotReread
                    }
                    break   // Counted as a failed read: the whole file is read again below.
                }
                guard let again, again.count == w.length, SpotCheck.hash(again)?.hexString == w.hash else {
                    if changedSinceOpen() { return movedOutcome() }
                    mismatches += 1
                    continue
                }
            }
            if mismatches > 0 {
                let file = SourceHealth.relative(c.sourcePath, root: c.rootPath)
                sourceReads.record(root: c.rootPath) { $0.spotMismatches += mismatches; $0.note(file: file) }
                DebugLog.error("FanOutCopier: \(mismatches) of \(c.spotWindows.count) pieces of \(c.sourcePath) read differently the second time")
            }
        }
        let escalate = mismatches > 0
            || sourceReads.hadAnomaly(path: c.sourcePath)
            || sourceReads.snapshot[c.rootPath]?.verdict == .unreliable
        guard escalate else { return .ok }

        let again: String?
        do {
            again = try await Self.rereadHashDetached(
                url: c.sourceURL, chunkSz: c.chunkSz, dropCache: true, perfKey: "source re-read",
                shouldAbandon: config.shouldAbandonVerify,
                sourceReads: sourceReads, sourceRoot: c.rootPath)
        } catch Error.verifyAbandoned {
            return .cancelled
        } catch {
            DebugLog.error("FanOutCopier: source re-read failed for \(c.sourcePath): \(error.localizedDescription)")
            again = nil
        }
        if again == c.verifiedSourceHash {
            await noteEscalated(c.sourcePath)
            return .ok
        }
        if changedSinceOpen() { return movedOutcome() }
        guard again != nil else { return mismatches > 0 ? .unreadable : .couldNotReread }
        let file = SourceHealth.relative(c.sourcePath, root: c.rootPath)
        sourceReads.record(root: c.rootPath) { $0.filesReadDifferently += 1; $0.note(file: file) }
        DebugLog.error("FanOutCopier: \(c.sourcePath) read differently the second time: no copy of it can be trusted")
        return .readDifferently
    }

    private func noteEscalated(_ sourcePath: String) { escalatedSources.insert(sourcePath) }

    /// Fails one source file on every destination that has it: sets aside only the
    /// copies this run wrote and flips each card red. Returns those destinations.
    nonisolated private func failSourceFile(_ c: CopyResult, pendingAfter: Int,
                                            message: String) async -> Set<String> {
        var failed: Set<String> = []
        for r in c.writerResults where r.success && r.filesTransferred > 0 {
            if r.wroteFileThisRun { await setAsideDoubtful(r.writtenFilePath, hash: c.verifiedSourceHash, dest: r.destPath) }
            failed.insert(r.destPath)
            await clearVerifyInFlight(destPath: r.destPath)
            let dTotal = c.bytesTotalByDest[r.destPath] ?? c.totalBytesAllSources
            var prog = DestProgress(
                id: r.destPath, displayName: (r.destPath as NSString).lastPathComponent,
                status: .failed(.verify), bytesTotal: dTotal,
                filesTotal: c.filesTotalByDest[r.destPath] ?? c.totalSources, verifyMode: r.verifyMode)
            prog.bytesCompleted = await finalizedBytesForDest(r.destPath)
            prog.filesCompleted = await completedFilesForDest(r.destPath)
            prog.verifyBytesTotal = r.verifyMode == .off ? 0 : dTotal
            prog.verifyBytesCompleted = await verifiedBytesForDest(r.destPath)
            prog.currentFile = message
            prog.filesSkipped = c.skippedByDest[r.destPath] ?? 0
            prog.pendingVerifyFiles = pendingAfter
            config.progressHandler?(prog)
        }
        return failed
    }

    // Combined-throughput speed/ETA per destination.
    //
    // ETA = remaining combined work ÷ throughput. Total work is known up front
    // (copy + verify ≈ 2x when verifying, copy only when off — see `combinedWork`). Verify
    // overlaps copy via the pipeline and steals bandwidth in waves, so the raw rate
    // ripples; at low % with huge remaining those ripples become large ETA swings.
    //
    // Throughput is measured over a 30 s sliding window of combined work and then
    // EMA-smoothed (`emaThroughput`) so the displayed ETA stays stable and converges
    // rather than oscillating. While copying, the displayed speed is the measured copy rate
    // (`displayedSpeed`); in the verify tail it is the read rate.
    private var copyDoneByDest: [String: Int64] = [:]
    private var combinedSamplesByDest: [String: [(t: Date, done: Int64)]] = [:]
    /// Copy-only progress samples per dest, for the displayed speed while copying.
    private var copySamplesByDest: [String: [(t: Date, done: Int64)]] = [:]
    private let copySpeedWindow: TimeInterval = 10.0
    private var etaEmitByDest: [String: (t: Date, speed: Double, eta: TimeInterval?)] = [:]
    /// EMA-smoothed combined throughput (bytes/sec) per dest, feeding the ETA.
    private var etaSmoothedThroughputByDest: [String: Double] = [:]
    private let etaMinElapsed: TimeInterval = 2.0
    private let etaEmitInterval: TimeInterval = 3.0
    private let throughputWindow: TimeInterval = 30.0
    // Asymmetric: slow to believe a higher rate (resist early write-cache-burst
    // optimism), fast to believe a lower rate (climb to the true ETA quickly).
    private let emaAlphaUp: Double = 0.1
    private let emaAlphaDown: Double = 0.4

    /// `copyDoneNow` updates the stored copy progress (pass on copy emits, nil on
    /// verify emits). Reads live verified bytes from `verifiedBytesByDest`.
    private func combinedThroughputETA(
        destPath: String, copyDoneNow: Int64?, copyTotal: Int64,
        verifyMode: VerifyMode, jobStart: Date
    ) -> (speed: Double, eta: TimeInterval?) {
        if let c = copyDoneNow {
            copyDoneByDest[destPath] = max(copyDoneByDest[destPath] ?? 0, c)
        }
        let copyDone = copyDoneByDest[destPath] ?? 0
        let verifyDoneRaw = (verifiedBytesByDest[destPath] ?? 0) + (verifyInFlightByDest[destPath] ?? 0)
        let work = Self.combinedWork(
            copyDone: copyDone, copyTotal: copyTotal,
            verifyDone: verifyDoneRaw, verifyMode: verifyMode)
        let combinedDone = work.done
        let combinedTotal = work.total
        let now = Date()

        // Record a sample of cumulative combined work and keep a sliding window.
        var samples = combinedSamplesByDest[destPath] ?? []
        samples.append((now, combinedDone))
        let cutoff = now.addingTimeInterval(-throughputWindow)
        if let keepFrom = samples.firstIndex(where: { $0.t >= cutoff }), keepFrom > 0 {
            samples.removeFirst(keepFrom)
        }
        combinedSamplesByDest[destPath] = samples
        var copySamples = copySamplesByDest[destPath] ?? []
        copySamples.append((now, copyDone))
        let copyCutoff = now.addingTimeInterval(-copySpeedWindow)
        if let keepFrom = copySamples.firstIndex(where: { $0.t >= copyCutoff }), keepFrom > 0 {
            copySamples.removeFirst(keepFrom)
        }
        copySamplesByDest[destPath] = copySamples

        let elapsed = now.timeIntervalSince(jobStart)
        guard elapsed >= etaMinElapsed, combinedDone > 0, combinedTotal > 0, copyTotal > 0
        else { return (0, nil) }

        // Throttle the displayed value (hold between ticks).
        if let last = etaEmitByDest[destPath], now.timeIntervalSince(last.t) < etaEmitInterval {
            return (last.speed, last.eta)
        }

        // Windowed throughput = work done across the retained window, then
        // EMA-smoothed so a transient rate ripple does not swing the ETA.
        guard let oldest = samples.first else { return (0, nil) }
        let dt = now.timeIntervalSince(oldest.t)
        let db = combinedDone - oldest.done
        guard dt >= 0.5, db > 0 else {
            // Not enough movement yet — keep showing the last value if we have one.
            if let last = etaEmitByDest[destPath] { return (last.speed, last.eta) }
            return (0, nil)
        }
        let smoothed = Self.emaThroughput(
            previous: etaSmoothedThroughputByDest[destPath],
            raw: Double(db) / dt, alphaUp: emaAlphaUp, alphaDown: emaAlphaDown)
        etaSmoothedThroughputByDest[destPath] = smoothed

        let inVerifyTail = verifyMode != .off && copyDone >= copyTotal
        let combined = Self.computeCombinedSpeedETA(
            combinedDone: combinedDone, combinedTotal: combinedTotal,
            copyTotal: copyTotal, throughput: smoothed,
            verifyTailReadPasses: inVerifyTail ? (verifyMode == .paranoid ? 2 : 1) : nil)
        let speed = Self.displayedSpeed(
            combinedSpeed: combined.speed,
            copyRate: inVerifyTail ? nil : Self.windowedRate(copySamples, now: now))
        etaEmitByDest[destPath] = (now, speed, combined.eta)
        return (speed, combined.eta)
    }

    /// Bytes per second across a sample window, or nil before it spans 0.5 s.
    static func windowedRate(_ samples: [(t: Date, done: Int64)], now: Date) -> Double? {
        guard let oldest = samples.first, let newest = samples.last else { return nil }
        let dt = now.timeIntervalSince(oldest.t)
        guard dt >= 0.5 else { return nil }
        return Double(max(0, newest.done - oldest.done)) / dt
    }

    /// QA 2026-12-10 G2/#4: while copying, the readout showed combined throughput ÷ 2,
    /// which is half the real rate whenever verify has not started yet (one big clip
    /// is re-read only once fully copied) and climbed slowly through the cautious
    /// average. The speed shown while copying is now the measured copy rate; the
    /// ETA still counts the verify pass.
    static func displayedSpeed(combinedSpeed: Double, copyRate: Double?) -> Double {
        guard let copyRate, copyRate > 0 else { return combinedSpeed }
        return copyRate
    }

    /// Combined copy+verify work for the ETA model. Fast and Paranoid both run a
    /// verify pass (Fast re-reads every destination), so verify counts in BOTH the
    /// done and total figures; only `.off` is copy-only. Leaving it out made the
    /// ETA hit zero at copy end and show "Estimating…" through a long verify tail.
    static func combinedWork(
        copyDone: Int64, copyTotal: Int64, verifyDone: Int64, verifyMode: VerifyMode
    ) -> (done: Int64, total: Int64) {
        guard verifyMode != .off else { return (copyDone, copyTotal) }
        return (copyDone + verifyDone, copyTotal * 2)
    }

    enum ParanoidVerifyPass { case sourceReread, destReread }

    /// Paranoid verifies a file in two serial passes (source re-read, then
    /// destination re-read). Each pass fills half of the file's green-bar share,
    /// so the bar and ETA keep moving during the source pass of a big file
    /// instead of freezing until the destination pass starts.
    static func paranoidVerifyInFlight(
        pass: ParanoidVerifyPass, bytesRead: Int64, fileSize: Int64
    ) -> Int64 {
        let firstHalf = fileSize / 2
        switch pass {
        case .sourceReread:
            return min(bytesRead, fileSize) / 2
        case .destReread:
            let secondHalf = fileSize - firstHalf
            guard fileSize > 0 else { return 0 }
            return firstHalf + Int64(Double(secondHalf) * Double(min(bytesRead, fileSize)) / Double(fileSize))
        }
    }

    /// Asymmetric exponential moving average of throughput. First sample seeds the
    /// average. Afterwards it reacts FAST to slowdowns (`alphaDown`, raw < previous)
    /// and SLOW to speedups (`alphaUp`, raw > previous). This biases the estimate
    /// conservative: the ETA climbs quickly toward the truth when the real sustained
    /// rate is lower than an early write-cache burst, but resists optimism from
    /// transient fast spikes — the behaviour a backup tool's ETA should have.
    static func emaThroughput(
        previous: Double?, raw: Double, alphaUp: Double, alphaDown: Double
    ) -> Double {
        guard let previous else { return raw }
        let alpha = raw > previous ? alphaUp : alphaDown
        return previous + alpha * (raw - previous)
    }

    /// Pure speed/ETA math (no timing/throttle) so it can be unit-tested.
    /// `throughput` is the measured combined (copy+verify) bytes/sec. Speed =
    /// throughput ÷ verify factor (effective copy rate, predicts the verify
    /// slowdown). ETA = remaining combined work ÷ throughput (counts the verify
    /// pass from the start). Once copy is done (`verifyTailReadPasses` non-nil)
    /// the effective copy rate means nothing, so speed is the raw read rate:
    /// Paranoid reads each verified byte twice (source + dest passes).
    static func computeCombinedSpeedETA(
        combinedDone: Int64, combinedTotal: Int64, copyTotal: Int64, throughput: Double,
        verifyTailReadPasses: Int? = nil
    ) -> (speed: Double, eta: TimeInterval?) {
        guard throughput > 0, combinedDone > 0, copyTotal > 0 else { return (0, nil) }
        let verifyFactor = Double(combinedTotal) / Double(copyTotal)
        let speed = verifyTailReadPasses.map { throughput * Double($0) } ?? throughput / verifyFactor
        let remaining = combinedTotal - combinedDone
        let eta = remaining > 0 ? Double(remaining) / throughput : nil
        return (speed, eta)
    }

    /// Whether `copy` is byte for byte the start of `source` (an empty file is): a cut-off
    /// copy. An unreadable copy counts as one, an unreadable source does not.
    nonisolated static func isBeginning(
        of source: String, copy: String, chunkSz: Int = 4 * 1024 * 1024,
        sourceReads: SourceReads, sourceRoot: String,
        shouldCancel: @escaping @Sendable () -> Bool
    ) async throws -> Bool {
        try await Task.detached(priority: .utility) { () async throws -> Bool in
            let copyFD = open(copy, O_RDONLY)
            guard copyFD >= 0 else { return true }
            defer { close(copyFD) }
            Hashing.readPastCache(copyFD)
            let sourceFD = open(source, O_RDONLY)
            guard sourceFD >= 0 else {
                let error = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                if sourceReads.isDisconnected(error, root: sourceRoot) {
                    sourceReads.record(root: sourceRoot) { $0.disconnected = true }
                } else {
                    let file = SourceHealth.relative(source, root: sourceRoot)
                    sourceReads.record(root: sourceRoot) { $0.failedReads += 1; $0.note(file: file) }
                }
                return false
            }
            defer { close(sourceFD) }
            _ = fcntl(sourceFD, F_NOCACHE, 1)
            var buffer = [UInt8](repeating: 0, count: chunkSz)
            var offset: Int64 = 0
            while true {
                if shouldCancel() { throw CancellationError() }
                let n = buffer.withUnsafeMutableBytes { pread(copyFD, $0.baseAddress, chunkSz, off_t(offset)) }
                guard n > 0 else { return true }
                let data: Data?
                do {
                    data = try await sourceReads.readChunk(
                        fd: sourceFD, path: source, root: sourceRoot, offset: offset, count: n)
                } catch {
                    if shouldCancel() { throw CancellationError() }
                    return false
                }
                guard let data, data.count == n, data.elementsEqual(buffer[0..<n]) else { return false }
                offset += Int64(n)
            }
        }.value
    }

    /// Re-reads `url` with caching disabled and returns its xxh128 hex hash. `dropCache`
    /// also drops the pages already in memory: for any file this run did not write.
    /// Any open or read error is thrown — never mistaken for end of file.
    /// `onProgress`, if provided, is called with the cumulative bytes read so far
    /// each time another `reportEveryBytes` have been read (and once more at EOF if
    /// the tail since the last report is non-empty). Throttling by bytes (not time)
    /// keeps reporting deterministic and the hash loop tight.
    /// A SOURCE re-read passes `sourceReads` (and its root): every chunk then goes
    /// through the retrying, timed source read. Destination re-reads pass nil.
    nonisolated static func rereadHashDetached(
        url: URL, chunkSz: Int,
        dropCache: Bool,
        reportEveryBytes: Int64 = 16 * 1024 * 1024,
        perfKey: String = "verify",
        driveCall: DriveWatch.Call? = nil,
        shouldAbandon: (@Sendable () -> Bool)? = nil,
        sourceReads: SourceReads? = nil,
        sourceRoot: String = "",
        shouldCancel: (@Sendable () -> Bool)? = nil,
        onProgress: (@Sendable (Int64) async -> Void)? = nil
    ) async throws -> String {
        // A detached task does not inherit task-local values.
        let inLane = Self.inVerifyLane
        return try await Task.detached(priority: .utility) { () async throws -> String in
            if shouldAbandon?() == true { throw Error.verifyAbandoned }
            driveCall?.begin()
            let handle: FileHandle
            do {
                handle = try FileHandle(forReadingFrom: url)
            } catch {
                // A source that cannot even be opened again is a pulled card or a
                // failed read, never a silent "good".
                if let sourceReads {
                    if sourceReads.isDisconnected(error, root: sourceRoot) {
                        sourceReads.record(root: sourceRoot) { $0.disconnected = true }
                    } else {
                        let file = SourceHealth.relative(url.path, root: sourceRoot)
                        sourceReads.record(root: sourceRoot) { $0.failedReads += 1; $0.note(file: file) }
                    }
                }
                throw error
            }
            defer { try? handle.close() }
            if dropCache {
                Hashing.readPastCache(handle.fileDescriptor)
            } else {
                _ = fcntl(handle.fileDescriptor, F_NOCACHE, 1)
            }
            guard let hasher = XXH128StreamingHasher() else {
                throw Error.sourceReadFailed(LF("xxhash unavailable for %@", String(describing: url.path)))
            }
            var readSoFar: Int64 = 0
            var lastReported: Int64 = 0
            if let sourceReads {
                while true {
                    // Stop Now (verify lane) or Stop (before the copy) ends the re-read at
                    // the next chunk or retry pause, not at the end of the file.
                    if shouldAbandon?() == true { throw Error.verifyAbandoned }
                    if shouldCancel?() == true { throw CancellationError() }
                    let readStart = DispatchTime.now()
                    let offset = readSoFar
                    let chunk: Data?
                    do {
                        chunk = try await Self.$inVerifyLane.withValue(inLane) {
                            try await sourceReads.readChunk(
                                fd: handle.fileDescriptor, path: url.path, root: sourceRoot,
                                offset: offset, count: chunkSz)
                        }
                    } catch is CancellationError where shouldAbandon?() == true {
                        throw Error.verifyAbandoned
                    }
                    guard let data = chunk else { break }
                    IOPerfProbe.shared.record(
                        .verifyRead, key: perfKey,
                        nanos: DispatchTime.now().uptimeNanoseconds &- readStart.uptimeNanoseconds,
                        bytes: Int64(data.count))
                    IOPerfProbe.shared.measure(.verifyHash, key: perfKey, bytes: Int64(data.count)) {
                        hasher.update(data: data)
                    }
                    readSoFar += Int64(data.count)
                    if let onProgress, readSoFar - lastReported >= reportEveryBytes {
                        lastReported = readSoFar
                        await onProgress(readSoFar)
                    }
                }
                if let onProgress, readSoFar > lastReported {
                    await onProgress(readSoFar)
                }
                return hasher.finalize().hexString
            }
            // This is a tight synchronous loop with no `await` to drain the
            // autorelease pool, so FileHandle.read's autoreleased Data would
            // accumulate for the ENTIRE file (observed: 2 dests + source re-read
            // ~= 3x a multi-GB clip = >15 GB). Drain per chunk.
            while true {
                if shouldAbandon?() == true { throw Error.verifyAbandoned }
                if shouldCancel?() == true { throw CancellationError() }
                driveCall?.begin()
                let chunkLen = try autoreleasepool { () throws -> Int in
                    let readStart = DispatchTime.now()
                    if #available(macOS 10.15.4, *) {
                        guard let data = try handle.read(upToCount: chunkSz), !data.isEmpty else { return 0 }
                        IOPerfProbe.shared.record(
                            .verifyRead, key: perfKey,
                            nanos: DispatchTime.now().uptimeNanoseconds &- readStart.uptimeNanoseconds,
                            bytes: Int64(data.count))
                        IOPerfProbe.shared.measure(.verifyHash, key: perfKey, bytes: Int64(data.count)) {
                            hasher.update(data: data)
                        }
                        return data.count
                    } else {
                        let data = handle.readData(ofLength: chunkSz)
                        if data.isEmpty { return 0 }
                        IOPerfProbe.shared.record(
                            .verifyRead, key: perfKey,
                            nanos: DispatchTime.now().uptimeNanoseconds &- readStart.uptimeNanoseconds,
                            bytes: Int64(data.count))
                        IOPerfProbe.shared.measure(.verifyHash, key: perfKey, bytes: Int64(data.count)) {
                            hasher.update(data: data)
                        }
                        return data.count
                    }
                }
                if chunkLen == 0 { break }
                readSoFar += Int64(chunkLen)
                if let onProgress, readSoFar - lastReported >= reportEveryBytes {
                    lastReported = readSoFar
                    await onProgress(readSoFar)
                }
            }
            if let onProgress, readSoFar > lastReported {
                await onProgress(readSoFar)
            }
            return hasher.finalize().hexString
        }.value
    }
}
