import Foundation

struct RunContext: Codable {
    var organizationPresetId: UUID?
    var cameraFolderTemplate: String?
    var soundFolderTemplate: String?
    var copyFolderContents: Bool
    var sourceMediaKinds: [String: SourceMediaKind]
    var duplicatePolicy: OrganizationPreset.DuplicatePolicy
    var hashListStyle: HashListStyle
    /// Source path → assigned roll name for this run (empty when numbering was off).
    var rollNames: [String: String] = [:]
    /// Episode / day / unit / camera format / movie of the run (Netflix folder tokens).
    /// Nil for entries recorded before it was kept.
    var shootMetadata: ShootMetadata? = nil
    /// The folder, naming and filter settings the run really used. The movie's own record
    /// can change or be deleted afterwards. Nil: the run had none, or an older entry.
    var preset: OrganizationPreset? = nil
    /// The run's settings as they were, to start another movie from. Nil in older entries.
    var settings: BackupConfiguration? = nil
}

extension RunContext {
    private enum CodingKeys: String, CodingKey {
        case organizationPresetId, cameraFolderTemplate, soundFolderTemplate, copyFolderContents
        case sourceMediaKinds, duplicatePolicy, hashListStyle, rollNames, shootMetadata
        case preset, settings
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        organizationPresetId = try c.decodeIfPresent(UUID.self, forKey: .organizationPresetId)
        cameraFolderTemplate = try c.decodeIfPresent(String.self, forKey: .cameraFolderTemplate)
        soundFolderTemplate = try c.decodeIfPresent(String.self, forKey: .soundFolderTemplate)
        copyFolderContents = try c.decode(Bool.self, forKey: .copyFolderContents)
        sourceMediaKinds = try c.decode([String: SourceMediaKind].self, forKey: .sourceMediaKinds)
        duplicatePolicy = try c.decode(OrganizationPreset.DuplicatePolicy.self, forKey: .duplicatePolicy)
        hashListStyle = try c.decode(HashListStyle.self, forKey: .hashListStyle)
        rollNames = try c.decodeIfPresent([String: String].self, forKey: .rollNames) ?? [:]
        shootMetadata = try c.decodeIfPresent(ShootMetadata.self, forKey: .shootMetadata)
        preset = try c.decodeIfPresent(OrganizationPreset.self, forKey: .preset)
        settings = try c.decodeIfPresent(BackupConfiguration.self, forKey: .settings)
    }
}

struct TransferHistoryEntry: Codable, Identifiable {
    var id: UUID = UUID()
    var configId: UUID?
    var configName: String
    var startedAt: Date
    var endedAt: Date
    var success: Bool
    var sources: [String]
    var destinations: [String]
    var results: [TransferResultRecord]
    var options: TransferOptionsSnapshot
    var hashListPath: String?
    var hashRoots: [String] = []
    var runContext: RunContext? = nil
}

struct TransferResultRecord: Codable, Identifiable {
    var id: UUID = UUID()
    var destination: String
    var success: Bool
    var errorMessage: String?
    var warningMessage: String?
    var alertMessage: String?
    var filesTransferred: Int
    var filesSkipped: Int
    var bytesTransferred: Int64
    var totalBytes: Int64 = 0
    var startTime: Date
    var endTime: Date?
    var logFilePath: String?
    var hashListPath: String?
    /// One list per card of the run. Empty in older entries, which kept the first only.
    var hashListPaths: [String] = []
    /// A few lines of each simple hidden list, by list path (`HistoryDataCheck.samples`).
    var hashListSamples: [String: [String]] = [:]
    /// Set when a failed destination was completed afterwards with Retry.
    var repairedAt: Date?
    var hashRoots: [String] = []
    var visibleFilesTransferred: Int?
    var visibleFilesSkipped: Int?
    var wasPaused: Bool = false
    var wasVerified: Bool = false
    var organizationPresetName: String?
    var duplicatePolicy: String?
    var duplicateHits: Int = 0
    /// How each source card read during the run (keyed by source path). Empty for
    /// entries recorded before it was kept.
    var sourceHealth: [String: SourceHealth] = [:]
    /// The PDF report, once written (it is made after the run is recorded).
    var reportPath: String?
    /// Why the report, or its copy on this Mac, is missing.
    var reportProblem: String?
    /// What the card held that was left out, named as the report names it: the first
    /// `leftOutLimit`, and how many there were.
    var leftOut: [String] = []
    var leftOutCount: Int = 0
    static let leftOutLimit = 50
    /// The user stopped this drive's copy.
    var stopped = false
}

extension TransferHistoryEntry {
    /// What keeps a run that succeeded from being green.
    enum Reserve: Equatable {
        case alert(String)
        case warning(String)

        var text: String {
            switch self {
            case .alert(let text), .warning(let text): return text
            }
        }

        static func of(_ results: [TransferResultRecord]) -> Reserve? {
            func joined(_ parts: [String?]) -> String {
                var seen = Set<String>()
                return parts.compactMap { $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }
                    .joined(separator: " ")
            }
            let alerts = joined(results.map(\.alertMessage))
            if !alerts.isEmpty { return .alert(alerts) }
            let warnings = joined(results.flatMap { r -> [String?] in
                [r.leftOutText, SourceHealthNotice.messageLine(for: r.sourceHealth), r.warningMessage]
            })
            return warnings.isEmpty ? nil : .warning(warnings)
        }
    }

    /// Not done because the user stopped it, and for no other reason.
    var wasStopped: Bool {
        let undone = results.filter { !$0.success }
        return !success && !undone.isEmpty && undone.allSatisfy(\.wasStopped)
    }

    /// Nil for a failed entry, which is already red.
    var reserve: Reserve? { success ? Reserve.of(results) : nil }
}

extension TransferResultRecord {
    var reserve: TransferHistoryEntry.Reserve? { success ? .of([self]) : nil }

    /// Entries written before `stopped` was kept only have the sentence.
    var wasStopped: Bool {
        !success && (stopped || errorMessage == "Cancelled by user"
                     || errorMessage == DestFailureReason.userCancel.displayMessage)
    }

    fileprivate var leftOutText: String? {
        guard leftOutCount > 0 else { return nil }
        let more = leftOutCount - leftOut.count
        return LF("Left out of this backup: %@", leftOut.joined(separator: listSeparator)
                  + (more > 0 ? LF(", and %@ more", String(describing: more)) : ""))
    }
}

struct TransferOptionsSnapshot: Codable, Equatable {
    var copyFolderContents: Bool
    var runInParallel: Bool
    var organizationPresetName: String?
    var logEnabled: Bool
    var copyEngine: String
    var duplicatePolicy: String
    var duplicateCounterTemplate: String
    var useChecksum: Bool
    var checksumChoice: String
    var postVerify: Bool
    var onlyCopyChanged: Bool
    var reuseOrganizedFiles: Bool
    var allowResume: Bool
    var deleteExtraFiles: Bool
    var updateInPlace: Bool
    var customArgs: String
}

extension TransferOptionsSnapshot {
    private enum CodingKeys: String, CodingKey {
        case copyFolderContents
        case runInParallel
        case organizationPresetName
        case logEnabled
        case copyEngine
        case duplicatePolicy
        case duplicateCounterTemplate
        case useChecksum
        case checksumChoice
        case postVerify
        case onlyCopyChanged
        case reuseOrganizedFiles
        case allowResume
        case deleteExtraFiles
        case updateInPlace
        case customArgs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        copyFolderContents = try c.decodeIfPresent(Bool.self, forKey: .copyFolderContents) ?? false
        runInParallel = try c.decodeIfPresent(Bool.self, forKey: .runInParallel) ?? false
        organizationPresetName = try c.decodeIfPresent(String.self, forKey: .organizationPresetName)
        logEnabled = try c.decodeIfPresent(Bool.self, forKey: .logEnabled) ?? true
        copyEngine = try c.decodeIfPresent(String.self, forKey: .copyEngine) ?? "rsync"
        duplicatePolicy = try c.decodeIfPresent(String.self, forKey: .duplicatePolicy) ?? OrganizationPreset.DuplicatePolicy.increment.rawValue
        duplicateCounterTemplate = try c.decodeIfPresent(String.self, forKey: .duplicateCounterTemplate) ?? "_001"
        useChecksum = try c.decodeIfPresent(Bool.self, forKey: .useChecksum) ?? false
        checksumChoice = try c.decodeIfPresent(String.self, forKey: .checksumChoice) ?? FilmCanHashAlgorithm.xxh128.rawValue
        postVerify = try c.decodeIfPresent(Bool.self, forKey: .postVerify) ?? false
        onlyCopyChanged = try c.decodeIfPresent(Bool.self, forKey: .onlyCopyChanged) ?? false
        reuseOrganizedFiles = try c.decodeIfPresent(Bool.self, forKey: .reuseOrganizedFiles) ?? false
        allowResume = try c.decodeIfPresent(Bool.self, forKey: .allowResume) ?? false
        deleteExtraFiles = try c.decodeIfPresent(Bool.self, forKey: .deleteExtraFiles) ?? false
        updateInPlace = try c.decodeIfPresent(Bool.self, forKey: .updateInPlace) ?? false
        customArgs = try c.decodeIfPresent(String.self, forKey: .customArgs) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(copyFolderContents, forKey: .copyFolderContents)
        try c.encode(runInParallel, forKey: .runInParallel)
        try c.encodeIfPresent(organizationPresetName, forKey: .organizationPresetName)
        try c.encode(logEnabled, forKey: .logEnabled)
        try c.encode(copyEngine, forKey: .copyEngine)
        try c.encode(duplicatePolicy, forKey: .duplicatePolicy)
        try c.encode(duplicateCounterTemplate, forKey: .duplicateCounterTemplate)
        try c.encode(useChecksum, forKey: .useChecksum)
        try c.encode(checksumChoice, forKey: .checksumChoice)
        try c.encode(postVerify, forKey: .postVerify)
        try c.encode(onlyCopyChanged, forKey: .onlyCopyChanged)
        try c.encode(reuseOrganizedFiles, forKey: .reuseOrganizedFiles)
        try c.encode(allowResume, forKey: .allowResume)
        try c.encode(deleteExtraFiles, forKey: .deleteExtraFiles)
        try c.encode(updateInPlace, forKey: .updateInPlace)
        try c.encode(customArgs, forKey: .customArgs)
    }
}

extension TransferResultRecord {
    private enum CodingKeys: String, CodingKey {
        case reportPath, reportProblem, hashListPaths, hashListSamples, repairedAt
        case id, destination, success, errorMessage, warningMessage, alertMessage, filesTransferred, filesSkipped, bytesTransferred
        case totalBytes, startTime, endTime, logFilePath, hashListPath, hashRoots
        case visibleFilesTransferred, visibleFilesSkipped, wasPaused, wasVerified
        case organizationPresetName, duplicatePolicy, duplicateHits, sourceHealth, leftOut, leftOutCount, stopped
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        destination = try c.decodeIfPresent(String.self, forKey: .destination) ?? ""
        success = try c.decodeIfPresent(Bool.self, forKey: .success) ?? false
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
        warningMessage = try c.decodeIfPresent(String.self, forKey: .warningMessage)
        alertMessage = try c.decodeIfPresent(String.self, forKey: .alertMessage)
        filesTransferred = try c.decodeIfPresent(Int.self, forKey: .filesTransferred) ?? 0
        filesSkipped = try c.decodeIfPresent(Int.self, forKey: .filesSkipped) ?? 0
        bytesTransferred = try c.decodeIfPresent(Int64.self, forKey: .bytesTransferred) ?? 0
        totalBytes = try c.decodeIfPresent(Int64.self, forKey: .totalBytes) ?? 0
        startTime = try c.decodeIfPresent(Date.self, forKey: .startTime) ?? Date()
        endTime = try c.decodeIfPresent(Date.self, forKey: .endTime)
        logFilePath = try c.decodeIfPresent(String.self, forKey: .logFilePath)
        hashListPath = try c.decodeIfPresent(String.self, forKey: .hashListPath)
        hashRoots = try c.decodeIfPresent([String].self, forKey: .hashRoots) ?? []
        hashListPaths = try c.decodeIfPresent([String].self, forKey: .hashListPaths) ?? []
        hashListSamples = try c.decodeIfPresent([String: [String]].self, forKey: .hashListSamples) ?? [:]
        repairedAt = try c.decodeIfPresent(Date.self, forKey: .repairedAt)
        visibleFilesTransferred = try c.decodeIfPresent(Int.self, forKey: .visibleFilesTransferred)
        visibleFilesSkipped = try c.decodeIfPresent(Int.self, forKey: .visibleFilesSkipped)
        wasPaused = try c.decodeIfPresent(Bool.self, forKey: .wasPaused) ?? false
        wasVerified = try c.decodeIfPresent(Bool.self, forKey: .wasVerified) ?? false
        organizationPresetName = try c.decodeIfPresent(String.self, forKey: .organizationPresetName)
        duplicatePolicy = try c.decodeIfPresent(String.self, forKey: .duplicatePolicy)
        duplicateHits = try c.decodeIfPresent(Int.self, forKey: .duplicateHits) ?? 0
        sourceHealth = try c.decodeIfPresent([String: SourceHealth].self, forKey: .sourceHealth) ?? [:]
        reportPath = try c.decodeIfPresent(String.self, forKey: .reportPath)
        reportProblem = try c.decodeIfPresent(String.self, forKey: .reportProblem)
        leftOut = try c.decodeIfPresent([String].self, forKey: .leftOut) ?? []
        leftOutCount = try c.decodeIfPresent(Int.self, forKey: .leftOutCount) ?? 0
        stopped = try c.decodeIfPresent(Bool.self, forKey: .stopped) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(destination, forKey: .destination)
        try c.encode(success, forKey: .success)
        try c.encodeIfPresent(errorMessage, forKey: .errorMessage)
        try c.encodeIfPresent(warningMessage, forKey: .warningMessage)
        try c.encodeIfPresent(alertMessage, forKey: .alertMessage)
        try c.encode(filesTransferred, forKey: .filesTransferred)
        try c.encode(filesSkipped, forKey: .filesSkipped)
        try c.encode(bytesTransferred, forKey: .bytesTransferred)
        try c.encode(totalBytes, forKey: .totalBytes)
        try c.encode(startTime, forKey: .startTime)
        try c.encodeIfPresent(endTime, forKey: .endTime)
        try c.encodeIfPresent(logFilePath, forKey: .logFilePath)
        try c.encodeIfPresent(hashListPath, forKey: .hashListPath)
        try c.encode(hashRoots, forKey: .hashRoots)
        if !hashListPaths.isEmpty { try c.encode(hashListPaths, forKey: .hashListPaths) }
        if !hashListSamples.isEmpty { try c.encode(hashListSamples, forKey: .hashListSamples) }
        try c.encodeIfPresent(repairedAt, forKey: .repairedAt)
        try c.encodeIfPresent(visibleFilesTransferred, forKey: .visibleFilesTransferred)
        try c.encodeIfPresent(visibleFilesSkipped, forKey: .visibleFilesSkipped)
        try c.encode(wasPaused, forKey: .wasPaused)
        try c.encode(wasVerified, forKey: .wasVerified)
        try c.encodeIfPresent(organizationPresetName, forKey: .organizationPresetName)
        try c.encodeIfPresent(duplicatePolicy, forKey: .duplicatePolicy)
        try c.encode(duplicateHits, forKey: .duplicateHits)
        if !sourceHealth.isEmpty { try c.encode(sourceHealth, forKey: .sourceHealth) }
        try c.encodeIfPresent(reportPath, forKey: .reportPath)
        try c.encodeIfPresent(reportProblem, forKey: .reportProblem)
        if !leftOut.isEmpty { try c.encode(leftOut, forKey: .leftOut) }
        if leftOutCount > 0 { try c.encode(leftOutCount, forKey: .leftOutCount) }
        if stopped { try c.encode(stopped, forKey: .stopped) }
    }

    init(from result: TransferResult) {
        destination = result.destination
        success = result.success
        errorMessage = result.errorMessage
        warningMessage = result.warningMessage
        alertMessage = result.alertMessage
        filesTransferred = result.filesTransferred
        filesSkipped = result.filesSkipped
        bytesTransferred = result.bytesTransferred
        totalBytes = result.totalBytes
        startTime = result.startTime
        endTime = result.endTime
        logFilePath = result.logFilePath
        hashListPath = result.hashListPath
        hashListPaths = result.hashListPaths
        hashRoots = result.hashRoots
        visibleFilesTransferred = result.visibleFilesTransferred
        visibleFilesSkipped = result.visibleFilesSkipped
        wasPaused = result.wasPaused
        wasVerified = result.wasVerified
        organizationPresetName = result.organizationPresetName
        duplicatePolicy = result.duplicatePolicy?.rawValue
        duplicateHits = result.duplicateHits
        sourceHealth = result.sourceHealth
        stopped = !result.success && result.destinationResults.first?.failureReason == .userCancel
    }
}

extension TransferOptionsSnapshot {
    init(config: BackupConfiguration, presetName: String?) {
        copyFolderContents = config.copyFolderContents
        runInParallel = config.runInParallel
        organizationPresetName = presetName
        logEnabled = config.logEnabled
        copyEngine = "custom"
        duplicatePolicy = config.duplicatePolicy.rawValue
        duplicateCounterTemplate = config.duplicateCounterTemplate
        useChecksum = false
        checksumChoice = FilmCanHashAlgorithm.xxh128.rawValue
        postVerify = config.engineOptions.postVerify
        onlyCopyChanged = config.engineOptions.onlyCopyChanged
        reuseOrganizedFiles = config.engineOptions.reuseOrganizedFiles
        allowResume = config.engineOptions.allowResume
        deleteExtraFiles = false
        updateInPlace = false
        customArgs = ""
    }
}
