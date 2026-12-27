import Foundation

struct BackupConfiguration: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String = "New Backup"
    var sourcePaths: [String] = []
    var destinationPaths: [String] = []
    var engineOptions: EngineOptions = EngineOptions()
    var logEnabled: Bool = true
    /// Write a PDF report (with clip thumbnails) next to each transfer log.
    var reportEnabled: Bool = false
    var logLocation: LogLocation = .sameAsDestination
    var customLogPath: String = ""
    var logFileNameTemplate: String = "transfer_{datetime}"
    var selectedOrganizationPresetId: UUID?
    var organizationReuseByDestination: [String: OrganizationReuseInfo] = [:]
    var copyFolderContents: Bool = false
    /// Ignore prior hash lists and re-copy every file (disables resume skip).
    var forceRecopy: Bool = false
    // Netflix shoot metadata (used by the Netflix Ingest preset's folder tokens).
    var episode: String = ""
    var day: String = ""
    var unit: String = ""
    var cameraFormat: String = ""
    /// Hash-list format written by the engine (ASC MHL vs simple hidden).
    var hashListStyle: HashListStyle = .ascMHL
    var runInParallel: Bool = false
    /// How the FilmCan fan-out engine writes to multiple destinations.
    var destinationCopyMode: DestinationCopyMode = .automatic
    var sourceAutoDetectEnabled: Bool = false
    var sourceAutoDetectPatterns: [String] = []
    /// Camera/Sound tag per source path (absent ⇒ camera). Netflix routing.
    var sourceMediaKinds: [String: SourceMediaKind] = [:]
    /// Card (`RollNumberer.cardKey`) each tag above was given to: another card that mounts
    /// at the same path does not inherit it.
    var sourceMediaKindCards: [String: String] = [:]
    /// Auto-tag a source as Sound when its path/volume matches one of these patterns.
    var soundAutoDetectEnabled: Bool = false
    var soundAutoDetectPatterns: [String] = []
    /// Sound cards are never wiped: copy only the dated folder of the day, not the root.
    var soundDayFolderAutoDetect: Bool = false
    /// Editable Camera/Sound folder templates for the Netflix preset. Empty ⇒ use
    /// the preset's built-in template.
    var cameraFolderTemplate: String = "{date}_{episode}_{day}_{unit}/Camera_Media/{cameraFormat}"
    var soundFolderTemplate: String = "{date}_{episode}_{day}_{unit}/Sound_Media"
    /// Automatic roll names (A001/S001...). Off by default.
    var rollNumbering: RollNumbering = RollNumbering()
    /// Roll folder given to a generic-named card (Untitled, DJI...), keyed by card
    /// identity (`RollNumberer.cardKey`), never by path: every Sony card mounts at the same path.
    var genericRollNames: [String: String] = [:]
    /// Advance `day` by one on the first backup of each new calendar day.
    var dayAutoAdvance: Bool = false
    /// Recognise camera/sound cards from their folder layout and add them as sources.
    var cardAutoDetectEnabled: Bool = false
    /// Transient: source path -> roll name for the current run. Filled by
    /// `TransferViewModel`; deliberately NOT in CodingKeys (never persisted).
    var runRollNames: [String: String] = [:]
    /// Made by a Quick Copy window, for one copy. Never persisted either.
    var isQuickCopy = false
    /// Sources/destinations kept in the list but left out of the backup (unchecked).
    var excludedSourcePaths: Set<String> = []
    /// Card (`FilmDriveDetector.cardWitness`) each source was unticked for: another card
    /// that mounts at the same path arrives ticked.
    var excludedSourceCards: [String: String] = [:]
    /// Day folders the user added: auto-detection never swaps them for today's.
    var handPickedDayFolders: Set<String> = []
    var excludedDestinationPaths: Set<String> = []
    var destinationAutoDetectEnabled: Bool = false
    var destinationAutoDetectPatterns: [String] = []
    var duplicatePolicy: OrganizationPreset.DuplicatePolicy = .ask
    var duplicateCounterTemplate: String = "_001"
    var reVerifyExistingOnResume: Bool = false
    var organizationFolderTemplate: String = ""
    var organizationRenameTemplate: String = ""
    var organizationUseFolderTemplate: Bool = false
    var organizationUseRenameTemplate: Bool = false
    var organizationRenameOnlyPatterns: [String] = []
    var organizationIncludePatterns: [String] = []
    var organizationExcludePatterns: [String] = []
    var organizationCopyOnlyPatterns: [String] = []
    var organizationUseCustomDate: Bool = false
    var organizationCustomDate: Date = Date()
    var offOrganizationFolderTemplate: String = ""
    var offOrganizationRenameTemplate: String = ""
    var offOrganizationUseFolderTemplate: Bool = false
    var offOrganizationUseRenameTemplate: Bool = false
    var offOrganizationRenameOnlyPatterns: [String] = []
    var offOrganizationIncludePatterns: [String] = []
    var offOrganizationExcludePatterns: [String] = []
    var offOrganizationCopyOnlyPatterns: [String] = []
    var offOrganizationUseCustomDate: Bool = false
    var offOrganizationCustomDate: Date = Date()
    var createdAt: Date = Date()
    var lastUsedAt: Date?
    var webhookTemplateFormatVersion: Int = 1
    /// Bumped when the on-disk shape changes in a way a reader must know about.
    var schemaVersion: Int = 1

    enum LogLocation: String, Codable, CaseIterable {
        case sameAsDestination = "same"
        case custom = "custom"
    }
    
    // Custom decoder: migrate old single-source configs saved as "sourcePath"
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id           = try c.decodeIfPresent(UUID.self,   forKey: .id)           ?? UUID()
        name         = try c.decodeIfPresent(String.self, forKey: .name)         ?? "New Backup"
        destinationPaths = try c.decodeIfPresent([String].self, forKey: .destinationPaths) ?? []
        engineOptions = try c.decodeIfPresent(EngineOptions.self, forKey: .engineOptions) ?? EngineOptions()
        logEnabled = try c.decodeIfPresent(Bool.self, forKey: .logEnabled) ?? true
        reportEnabled = try c.decodeIfPresent(Bool.self, forKey: .reportEnabled) ?? false
        logLocation  = try c.decodeIfPresent(LogLocation.self, forKey: .logLocation) ?? .sameAsDestination
        customLogPath = try c.decodeIfPresent(String.self, forKey: .customLogPath) ?? ""
        logFileNameTemplate = try c.decodeIfPresent(String.self, forKey: .logFileNameTemplate) ?? "transfer_{datetime}"
        selectedOrganizationPresetId = try c.decodeIfPresent(UUID.self, forKey: .selectedOrganizationPresetId)
        organizationReuseByDestination = try c.decodeIfPresent([String: OrganizationReuseInfo].self, forKey: .organizationReuseByDestination) ?? [:]
        copyFolderContents = try c.decodeIfPresent(Bool.self, forKey: .copyFolderContents) ?? false
        forceRecopy = try c.decodeIfPresent(Bool.self, forKey: .forceRecopy) ?? false
        episode = try c.decodeIfPresent(String.self, forKey: .episode) ?? ""
        day = try c.decodeIfPresent(String.self, forKey: .day) ?? ""
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? ""
        cameraFormat = try c.decodeIfPresent(String.self, forKey: .cameraFormat) ?? ""
        hashListStyle = try c.decodeIfPresent(HashListStyle.self, forKey: .hashListStyle) ?? .ascMHL
        runInParallel = try c.decodeIfPresent(Bool.self,   forKey: .runInParallel) ?? false
        destinationCopyMode = try c.decodeIfPresent(DestinationCopyMode.self, forKey: .destinationCopyMode) ?? .automatic
        sourceAutoDetectEnabled = try c.decodeIfPresent(Bool.self, forKey: .sourceAutoDetectEnabled) ?? false
        sourceAutoDetectPatterns = try c.decodeIfPresent([String].self, forKey: .sourceAutoDetectPatterns) ?? []
        sourceMediaKinds = try c.decodeIfPresent([String: SourceMediaKind].self, forKey: .sourceMediaKinds) ?? [:]
        sourceMediaKindCards = try c.decodeIfPresent([String: String].self, forKey: .sourceMediaKindCards) ?? [:]
        soundAutoDetectEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundAutoDetectEnabled) ?? false
        soundAutoDetectPatterns = try c.decodeIfPresent([String].self, forKey: .soundAutoDetectPatterns) ?? []
        soundDayFolderAutoDetect = try c.decodeIfPresent(Bool.self, forKey: .soundDayFolderAutoDetect) ?? false
        cameraFolderTemplate = try c.decodeIfPresent(String.self, forKey: .cameraFolderTemplate) ?? "{date}_{episode}_{day}_{unit}/Camera_Media/{cameraFormat}"
        soundFolderTemplate = try c.decodeIfPresent(String.self, forKey: .soundFolderTemplate) ?? "{date}_{episode}_{day}_{unit}/Sound_Media"
        rollNumbering = try c.decodeIfPresent(RollNumbering.self, forKey: .rollNumbering) ?? RollNumbering()
        genericRollNames = try c.decodeIfPresent([String: String].self, forKey: .genericRollNames) ?? [:]
        dayAutoAdvance = try c.decodeIfPresent(Bool.self, forKey: .dayAutoAdvance) ?? false
        cardAutoDetectEnabled = try c.decodeIfPresent(Bool.self, forKey: .cardAutoDetectEnabled) ?? false
        destinationAutoDetectEnabled = try c.decodeIfPresent(Bool.self, forKey: .destinationAutoDetectEnabled) ?? false
        destinationAutoDetectPatterns = try c.decodeIfPresent([String].self, forKey: .destinationAutoDetectPatterns) ?? []
        duplicatePolicy = try c.decodeIfPresent(OrganizationPreset.DuplicatePolicy.self, forKey: .duplicatePolicy) ?? .ask
        duplicateCounterTemplate = try c.decodeIfPresent(String.self, forKey: .duplicateCounterTemplate) ?? "_001"
        reVerifyExistingOnResume = try c.decodeIfPresent(Bool.self, forKey: .reVerifyExistingOnResume) ?? false
        organizationFolderTemplate = try c.decodeIfPresent(String.self, forKey: .organizationFolderTemplate) ?? ""
        organizationRenameTemplate = try c.decodeIfPresent(String.self, forKey: .organizationRenameTemplate) ?? ""
        organizationUseFolderTemplate = try c.decodeIfPresent(Bool.self, forKey: .organizationUseFolderTemplate)
            ?? !organizationFolderTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        organizationUseRenameTemplate = try c.decodeIfPresent(Bool.self, forKey: .organizationUseRenameTemplate)
            ?? !organizationRenameTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        organizationRenameOnlyPatterns = try c.decodeIfPresent([String].self, forKey: .organizationRenameOnlyPatterns) ?? []
        organizationIncludePatterns = try c.decodeIfPresent([String].self, forKey: .organizationIncludePatterns) ?? []
        organizationExcludePatterns = try c.decodeIfPresent([String].self, forKey: .organizationExcludePatterns) ?? []
        organizationCopyOnlyPatterns = try c.decodeIfPresent([String].self, forKey: .organizationCopyOnlyPatterns) ?? []
        organizationUseCustomDate = try c.decodeIfPresent(Bool.self, forKey: .organizationUseCustomDate) ?? false
        organizationCustomDate = try c.decodeIfPresent(Date.self, forKey: .organizationCustomDate) ?? Date()
        offOrganizationFolderTemplate = try c.decodeIfPresent(String.self, forKey: .offOrganizationFolderTemplate) ?? organizationFolderTemplate
        offOrganizationRenameTemplate = try c.decodeIfPresent(String.self, forKey: .offOrganizationRenameTemplate) ?? organizationRenameTemplate
        offOrganizationUseFolderTemplate = try c.decodeIfPresent(Bool.self, forKey: .offOrganizationUseFolderTemplate) ?? organizationUseFolderTemplate
        offOrganizationUseRenameTemplate = try c.decodeIfPresent(Bool.self, forKey: .offOrganizationUseRenameTemplate) ?? organizationUseRenameTemplate
        offOrganizationRenameOnlyPatterns = try c.decodeIfPresent([String].self, forKey: .offOrganizationRenameOnlyPatterns) ?? organizationRenameOnlyPatterns
        offOrganizationIncludePatterns = try c.decodeIfPresent([String].self, forKey: .offOrganizationIncludePatterns) ?? organizationIncludePatterns
        offOrganizationExcludePatterns = try c.decodeIfPresent([String].self, forKey: .offOrganizationExcludePatterns) ?? organizationExcludePatterns
        offOrganizationCopyOnlyPatterns = try c.decodeIfPresent([String].self, forKey: .offOrganizationCopyOnlyPatterns) ?? organizationCopyOnlyPatterns
        offOrganizationUseCustomDate = try c.decodeIfPresent(Bool.self, forKey: .offOrganizationUseCustomDate) ?? organizationUseCustomDate
        offOrganizationCustomDate = try c.decodeIfPresent(Date.self, forKey: .offOrganizationCustomDate) ?? organizationCustomDate
        createdAt    = try c.decodeIfPresent(Date.self,   forKey: .createdAt)    ?? Date()
        lastUsedAt   = try c.decodeIfPresent(Date.self,   forKey: .lastUsedAt)
        webhookTemplateFormatVersion = try c.decodeIfPresent(Int.self, forKey: .webhookTemplateFormatVersion) ?? 1
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        sourcePaths = try c.decodeIfPresent([String].self, forKey: .sourcePaths) ?? []
        excludedSourcePaths = try c.decodeIfPresent(Set<String>.self, forKey: .excludedSourcePaths) ?? []
        excludedSourceCards = try c.decodeIfPresent([String: String].self, forKey: .excludedSourceCards) ?? [:]
        handPickedDayFolders = try c.decodeIfPresent(Set<String>.self, forKey: .handPickedDayFolders) ?? []
        excludedDestinationPaths = try c.decodeIfPresent(Set<String>.self, forKey: .excludedDestinationPaths) ?? []
    }
    
    // Explicit memberwise init used internally
    init() {}
    
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id,               forKey: .id)
        try c.encode(name,             forKey: .name)
        try c.encode(sourcePaths,      forKey: .sourcePaths)
        try c.encode(destinationPaths, forKey: .destinationPaths)
        try c.encode(engineOptions,    forKey: .engineOptions)
        try c.encode(logEnabled,       forKey: .logEnabled)
        try c.encode(reportEnabled,    forKey: .reportEnabled)
        try c.encode(logLocation,      forKey: .logLocation)
        try c.encode(customLogPath,    forKey: .customLogPath)
        try c.encode(logFileNameTemplate, forKey: .logFileNameTemplate)
        try c.encodeIfPresent(selectedOrganizationPresetId, forKey: .selectedOrganizationPresetId)
        try c.encode(organizationReuseByDestination, forKey: .organizationReuseByDestination)
        try c.encode(copyFolderContents, forKey: .copyFolderContents)
        try c.encode(forceRecopy, forKey: .forceRecopy)
        try c.encode(episode, forKey: .episode)
        try c.encode(day, forKey: .day)
        try c.encode(unit, forKey: .unit)
        try c.encode(cameraFormat, forKey: .cameraFormat)
        try c.encode(hashListStyle, forKey: .hashListStyle)
        try c.encode(runInParallel,    forKey: .runInParallel)
        try c.encode(destinationCopyMode, forKey: .destinationCopyMode)
        try c.encode(sourceAutoDetectEnabled, forKey: .sourceAutoDetectEnabled)
        try c.encode(sourceAutoDetectPatterns, forKey: .sourceAutoDetectPatterns)
        try c.encode(sourceMediaKinds, forKey: .sourceMediaKinds)
        try c.encode(sourceMediaKindCards, forKey: .sourceMediaKindCards)
        try c.encode(soundAutoDetectEnabled, forKey: .soundAutoDetectEnabled)
        try c.encode(soundAutoDetectPatterns, forKey: .soundAutoDetectPatterns)
        try c.encode(soundDayFolderAutoDetect, forKey: .soundDayFolderAutoDetect)
        try c.encode(cameraFolderTemplate, forKey: .cameraFolderTemplate)
        try c.encode(soundFolderTemplate, forKey: .soundFolderTemplate)
        try c.encode(rollNumbering, forKey: .rollNumbering)
        try c.encode(genericRollNames, forKey: .genericRollNames)
        try c.encode(dayAutoAdvance, forKey: .dayAutoAdvance)
        try c.encode(cardAutoDetectEnabled, forKey: .cardAutoDetectEnabled)
        try c.encode(excludedSourcePaths.sorted(), forKey: .excludedSourcePaths)
        try c.encode(excludedSourceCards, forKey: .excludedSourceCards)
        try c.encode(handPickedDayFolders.sorted(), forKey: .handPickedDayFolders)
        try c.encode(excludedDestinationPaths.sorted(), forKey: .excludedDestinationPaths)
        try c.encode(destinationAutoDetectEnabled, forKey: .destinationAutoDetectEnabled)
        try c.encode(destinationAutoDetectPatterns, forKey: .destinationAutoDetectPatterns)
        try c.encode(duplicatePolicy, forKey: .duplicatePolicy)
        try c.encode(duplicateCounterTemplate, forKey: .duplicateCounterTemplate)
        try c.encode(reVerifyExistingOnResume, forKey: .reVerifyExistingOnResume)
        try c.encode(organizationFolderTemplate, forKey: .organizationFolderTemplate)
        try c.encode(organizationRenameTemplate, forKey: .organizationRenameTemplate)
        try c.encode(organizationUseFolderTemplate, forKey: .organizationUseFolderTemplate)
        try c.encode(organizationUseRenameTemplate, forKey: .organizationUseRenameTemplate)
        try c.encode(organizationRenameOnlyPatterns, forKey: .organizationRenameOnlyPatterns)
        try c.encode(organizationIncludePatterns, forKey: .organizationIncludePatterns)
        try c.encode(organizationExcludePatterns, forKey: .organizationExcludePatterns)
        try c.encode(organizationCopyOnlyPatterns, forKey: .organizationCopyOnlyPatterns)
        try c.encode(organizationUseCustomDate, forKey: .organizationUseCustomDate)
        try c.encode(organizationCustomDate, forKey: .organizationCustomDate)
        try c.encode(offOrganizationFolderTemplate, forKey: .offOrganizationFolderTemplate)
        try c.encode(offOrganizationRenameTemplate, forKey: .offOrganizationRenameTemplate)
        try c.encode(offOrganizationUseFolderTemplate, forKey: .offOrganizationUseFolderTemplate)
        try c.encode(offOrganizationUseRenameTemplate, forKey: .offOrganizationUseRenameTemplate)
        try c.encode(offOrganizationRenameOnlyPatterns, forKey: .offOrganizationRenameOnlyPatterns)
        try c.encode(offOrganizationIncludePatterns, forKey: .offOrganizationIncludePatterns)
        try c.encode(offOrganizationExcludePatterns, forKey: .offOrganizationExcludePatterns)
        try c.encode(offOrganizationCopyOnlyPatterns, forKey: .offOrganizationCopyOnlyPatterns)
        try c.encode(offOrganizationUseCustomDate, forKey: .offOrganizationUseCustomDate)
        try c.encode(offOrganizationCustomDate, forKey: .offOrganizationCustomDate)
        try c.encode(createdAt,        forKey: .createdAt)
        try c.encodeIfPresent(lastUsedAt, forKey: .lastUsedAt)
        try c.encode(webhookTemplateFormatVersion, forKey: .webhookTemplateFormatVersion)
        try c.encode(schemaVersion, forKey: .schemaVersion)
    }

    private enum CodingKeys: String, CodingKey {
        case episode, day, unit, cameraFormat, hashListStyle
        case id, name, sourcePaths, destinationPaths, engineOptions
        case logEnabled, logLocation, customLogPath, runInParallel, destinationCopyMode, createdAt, lastUsedAt, webhookTemplateFormatVersion, schemaVersion
        case sourceAutoDetectEnabled, sourceAutoDetectPatterns
        case sourceMediaKinds, sourceMediaKindCards, soundAutoDetectEnabled, soundAutoDetectPatterns, soundDayFolderAutoDetect
        case cameraFolderTemplate, soundFolderTemplate
        case rollNumbering, genericRollNames, dayAutoAdvance, cardAutoDetectEnabled
        case destinationAutoDetectEnabled, destinationAutoDetectPatterns
        case excludedSourcePaths, excludedSourceCards, excludedDestinationPaths, handPickedDayFolders
        case logFileNameTemplate, reportEnabled
        case selectedOrganizationPresetId, organizationReuseByDestination, copyFolderContents, forceRecopy
        case duplicatePolicy, duplicateCounterTemplate, reVerifyExistingOnResume
        case organizationFolderTemplate, organizationRenameTemplate
        case organizationUseFolderTemplate, organizationUseRenameTemplate
        case organizationRenameOnlyPatterns
        case organizationIncludePatterns, organizationExcludePatterns, organizationCopyOnlyPatterns
        case organizationUseCustomDate, organizationCustomDate
        case offOrganizationFolderTemplate, offOrganizationRenameTemplate
        case offOrganizationUseFolderTemplate, offOrganizationUseRenameTemplate
        case offOrganizationRenameOnlyPatterns
        case offOrganizationIncludePatterns, offOrganizationExcludePatterns, offOrganizationCopyOnlyPatterns
        case offOrganizationUseCustomDate, offOrganizationCustomDate
    }
    
    var includedSourcePaths: [String] { sourcePaths.filter { !excludedSourcePaths.contains($0) } }
    var includedDestinationPaths: [String] { destinationPaths.filter { !excludedDestinationPaths.contains($0) } }

    /// This config as a run sees it: unchecked sources and destinations dropped.
    func restrictedToIncluded() -> BackupConfiguration {
        var copy = self
        copy.sourcePaths = includedSourcePaths
        copy.destinationPaths = includedDestinationPaths
        copy.excludedSourcePaths = []
        copy.excludedSourceCards = [:]
        copy.excludedDestinationPaths = []
        return copy
    }

    /// Copy where each source without a run roll name takes the one saved for its card.
    func withGenericRollNames(keyFor: (String) -> String) -> BackupConfiguration {
        guard !rollNumbering.enabled, !genericRollNames.isEmpty else { return self }
        var copy = self
        for path in sourcePaths where copy.runRollNames[path] == nil {
            if let name = genericRollNames[keyFor(path)], !name.isEmpty {
                copy.runRollNames[path] = name
            }
        }
        return copy
    }

    /// Copy where each source without a run roll name takes the one given here
    /// (Netflix auto-fix). Numbered and generic-card names stay as they are.
    func withRollNameFallbacks(_ names: [String: String]) -> BackupConfiguration {
        guard !names.isEmpty else { return self }
        var copy = self
        for path in sourcePaths where copy.runRollNames[path] == nil {
            if let name = names[path], !name.isEmpty { copy.runRollNames[path] = name }
        }
        return copy
    }

    var isValid: Bool {
        !includedSourcePaths.isEmpty &&
        !includedDestinationPaths.isEmpty &&
        includedSourcePaths.allSatisfy { FileManager.default.fileExists(atPath: $0) } &&
        !name.isEmpty
    }
    
    static var empty: BackupConfiguration {
        BackupConfiguration()
    }

    /// A film the user just created. Differs from `empty` (and from what an old saved
    /// film decodes to) only by first-run friendly defaults: cards are recognised
    /// without any setup, and every backup leaves a PDF report. Quick Copy, history
    /// recall and decoding keep using the plain defaults.
    static func newFilm(name: String) -> BackupConfiguration {
        var config = BackupConfiguration()
        config.name = name
        config.cardAutoDetectEnabled = true
        config.reportEnabled = true
        return config
    }
    
    static var sample: BackupConfiguration {
        var config = BackupConfiguration()
        config.name = "Sample Backup"
        config.sourcePaths = ["/Users/sample/Documents"]
        config.destinationPaths = ["/Users/sample/Backups/Documents"]
        return config
    }
}

struct OrganizationReuseInfo: Codable, Equatable {
    var presetId: UUID?
    var sourceRoots: [String: String] = [:]
}

/// How the FilmCan fan-out engine writes to multiple destinations.
enum DestinationCopyMode: String, Codable, CaseIterable, Identifiable {
    /// Decide per run: one destination at a time for a network drive or two
    /// destinations on the same volume, otherwise all at once
    /// (`DestinationCopyPlan.isSequential`).
    case automatic
    /// Always read the source once and write to all destinations at the same time.
    case parallel
    /// Copy to one destination fully before starting the next (gentler on a
    /// shared bus or HDDs; re-reads the source per destination).
    case sequential

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .automatic:  return "Automatic"
        case .parallel:   return L("All destinations at once")
        case .sequential: return L("One destination at a time")
        }
    }

    var description: String {
        switch self {
        case .automatic:  return L("One at a time for network drives or two folders on one drive, otherwise all at once")
        case .parallel:   return L("Fastest with multiple SSDs — reads the source once")
        case .sequential: return L("Gentler on shared buses and hard drives")
        }
    }
}
