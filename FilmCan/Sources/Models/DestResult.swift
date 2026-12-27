import Foundation

struct DestResult: Equatable {
    var destinationPath: String
    var displayName: String
    var success: Bool = false
    var filesTransferred: Int = 0
    var filesSkipped: Int = 0
    var filesFailedAfterCopy: Int = 0
    var bytesTransferred: Int64 = 0
    var failureReason: DestFailureReason?
    var mhlPath: String?
    /// Every roll's manifest at this destination (one per roll). `mhlPath` is only
    /// the first; repair and anything that must cover the whole run reads this.
    var mhlPaths: [String] = []
    /// Non-nil when the copy + verify succeeded but the ASC MHL manifest could not
    /// be sealed (data is safe; only the chain-of-custody deliverable is missing).
    /// Carries the seal error so the UI can explain it. Distinct from `failureReason`
    /// — this never makes `success` false.
    var manifestUnsealedReason: String?
    var durationSec: TimeInterval = 0
    var verifyMode: VerifyMode = .paranoid
    /// Manifest-relative names of files actually copied this run (truthful list,
    /// independent of the cumulative hash list).
    var transferredFileNames: [String] = []
    /// Those of `transferredFileNames` that were already at the destination: compared with
    /// the card and kept, not written by this run.
    var adoptedFileNames: [String] = []
    /// Source root path → roll folder written at this destination this run. Roots whose
    /// files were all skipped (resume) are absent.
    var rollFolders: [String: String] = [:]
    /// Source root path → the folder its files were planned into at this destination, for
    /// EVERY planned root: also a card already there in full, or one no file of which could
    /// be written (its folder may not exist).
    var plannedRollFolders: [String: String] = [:]
    /// The same for single files picked as a source: they have no roll of their own.
    var plannedLooseFolders: [String: String] = [:]
    /// Source root path → names of the files this run wrote and kept for that root, as in
    /// `transferredFileNames`. Two cards can hold a clip of the same name.
    var transferredByRoot: [String: [String]] = [:]
    /// Source root path → the card's own file paths (relative to its roll folder), for
    /// flat rolls only ("Copy folder contents only"). Their roll folder is shared with
    /// whatever else sits there, so the report and the catalog list these, never the
    /// whole folder. Names as they are on this drive (counter names included).
    var flatRollFiles: [String: [String]] = [:]
    /// Source root path → every file of this run for that root, for all rolls. Names relative
    /// to the roll folder and as they are on this drive. A repair must bring back each one.
    var plannedRollFiles: [String: [String]] = [:]
    /// Absolute source paths whose bytes at this destination were compared by hash in
    /// this run: copied and checked (Fast/Paranoid), or already there and re-hashed
    /// (or recorded by an earlier checked run). The card seal and the catalog's
    /// "verified" flag require every planned file here; a run with Verification Off
    /// leaves it empty.
    var verifiedSourcePaths: Set<String> = []
    /// Bytes this destination needed this run (after resume). 0 when unknown.
    var bytesPlanned: Int64 = 0
    var historyNotes: [String] = []
    /// Card history disagreements (the card's checksum differs from what FilmCan read):
    /// shown as errors, apart from the harmless `historyNotes`. Also a file Fast kept
    /// without a second card read that the card now reads differently.
    var historyErrors: [String] = []
    /// The source roots those disagreements are about.
    var historyErrorRoots: Set<String> = []
    /// Fast: roll-relative names of files whose second card read failed (read error or
    /// card gone) while the destination re-read matched the copy-time hash. Kept, with a note.
    var sourceNotRereadFiles: [String] = []
    /// Paranoid: roll-relative names of complete copies kept here although the card could
    /// not be read again. Not verified: the destination fails, no hash list names them.
    var keptUnverifiedFiles: [String] = []
    /// Copied by an earlier run without a check, and compared with their checksum by this one.
    var provedLaterFiles: [String] = []
    /// Files copied here that did not pass the check: moved aside, not in the list.
    var mismatchedFiles: [String] = []
    /// Source root path → planned files that are not here because a different file
    /// already holds their name.
    var conflictFiles: [String: [String]] = [:]

    /// Source root path → where its files are, or should be, for every source of the run.
    var reportFolders: [String: String] {
        plannedLooseFolders.merging(plannedRollFolders) { $1 }.merging(rollFolders) { $1 }
    }

    /// Files this run wrote, for display: a kept file counts as already there.
    var filesWritten: Int { max(0, filesTransferred - adoptedFileNames.count) }
    var filesAlreadyThere: Int { filesSkipped + adoptedFileNames.count }
    /// Names of the files this run wrote. Two cards can hold a clip of the same name, so
    /// each kept file takes out one name only.
    var writtenFileNames: [String] {
        var kept = Dictionary(adoptedFileNames.map { ($0, 1) }, uniquingKeysWith: +)
        return transferredFileNames.filter { name in
            guard let n = kept[name], n > 0 else { return true }
            kept[name] = n - 1
            return false
        }
    }
}
