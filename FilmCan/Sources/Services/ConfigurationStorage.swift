import Foundation
import Combine

@MainActor
class ConfigurationStorage: ObservableObject {
    static let shared = ConfigurationStorage()
    
    @Published var configurations: [BackupConfiguration] = []
    @Published var lastUsedConfigId: UUID?
    @Published var organizationPresets: [OrganizationPreset] = []
    @Published var transferHistory: [TransferHistoryEntry] = []
    @Published private(set) var lastSaveError: String?
    @Published private(set) var lastLoadError: String?
    /// Files read from the save before, because the last one was damaged.
    @Published private(set) var restoredNotices: [String] = []
    /// Set when a file existed but could not be decoded. Blocks `save()` so a
    /// recoverable file is never overwritten with an empty set behind the user's back.
    @Published private(set) var saveIsBlocked = false
    
    private let fileManager = FileManager.default
    private let configFileURL: URL
    private let presetsFileURL: URL
    private let historyFileURL: URL
    private let configBackupFileURL: URL
    private let presetsBackupFileURL: URL
    private let historyBackupFileURL: URL
    /// Roll numbers and shoot days already given, kept next to the movies.
    let rollStore: RollNumberingStore
    private let totalTransferCountKey = "totalTransferCount"
    private static let storageFolderName = "FilmCan"
    private static let legacyStorageFolderNames = ["RushesTransfer"]
    
    private static func resolveStorageFolderURL(fileManager: FileManager) -> URL {
        let folder = AppFolders.applicationSupport.appendingPathComponent(storageFolderName, isDirectory: true)
        if !fileManager.fileExists(atPath: folder.path) {
            try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder
    }

    private static func migrateLegacyStorageIfNeeded(fileManager: FileManager, targetFolder: URL) {
        let targetConfig = targetFolder.appendingPathComponent("configs.json")
        let targetPresets = targetFolder.appendingPathComponent("presets.json")
        let targetHistory = targetFolder.appendingPathComponent("history.json")

        // Nothing to migrate if all target files already exist.
        if fileManager.fileExists(atPath: targetConfig.path)
            && fileManager.fileExists(atPath: targetPresets.path)
            && fileManager.fileExists(atPath: targetHistory.path) {
            return
        }

        let appSupport = targetFolder.deletingLastPathComponent()
        for legacyName in legacyStorageFolderNames {
            let legacyFolder = appSupport.appendingPathComponent(legacyName, isDirectory: true)
            guard fileManager.fileExists(atPath: legacyFolder.path) else { continue }

            copyFirstExisting(
                fileManager: fileManager,
                from: legacyFolder,
                candidates: ["configs.json", "configurations.json"],
                to: targetConfig
            )
            copyFirstExisting(
                fileManager: fileManager,
                from: legacyFolder,
                candidates: ["presets.json", "organizationPresets.json"],
                to: targetPresets
            )
            copyFirstExisting(
                fileManager: fileManager,
                from: legacyFolder,
                candidates: ["history.json", "transferHistory.json"],
                to: targetHistory
            )

            if fileManager.fileExists(atPath: targetConfig.path)
                && fileManager.fileExists(atPath: targetPresets.path)
                && fileManager.fileExists(atPath: targetHistory.path) {
                break
            }
        }
    }

    private static func copyFirstExisting(
        fileManager: FileManager,
        from folder: URL,
        candidates: [String],
        to destination: URL
    ) {
        guard !fileManager.fileExists(atPath: destination.path) else { return }
        for name in candidates {
            let source = folder.appendingPathComponent(name)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            do {
                try fileManager.copyItem(at: source, to: destination)
                return
            } catch {
                continue
            }
        }
    }
    
    private let userDefaults: UserDefaults
    private let lastUsedKey = "lastUsedConfigurationId"

    private struct MoviesHistoryExport: Codable {
        let configurations: [BackupConfiguration]
        let transferHistory: [TransferHistoryEntry]
        let lastUsedConfigId: UUID?
        /// Each exported movie's own settings (absent in exports made before movies
        /// owned their settings).
        var filmPresets: [OrganizationPreset]? = nil
        /// Roll numbers already given, by movie id (absent in older exports).
        var rollNumbers: [String: RollNumberingStore.ConfigState]? = nil
    }
    
    private init() {
        userDefaults = .standard
        rollStore = .shared
        let storageFolder = Self.resolveStorageFolderURL(fileManager: fileManager)
        Self.migrateLegacyStorageIfNeeded(fileManager: fileManager, targetFolder: storageFolder)
        configFileURL = storageFolder.appendingPathComponent("configs.json")
        presetsFileURL = storageFolder.appendingPathComponent("presets.json")
        historyFileURL = storageFolder.appendingPathComponent("history.json")
        configBackupFileURL = configFileURL.appendingPathExtension("bak")
        presetsBackupFileURL = presetsFileURL.appendingPathExtension("bak")
        historyBackupFileURL = historyFileURL.appendingPathExtension("bak")
        load()
    }

    init(baseDirectory: URL, userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        rollStore = RollNumberingStore(fileURL: baseDirectory.appendingPathComponent("roll-numbering.json"))
        configFileURL = baseDirectory.appendingPathComponent("configs.json")
        presetsFileURL = baseDirectory.appendingPathComponent("presets.json")
        historyFileURL = baseDirectory.appendingPathComponent("history.json")
        configBackupFileURL = configFileURL.appendingPathExtension("bak")
        presetsBackupFileURL = presetsFileURL.appendingPathExtension("bak")
        historyBackupFileURL = historyFileURL.appendingPathExtension("bak")
        load()
    }
    
    // MARK: - CRUD Operations
    
    func add(_ config: BackupConfiguration) {
        configurations.append(config)
        save()
    }
    
    func update(_ config: BackupConfiguration) {
        if let index = configurations.firstIndex(where: { $0.id == config.id }) {
            configurations[index] = config
            save()
        }
    }
    
    func delete(_ config: BackupConfiguration) {
        configurations.removeAll { $0.id == config.id }
        organizationPresets = FilmPresetOwnership.removingCopies(ownedBy: config.id, from: organizationPresets)
        save()
    }
    
    func delete(at indexSet: IndexSet) {
        let removed = indexSet.filter { configurations.indices.contains($0) }.map { configurations[$0].id }
        configurations.remove(atOffsets: indexSet)
        for id in removed {
            organizationPresets = FilmPresetOwnership.removingCopies(ownedBy: id, from: organizationPresets)
        }
        save()
    }

    /// Gives every film that still points at a shared preset its own copy.
    /// Does nothing (and writes nothing) when every film already owns its settings.
    @discardableResult
    func adoptPresetCopies() -> Bool {
        let adoption = FilmPresetOwnership.adopt(configurations: configurations, presets: organizationPresets)
        guard adoption.changed else { return false }
        organizationPresets = adoption.presets
        configurations = adoption.configurations
        return true
    }

    /// The one-time "movies only" migration (see `FilmPresetOwnership.migrateToFilmsOnly`).
    /// Writes nothing; returns whether anything changed.
    @discardableResult
    func migrateToFilmsOnly(keepingOrphans: Bool = false) -> Bool {
        let result = FilmPresetOwnership.migrateToFilmsOnly(
            configurations: configurations, presets: organizationPresets, keepingOrphans: keepingOrphans)
        guard result.changed else { return false }
        organizationPresets = result.presets
        configurations = result.configurations
        return true
    }

    func moveConfig(from sourceId: UUID, to destinationId: UUID) {
        guard let fromIndex = configurations.firstIndex(where: { $0.id == sourceId }),
              let toIndex = configurations.firstIndex(where: { $0.id == destinationId }),
              fromIndex != toIndex else { return }
        var updated = configurations
        let item = updated.remove(at: fromIndex)
        let insertionIndex = min(max(toIndex, 0), updated.count)
        updated.insert(item, at: insertionIndex)
        configurations = updated
        save()
    }
    
    // MARK: - Persistence
    
    @discardableResult
    func save() -> Bool {
        guard !saveIsBlocked else {
            DebugLog.error("ConfigurationStorage: save suppressed — a quarantined file is unresolved")
            return false
        }
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = .prettyPrinted
            // Encode ALL three before any write so an encode error can't leave a
            // partially-updated set on disk.
            let configData  = try encoder.encode(configurations)
            let presetData  = try encoder.encode(organizationPresets)
            let historyData = try encoder.encode(transferHistory)
            try writeWithBackup(configData,  to: configFileURL,  backupURL: configBackupFileURL)
            try writeWithBackup(presetData,  to: presetsFileURL, backupURL: presetsBackupFileURL)
            try writeWithBackup(historyData, to: historyFileURL, backupURL: historyBackupFileURL)
            lastSaveError = nil
            return true
        } catch {
            lastSaveError = error.localizedDescription
            DebugLog.error("Failed to save configurations: \(error)")
            return false
        }
    }
    
    func load() {
        // The three files are read on their own: a missing movies file (first launch, or
        // one set aside by an earlier launch) says nothing about the other two.
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var configsLoaded = false
        if let loadedConfigs: [BackupConfiguration] = decodeWithFallback(
            type: [BackupConfiguration].self,
            primaryURL: configFileURL,
            backupURL: configBackupFileURL,
            decoder: decoder,
                what: L("Your movies")
        ) {
            configurations = loadedConfigs
            configsLoaded = true
        } else if fileManager.fileExists(atPath: configFileURL.path) {
            quarantine(configFileURL)
            noteLoadFailure("configs.json")
            configurations = []
        } else {
            configurations = []
        }

        if fileManager.fileExists(atPath: presetsFileURL.path) || fileManager.fileExists(atPath: presetsBackupFileURL.path) {
            if let loadedPresets: [OrganizationPreset] = decodeWithFallback(
                type: [OrganizationPreset].self,
                primaryURL: presetsFileURL,
                backupURL: presetsBackupFileURL,
                decoder: decoder,
                what: L("Folder and naming settings")
            ) {
                organizationPresets = loadedPresets
            } else if fileManager.fileExists(atPath: presetsFileURL.path) {
                quarantine(presetsFileURL)
                noteLoadFailure("presets.json")
                organizationPresets = []
            } else {
                organizationPresets = []
            }
        } else {
            organizationPresets = []
        }

        if fileManager.fileExists(atPath: historyFileURL.path) || fileManager.fileExists(atPath: historyBackupFileURL.path) {
            if let loadedHistory: [TransferHistoryEntry] = decodeWithFallback(
                type: [TransferHistoryEntry].self,
                primaryURL: historyFileURL,
                backupURL: historyBackupFileURL,
                decoder: decoder,
                what: L("Your history")
            ) {
                transferHistory = loadedHistory
            } else if fileManager.fileExists(atPath: historyFileURL.path) {
                quarantine(historyFileURL)
                noteLoadFailure("history.json")
                transferHistory = []
            } else {
                transferHistory = []
            }
        } else {
            transferHistory = []
        }
        seedTotalTransferCountIfNeeded()
        // Movies only: each movie keeps its own settings record, shared presets go
        // (after every movie pointing at one got its own copy), and so do records of
        // movies that no longer exist. Skipped when the movies did not load: every
        // record would look orphaned. `save` refuses to write while a quarantined file
        // is unresolved.
        if configsLoaded {
            // A movies file set aside earlier may still be put back: keep its records.
            let waiting = !setAsideFiles("configs.json").isEmpty
            organizationPresets += FilmPresetOwnership.rebuiltLostRecords(
                configurations: configurations, presets: organizationPresets)
            if migrateToFilmsOnly(keepingOrphans: waiting) { save() }
        }
        noteFilesStillSetAside()

        // Load last used
        if let lastUsedIdString = userDefaults.string(forKey: lastUsedKey),
           let lastUsedId = UUID(uuidString: lastUsedIdString) {
            lastUsedConfigId = lastUsedId
        }
    }

    private func writeWithBackup(_ data: Data, to destination: URL, backupURL: URL) throws {
        if fileManager.fileExists(atPath: destination.path) {
            if fileManager.fileExists(atPath: backupURL.path) {
                try? fileManager.removeItem(at: backupURL)
            }
            try? fileManager.copyItem(at: destination, to: backupURL)
        }
        try data.write(to: destination, options: .atomic)
    }

    private func decodeWithFallback<T: Decodable>(
        type: T.Type,
        primaryURL: URL,
        backupURL: URL,
        decoder: JSONDecoder,
        what: String
    ) -> T? {
        if let data = try? Data(contentsOf: primaryURL),
           let decoded = try? decoder.decode(T.self, from: data) {
            return decoded
        }
        if let data = try? Data(contentsOf: backupURL),
           let decoded = try? decoder.decode(T.self, from: data) {
            if fileManager.fileExists(atPath: primaryURL.path) {
                // Moved away, so that the next save does not replace the good copy with it.
                SavedFile.setAside(primaryURL, as: "damaged")
                restoredNotices.append(SavedFile.restoredNotice(what))
            }
            return decoded
        }
        return nil
    }

    /// Move an undecodable file aside rather than letting the next save overwrite it.
    private func quarantine(_ url: URL) {
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let dead = url.appendingPathExtension("corrupt-\(stamp)")
        try? fileManager.moveItem(at: url, to: dead)
        // The .bak is a copy of the same generation — quarantine it too, or the
        // next load silently "recovers" from an equally broken file.
        let bak = url.appendingPathExtension("bak")
        if fileManager.fileExists(atPath: bak.path) {
            try? fileManager.moveItem(at: bak, to: bak.appendingPathExtension("corrupt-\(stamp)"))
        }
    }

    private func noteLoadFailure(_ name: String) {
        saveIsBlocked = true
        let message = LF("%@ could not be read and was set aside. Nothing was deleted — ", String(describing: name))
            + L("quit FilmCan and check ~/Library/Application Support/FilmCan before continuing.")
        lastLoadError = [lastLoadError, message].compactMap { $0 }.joined(separator: "\n")
        DebugLog.error("ConfigurationStorage: \(name) failed to decode; quarantined")
    }

    /// Names of the unreadable copies of `name` set aside in the storage folder.
    private func setAsideFiles(_ name: String) -> [String] {
        let folder = configFileURL.deletingLastPathComponent().path
        return ((try? fileManager.contentsOfDirectory(atPath: folder)) ?? [])
            .filter { $0.hasPrefix(name + ".corrupt-") }.sorted()
    }

    /// The alert outlives the launch that set a file aside: it goes when the file does.
    private func noteFilesStillSetAside() {
        guard !saveIsBlocked else { return }
        let lost = [("configs.json", "Your movies"), ("presets.json", "Folder and naming settings"),
                    ("history.json", "Your history")]
        let messages = lost.compactMap { name, what -> String? in
            guard let file = setAsideFiles(name).last else { return nil }
            let rebuilt = name == "presets.json" ? L(" They were rebuilt from each movie: check them before you copy, above all the sound folder.") : ""
            return LF("%@ could not be read and were set aside in %@.%@ Move that file out of ~/Library/Application Support/FilmCan to stop this message.",
                      L(what), file, rebuilt)
        }
        if !messages.isEmpty { lastLoadError = messages.joined(separator: "\n") }
    }

    func markAsUsed(_ config: BackupConfiguration) {
        lastUsedConfigId = config.id
        userDefaults.set(config.id.uuidString, forKey: lastUsedKey)
        
        // Update lastUsedAt
        if var updatedConfig = configurations.first(where: { $0.id == config.id }) {
            updatedConfig.lastUsedAt = Date()
            update(updatedConfig)
        }
    }

    func setLastSelectedConfigId(_ id: UUID?) {
        lastUsedConfigId = id
        if let id {
            userDefaults.set(id.uuidString, forKey: lastUsedKey)
        } else {
            userDefaults.removeObject(forKey: lastUsedKey)
        }
    }
    
    func getLastUsed() -> BackupConfiguration? {
        guard let id = lastUsedConfigId else { return nil }
        return configurations.first { $0.id == id }
    }
    
    // MARK: - Remember Last Paths
    
    private let lastSourceKey = "lastSourcePath"
    private let lastDestKey = "lastDestinationPath"
    
    var lastSourcePath: String? {
        get { userDefaults.string(forKey: lastSourceKey) }
        set { userDefaults.set(newValue, forKey: lastSourceKey) }
    }
    
    var lastDestinationPath: String? {
        get { userDefaults.string(forKey: lastDestKey) }
        set { userDefaults.set(newValue, forKey: lastDestKey) }
    }

    // MARK: - Import / Export

    func exportMoviesHistoryData() throws -> Data {
        let allIds = Set(configurations.map(\.id))
        return try exportMoviesHistoryData(for: allIds)
    }

    func exportMoviesHistoryData(for configIds: Set<UUID>) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let filteredConfigs = configurations.filter { configIds.contains($0.id) }
        let filteredHistory = transferHistory.filter { entry in
            entry.configId.map(configIds.contains) ?? false
        }
        let filteredLastUsed = lastUsedConfigId.flatMap { configIds.contains($0) ? $0 : nil }
        let payload = MoviesHistoryExport(
            configurations: filteredConfigs,
            transferHistory: filteredHistory,
            lastUsedConfigId: filteredLastUsed,
            filmPresets: organizationPresets.filter { $0.ownerFilmId.map(configIds.contains) ?? false },
            rollNumbers: rollStore.allStates.filter { id, _ in UUID(uuidString: id).map(configIds.contains) ?? false }
        )
        return try encoder.encode(payload)
    }

    func importMoviesHistory(from data: Data, retentionLimit: Int) throws {
        let payload = try decodeMoviesHistoryPayload(from: data)
        applyMoviesHistoryImport(payload, retentionLimit: retentionLimit)
    }

    func importMoviesHistory(from data: Data, retentionLimit: Int, selectedConfigIds: Set<UUID>) throws {
        guard !selectedConfigIds.isEmpty else { return }
        let payload = try decodeMoviesHistoryPayload(from: data)
        let filteredConfigs = payload.configurations.filter { selectedConfigIds.contains($0.id) }
        let filteredHistory = payload.transferHistory.filter { entry in
            entry.configId.map(selectedConfigIds.contains) ?? false
        }
        let filteredLastUsed = payload.lastUsedConfigId.flatMap { selectedConfigIds.contains($0) ? $0 : nil }
        let filteredPayload = MoviesHistoryExport(
            configurations: filteredConfigs,
            transferHistory: filteredHistory,
            lastUsedConfigId: filteredLastUsed,
            filmPresets: payload.filmPresets?.filter { $0.ownerFilmId.map(selectedConfigIds.contains) ?? false },
            rollNumbers: payload.rollNumbers
        )
        applyMoviesHistoryImport(filteredPayload, retentionLimit: retentionLimit)
    }

    func decodeMoviesHistoryConfigurations(from data: Data) throws -> [BackupConfiguration] {
        try decodeMoviesHistoryPayload(from: data).configurations
    }

    /// Movies an import would replace: their disks, cards and settings here would be lost.
    func moviesAlreadyHere(among offered: [BackupConfiguration]) -> Set<UUID> {
        Set(offered.map(\.id)).intersection(configurations.map(\.id))
    }

    private func decodeMoviesHistoryPayload(from data: Data) throws -> MoviesHistoryExport {
        if MovieSettingsFile.looksLikeOldPresetsFile(data) { throw MovieSettingsFile.ImportError.presetsFile }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(MoviesHistoryExport.self, from: data)
    }

    private func applyMoviesHistoryImport(_ payload: MoviesHistoryExport, retentionLimit: Int) {
        var updatedConfigs = configurations
        for config in payload.configurations {
            if let index = updatedConfigs.firstIndex(where: { $0.id == config.id }) {
                updatedConfigs[index] = config
            } else {
                updatedConfigs.append(config)
            }
        }
        configurations = updatedConfigs

        // The movies' own settings come with them.
        let importedIds = Set(payload.configurations.map(\.id))
        var updatedPresets = organizationPresets
        for preset in payload.filmPresets ?? [] where preset.ownerFilmId.map(importedIds.contains) ?? false {
            if let index = updatedPresets.firstIndex(where: { $0.id == preset.id }) {
                updatedPresets[index] = preset
            } else {
                updatedPresets.append(preset)
            }
        }
        organizationPresets = updatedPresets
        for id in importedIds {
            if let numbers = payload.rollNumbers?[id.uuidString] { rollStore.merge(numbers, for: id) }
        }

        var updatedHistory = transferHistory
        for entry in payload.transferHistory {
            if let index = updatedHistory.firstIndex(where: { $0.id == entry.id }) {
                updatedHistory[index] = entry
            } else {
                updatedHistory.append(entry)
            }
        }
        updatedHistory.sort { $0.endedAt > $1.endedAt }
        transferHistory = trimmed(updatedHistory, limit: retentionLimit)

        if let lastUsed = payload.lastUsedConfigId {
            lastUsedConfigId = lastUsed
            userDefaults.set(lastUsed.uuidString, forKey: lastUsedKey)
        }

        seedTotalTransferCountIfNeeded()
        adoptPresetCopies()
        save()
    }

    /// Keeps the newest `limit` entries of each movie. Copies filed under no movie share
    /// one limit of their own, so they never push a movie's backups out.
    private func trimmed(_ history: [TransferHistoryEntry], limit: Int) -> [TransferHistoryEntry] {
        guard limit > 0 else { return history }
        let movies = Set(configurations.map(\.id))
        var kept: [UUID?: Int] = [:]
        return history.filter { entry in
            let movie = entry.configId.flatMap { movies.contains($0) ? $0 : nil }
            kept[movie, default: 0] += 1
            return kept[movie, default: 0] <= limit
        }
    }

    /// Entries the next backup would drop with this limit.
    func historyEntriesOver(limit: Int) -> Int {
        transferHistory.count - trimmed(transferHistory, limit: limit).count
    }

    func appendHistory(_ entry: TransferHistoryEntry, retentionLimit: Int) {
        transferHistory = trimmed([entry] + transferHistory, limit: retentionLimit)
        // "You have completed N backups": a failed or stopped run is not one.
        if entry.success { incrementTotalTransferCount() }
        save()
    }

    /// The PDF report is written after its run was recorded: what became of it is added
    /// to that destination's record.
    func recordReport(path: String?, problem: String?, destination: String, startTime: Date) {
        for e in transferHistory.indices {
            guard let r = transferHistory[e].results.firstIndex(where: {
                $0.destination == destination && abs($0.startTime.timeIntervalSince(startTime)) < 0.001
            }) else { continue }
            transferHistory[e].results[r].reportPath = path
            transferHistory[e].results[r].reportProblem = problem
            save()
            return
        }
    }

    /// A failed destination completed with Retry: its line, and the entry when no other
    /// destination is left failed, become a success that says it was repaired.
    /// `answeredWarnings`: what the failed run said that the repair has settled.
    func recordRepair(destination: String, startTime: Date, filesHeld: Int, hashListPaths: [String],
                      verified: Bool = false, sourceHealth: [String: SourceHealth] = [:],
                      listWarning: String? = nil, answeredWarnings: [String] = [], hashListSamples: [String: [String]] = [:],
                      at date: Date = Date()) {
        for e in transferHistory.indices {
            guard let r = transferHistory[e].results.firstIndex(where: {
                $0.destination == destination && abs($0.startTime.timeIntervalSince(startTime)) < 0.001
            }) else { continue }
            var line = transferHistory[e].results[r]
            line.success = true
            line.errorMessage = nil
            line.repairedAt = date
            line.wasVerified = verified
            if !sourceHealth.isEmpty { line.sourceHealth = sourceHealth }
            line.warningMessage = BackupLogWriter.withoutWarnings(answeredWarnings, in: line.warningMessage)
            if let listWarning {
                line.warningMessage = BackupLogWriter.mergeWarning(line.warningMessage, listWarning)
            }
            line.filesTransferred = max(0, filesHeld - line.filesSkipped)
            line.visibleFilesTransferred = nil
            if !hashListPaths.isEmpty {
                line.hashListPaths = hashListPaths
                line.hashListPath = hashListPaths.first
                line.hashListSamples = hashListSamples
            }
            transferHistory[e].results[r] = line
            transferHistory[e].success = transferHistory[e].results.allSatisfy(\.success)
            save()
            return
        }
    }

    func clearHistory() {
        transferHistory = []
        save()
    }

    func clearHistory(for configId: UUID) {
        transferHistory.removeAll { $0.configId == configId }
        save()
    }

    /// Quick Copies made without a movie, and the backups of movies deleted since.
    var historyWithoutMovie: [TransferHistoryEntry] {
        let movies = Set(configurations.map(\.id))
        return transferHistory.filter { !($0.configId.map(movies.contains) ?? false) }
    }

    func clearHistoryWithoutMovie() {
        let gone = Set(historyWithoutMovie.map(\.id))
        transferHistory.removeAll { gone.contains($0.id) }
        save()
    }

    func deleteHistoryEntry(_ entry: TransferHistoryEntry) {
        transferHistory.removeAll { $0.id == entry.id }
        save()
    }

    var totalTransferCount: Int {
        get { userDefaults.integer(forKey: totalTransferCountKey) }
        set { userDefaults.set(newValue, forKey: totalTransferCountKey) }
    }

    private func incrementTotalTransferCount() {
        totalTransferCount = max(0, totalTransferCount) + 1
    }

    private func seedTotalTransferCountIfNeeded() {
        // Seed the lifetime counter ONCE (first launch / migration) from the
        // existing history. Never reseed afterwards: the counter tracks backups
        // actually performed, so importing history or trimming retention must not
        // inflate or reset it — it only moves via incrementTotalTransferCount().
        guard userDefaults.object(forKey: totalTransferCountKey) == nil else { return }
        totalTransferCount = transferHistory.filter(\.success).count
    }
}
