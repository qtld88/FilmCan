import Foundation

/// Pure logic behind the Quick Copy window: form state → temporary
/// `BackupConfiguration` + run-time `OrganizationPreset`, validation, folder
/// preview. No UI; the only I/O is the injectable `pathExists`.
struct QuickCopyFormModel {

    enum OrganizationMode: String, CaseIterable, Identifiable {
        case none, dateOnly, projectAndDay
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .none: return L("None")
            case .dateOnly: return L("Date only")
            case .projectAndDay: return L("Project + day")
            }
        }
    }

    struct Item: Identifiable, Equatable {
        let path: String
        let isDirectory: Bool
        var kind: SourceMediaKind
        var id: String { path }
        var name: String { (path as NSString).lastPathComponent }
    }

    // MARK: Templates (existing tokens only)
    static let projectCameraTemplate = "{date}_{episode}_{day}/Camera_Media"
    static let projectSoundTemplate = "{date}_{episode}_{day}/Sound_Media"
    static let dateCameraTemplate = "{date}/Camera_Media"
    static let dateSoundTemplate = "{date}/Sound_Media"

    // MARK: Inputs
    var items: [Item]
    var destinations: [String] = []
    /// Every stored settings record. Only the picked movie's own record is ever used.
    var savedPresets: [OrganizationPreset] = []
    /// Saved films (main-window tabs). Picking one files the copy under it in history
    /// and the catalog, and loads its folder settings and shoot fields.
    var savedFilms: [BackupConfiguration] = []
    var selectedFilmId: UUID?
    /// Sources and destinations the selected movie brought in (not the user's own),
    /// taken out again when another movie is picked.
    var filmAddedSources: [String] = []
    var filmAddedDestinations: [String] = []
    /// What the movie offered at the last look, kept or not. A drive is added only when
    /// it is new here, so one the user removed stays out until it is plugged in again.
    private(set) var filmOfferedPaths: Set<String> = []
    /// Camera/Sound picked in this window: nothing replaces it.
    private(set) var handPickedKinds: Set<String> = []
    var verification: VerifyMode = .fast
    var duplicatePolicy: OrganizationPreset.DuplicatePolicy = .skip
    var copyFolderContents = false
    /// Folder-vs-contents picked in the preview for this copy only, over the preset's.
    var copyFolderContentsOverride: Bool?
    var organization: OrganizationMode = .none
    /// nil ⇒ today.
    var pickedDate: Date?
    /// Typed name for the top folder; nil ⇒ the name the templates resolve to.
    var rootFolderName: String?
    /// Camera/Sound folder typed by the user when the preset has none.
    var mediaFolderNames: [SourceMediaKind: String] = [:]
    var project = ""
    var day = ""
    var today = Date()
    /// Folder date of a copy left unfinished before midnight: this one goes on there.
    var continuedDate: Date?
    var pathExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    /// Roll folder per generic-named card (Untitled -> Untitled_01), keyed by path:
    /// one window is one run, so no card identity is needed here.
    var rollNameOverrides: [String: String] = [:]
    var editedRollNames: Set<String> = []
    var dismissedGenericCards: Set<String> = []
    var existingRollNames: (String) -> [String] = { _ in [] }
    /// The roll a destination already holds for this very card: its copy goes on there.
    var ownRollName: (String) -> String? = { _ in nil }
    /// The movie's shoot day as the main window shows it (its day counter included).
    var shootDay: (BackupConfiguration) -> String = { $0.day }
    /// What the movie put in Episode and Shoot day: a value the user typed is kept.
    private(set) var loadedProject = ""
    private(set) var loadedDay = ""
    /// The movie's "Custom date in names", when it has one.
    private(set) var loadedDate: Date?
    /// Roll names the movie's automatic numbering gives these cards. Saves nothing.
    var numberedRollNames: (BackupConfiguration, [Item]) -> [String: String] = { _, _ in [:] }
    private(set) var numberedPaths: Set<String> = []

    // MARK: Building items
    static func items(for paths: [String], fileManager: FileManager = .default) -> [Item] {
        var seen = Set<String>()
        return paths.compactMap { path in
            guard seen.insert(path).inserted else { return nil }
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: path, isDirectory: &isDir) else { return nil }
            return Item(path: path, isDirectory: isDir.boolValue,
                        kind: MediaKindGuesser.guess(path: path, fileManager: fileManager))
        }
    }

    mutating func setKind(_ kind: SourceMediaKind, for path: String) {
        guard let index = items.firstIndex(where: { $0.path == path }) else { return }
        items[index].kind = kind
        handPickedKinds.insert(path)
    }

    /// Another card is there now: what was typed or picked for the first one is not its own.
    mutating func forgetCard(at path: String) {
        editedRollNames.remove(path)
        rollNameOverrides[path] = nil
        dismissedGenericCards.remove(path)
        handPickedKinds.remove(path)
        guard let index = items.firstIndex(where: { $0.path == path }) else { return }
        items[index].kind = selectedFilm?.sourceMediaKinds[path] ?? MediaKindGuesser.guess(path: path)
    }

    // MARK: Generic card names (Untitled, DJI ...)
    private func isGenericItem(_ item: Item) -> Bool {
        item.isDirectory && GenericCardName.isGeneric(item.name)
    }

    private func otherRollNames(except path: String) -> [String] {
        rollNameOverrides.filter { $0.key != path }.map(\.value)
    }

    func suggestedRollName(for item: Item) -> String {
        let others = otherRollNames(except: item.path)
        if let own = ownRollName(item.path), !others.contains(own) { return own }
        return GenericCardName.nextNumberedName(
            base: GenericCardName.baseName(item.name),
            taken: existingRollNames(item.path) + others)
    }

    mutating func refreshGenericRollNames() {
        let paths = Set(items.map(\.path))
        rollNameOverrides = rollNameOverrides.filter { paths.contains($0.key) }
        for path in numberedPaths where !editedRollNames.contains(path) { rollNameOverrides[path] = nil }
        numberedPaths = []
        if let film = selectedFilm, film.rollNumbering.enabled {
            // Edited names first: a number already typed for one card is taken for the others.
            for (path, name) in numberedRollNames(film, items)
            where paths.contains(path) && !editedRollNames.contains(path) {
                rollNameOverrides[path] = name
                numberedPaths.insert(path)
            }
            return
        }
        guard !effectiveCopyFolderContents else { return }
        let candidates = items.filter { isGenericItem($0) && !editedRollNames.contains($0.path) }
        for item in candidates { rollNameOverrides[item.path] = nil }
        for item in candidates {
            rollNameOverrides[item.path] = suggestedRollName(for: item)
        }
    }

    mutating func setRollNameOverride(_ raw: String, for path: String) {
        editedRollNames.insert(path)
        let name = Self.sanitizeName(raw).filter { $0 != "{" && $0 != "}" }
        if name.isEmpty {
            rollNameOverrides[path] = nil
            if selectedFilm?.rollNumbering.enabled == true {
                editedRollNames.remove(path)   // back to the movie's number
                return
            }
            dismissedGenericCards.insert(path)
        } else {
            rollNameOverrides[path] = name
        }
    }

    var pendingGenericWarning: Item? {
        guard effectiveCopyFolderContents else { return nil }
        return items.first {
            isGenericItem($0) && rollNameOverrides[$0.path] == nil && !dismissedGenericCards.contains($0.path)
        }
    }

    func rollFolderFieldValue(for item: Item) -> String? {
        guard isGenericItem(item) else { return nil }
        let override = rollNameOverrides[item.path]
        return effectiveCopyFolderContents && override == nil ? nil : (override ?? "")
    }

    mutating func acceptGenericWarning() {
        guard let item = pendingGenericWarning else { return }
        setRollNameOverride(suggestedRollName(for: item), for: item.path)
    }

    mutating func dismissGenericWarning() {
        guard let item = pendingGenericWarning else { return }
        dismissedGenericCards.insert(item.path)
    }

    // MARK: Sanitizing
    /// Whitespace → "_", then Netflix-prohibited characters → "_".
    static func sanitizeName(_ raw: String) -> String {
        let joined = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: "_")
        return NetflixNameValidator.sanitize(joined)
    }

    var sanitizedProject: String {
        // A hidden field's leftover text must not override the movie's project name.
        if selectedPreset == nil || showsProjectField {
            let typed = nameAsWritten(project)
            if !typed.isEmpty { return typed }
        }
        return nameAsWritten(selectedPreset?.projectName ?? "")
    }

    var sanitizedDay: String { nameAsWritten(day) }

    /// Under a movie, a name goes to the folders as the main window sends it: the same
    /// card copied from either window lands in the same folder.
    private func nameAsWritten(_ raw: String) -> String {
        selectedFilm == nil ? Self.sanitizeName(raw) : raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Film
    var selectedFilm: BackupConfiguration? {
        guard let id = selectedFilmId else { return nil }
        return savedFilms.first { $0.id == id }
    }

    /// Loads the film's preset (when it still exists), project and day. The preset
    /// can still be changed afterwards for this copy only.
    /// `drives`: the movie's mounted cards (kinds already resolved) and destinations,
    /// added next to what the window was opened with. `missing`: its destinations that are
    /// not connected, listed too, so that the copy never leaves one out unnoticed.
    mutating func selectFilm(_ id: UUID?, drives: (sources: [Item], destinations: [String]) = ([], []),
                             missing: [String] = []) {
        items.removeAll { filmAddedSources.contains($0.path) }
        destinations.removeAll { filmAddedDestinations.contains($0) }
        filmAddedSources = []
        filmAddedDestinations = []
        let hadFilm = selectedFilm != nil
        selectedFilmId = id
        guard let film = selectedFilm else {
            // The project and day loaded from the previous movie are not this copy's.
            if hadFilm {
                if project == loadedProject { project = "" }
                if day == loadedDay { day = "" }
                if pickedDate == loadedDate { pickedDate = nil }
                loadedDate = nil
            }
            return
        }
        filmOfferedPaths = []
        // The choice saved in the movie for a card this window was opened with.
        for index in items.indices where !handPickedKinds.contains(items[index].path) {
            if let saved = drives.sources.first(where: { $0.path == items[index].path })?.kind {
                items[index].kind = saved
            }
        }
        addNewlyOffered(drives)
        for destination in missing where !destinations.contains(destination) {
            destinations.append(destination)
            filmAddedDestinations.append(destination)
        }
        loadedProject = film.episode
        loadedDay = shootDay(film)
        loadedDate = customDate
        project = loadedProject
        day = loadedDay
        pickedDate = loadedDate
        copyFolderContentsOverride = nil
    }

    /// Destinations remembered from the last window that are the picked movie's own: they
    /// leave with it when another movie is picked.
    mutating func attachToFilm(_ remembered: [String]) {
        guard let film = selectedFilm else { return }
        filmAddedDestinations += remembered.filter {
            film.includedDestinationPaths.contains($0) && !filmAddedDestinations.contains($0)
        }
    }

    /// Destinations to propose again in the next window: the user's own choice, not what a
    /// movie brought in.
    var destinationsToRemember: [String] { destinations.filter { !filmAddedDestinations.contains($0) } }

    /// The movies changed in the main window, or the day did: take their settings as they
    /// are now. What the user typed or picked here stays.
    mutating func reloadFilms(_ films: [BackupConfiguration], presets: [OrganizationPreset]) {
        savedFilms = films
        savedPresets = presets
        guard selectedFilmId != nil else { return }
        guard let film = selectedFilm else {
            items.removeAll { filmAddedSources.contains($0.path) }
            destinations.removeAll { filmAddedDestinations.contains($0) }
            filmAddedSources = []
            filmAddedDestinations = []
            selectedFilmId = nil
            return
        }
        let newDay = shootDay(film)
        if project == loadedProject { project = film.episode }
        if day == loadedDay { day = newDay }
        if pickedDate == loadedDate { pickedDate = customDate }
        loadedProject = film.episode
        loadedDay = newDay
        loadedDate = customDate
    }

    private var customDate: Date? {
        selectedPreset.flatMap { $0.useCustomDate ? $0.customDate : nil }
    }

    /// Follows the drives of the picked movie: adds those plugged in since the last look
    /// and drops the movie's cards listed in `gone`. A missing destination stays listed,
    /// marked not connected, so a backup drive never drops out unnoticed.
    /// Leaves everything the user typed or picked alone. Returns whether anything changed.
    mutating func updateFilmDrives(_ drives: (sources: [Item], destinations: [String]), gone: Set<String>) -> Bool {
        guard selectedFilm != nil else { return false }
        let before = (items.map(\.path), destinations, filmOfferedPaths)
        items.removeAll { gone.contains($0.path) && filmAddedSources.contains($0.path) }
        filmAddedSources.removeAll { gone.contains($0) }
        addNewlyOffered(drives)
        return before != (items.map(\.path), destinations, filmOfferedPaths)
    }

    private mutating func addNewlyOffered(_ drives: (sources: [Item], destinations: [String])) {
        for destination in drives.destinations
        where !filmOfferedPaths.contains(destination) && !destinations.contains(destination) {
            destinations.append(destination)
            filmAddedDestinations.append(destination)
        }
        for item in drives.sources
        where !filmOfferedPaths.contains(item.path) && !overlapsItem(item.path) && !overlapsDestination(item.path) {
            items.append(item)
            filmAddedSources.append(item.path)
        }
        filmOfferedPaths = Set(drives.sources.map(\.path) + drives.destinations)
    }

    /// The movie's rules know its own destinations only; this window can have others.
    private func overlapsDestination(_ path: String) -> Bool {
        destinations.contains { $0 == path || $0.hasPrefix(path + "/") || path.hasPrefix($0 + "/") }
    }

    /// Same path, or one inside the other (a card and its DCIM folder).
    private func overlapsItem(_ path: String) -> Bool {
        items.contains { $0.path == path || $0.path.hasPrefix(path + "/") || path.hasPrefix($0.path + "/") }
    }

    /// Unit and camera format come from the film (Quick Copy has no field for them).
    var shootMetadata: ShootMetadata {
        ShootMetadata(episode: sanitizedProject, day: sanitizedDay,
                      unit: selectedFilm?.unit ?? "", cameraFormat: selectedFilm?.cameraFormat ?? "",
                      movie: recordName)
    }

    /// Name history and the catalog file this copy under.
    var recordName: String {
        if let film = selectedFilm { return film.name }
        return sanitizedProject.isEmpty ? "Quick Copy" : sanitizedProject
    }

    // MARK: Movie settings / organization state
    /// The picked movie's settings: its own record or, when it has none yet, what the
    /// movie itself holds, as in the main window. Nil without a movie. Read only: a
    /// change made in this window never reaches the movie.
    var selectedPreset: OrganizationPreset? {
        guard let film = selectedFilm else { return nil }
        return storedRecord ?? .ownSettings(of: film)
    }

    private var storedRecord: OrganizationPreset? {
        guard let film = selectedFilm, let id = film.selectedOrganizationPresetId else { return nil }
        return savedPresets.first { $0.id == id && $0.ownerFilmId == film.id }
    }

    var selectedPresetId: UUID? { storedRecord?.id }

    private static func isBlank(_ s: String) -> Bool {
        s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var organizationActive: Bool {
        if let p = selectedPreset { return p.useFolderTemplate && !Self.isBlank(p.folderTemplate) }
        return organization != .none
    }

    var showsMediaKind: Bool { organizationActive }

    /// The preset has no separate Camera/Sound folder: the user must name one per
    /// kind in use, or both kinds would land in the same folder. A movie without
    /// folders has none to split.
    var lacksMediaFolder: Bool {
        guard organizationActive, let p = organizedPreset() else { return false }
        return Self.isBlank(p.soundFolderTemplate) || p.soundFolderTemplate == p.folderTemplate
    }

    /// Sanitized typed media folder name for `kind`; nil when empty.
    func mediaFolder(for kind: SourceMediaKind) -> String? {
        let name = Self.sanitizeName(mediaFolderNames[kind] ?? "").filter { $0 != "{" && $0 != "}" }
        return name.isEmpty ? nil : name
    }

    var missingMediaFolderKind: SourceMediaKind? {
        guard lacksMediaFolder else { return nil }
        return SourceMediaKind.allCases.first { kind in
            items.contains { $0.kind == kind } && mediaFolder(for: kind) == nil
        }
    }

    /// Sanitized `rootFolderName`; nil when empty. Braces are dropped so typed text
    /// is never read as a template token.
    var rootFolderOverride: String? {
        guard let raw = rootFolderName else { return nil }
        let name = Self.sanitizeName(raw).filter { $0 != "{" && $0 != "}" }
        return name.isEmpty ? nil : name
    }

    /// The top folder name the templates produce, used to pre-fill the field.
    var defaultRootFolderName: String? {
        guard organizationActive else { return nil }
        var plain = self
        plain.rootFolderName = nil
        guard let rel = plain.relativePaths(for: "/").first else { return nil }
        let parts = rel.split(separator: "/")
        return parts.count > 1 ? String(parts[0]) : nil
    }

    /// The Camera/Sound folder name the templates produce for `kind`.
    func defaultMediaFolderName(for kind: SourceMediaKind) -> String? {
        guard !lacksMediaFolder, let p = organizedPreset(),
              let index = Self.mediaComponentIndex(in: Self.template(for: kind, in: p), kind: kind),
              let item = items.first(where: { $0.kind == kind }) ?? items.first else { return nil }
        var plain = self
        plain.mediaFolderNames[kind] = nil
        var probe = item
        probe.kind = kind
        plain.items = [probe]
        guard let rel = plain.relativePaths(for: "/").first else { return nil }
        let parts = rel.split(separator: "/")
        return index < parts.count - 1 ? String(parts[index]) : nil
    }

    private static func template(for kind: SourceMediaKind, in p: OrganizationPreset) -> String {
        FolderTreeBuilder.template(for: kind, in: p)
    }

    static func mediaComponentIndex(in template: String, kind: SourceMediaKind) -> Int? {
        FolderTreeBuilder.mediaComponentIndex(in: template, kind: kind)
    }

    static func replacingComponent(_ index: Int, of template: String, with name: String) -> String {
        var parts = template.split(separator: "/").map(String.init)
        guard index < parts.count else { return template }
        parts[index] = name
        return parts.joined(separator: "/")
    }

    /// Stores a typed name; one equal to the suggestion stores nothing.
    mutating func setFolderName(_ raw: String, root: Bool, kind: SourceMediaKind?) {
        if root {
            rootFolderName = raw == defaultRootFolderName ? nil : raw
        } else if let kind {
            let suggestion = lacksMediaFolder ? nil : defaultMediaFolderName(for: kind)
            mediaFolderNames[kind] = raw == suggestion ? nil : raw
        }
    }

    func isFolderNameEdited(root: Bool, kind: SourceMediaKind?) -> Bool {
        if root { return rootFolderOverride != nil }
        guard let kind, !lacksMediaFolder else { return false }
        return mediaFolder(for: kind) != nil
    }

    var showsProjectField: Bool {
        if let p = selectedPreset {
            return organizationActive && templatesContain("{episode}", in: p) && Self.isBlank(p.projectName)
        }
        return organization == .projectAndDay
    }

    var showsDayField: Bool {
        if let p = selectedPreset { return organizationActive && templatesContain("{day}", in: p) }
        return organization == .projectAndDay
    }

    private func templatesContain(_ token: String, in p: OrganizationPreset) -> Bool {
        p.folderTemplate.contains(token) || p.soundFolderTemplate.contains(token)
    }

    // MARK: Effective run values (preset wins over the basic options)
    var effectiveVerification: VerifyMode {
        selectedPreset?.engineOptions.verificationMode ?? verification
    }

    var effectiveDuplicatePolicy: OrganizationPreset.DuplicatePolicy {
        let policy = selectedPreset?.duplicatePolicy ?? duplicatePolicy
        return policy == .ask ? .skip : policy
    }

    /// True when the chosen preset says "Ask each time" and Quick Copy runs Skip.
    var duplicatePolicyWasMapped: Bool { selectedPreset?.duplicatePolicy == .ask }

    var effectiveCopyFolderContents: Bool {
        copyFolderContentsOverride ?? selectedPreset?.copyFolderContents ?? copyFolderContents
    }

    /// Without a preset the basic option is edited; with one, an override for this copy.
    mutating func setCopyFolderContents(_ value: Bool) {
        if let preset = selectedPreset {
            copyFolderContentsOverride = value == preset.copyFolderContents ? nil : value
        } else {
            copyFolderContentsOverride = nil
            copyFolderContents = value
        }
    }
    var effectiveHashListStyle: HashListStyle { selectedFilm?.hashListStyle ?? .ascMHL }

    /// The movie copies everything again: what a drive already holds saves no space.
    var copiesEverythingAgain: Bool { selectedFilm?.forceRecopy ?? false }

    // MARK: Run preset
    /// The preset the engine runs with (nil ⇒ no organization). A picked date lands
    /// on this copy only — never on a stored preset.
    func runPreset() -> OrganizationPreset? {
        guard var preset = organizedPreset() else { return nil }
        if organizationActive {
            if lacksMediaFolder {
                let base = preset.folderTemplate
                preset.folderTemplate = Self.appending(mediaFolder(for: .camera), to: base)
                preset.soundFolderTemplate = Self.appending(mediaFolder(for: .sound), to: base)
            } else {
                if let name = mediaFolder(for: .camera),
                   let index = Self.mediaComponentIndex(in: preset.folderTemplate, kind: .camera) {
                    preset.folderTemplate = Self.replacingComponent(index, of: preset.folderTemplate, with: name)
                }
                if let name = mediaFolder(for: .sound), !Self.isBlank(preset.soundFolderTemplate),
                   let index = Self.mediaComponentIndex(in: preset.soundFolderTemplate, kind: .sound) {
                    preset.soundFolderTemplate = Self.replacingComponent(index, of: preset.soundFolderTemplate,
                                                                         with: name)
                }
            }
            if let root = rootFolderOverride {
                preset.folderTemplate = Self.replacingComponent(0, of: preset.folderTemplate, with: root)
                if !Self.isBlank(preset.soundFolderTemplate) {
                    preset.soundFolderTemplate = Self.replacingComponent(0, of: preset.soundFolderTemplate,
                                                                         with: root)
                }
            }
        }
        return preset
    }

    private static func appending(_ folder: String?, to template: String) -> String {
        guard let folder else { return template }
        return template.hasSuffix("/") ? template + folder : template + "/" + folder
    }

    /// `template` with its folder named after Camera turned into a Sound one ("Camera" →
    /// "Sound", "Camera_Media" → "Sound_Media"). Nil when no folder is named after it: a
    /// token such as {cameraFormat} is not a name.
    static func soundTemplate(besideCameraIn template: String) -> String? {
        if template.contains("Camera_Media") {
            return template.replacingOccurrences(of: "Camera_Media", with: "Sound_Media")
        }
        var parts = template.components(separatedBy: "/")
        for index in parts.indices {
            let part = parts[index]
            var from = part.startIndex
            while let match = part.range(of: "camera", options: [.caseInsensitive, .diacriticInsensitive],
                                         range: from..<part.endIndex) {
                let before = part[..<match.lowerBound]
                if before.filter({ $0 == "{" }).count == before.filter({ $0 == "}" }).count {
                    parts[index] = part.replacingCharacters(in: match, with: "Sound")
                    return parts.joined(separator: "/")
                }
                from = match.upperBound
            }
        }
        return nil
    }

    /// Stored or basic-mode preset with the date and the derived sound template,
    /// before the user's typed folder names.
    private func organizedPreset() -> OrganizationPreset? {
        var preset: OrganizationPreset
        if let saved = selectedPreset {
            preset = saved
            // Same as `TransferViewModel.resolveOrganizationPreset`: the film's edited
            // Camera/Sound templates drive the Netflix preset.
            if let film = selectedFilm, saved.id == film.selectedOrganizationPresetId,
               saved.name == OrganizationPreset.netflixIngestName {
                if !Self.isBlank(film.cameraFolderTemplate) { preset.folderTemplate = film.cameraFolderTemplate }
                if !Self.isBlank(film.soundFolderTemplate) { preset.soundFolderTemplate = film.soundFolderTemplate }
            }
        } else {
            switch organization {
            case .none:
                return nil
            case .dateOnly:
                preset = OrganizationPreset()
                preset.folderTemplate = Self.dateCameraTemplate
                preset.soundFolderTemplate = Self.dateSoundTemplate
            case .projectAndDay:
                preset = OrganizationPreset()
                preset.folderTemplate = Self.projectCameraTemplate
                preset.soundFolderTemplate = Self.projectSoundTemplate
            }
            preset.name = "Quick Copy"
            preset.useFolderTemplate = true
        }
        if organizationActive {
            // No picked date means "Today", whatever the stored preset says.
            preset.useCustomDate = pickedDate != nil
            if let picked = pickedDate { preset.customDate = picked }
            // A preset without a sound folder would send Sound cards to the Camera one.
            if Self.isBlank(preset.soundFolderTemplate) || preset.soundFolderTemplate == preset.folderTemplate,
               let sound = Self.soundTemplate(besideCameraIn: preset.folderTemplate) {
                preset.soundFolderTemplate = sound
            }
        }
        return preset
    }
}

// MARK: - Temporary configuration, validation, saved preset

extension QuickCopyFormModel {

    /// Never written to `configs.json`. Engine options are read from the CONFIG by
    /// `TransferViewModel.runFanOut`, so preset values are copied in here; the
    /// organization preset itself travels separately (`runPreset()`).
    func makeConfiguration() -> BackupConfiguration {
        var c = BackupConfiguration()
        c.name = recordName
        c.isQuickCopy = true
        c.sourcePaths = items.map(\.path)
        c.destinationPaths = destinations
        c.sourceMediaKinds = Dictionary(items.map { ($0.path, $0.kind) }, uniquingKeysWith: { first, _ in first })
        c.episode = sanitizedProject
        c.day = sanitizedDay
        c.unit = shootMetadata.unit
        c.cameraFormat = shootMetadata.cameraFormat

        var options = selectedPreset?.engineOptions ?? EngineOptions()
        options.verificationMode = effectiveVerification
        c.engineOptions = options

        c.hashListStyle = effectiveHashListStyle
        c.duplicatePolicy = effectiveDuplicatePolicy
        c.copyFolderContents = effectiveCopyFolderContents
        c.logEnabled = selectedPreset?.logEnabled ?? true
        if let p = selectedPreset {
            c.logLocation = p.logLocation
            c.customLogPath = p.customLogPath
            c.logFileNameTemplate = p.logFileNameTemplate
            c.duplicateCounterTemplate = p.duplicateCounterTemplate
            c.runInParallel = p.runInParallel
        }
        if let film = selectedFilm {
            c.destinationCopyMode = film.destinationCopyMode
            c.reVerifyExistingOnResume = film.reVerifyExistingOnResume
            c.forceRecopy = film.forceRecopy
            c.rollNumbering = film.rollNumbering
            // A day typed for this copy does not move the movie's counter.
            c.dayAutoAdvance = film.dayAutoAdvance && day == loadedDay
        }
        c.selectedOrganizationPresetId = selectedPresetId
        // The PDF report switch belongs to the movie, not to a preset: a copy filed
        // under a movie follows that movie's switch. With no movie there is none.
        c.reportEnabled = selectedFilm?.reportEnabled ?? false
        let paths = Set(items.map(\.path))
        c.runRollNames = rollNameOverrides.filter { paths.contains($0.key) && !$0.value.isEmpty }
        return c
    }

    // MARK: Unplugged destinations
    /// What a run started now would write to. An unplugged destination is left out,
    /// never a reason to refuse the copy to the others.
    var connectedDestinations: [String] { destinations.filter(pathExists) }

    var missingDestinations: [String] { destinations.filter { !pathExists($0) } }

    /// "RAID is not connected. Copying to 1 drive only." Nil when nothing is missing,
    /// or when nothing is connected (the blocker says so).
    var missingDestinationWarning: String? {
        let missing = missingDestinations
        let left = destinations.count - missing.count
        guard !missing.isEmpty, left > 0 else { return nil }
        let names = missing.map { ($0 as NSString).lastPathComponent }.joined(separator: listSeparator)
        return LF(missing.count == 1 ? "%@ is not connected. " : "%@ are not connected. ", names)
            + LFPlural(left, "Copying to %lld drive only.", "Copying to %lld drives only.")
    }

    // MARK: Run blockers
    enum Blocker: Equatable {
        case noSources
        case noDestination
        case noConnectedDestination
        case missingProject
        case invalidRollName(String)
        case multipleFiles
        case missingMediaFolder(SourceMediaKind)
        case notEnoughSpace([String])

        /// Something still to fill in, not a mistake.
        var isNextStep: Bool {
            switch self {
            case .noSources, .noDestination, .missingProject, .missingMediaFolder: return true
            case .noConnectedDestination, .invalidRollName, .multipleFiles, .notEnoughSpace: return false
            }
        }

        var message: String {
            switch self {
            case .noSources: return L("Nothing to copy.")
            case .noDestination: return L("Add a destination to continue.")
            case .noConnectedDestination: return L("No destination is connected.")
            case .missingProject: return L("Fill in Episode / Project to continue.")
            case .invalidRollName(let name):
                let chars = String(Array(Set(name.filter { NetflixNameValidator.prohibited.contains($0) })))
                return LF("“%@” contains characters Netflix prohibits (%@). Rename the folder first.", String(describing: name), String(describing: chars))
            case .missingMediaFolder(let kind):
                return LF("Name the %@ folder in the preview below.", String(describing: kind.displayName))
            case .notEnoughSpace(let paths):
                let names = paths.map { ($0 as NSString).lastPathComponent }.joined(separator: listSeparator)
                return LF(paths.count == 1
                          ? "Not enough space on %@. Free some space or remove it from Save To."
                          : "Not enough space on %@. Free some space or remove them from Save To.", names)
            case .multipleFiles:
                return L("Several loose files can't be copied together yet — select a folder, or copy the files one at a time.")
            }
        }
    }

    var blocker: Blocker? {
        if items.isEmpty { return .noSources }
        if destinations.isEmpty { return .noDestination }
        if connectedDestinations.isEmpty { return .noConnectedDestination }
        if showsProjectField, sanitizedProject.isEmpty, rootFolderOverride == nil { return .missingProject }
        if let kind = missingMediaFolderKind { return .missingMediaFolder(kind) }
        if selectedPreset?.name == OrganizationPreset.netflixIngestName {
            for issue in NetflixNameValidator.validate(rollNames: items.map { rollNameOverrides[$0.path] ?? $0.name }) {
                if case .prohibitedChars(let name, _) = issue { return .invalidRollName(name) }
            }
        }
        if items.filter({ !$0.isDirectory }).count > 1 { return .multipleFiles }
        return nil
    }

    var canRun: Bool { blocker == nil }

    /// Connected destinations whose free space is below what is left to copy there (the
    /// engine's preflight would refuse the whole run). `held`: bytes of this selection a
    /// destination already has. Folders on one drive share its space, so their needs add up.
    static func destinationsShortOfSpace(_ destinations: [String], totalBytes: Int64,
                                         capacities: [String: (total: Int64?, available: Int64?)],
                                         held: [String: Int64] = [:],
                                         volumeKey: (String) -> String = { $0 },
                                         promised: (String) -> Int64 = { _ in 0 },
                                         holdsBackup: (String) -> Bool) -> [String] {
        let full = Dictionary(destinations.filter(holdsBackup).map { ($0, totalBytes) },
                              uniquingKeysWith: { first, _ in first })
        return DestinationSpaceCheck.shortfalls(
            destinations: destinations, requiredBytes: totalBytes,
            probe: { path in
                guard let capacity = capacities[path], let total = capacity.total, total > 0 else { return nil }
                return .init(volumeKey: volumeKey(path), available: capacity.available,
                             writableNow: capacity.available)
            },
            held: DestinationSpaceCheck.mergingHeld(held, full), promised: promised).map(\.destination)
    }

    // MARK: Summary
    /// Short chips describing the picked movie's settings (nil with No movie).
    var presetChips: [String]? {
        guard let p = selectedPreset else { return nil }
        let verify = effectiveVerification == .off
            ? L("No verification") : effectiveVerification.displayName
        let policy = duplicatePolicyWasMapped ? OrganizationPreset.DuplicatePolicy.skip : p.duplicatePolicy
        let existing: String
        switch policy {
        case .skip, .ask: existing = L("Skip existing files")
        case .overwrite: existing = L("Overwrite existing files")
        case .increment: existing = L("Add counter if exists")
        case .verify: existing = L("Ask if files exist")
        }
        return [verify, existing, effectiveCopyFolderContents ? L("Contents only") : L("Whole folder"),
                effectiveHashListStyle.shortName] + movieOnlyChips
    }

    /// Settings with no field in this window: shown only when the movie turns them on.
    private var movieOnlyChips: [String] {
        guard let film = selectedFilm else { return [] }
        var chips: [String] = []
        if film.rollNumbering.enabled { chips.append(L("Numbered rolls")) }
        if let date = pickedDate { chips.append(LF("Date %@", String(describing: date.formatted(date: .abbreviated, time: .omitted)))) }
        if film.reVerifyExistingOnResume { chips.append(L("Re-verify on resume")) }
        if film.forceRecopy { chips.append(L("Force re-copy")) }
        if film.destinationCopyMode != .automatic { chips.append(film.destinationCopyMode.displayName) }
        return chips
    }

    /// Tooltip for the "Ask each time" to Skip mapping (nil when it does not apply).
    var presetChipsHelp: String? {
        guard selectedPreset != nil, duplicatePolicyWasMapped else { return nil }
        return L("The movie says \"Ask each time\"; Quick Copy skips existing files instead.")
    }
}

// MARK: - Folder tree preview

extension QuickCopyFormModel {

    typealias TreeLine = FolderTreeLine

    private var treeSources: [FolderTreeBuilder.Source] {
        items.map {
            FolderTreeBuilder.Source(path: $0.path, isDirectory: $0.isDirectory, kind: $0.kind,
                                     rollName: $0.isDirectory ? rollNameOverrides[$0.path] : nil)
        }
    }

    private var treeOptions: FolderTreeBuilder.Options {
        var o = FolderTreeBuilder.Options()
        o.preset = runPreset()
        o.organizationActive = organizationActive
        o.copyContents = effectiveCopyFolderContents
        o.date = continuedDate ?? today
        o.metadata = shootMetadata
        o.lacksMediaFolder = lacksMediaFolder
        o.hasTypedMediaFolder = { mediaFolder(for: $0) != nil }
        o.mediaIndexPreset = organizedPreset()
        o.pathExists = pathExists
        return o
    }

    /// Path of each item under `destination`, relative to it, resolved with the
    /// SAME function the engine uses so the preview cannot drift from what is written.
    func relativePaths(for destination: String) -> [String] {
        FolderTreeBuilder.relativePaths(for: destination, sources: treeSources, options: treeOptions)
    }

    func treePreview(for destination: String) -> [TreeLine] {
        FolderTreeBuilder.lines(for: destination, sources: treeSources, options: treeOptions)
    }

    func copyFolders(for destination: String) -> [String] {
        var seen = Set<String>()
        var folders: [String] = []
        for rel in relativePaths(for: destination) {
            let parent = (rel as NSString).deletingLastPathComponent
            let full = parent.isEmpty ? destination : (destination as NSString).appendingPathComponent(parent)
            if seen.insert(full).inserted { folders.append(full) }
        }
        return folders.isEmpty ? [destination] : folders
    }

    /// The folders a finished run really used at its destination, in the order of the
    /// selection. The name can differ from the preview (another card of the same name).
    func writtenFolders(_ rollFolders: [String: String]) -> [String] {
        var seen = Set<String>()
        return items.compactMap { rollFolders[$0.path] }.filter { seen.insert($0).inserted }
    }

    /// Folder to reveal in Finder after the copy: the top folder the run created
    /// under `destination` (or the destination itself when nothing nests below it).
    /// `rollFolders`: where the engine wrote each source, when the run says so.
    func revealPath(for destination: String, rollFolders: [String: String] = [:]) -> String {
        if let written = writtenFolders(rollFolders).first {
            let prefix = destination.hasSuffix("/") ? destination : destination + "/"
            guard written.hasPrefix(prefix),
                  let top = written.dropFirst(prefix.count).split(separator: "/").first else { return destination }
            return prefix + top
        }
        guard let rel = relativePaths(for: destination).first else { return destination }
        let parts = rel.split(separator: "/")
        if effectiveCopyFolderContents, items.first?.isDirectory == true, parts.count == 1 {
            return destination
        }
        guard let top = parts.first else { return destination }
        return (destination as NSString).appendingPathComponent(String(top))
    }
}
