import Foundation

// A movie is the only kind of settings. Everything here is pure (no storage, no UI)
// so the rules are testable: the one-time migration, the starting points of a new
// movie, and the `.filmcan-movie` settings file.

extension FilmPresetOwnership {
    /// One-time migration at load: every movie gets its own copy of the shared preset
    /// it pointed at, then every shared record goes, then own copies whose movie no
    /// longer exists. Running it again on its own result changes nothing.
    /// `keepingOrphans`: records of movies that are not in the list stay (the movies
    /// file could not be read and may still be put back).
    static func migrateToFilmsOnly(configurations: [BackupConfiguration],
                                   presets: [OrganizationPreset],
                                   keepingOrphans: Bool = false) -> Adoption {
        let adopted = adopt(configurations: configurations, presets: presets)
        let movieIds = Set(adopted.configurations.map(\.id))
        let kept = adopted.presets.filter { preset in
            guard let owner = preset.ownerFilmId else { return false }
            return keepingOrphans || movieIds.contains(owner)
        }
        let back = bringBackSetAside(configurations: adopted.configurations, presets: kept)
        return Adoption(configurations: back.configurations, presets: back.presets,
                        changed: adopted.changed || kept.count != adopted.presets.count || back.changed)
    }

    /// The "Organize folders" switch is gone. A movie left on "Off" with its own record
    /// set aside points at that record again, rewritten to run exactly as "Off" did:
    /// folder layout, renaming, filters and custom date from the "Off" fields, copy,
    /// log and duplicate settings from the movie. A template that "Off" left unused
    /// keeps the set-aside text, so switching it on brings it back.
    static func bringBackSetAside(configurations: [BackupConfiguration],
                                  presets: [OrganizationPreset]) -> Adoption {
        var configs = configurations
        var all = presets
        var changed = false
        for index in configs.indices where configs[index].selectedOrganizationPresetId == nil {
            let film = configs[index]
            guard let recordIndex = all.firstIndex(where: { $0.ownerFilmId == film.id }) else { continue }
            let aside = all[recordIndex]
            var record = OrganizationPreset.ownSettings(of: film)
            record.id = aside.id
            if !film.offOrganizationUseFolderTemplate {
                record.folderTemplate = aside.folderTemplate
                record.soundFolderTemplate = aside.soundFolderTemplate
            }
            if !film.offOrganizationUseRenameTemplate { record.renameTemplate = aside.renameTemplate }
            all[recordIndex] = record
            configs[index].mirrorOrganization(from: record)
            configs[index].selectedOrganizationPresetId = record.id
            changed = true
        }
        return Adoption(configurations: configs, presets: all, changed: changed)
    }
}

/// What a new movie can start from.
enum FilmStarter {
    struct Result: Equatable {
        var config: BackupConfiguration
        /// The movie's own settings record (`ownerFilmId == config.id`), if it has one.
        var preset: OrganizationPreset?
    }

    /// Today's first-run defaults, no settings record.
    static func blank(name: String) -> Result {
        Result(config: BackupConfiguration.newFilm(name: name), preset: nil)
    }

    /// A blank movie with the built-in Netflix Ingest folder settings, `Reports` log
    /// folder included. Same values as the old built-in preset.
    static func netflixIngest(name: String) -> Result {
        var config = BackupConfiguration.newFilm(name: name)
        let model = OrganizationPreset.netflixIngest()
        config.takeSettings(from: model)
        var copy = FilmPresetOwnership.ownCopy(of: model, for: config.id)
        // Same log folder in the record as in the movie (Netflix pre-fills "Reports").
        copy.logLocation = config.logLocation
        copy.customLogPath = config.customLogPath
        config.selectedOrganizationPresetId = copy.id
        return Result(config: config, preset: copy)
    }

    /// A copy of `source`'s settings (see `BackupConfiguration.newFilm(name:like:)`)
    /// with its own settings record when the source has one.
    static func like(_ source: BackupConfiguration, name: String,
                     presets: [OrganizationPreset]) -> Result {
        var config = BackupConfiguration.newFilm(name: name, like: source)
        guard let id = source.selectedOrganizationPresetId,
              let preset = presets.first(where: { $0.id == id }) else {
            return Result(config: config, preset: nil)
        }
        let copy = FilmPresetOwnership.ownCopy(
            of: FilmTemplate.startingRecord(from: preset, filmName: source.name),
            for: config.id)
        config.selectedOrganizationPresetId = copy.id
        config.mirrorOrganization(from: copy)
        return Result(config: config, preset: copy)
    }

    /// "Duplicate": the same movie, cards and drives included, with its own settings
    /// record. Two movies on one record would change each other's folders, and deleting
    /// one would take the other's settings away.
    static func duplicate(of source: BackupConfiguration, presets: [OrganizationPreset]) -> Result {
        var config = source
        config.id = UUID()
        config.name = source.name + " Copy"
        config.createdAt = Date()
        config.lastUsedAt = nil
        guard let id = source.selectedOrganizationPresetId,
              let preset = presets.first(where: { $0.id == id }) else {
            return Result(config: config, preset: nil)
        }
        let copy = FilmPresetOwnership.ownCopy(of: preset, for: config.id)
        config.selectedOrganizationPresetId = copy.id
        return Result(config: config, preset: copy)
    }

    /// "New Movie from These Settings" in History: the settings of that run, cards and
    /// drives included, with its own settings record. An older entry kept only a part of
    /// them; `notes` says what the user must check.
    static func recalling(_ entry: TransferHistoryEntry, name: String,
                          presets: [OrganizationPreset]) -> (started: Result, notes: [String]) {
        var config: BackupConfiguration
        var preset = entry.runContext?.preset
        var notes: [String] = []
        if let settings = entry.runContext?.settings {
            config = settings
            config.runRollNames = [:]
            config.genericRollNames = [:]
        } else {
            config = BackupConfiguration.empty
            config.sourcePaths = entry.sources
            config.destinationPaths = entry.destinations
            config.copyFolderContents = entry.options.copyFolderContents
            config.runInParallel = entry.options.runInParallel
            config.logEnabled = entry.options.logEnabled
            if let policy = OrganizationPreset.DuplicatePolicy(rawValue: entry.options.duplicatePolicy) {
                config.duplicatePolicy = policy
            }
            config.duplicateCounterTemplate = entry.options.duplicateCounterTemplate
            config.engineOptions.postVerify = entry.options.postVerify
            config.engineOptions.onlyCopyChanged = entry.options.onlyCopyChanged
            config.engineOptions.allowResume = entry.options.allowResume
            notes.append(L("This older entry does not say how the copy was verified: the new movie uses Fast check."))
            if let context = entry.runContext {
                config.sourceMediaKinds = context.sourceMediaKinds
                config.hashListStyle = context.hashListStyle
                if let camera = context.cameraFolderTemplate { config.cameraFolderTemplate = camera }
                if let sound = context.soundFolderTemplate { config.soundFolderTemplate = sound }
                preset = presets.first { $0.id == context.organizationPresetId }
            }
            notes.append(preset == nil
                ? L("Folders, renaming and filters are not in this entry: set them in Movie settings.")
                : L("Folders, renaming and filters are the ones the movie has today."))
        }
        config.id = UUID()
        config.name = name
        config.createdAt = Date()
        config.lastUsedAt = nil
        config.selectedOrganizationPresetId = nil
        guard let preset else { return (Result(config: config, preset: nil), notes) }
        let copy = FilmPresetOwnership.ownCopy(of: preset, for: config.id)
        config.selectedOrganizationPresetId = copy.id
        config.mirrorOrganization(from: copy)
        return (Result(config: config, preset: copy), notes)
    }

    /// "Movie 3": numbered after the existing ones, skipping names already taken.
    static func nextName(existing: [String]) -> String {
        let taken = Set(existing)
        var number = existing.count + 1
        func name() -> String { LF("Movie %@", String(number)) }
        while taken.contains(name()) { number += 1 }
        return name()
    }
}

/// The `.filmcan-movie` file: one movie's settings, to start another movie from.
struct MovieSettingsFile: Codable, Equatable {
    static let formatName = "filmcan-movie"
    static let currentVersion = 1
    static let fileExtension = "filmcan-movie"

    var format: String
    var version: Int
    var movie: BackupConfiguration
    var folderSettings: OrganizationPreset?

    enum ImportError: LocalizedError, Equatable {
        case presetsFile
        case notAMovieFile
        case unsupportedVersion(Int)

        var errorDescription: String? {
            switch self {
            case .presetsFile:
                return L("Presets no longer exist. Create a movie and export its settings instead.")
            case .notAMovieFile:
                return L("This is not a FilmCan movie settings file.")
            case .unsupportedVersion(let version):
                return LF("This settings file is version %@. Update FilmCan to open it.", String(describing: version))
            }
        }
    }

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    /// True for a JSON array: what the removed preset export wrote.
    static func looksLikeOldPresetsFile(_ data: Data) -> Bool {
        guard let first = data.first(where: { !" \n\r\t".utf8.contains($0) }) else { return false }
        return first == UInt8(ascii: "[")
    }

    /// The movie as `newFilm(name:like:)` would leave it (no drives, sources,
    /// destinations, card names, day, episode, run roll names) with its own settings
    /// record. The id is not written (all zeros).
    static func export(movie: BackupConfiguration, presets: [OrganizationPreset]) throws -> Data {
        var stripped = BackupConfiguration.newFilm(name: movie.name, like: movie)
        var folderSettings: OrganizationPreset?
        if let id = movie.selectedOrganizationPresetId,
           let own = presets.first(where: { $0.id == id }) {
            folderSettings = FilmTemplate.startingRecord(from: own, filmName: movie.name)
            folderSettings?.ownerFilmId = nil
            folderSettings?.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        }
        stripped.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        let file = MovieSettingsFile(format: formatName, version: currentVersion,
                                     movie: stripped, folderSettings: folderSettings)
        return try encoder().encode(file)
    }

    /// A new movie (new id) with its own copy of the folder settings. `name` is the
    /// file's name; it becomes "<name> 2" (then 3, ...) when a movie already has it.
    static func makeMovie(from data: Data, name: String?,
                          existingNames: [String]) throws -> FilmStarter.Result {
        if looksLikeOldPresetsFile(data) { throw ImportError.presetsFile }
        struct Header: Decodable { var format: String?; var version: Int? }
        guard let header = try? decoder().decode(Header.self, from: data),
              header.format == formatName, let version = header.version else {
            throw ImportError.notAMovieFile
        }
        guard version <= currentVersion else { throw ImportError.unsupportedVersion(version) }
        let file = try decoder().decode(MovieSettingsFile.self, from: data)

        var config = file.movie
        config.id = UUID()
        config.createdAt = Date()
        config.lastUsedAt = nil
        config.selectedOrganizationPresetId = nil
        let base = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        config.name = uniqueName(base.isEmpty ? file.movie.name : base, existing: existingNames)

        var copy: OrganizationPreset?
        // A file written by an earlier version can carry the other shoot's date.
        config.organizationUseCustomDate = false
        config.offOrganizationUseCustomDate = false
        if var settings = file.folderSettings {
            settings.useCustomDate = false
            let own = FilmPresetOwnership.ownCopy(of: settings, for: config.id)
            config.selectedOrganizationPresetId = own.id
            config.mirrorOrganization(from: own)
            copy = own
        }
        return FilmStarter.Result(config: config, preset: copy)
    }

    static func uniqueName(_ base: String, existing: [String]) -> String {
        let taken = Set(existing)
        guard taken.contains(base) else { return base }
        var number = 2
        while taken.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }
}

extension OrganizationPreset {
    /// The settings a movie holds itself, as a record: what it runs with while it has no
    /// record of its own (its folder layout was never touched).
    static func ownSettings(of film: BackupConfiguration) -> OrganizationPreset {
        var record = OrganizationPreset()
        record.ownerFilmId = film.id
        record.name = "Custom"
        record.useFolderTemplate = film.offOrganizationUseFolderTemplate
        record.folderTemplate = film.offOrganizationFolderTemplate
        record.useRenameTemplate = film.offOrganizationUseRenameTemplate
        record.renameTemplate = film.offOrganizationRenameTemplate
        record.renameOnlyPatterns = film.offOrganizationRenameOnlyPatterns
        record.includePatterns = film.offOrganizationIncludePatterns
        record.excludePatterns = film.offOrganizationExcludePatterns
        record.copyOnlyPatterns = film.offOrganizationCopyOnlyPatterns
        record.useCustomDate = film.offOrganizationUseCustomDate
        record.customDate = film.offOrganizationCustomDate
        record.copyFolderContents = film.copyFolderContents
        record.runInParallel = film.runInParallel
        record.engineOptions = film.engineOptions
        record.logEnabled = film.logEnabled
        record.logLocation = film.logLocation
        record.customLogPath = film.customLogPath
        record.logFileNameTemplate = film.logFileNameTemplate
        record.duplicatePolicy = film.duplicatePolicy
        record.duplicateCounterTemplate = film.duplicateCounterTemplate
        record.hashListStyle = film.hashListStyle
        return record
    }
}
