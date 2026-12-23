import Foundation

struct TransferResult: Identifiable {
    let id: UUID = UUID()
    var configurationName: String
    let destination: String
    let startTime: Date
    var endTime: Date?
    var success: Bool = true
    var errorMessage: String?
    var warningMessage: String?
    /// Shown in red, apart from the warning (and an `Alert:` line in the copy log): a
    /// card history that disagrees with what FilmCan read, or a file kept without a
    /// second card read that the card now reads differently. Never changes `success`.
    var alertMessage: String?
    var filesTransferred: Int = 0
    var bytesTransferred: Int64 = 0
    var totalBytes: Int64 = 0
    var filesSkipped: Int = 0
    var errors: [String] = []
    var organizationRoots: [String: String] = [:]
    var logFilePath: String? = nil
    var hashListPath: String? = nil
    /// Every card's checksum list at this destination; `hashListPath` is the first one.
    var hashListPaths: [String] = []
    var hashRoots: [String] = []
    var transferredPaths: [String] = []
    var usedItemizedOutput: Bool = false
    var visibleFilesTransferred: Int? = nil
    var visibleFilesSkipped: Int? = nil
    var sourceHashes: [String: String] = [:]
    var wasPaused: Bool = false
    var wasVerified: Bool = false
    var destinationResults: [DestResult] = []
    var organizationPresetName: String? = nil
    var duplicatePolicy: OrganizationPreset.DuplicatePolicy? = nil
    var duplicateHits: Int = 0
    /// What the engine enumerated for this run and which unreadable items were ignored.
    /// Set on the aggregate fan-out result only; nil when the engine never got that far.
    var runPlan: RunPlan? = nil
    /// How each source root behaved while read (keyed by source path). Aggregate
    /// fan-out result only.
    var sourceHealth: [String: SourceHealth] = [:]

    var isAlreadyAtDestination: Bool {
        if filesTransferred > 0 {
            return false
        }
        if filesSkipped > 0 {
            return true
        }
        if duplicateHits > 0, duplicatePolicy == .skip {
            return true
        }
        return false
    }

    var isAlreadyAtDestinationAndVerified: Bool {
        success && wasVerified && isAlreadyAtDestination
    }
    
    var duration: TimeInterval? {
        guard let end = endTime else { return nil }
        return end.timeIntervalSince(startTime)
    }
    
    var formattedDuration: String {
        guard let dur = duration else { return "N/A" }
        return FilmCanFormatters.durationCompact(dur)
    }
    
    var summary: String {
        if success {
            let noun = filesTransferred == 1 ? "file" : "files"
            return "Transferred \(filesTransferred) \(noun)"
        } else {
            return "Failed: \(errorMessage ?? "Unknown error")"
        }
    }
}
