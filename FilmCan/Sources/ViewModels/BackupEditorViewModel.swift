import Foundation
import Combine
import SwiftUI

struct GenericCardWarning: Identifiable, Equatable {
    /// Card key (volume UUID + relative path).
    let id: String
    let path: String
    let name: String
    let suggested: String
}

@MainActor
class BackupEditorViewModel: ObservableObject {
    @Published var config: BackupConfiguration
    @Published var showValidationError: Bool = false
    @Published var validationMessage: String = ""
    /// Netflix auto-fix: destination roll names for the next run (source path → name).
    var netflixRollNameFixes: [String: String] = [:]
    
    private let storage: ConfigurationStorage
    private var isSyncingFromPreset = false
    
    /// `storage`: the app's storage unless a test passes its own (a temp directory).
    init(config: BackupConfiguration, storage: ConfigurationStorage? = nil) {
        self.config = config
        self.storage = storage ?? AppState.shared.storage
    }

    func syncFromStorage(_ updated: BackupConfiguration) {
        guard updated.id == config.id else { return }
        if config != updated {
            config = updated
        }
    }
    
    // Source paths
    var sourcePaths: [String] {
        get { config.sourcePaths }
        set {
            let previous = config.sourcePaths
            config.sourcePaths = newValue
            storage.lastSourcePath = newValue.last
            let removed = Set(previous).subtracting(newValue)
            tickSources(removed)
            config.handPickedDayFolders.subtract(removed)
            noteHandPicked(newValue.filter { !previous.contains($0) })
            forgetMediaKinds(for: removed)
            guessMediaKinds(for: newValue.filter { !previous.contains($0) })
            save()
            if !removed.isEmpty { keepReaddedSourcesUnchecked(removed, previous: previous) }
            refreshGenericCards()
        }
    }

    var includedSourcePaths: [String] { config.includedSourcePaths }

    func isSourceIncluded(_ path: String) -> Bool { !config.excludedSourcePaths.contains(path) }

    func setSourcesIncluded(_ paths: [String], _ included: Bool) {
        if included { tickSources(paths) } else { untickSources(paths) }
        save()
    }

    private func tickSources<S: Sequence>(_ paths: S) where S.Element == String {
        for path in paths {
            config.excludedSourcePaths.remove(path)
            config.excludedSourceCards[path] = nil
        }
    }

    private func untickSources<S: Sequence>(_ paths: S) where S.Element == String {
        for path in paths {
            config.excludedSourcePaths.insert(path)
            config.excludedSourceCards[path] = FileManager.default.fileExists(atPath: path)
                ? witness(path) : nil
        }
    }

    /// An unticked source belongs to its card: another card at the same path arrives ticked.
    private func refreshUntickedCards() {
        let before = config
        for path in config.excludedSourcePaths where FileManager.default.fileExists(atPath: path) {
            let witness = witness(path)
            if let known = config.excludedSourceCards[path], known != witness {
                tickSources([path])
            } else {
                config.excludedSourceCards[path] = witness
            }
        }
        if config != before { save() }
    }

    /// Drives marked "Not a card" (a test gives its own).
    var isRefusedCard: (URL) -> Bool = FilmDriveDetector.isRefusedCard

    /// With auto-detect on, a removed drive that is still plugged in comes straight back.
    /// Keep it where it was, unchecked, so it stays visibly out of the backup.
    private func keepReaddedSourcesUnchecked(_ removed: Set<String>, previous: [String]) {
        refreshAutoDetectedSources()
        refreshAutoDetectedSoundSources()
        refreshAutoDetectedCards()
        let readded = removed.intersection(config.sourcePaths)
        guard !readded.isEmpty else { return }
        let current = Set(config.sourcePaths)
        config.sourcePaths = previous.filter { current.contains($0) }
            + config.sourcePaths.filter { !previous.contains($0) }
        untickSources(readded)
        save()
    }
    
    func addSource(_ path: String) {
        guard !path.isEmpty && !config.sourcePaths.contains(path) else { return }
        config.sourcePaths.append(path)
        noteHandPicked([path])
        storage.lastSourcePath = path
        guessMediaKinds(for: [path])
        save()
        refreshGenericCards()
    }
    
    /// Dated sound folders the user agreed to add: they stay when the day changes.
    func addSoundFolders(_ paths: [String]) {
        for path in paths where !config.sourcePaths.contains(path) {
            config.sourcePaths.append(path)
            noteHandPicked([path])
            tag(path, .sound)
        }
        save()
    }

    /// The same for a movie that is not on screen.
    static func addFolders(_ paths: [String], to configId: UUID) {
        guard let config = AppState.shared.storage.configurations.first(where: { $0.id == configId }) else { return }
        BackupEditorViewModel(config: config).addSoundFolders(paths)
    }

    /// Rules typed but not applied yet, by field.
    @Published var ruleDrafts: [String: String] = [:]

    func ruleDraft(_ field: String) -> Binding<String?> {
        Binding(get: { self.ruleDrafts[field] }, set: { self.ruleDrafts[field] = $0 })
    }

    func removeSource(at index: Int) {
        guard index < config.sourcePaths.count else { return }
        let path = config.sourcePaths.remove(at: index)
        tickSources([path])
        config.handPickedDayFolders.remove(path)
        forgetMediaKinds(for: [path])
        save()
    }
    
    /// Only for sources the user adds; auto-detection writes `config.sourcePaths` itself.
    private func noteHandPicked(_ paths: [String]) {
        config.handPickedDayFolders.formUnion(paths.filter {
            DayFolderResolver.dayKey(($0 as NSString).lastPathComponent) != nil
        })
    }

    // Destinations
    var destinations: [String] {
        get { config.destinationPaths }
        set {
            let previous = config.destinationPaths
            config.destinationPaths = newValue
            if let first = newValue.first {
                storage.lastDestinationPath = first
            }
            let removed = Set(previous).subtracting(newValue)
            config.excludedDestinationPaths.subtract(removed)
            save()
            if !removed.isEmpty { keepReaddedDestinationsUnchecked(removed, previous: previous) }
            refreshGenericCards(recompute: true)
        }
    }

    var includedDestinationPaths: [String] { config.includedDestinationPaths }

    func isDestinationIncluded(_ path: String) -> Bool { !config.excludedDestinationPaths.contains(path) }

    func setDestinationsIncluded(_ paths: [String], _ included: Bool) {
        if included { config.excludedDestinationPaths.subtract(paths) } else { config.excludedDestinationPaths.formUnion(paths) }
        save()
    }

    private func keepReaddedDestinationsUnchecked(_ removed: Set<String>, previous: [String]) {
        refreshAutoDetectedDestinations()
        let readded = removed.intersection(config.destinationPaths)
        guard !readded.isEmpty else { return }
        let current = Set(config.destinationPaths)
        config.destinationPaths = previous.filter { current.contains($0) }
            + config.destinationPaths.filter { !previous.contains($0) }
        config.excludedDestinationPaths.formUnion(readded)
        save()
    }
    
    func addDestination(_ path: String) {
        if !path.isEmpty && !config.destinationPaths.contains(path) {
            config.destinationPaths.append(path)
            storage.lastDestinationPath = path
            save()
            refreshGenericCards(recompute: true)
        }
    }
    
    func removeDestination(at index: Int) {
        guard index < config.destinationPaths.count else { return }
        let path = config.destinationPaths.remove(at: index)
        config.excludedDestinationPaths.remove(path)
        save()
    }
    
    /// "Copy to … first": one destination at a time, those drives first. The movie keeps
    /// this choice (visible in its options) until the user changes it.
    func applySpeedAdvice(_ action: SpeedAdvice.Action) {
        switch action {
        case .copyFirst(let paths, _):
            config.destinationCopyMode = .sequential
            config.destinationPaths = SpeedAdvisor.reordered(config.destinationPaths, first: paths)
            save()
        }
    }

    func moveDestinations(from source: IndexSet, to destination: Int) {
        config.destinationPaths.move(fromOffsets: source, toOffset: destination)
        save()
    }
    
    // Rsync options
    var engineOptions: EngineOptions {
        get { config.engineOptions }
        set {
            config.engineOptions = newValue
            save()
        }
    }

    /// Verification mode (Off / Fast / Paranoid). Keeps `customVerifyEnabled`
    /// in sync so hash-list generation and verify-enabled UI follow the choice.
    var verificationMode: VerifyMode {
        get { config.engineOptions.verificationMode }
        set {
            config.engineOptions.verificationMode = newValue
            config.engineOptions.customVerifyEnabled = (newValue != .off)
            save()
        }
    }

    func enforceCustomEngineDefaultsIfNeeded() {}
    
    // Name
    var name: String {
        get { config.name }
        set {
            config.name = newValue
            save()
        }
    }
    
    // Log location
    var logEnabled: Bool {
        get { config.logEnabled }
        set {
            config.logEnabled = newValue
            save()
        }
    }

    var logLocation: BackupConfiguration.LogLocation {
        get { config.logLocation }
        set {
            config.logLocation = newValue
            save()
        }
    }
    
    var customLogPath: String {
        get { config.customLogPath }
        set {
            config.customLogPath = newValue
            save()
        }
    }

    var logFileNameTemplate: String {
        get { config.logFileNameTemplate }
        set {
            config.logFileNameTemplate = newValue
            save()
        }
    }
    
    var runInParallel: Bool {
        get { config.runInParallel }
        set {
            config.runInParallel = newValue
            save()
        }
    }

    var destinationCopyMode: DestinationCopyMode {
        get { config.destinationCopyMode }
        set {
            config.destinationCopyMode = newValue
            save()
        }
    }

    var forceRecopy: Bool {
        get { config.forceRecopy }
        set {
            config.forceRecopy = newValue
            save()
        }
    }

    var reVerifyExistingOnResume: Bool {
        get { config.reVerifyExistingOnResume }
        set { config.reVerifyExistingOnResume = newValue; save() }
    }

    var hashListStyle: HashListStyle {
        get { config.hashListStyle }
        set { config.hashListStyle = newValue; save() }
    }

    var episode: String {
        get { config.episode }
        set { config.episode = newValue; save() }
    }
    var day: String {
        get { config.day }
        set { config.day = newValue; save() }
    }
    var unit: String {
        get { config.unit }
        set { config.unit = newValue; save() }
    }
    var cameraFormat: String {
        get { config.cameraFormat }
        set { config.cameraFormat = newValue; save() }
    }

    var copyFolderContents: Bool {
        get { config.copyFolderContents }
        set {
            config.copyFolderContents = newValue
            save()
            refreshGenericCards(recompute: true)
        }
    }

    // MARK: - Generic card names (Untitled, DJI ...)

    /// Single guard: with automatic roll numbering on, none of the generic-name handling applies.
    var genericCardSupportActive: Bool { !config.rollNumbering.enabled }

    @Published var genericCardWarning: GenericCardWarning?
    /// Lives in `GenericCardDismissals` (per movie, for the app session): a tab switch
    /// builds a new view model, and the alert came back every time (QA G7).
    private var dismissedGenericCards: Set<String> {
        get { GenericCardDismissals.shared.keys(for: config.id) }
        set { GenericCardDismissals.shared.set(newValue, for: config.id) }
    }
    /// Card keys whose name the user typed (or cleared): never auto-written again.
    private var userEditedGenericCards: Set<String> = []
    /// Card keys whose name this session suggested: the only ones recomputed.
    private var autoWrittenGenericCards: Set<String> = []

    func isGenericSource(_ path: String) -> Bool {
        genericCardSupportActive && Self.isDirectory(path)
            && GenericCardName.isGeneric((path as NSString).lastPathComponent)
    }

    private var genericSourcePaths: [String] { config.sourcePaths.filter { isGenericSource($0) } }

    private func effectiveRunPreset() -> OrganizationPreset? {
        var preset: OrganizationPreset?
        if let id = config.selectedOrganizationPresetId,
           let selected = storage.organizationPresets.first(where: { $0.id == id }) {
            preset = selected
        } else {
            let local = localOrganizationPreset
            let hasTemplate = local.useFolderTemplate
                && !local.folderTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let hasRename = local.useRenameTemplate
                && !local.renameTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let hasPatterns = SourceFilterMatching.hasCustomFilterPatterns(
                include: local.includePatterns, exclude: local.excludePatterns, copyOnly: local.copyOnlyPatterns)
            if hasTemplate || hasRename || hasPatterns || local.useCustomDate { preset = local }
        }
        guard var result = preset else { return nil }
        if result.name == OrganizationPreset.netflixIngestName {
            let cam = config.cameraFolderTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cam.isEmpty { result.folderTemplate = config.cameraFolderTemplate }
            let snd = config.soundFolderTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
            if !snd.isEmpty { result.soundFolderTemplate = config.soundFolderTemplate }
        }
        return result
    }

    private func existingGenericNames(for path: String) -> [String] {
        GenericRollNameScanner.existingNames(
            source: path, destinations: config.destinationPaths,
            preset: effectiveRunPreset(), date: previewFolderDate,
            metadata: ShootMetadata(episode: config.episode, day: config.day,
                                    unit: config.unit, cameraFormat: config.cameraFormat,
                                    movie: config.name),
            mediaKind: mediaKind(for: path))
    }

    private func genericNamesOfOtherSources(excluding path: String, names: [String: String]) -> [String] {
        let own = RollNumberer.cardKey(forPath: path)
        return config.sourcePaths.compactMap { other in
            guard other != path else { return nil }
            let key = RollNumberer.cardKey(forPath: other)
            return key == own ? nil : names[key]
        }
    }

    /// Next free numbered name for a generic card, e.g. `Untitled_01`.
    func suggestedRollName(for path: String) -> String {
        suggestedRollName(for: path, names: config.genericRollNames)
    }

    private func suggestedRollName(for path: String, names: [String: String]) -> String {
        GenericCardName.nextNumberedName(
            base: GenericCardName.baseName((path as NSString).lastPathComponent),
            taken: existingGenericNames(for: path) + genericNamesOfOtherSources(excluding: path, names: names))
    }

    /// Roll folder name the next run gives this source: numbering, a saved card name,
    /// else the source's own name. Does not save anything.
    func plannedRollName(for path: String) -> String {
        assignedRollName(for: path) ?? (path as NSString).lastPathComponent
    }

    /// The name numbering, the card's own field or the Netflix fix gives this source; nil
    /// when it keeps the folder's.
    func assignedRollName(for path: String) -> String? {
        rollNamePreview(for: path) ?? rollNameOverride(for: path) ?? netflixRollNameFixes[path]
    }

    /// Names as the run writes them, for the checks made before it.
    func writtenRollName(for path: String) -> String {
        assignedRollName(for: path).flatMap(OrganizationTemplate.rollNameAsWritten) ?? (path as NSString).lastPathComponent
    }

    func rollNameOverride(for path: String) -> String? {
        guard genericCardSupportActive else { return nil }
        return config.genericRollNames[RollNumberer.cardKey(forPath: path)]
    }

    func setRollNameOverride(_ name: String, for path: String) {
        let key = RollNumberer.cardKey(forPath: path)
        // The name becomes one folder at every destination: same cleaning as the
        // folder templates ("/" and ".." can never escape the destination).
        let cleaned = OrganizationTemplate.rollNameAsWritten(name) ?? ""
        userEditedGenericCards.insert(key)
        autoWrittenGenericCards.remove(key)
        if cleaned.isEmpty {
            config.genericRollNames[key] = nil
            dismissedGenericCards.insert(key)
        } else {
            config.genericRollNames[key] = cleaned
        }
        save()
        updateGenericCardWarning()
    }

    /// Folder mode: gives each generic card without a name its suggestion. `recompute`
    /// (destinations, preset or copy mode changed) also refreshes the suggestions made this session.
    func ensureGenericRollNames(recompute: Bool = false) {
        guard genericCardSupportActive, !config.copyFolderContents else { return }
        var changed = false
        if recompute {
            for path in genericSourcePaths {
                let key = RollNumberer.cardKey(forPath: path)
                if autoWrittenGenericCards.contains(key), !userEditedGenericCards.contains(key),
                   config.genericRollNames.removeValue(forKey: key) != nil {
                    changed = true
                }
            }
        }
        let added = GenericRollNaming.namesToFill(
            sources: genericSourcePaths, isGeneric: { _ in true },
            keyFor: RollNumberer.cardKey(forPath:),
            existing: config.genericRollNames, userEdited: userEditedGenericCards,
            // Names given earlier in this pass count as taken, like the stored ones.
            suggest: { path, names in self.suggestedRollName(for: path, names: names) })
        for (key, name) in added {
            config.genericRollNames[key] = name
            autoWrittenGenericCards.insert(key)
            changed = true
        }
        if changed { save() }
    }

    /// A drive was mounted or ejected. Auto-detect may leave the source list as it was
    /// (a new "Untitled" card mounts at the same path as the one ejected), but the card
    /// under a path can be a different one: its roll name is looked up again.
    func drivesDidChange() { apply(nil) }

    /// Reads the drives off the main thread, then applies the rules. False when a drive did
    /// not answer: the lists stay as they are.
    @discardableResult
    func refreshDrives(within seconds: TimeInterval = 20) async -> Bool {
        for _ in 0..<3 {
            let mounted = DriveScanGate.mountSignature()
            guard let scan = await DriveScan.read(film: config, lookedAt: guessedCards, within: seconds) else { return false }
            // A drive that came or went meanwhile: what was read is not what is there.
            guard mounted == DriveScanGate.mountSignature() else { continue }
            apply(scan)
            return true
        }
        return false
    }

    private var scan: DriveScan?

    func apply(_ scan: DriveScan?) {
        self.scan = scan
        defer { self.scan = nil }
        refreshUntickedCards()
        refreshAutoDetectedSources()
        refreshMediaKinds()
        refreshAutoDetectedSoundSources()
        refreshAutoDetectedCards()
        refreshAutoDetectedDestinations()
        if let scan { cardCache.merge(scan.signatures) { $1 } }
        refreshGenericCards()
    }

    private func witness(_ path: String) -> String {
        scan?.witnesses[path] ?? FilmDriveDetector.cardWitness(path, key: cardKey(path))
    }

    private func isRefused(_ volume: URL) -> Bool {
        scan.map { $0.refused.contains(volume.path) } ?? isRefusedCard(volume)
    }

    /// Fills missing names (folder mode) and raises the contents-mode warning when needed.
    func refreshGenericCards(recompute: Bool = false) {
        ensureGenericRollNames(recompute: recompute)
        updateGenericCardWarning()
    }

    private func updateGenericCardWarning() {
        guard genericCardSupportActive, config.copyFolderContents else {
            genericCardWarning = nil
            return
        }
        if let current = genericCardWarning,
           config.sourcePaths.contains(current.path), config.genericRollNames[current.id] == nil,
           !dismissedGenericCards.contains(current.id) {
            return
        }
        genericCardWarning = nil
        for path in genericSourcePaths {
            let key = RollNumberer.cardKey(forPath: path)
            guard config.genericRollNames[key] == nil, !dismissedGenericCards.contains(key) else { continue }
            genericCardWarning = GenericCardWarning(
                id: key, path: path,
                name: GenericCardName.baseName((path as NSString).lastPathComponent),
                suggested: suggestedRollName(for: path))
            return
        }
    }

    func acceptGenericCardWarning() {
        guard let warning = genericCardWarning else { return }
        genericCardWarning = nil
        setRollNameOverride(warning.suggested, for: warning.path)
    }

    func dismissGenericCardWarning() {
        guard let warning = genericCardWarning else { return }
        dismissedGenericCards.insert(warning.id)
        genericCardWarning = nil
        updateGenericCardWarning()
    }

    var sourceAutoDetectEnabled: Bool {
        get { config.sourceAutoDetectEnabled }
        set {
            config.sourceAutoDetectEnabled = newValue
            save()
        }
    }

    var sourceAutoDetectPatterns: [String] {
        get { config.sourceAutoDetectPatterns }
        set {
            config.sourceAutoDetectPatterns = newValue
            save()
        }
    }

    // MARK: - Camera/Sound media kind (Netflix Sound_Media routing)

    /// A sound rule sorts a card nobody tagged, as in the run.
    func mediaKind(for path: String) -> SourceMediaKind {
        config.sourceMediaKinds[path] ?? cardFacts.kinds[path] ?? .camera
    }

    /// Read in the background by the editor.
    @Published var cardFacts = CardFacts() {
        didSet { if cardFacts.renamed != oldValue.renamed { renewGenericRollNames() } }
    }
    /// Folder date of a copy left unfinished before midnight: the next run goes on there.
    @Published var continuedFolderDate: Date?

    /// Date the next run puts in its folder names.
    var previewFolderDate: Date { continuedFolderDate ?? TodayClock.shared.today }

    /// A card without an identifier was changed for another: it gets a name of its own.
    private func renewGenericRollNames() {
        guard genericCardSupportActive, !config.rollNumbering.enabled else { return }
        var changed = false
        for (path, name) in cardFacts.renamed {
            let key = RollNumberer.cardKey(forPath: path)
            guard config.genericRollNames[key] == name, !userEditedGenericCards.contains(key) else { continue }
            config.genericRollNames[key] = nil
            changed = true
        }
        if changed { refreshGenericCards(); save() }
    }

    /// A source added by hand gets Camera or Sound from its content, as in Quick Copy.
    /// A choice already saved for that card is kept.
    private func guessMediaKinds(for added: [String]) {
        for path in added where config.sourceMediaKinds[path] == nil {
            if (scan?.guesses[path] ?? MediaKindGuesser.guess(path: path)) == .sound { tag(path, .sound) }
        }
    }

    /// Identity of the card mounted at a path (a test gives its own).
    var cardKey: (String) -> String = { RollNumberer.cardKey(forPath: $0) }

    private func tag(_ path: String, _ kind: SourceMediaKind) {
        config.sourceMediaKinds[path] = kind
        config.sourceMediaKindCards[path] = cardKey(path)
    }

    private func forgetMediaKinds<S: Sequence>(for paths: S) where S.Element == String {
        for path in paths {
            config.sourceMediaKinds[path] = nil
            config.sourceMediaKindCards[path] = nil
        }
    }

    private var guessedCards: [String: String] = [:]

    /// Two cards with the same name mount at the same path. The Camera/Sound tag belongs
    /// to the card: when another one is there now, the tag goes and the content decides.
    func refreshMediaKinds() {
        let before = config
        for path in config.sourcePaths where FileManager.default.fileExists(atPath: path) {
            let key = scan?.keys[path] ?? cardKey(path)
            guard config.sourceMediaKinds[path] != nil else {
                // Listed by an earlier version, or added by a name rule: look once per card.
                if guessedCards.updateValue(key, forKey: path) != key { guessMediaKinds(for: [path]) }
                continue
            }
            if let known = config.sourceMediaKindCards[path], known != key {
                forgetMediaKinds(for: [path])
                guessMediaKinds(for: [path])
            } else {
                config.sourceMediaKindCards[path] = key
            }
        }
        if config != before { save() }
    }

    func setMediaKind(_ kind: SourceMediaKind, for path: String) {
        tag(path, kind)   // Camera too: a choice made by hand beats every automatic rule
        save()
    }

    var cameraFolderTemplate: String {
        get { config.cameraFolderTemplate }
        set { config.cameraFolderTemplate = newValue; save() }
    }

    var soundFolderTemplate: String {
        get { config.soundFolderTemplate }
        set { config.soundFolderTemplate = newValue; save() }
    }

    var soundAutoDetectEnabled: Bool {
        get { config.soundAutoDetectEnabled }
        set { config.soundAutoDetectEnabled = newValue; save() }
    }

    var soundAutoDetectPatterns: [String] {
        get { config.soundAutoDetectPatterns }
        set { config.soundAutoDetectPatterns = newValue; save() }
    }

    var soundDayFolderAutoDetect: Bool {
        get { config.soundDayFolderAutoDetect }
        set { config.soundDayFolderAutoDetect = newValue; save() }
    }

    // MARK: - Card recognition and roll numbering

    var rollNumbering: RollNumbering {
        get { config.rollNumbering }
        set { config.rollNumbering = newValue; save() }
    }

    var dayAutoAdvance: Bool {
        get { config.dayAutoAdvance }
        set {
            guard newValue != config.dayAutoAdvance else { return }
            // The day shown must not jump when the counter is switched: turning it off
            // keeps today's day, turning it on goes on from the day shown.
            let shown = effectiveShootDay()
            config.dayAutoAdvance = newValue
            setShootDay(shown)
            save()
        }
    }

    var cardAutoDetectEnabled: Bool {
        get { config.cardAutoDetectEnabled }
        set { config.cardAutoDetectEnabled = newValue; save() }
    }

    private var cardCache: [String: CardSignature?] = [:]

    /// Detected camera/sound card for a source path (cached until the next drive refresh).
    func detectedCard(for path: String) -> CardSignature? {
        if let cached = cardCache[path] { return cached }
        let signature = CameraCardDetector.detect(rootPath: path)
        cardCache[path] = .some(signature)
        return signature
    }

    func clearCardCache() {
        cardCache.removeAll()
        objectWillChange.send()
    }

    /// Roll name the next run would give this source; nil when numbering is off or the
    /// source is not a folder. Does not save anything.
    func rollNamePreview(for path: String) -> String? {
        guard config.rollNumbering.enabled else { return nil }
        let state = RollNumberingStore.shared.state(for: config.id)
        let result = RollNumberer.assign(
            sources: config.includedSourcePaths,
            isDirectory: Self.isDirectory,
            kinds: Dictionary(config.includedSourcePaths.map { ($0, mediaKind(for: $0)) }, uniquingKeysWith: { a, _ in a }),
            settings: config.rollNumbering,
            existing: state.assignments,
            keyFor: { RollNumberer.cardKey(forPath: $0) },
            isAnotherCard: { [cardFacts] path, name in cardFacts.renamed[path] == name },
            signatureFor: { [weak self] in self?.detectedCard(for: $0) })
        return result.names[path]
    }

    /// "Next camera roll: A004 · next sound roll: S002".
    var nextRollSummary: String {
        let state = RollNumberingStore.shared.state(for: config.id)
        let assigned = Array(state.assignments.values)
        let cam = RollNumberer.nextName(kind: .camera, settings: config.rollNumbering, assigned: assigned)
        let snd = RollNumberer.nextName(kind: .sound, settings: config.rollNumbering, assigned: assigned)
        return LF("Next camera roll: %@ · next sound roll: %@", String(describing: cam), String(describing: snd))
    }

    /// Shoot day a run started now would use — same computation as
    /// `TransferViewModel.applyRollNumberingAndDay`, so the folder preview matches the copy.
    func effectiveShootDay(now: Date = Date()) -> String {
        let state = RollNumberingStore.shared.state(for: config.id)
        return keptShootDay(state) ?? ShootDayCounter.day(of: config, state: state, now: now)
    }

    /// Cards already copied keep their day, unless the user typed another one since.
    private func keptShootDay(_ state: RollNumberingStore.ConfigState) -> String? {
        config.dayAutoAdvance && state.dayTypedAt == nil ? cardFacts.knownDay : nil
    }

    /// Said before Run: a new shoot day starts, or these cards stay on an earlier one.
    func shootDayNotice(now: Date = Date()) -> String? {
        guard config.dayAutoAdvance else { return nil }
        let state = RollNumberingStore.shared.state(for: config.id)
        let counted = ShootDayCounter.day(of: config, state: state, now: now)
        if let kept = keptShootDay(state) {
            return kept == counted ? nil : LF("Already copied on %@", kept)
        }
        return ShootDayCounter.isNewDay(state, now: now) && counted != state.currentDay
            ? LF("New shoot day: %@", counted) : nil
    }

    /// The one way to change the shoot day (movie header and Destinations › Naming).
    /// With the day counter running, it stays until the next change of day. Before the counter's first backup it is the day that backup
    /// will use, whenever it runs: a movie prepared days ahead still starts on Day01.
    func setShootDay(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard trimmed != effectiveShootDay() else { return }
        guard config.dayAutoAdvance else {
            day = trimmed
            return
        }
        guard !trimmed.isEmpty else { return }
        var state = RollNumberingStore.shared.state(for: config.id)
        guard state.lastRunDate != nil else {
            // A day kept without a backup would win over the movie's own.
            state.currentDay = nil
            state.dayTypedAt = Date()
            RollNumberingStore.shared.update(state, for: config.id)
            day = trimmed
            return
        }
        state.type(trimmed, at: Date())
        RollNumberingStore.shared.update(state, for: config.id)
        objectWillChange.send()
    }

    func resetRollNumbering() {
        RollNumberingStore.shared.resetNumbering(for: config.id)
        objectWillChange.send()
    }

    private static func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    /// Volume UUID of the drive holding `path`, for the per-drive recognition override.
    func volumeUUID(for path: String) -> String? {
        FanOutCopier.sourceVolumeUUID(path)
    }

    /// Correct the detector for one drive and remember it (by volume UUID).
    func setCardRole(_ role: CardRole?, for path: String) {
        if let uuid = volumeUUID(for: path) {
            CardRoleOverrides.set(role, forVolumeUUID: uuid, driveName: FanOutCopier.sourceVolumeName(path))
        }
        if role == .sound { setMediaKind(.sound, for: path) }
        else if role == .camera { setMediaKind(.camera, for: path) }
        else if role == .notACard, let index = config.sourcePaths.firstIndex(of: path) {
            // Without an identifier the answer cannot be remembered: the drive stays listed, unticked.
            if volumeUUID(for: path) == nil { setSourcesIncluded([path], false) } else { removeSource(at: index) }
        }
        clearCardCache()
        refreshAutoDetectedCards()
    }

    /// Adds recognised camera/sound cards among the mounted external drives to the
    /// sources (sound cards are tagged Sound). Drives the user marked "not a card" are
    /// skipped; destinations are never added.
    func refreshAutoDetectedCards(volumes: [URL]? = nil) {
        cardCache.removeAll()
        guard config.cardAutoDetectEnabled else { return }
        var sources = config.sourcePaths
        var kinds = config.sourceMediaKinds
        var changed = false
        for volumeURL in volumes ?? mountedExternalVolumes() {
            let path = volumeURL.path
            if config.destinationPaths.contains(where: { $0 == path || $0.hasPrefix(path + "/") }) { continue }
            if sources.contains(path) && !config.soundDayFolderAutoDetect { continue }
            guard let role = scan?.roles[path] ?? FilmDriveDetector.detectedCardRole(path), role != .notACard else { continue }
            if role != .sound || !config.soundDayFolderAutoDetect, FolderPick.hasDeeperPick(under: path, in: sources) { continue }
            let added = role == .sound ? soundDayPaths(path) : [path]
            let updated = keepingOnlyToday(sources + added.filter { !sources.contains($0) },
                                           volumePath: path, resolved: added)
            if updated != sources { sources = updated; changed = true }
            if role == .sound {
                for day in added where kinds[day] == nil { kinds[day] = .sound; changed = true }
            }
        }
        if changed {
            config.sourcePaths = sources
            for (path, kind) in kinds where config.sourceMediaKinds[path] != kind { tag(path, kind) }
            save()
            refreshGenericCards()
        }
    }

    var destinationAutoDetectEnabled: Bool {
        get { config.destinationAutoDetectEnabled }
        set {
            config.destinationAutoDetectEnabled = newValue
            save()
        }
    }

    var destinationAutoDetectPatterns: [String] {
        get { config.destinationAutoDetectPatterns }
        set {
            config.destinationAutoDetectPatterns = newValue
            save()
        }
    }

    func refreshAutoDetectedSources(volumes: [URL]? = nil) {
        guard config.sourceAutoDetectEnabled else { return }
        let rules = config.sourceAutoDetectPatterns
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !rules.isEmpty else { return }

        var updated = config.sourcePaths
        let volumeURLs = volumes ?? mountedExternalVolumes()
        for volumeURL in volumeURLs where !isRefused(volumeURL) {
            let volumeName = volumeURL.lastPathComponent
            var found: [String] = []
            for rule in rules {
                let (pattern, subpath) = splitRule(rule)
                if matches(volumeName, pattern: pattern) {
                    let resolvedMatches = resolveSubpathMatches(rootURL: volumeURL, subpath: subpath)
                    for resolved in resolvedMatches
                    where !updated.contains(resolved) && !FolderPick.hasDeeperPick(under: resolved, in: updated) {
                        updated.append(resolved)
                    }
                    found += resolvedMatches
                }
            }
            updated = keepingOnlyToday(updated, volumePath: volumeURL.path, resolved: found)
        }

        if updated != config.sourcePaths {
            config.sourcePaths = updated
            save()
            refreshGenericCards()
        }
    }

    /// Like `refreshAutoDetectedSources`, but for Sound: matching drives/folders are
    /// added to the source list AND tagged as Sound (Netflix Sound_Media routing).
    func refreshAutoDetectedSoundSources(volumes: [URL]? = nil) {
        guard config.soundAutoDetectEnabled else { return }
        let rules = config.soundAutoDetectPatterns
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !rules.isEmpty else { return }

        var updated = config.sourcePaths
        var kinds = config.sourceMediaKinds
        var changed = false
        let volumeURLs = volumes ?? mountedExternalVolumes()
        for volumeURL in volumeURLs where !isRefused(volumeURL) {
            let volumeName = volumeURL.lastPathComponent
            var found: [String] = []
            for rule in rules {
                let (pattern, subpath) = splitRule(rule)
                guard matches(volumeName, pattern: pattern) else { continue }
                var resolvedMatches: [String] = []
                for match in resolveSubpathMatches(rootURL: volumeURL, subpath: subpath) {
                    let days = soundDayPaths(match)
                    if days != [match], let index = updated.firstIndex(of: match) {
                        updated.remove(at: index)
                        changed = true
                    }
                    resolvedMatches += days
                }
                for resolved in resolvedMatches {
                    if !updated.contains(resolved) { updated.append(resolved); changed = true }
                    if kinds[resolved] == nil { kinds[resolved] = .sound; changed = true }
                }
                found += resolvedMatches
            }
            let pruned = keepingOnlyToday(updated, volumePath: volumeURL.path, resolved: found)
            if pruned != updated { updated = pruned; changed = true }
        }

        if changed {
            config.sourcePaths = updated
            for (path, kind) in kinds where config.sourceMediaKinds[path] != kind { tag(path, kind) }
            save()
            refreshGenericCards()
        }
    }

    func refreshAutoDetectedDestinations(volumes: [URL]? = nil) {
        guard config.destinationAutoDetectEnabled else { return }
        let rules = config.destinationAutoDetectPatterns
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !rules.isEmpty else { return }

        var updated = config.destinationPaths
        let volumeURLs = volumes ?? mountedExternalVolumes()
        for volumeURL in volumeURLs {
            let volumeName = volumeURL.lastPathComponent
            for rule in rules {
                let (pattern, subpath) = splitRule(rule)
                if matches(volumeName, pattern: pattern) {
                    let resolvedMatches = resolveSubpathMatches(rootURL: volumeURL, subpath: subpath)
                    for resolved in resolvedMatches
                    where !updated.contains(resolved) && !FolderPick.hasDeeperPick(under: resolved, in: updated) {
                        updated.append(resolved)
                    }
                }
            }
        }

        if updated != config.destinationPaths {
            config.destinationPaths = updated
            if let first = updated.first {
                storage.lastDestinationPath = first
            }
            save()
            refreshGenericCards(recompute: true)
        }
    }

    var duplicatePolicy: OrganizationPreset.DuplicatePolicy {
        get { config.duplicatePolicy }
        set {
            config.duplicatePolicy = newValue
            save()
        }
    }

    var duplicateCounterTemplate: String {
        get { config.duplicateCounterTemplate }
        set {
            config.duplicateCounterTemplate = newValue
            save()
        }
    }

    private func mountedExternalVolumes() -> [URL] {
        scan?.volumes ?? FilmDriveDetector.mountedExternalVolumes()
    }

    private func splitRule(_ rule: String) -> (String, String) {
        FilmDriveDetector.splitRule(rule)
    }

    private func matches(_ name: String, pattern: String) -> Bool {
        FilmDriveDetector.matches(name, pattern: pattern)
    }

    private func soundDayPaths(_ path: String) -> [String] {
        guard config.soundDayFolderAutoDetect else { return [path] }
        let days = scan?.days[path] ?? DayFolderResolver.findDayFolders(in: path)
        return days.isEmpty ? [path] : days
    }

    private func keepingOnlyToday(_ sources: [String], volumePath: String, resolved: [String]) -> [String] {
        let days = resolved.filter { DayFolderResolver.dayKey(($0 as NSString).lastPathComponent) != nil }
        return DayFolderResolver.replacingStaleDays(in: sources, volumePath: volumePath, fresh: days,
                                                    keeping: config.handPickedDayFolders)
    }

    private func resolveSubpathMatches(rootURL: URL, subpath: String) -> [String] {
        scan?.folders[DriveScan.folderKey(rootURL, subpath)]
            ?? FilmDriveDetector.resolveSubpathMatches(rootURL: rootURL, subpath: subpath)
    }

    var organizationPresets: [OrganizationPreset] {
        get { storage.organizationPresets }
        set {
            objectWillChange.send()
            storage.organizationPresets = newValue
            storage.save()
        }
    }

    /// Makes the film's own copy a copy of `preset` and returns its id (stable once the
    /// film has a copy). The shared preset itself is never linked to the film.
    private func replaceOwnCopy(with preset: OrganizationPreset) -> UUID {
        objectWillChange.send()
        let placed = FilmPresetOwnership.settingOwnCopy(
            of: preset, for: config.id, in: storage.organizationPresets)
        storage.organizationPresets = placed.presets
        return placed.copy.id
    }

    /// Makes sure the film has its own settings record (a film on "Off" that never had
    /// one), carrying exactly what it runs with today. Needed before saving anything the
    /// plain "Off" fields cannot hold, such as a separate sound folder.
    func ensureOwnSettingsCopy() {
        // Settings kept aside while the film is on "Off" are never replaced from here.
        guard config.selectedOrganizationPresetId == nil, parkedOwnCopy == nil else { return }
        var preset = localOrganizationPreset
        preset.copyFolderContents = config.copyFolderContents
        preset.runInParallel = config.runInParallel
        preset.engineOptions = config.engineOptions
        preset.logEnabled = config.logEnabled
        preset.logLocation = config.logLocation
        preset.customLogPath = config.customLogPath
        preset.logFileNameTemplate = config.logFileNameTemplate
        preset.duplicatePolicy = config.duplicatePolicy
        preset.duplicateCounterTemplate = config.duplicateCounterTemplate
        isSyncingFromPreset = true
        config.mirrorOrganization(from: preset)
        config.selectedOrganizationPresetId = replaceOwnCopy(with: preset)
        save()
        isSyncingFromPreset = false
    }

    /// The film's own settings while the film is switched to "Off": kept, so switching
    /// back does not lose them.
    var parkedOwnCopy: OrganizationPreset? {
        guard config.selectedOrganizationPresetId == nil else { return nil }
        return storage.organizationPresets.first { $0.ownerFilmId == config.id }
    }

    var selectedOrganizationPresetId: UUID? {
        get { config.selectedOrganizationPresetId }
        set {
            config.selectedOrganizationPresetId = newValue
            save()
            refreshGenericCards(recompute: true)
        }
    }

    var localOrganizationPreset: OrganizationPreset {
        get {
            var preset = OrganizationPreset()
            preset.name = "Custom"
            preset.folderTemplate = config.offOrganizationFolderTemplate
            preset.renameTemplate = config.offOrganizationRenameTemplate
            preset.useFolderTemplate = config.offOrganizationUseFolderTemplate
            preset.useRenameTemplate = config.offOrganizationUseRenameTemplate
            preset.renameOnlyPatterns = config.offOrganizationRenameOnlyPatterns
            preset.includePatterns = config.offOrganizationIncludePatterns
            preset.excludePatterns = config.offOrganizationExcludePatterns
            preset.copyOnlyPatterns = config.offOrganizationCopyOnlyPatterns
            preset.useCustomDate = config.offOrganizationUseCustomDate
            preset.customDate = config.offOrganizationCustomDate
            return preset
        }
        set {
            config.offOrganizationFolderTemplate = newValue.folderTemplate
            config.offOrganizationRenameTemplate = newValue.renameTemplate
            config.offOrganizationUseFolderTemplate = newValue.useFolderTemplate
            config.offOrganizationUseRenameTemplate = newValue.useRenameTemplate
            config.offOrganizationRenameOnlyPatterns = newValue.renameOnlyPatterns
            config.offOrganizationIncludePatterns = newValue.includePatterns
            config.offOrganizationExcludePatterns = newValue.excludePatterns
            config.offOrganizationCopyOnlyPatterns = newValue.copyOnlyPatterns
            config.offOrganizationUseCustomDate = newValue.useCustomDate
            config.offOrganizationCustomDate = newValue.customDate
            if config.selectedOrganizationPresetId == nil {
                config.organizationFolderTemplate = newValue.folderTemplate
                config.organizationRenameTemplate = newValue.renameTemplate
                config.organizationUseFolderTemplate = newValue.useFolderTemplate
                config.organizationUseRenameTemplate = newValue.useRenameTemplate
                config.organizationRenameOnlyPatterns = newValue.renameOnlyPatterns
                config.organizationIncludePatterns = newValue.includePatterns
                config.organizationExcludePatterns = newValue.excludePatterns
                config.organizationCopyOnlyPatterns = newValue.copyOnlyPatterns
                config.organizationUseCustomDate = newValue.useCustomDate
                config.organizationCustomDate = newValue.customDate
            }
            save()
        }
    }

    /// Puts the built-in Netflix Ingest folder settings into this movie's own settings
    /// (replacing its folder and naming settings). Nothing is stored apart from the
    /// movie's own record.
    func applyNetflixIngestPreset() {
        objectWillChange.send()
        let model = OrganizationPreset.netflixIngest()
        config.takeSettings(from: model)
        // Folders edited in an earlier Netflix layout would win over the new ones.
        config.cameraFolderTemplate = ""
        config.soundFolderTemplate = ""
        config.selectedOrganizationPresetId = replaceOwnCopy(with: model)
        // Same log folder in the record as in the movie (Netflix pre-fills "Reports").
        if let id = config.selectedOrganizationPresetId,
           let index = storage.organizationPresets.firstIndex(where: { $0.id == id }) {
            storage.organizationPresets[index].logLocation = config.logLocation
            storage.organizationPresets[index].customLogPath = config.customLogPath
        }
        storage.save()
        save()
        refreshGenericCards(recompute: true)
    }

    /// The movie stops being a Netflix Ingest one: no more name checks, no imposed
    /// checksum list, logs back next to the backup unless the user chose a folder.
    func leaveNetflixIngest() {
        guard let id = config.selectedOrganizationPresetId,
              let index = storage.organizationPresets.firstIndex(where: { $0.id == id }),
              storage.organizationPresets[index].name == OrganizationPreset.netflixIngestName else { return }
        objectWillChange.send()
        storage.organizationPresets[index].name = "Custom"
        config.cameraFolderTemplate = ""
        config.soundFolderTemplate = ""
        if config.logLocation == .custom, config.customLogPath == OrganizationPreset.netflixReportsFolder {
            config.logLocation = .sameAsDestination
            config.customLogPath = ""
        }
        storage.organizationPresets[index].logLocation = config.logLocation
        storage.organizationPresets[index].customLogPath = config.customLogPath
        storage.save()
        save()
        refreshGenericCards(recompute: true)
    }

    /// The movie's folder and naming settings as a run would use them (shown in previews).
    var runPreset: OrganizationPreset? { effectiveRunPreset() }

    /// The movie as a run started now would copy it, for previews: today's shoot day.
    var previewConfig: BackupConfiguration {
        var copy = config
        copy.day = effectiveShootDay()
        return copy
    }

    func syncFromSelectedPresetIfNeeded() {
        guard let selectedId = config.selectedOrganizationPresetId,
              let preset = storage.organizationPresets.first(where: { $0.id == selectedId }) else { return }
        isSyncingFromPreset = true
        config.mirrorOrganization(from: preset)
        save()
        isSyncingFromPreset = false
    }

    func updateSelectedPresetFromCurrent() {
        guard let selectedId = config.selectedOrganizationPresetId,
              let index = storage.organizationPresets.firstIndex(where: { $0.id == selectedId }) else { return }
        var preset = storage.organizationPresets[index]
        preset.copyFolderContents = config.copyFolderContents
        preset.runInParallel = config.runInParallel
        preset.engineOptions = config.engineOptions
        preset.logEnabled = config.logEnabled
        preset.logLocation = config.logLocation
        preset.customLogPath = config.customLogPath
        preset.logFileNameTemplate = config.logFileNameTemplate
        preset.duplicatePolicy = config.duplicatePolicy
        preset.duplicateCounterTemplate = config.duplicateCounterTemplate
        preset.folderTemplate = config.organizationFolderTemplate
        preset.renameTemplate = config.organizationRenameTemplate
        preset.useFolderTemplate = config.organizationUseFolderTemplate
        preset.useRenameTemplate = config.organizationUseRenameTemplate
        preset.renameOnlyPatterns = config.organizationRenameOnlyPatterns
        preset.includePatterns = config.organizationIncludePatterns
        preset.excludePatterns = config.organizationExcludePatterns
        preset.copyOnlyPatterns = config.organizationCopyOnlyPatterns
        preset.useCustomDate = config.organizationUseCustomDate
        preset.customDate = config.organizationCustomDate
        storage.organizationPresets[index] = preset
        storage.save()
    }

    // Validation
    /// `drivesAreFresh`: `refreshDrives` was just called.
    func validate(drivesAreFresh: Bool = false) -> Bool {
        if !drivesAreFresh {
            refreshUntickedCards()
            if config.sourceAutoDetectEnabled {
                refreshAutoDetectedSources()
            }
            if config.soundAutoDetectEnabled {
                refreshAutoDetectedSoundSources()
            }
            if config.cardAutoDetectEnabled {
                refreshAutoDetectedCards()
            }
        }
        if config.includedSourcePaths.isEmpty {
            validationMessage = L("Please add at least one source file or folder")
            showValidationError = true
            return false
        }
        
        if config.includedDestinationPaths.isEmpty {
            validationMessage = L("Please add at least one destination folder")
            showValidationError = true
            return false
        }
        
        let fm = FileManager.default
        
        // Validate sources exist and are accessible
        // A card that is not plugged in is left out (the Run button says so): the others go on.
        let connected = config.includedSourcePaths.filter { fm.fileExists(atPath: $0) }
        guard !connected.isEmpty else {
            validationMessage = LF("Source does not exist: %@", config.includedSourcePaths.joined(separator: listSeparator))
            showValidationError = true
            return false
        }
        for src in connected {
            // Check if source is readable
            if !fm.isReadableFile(atPath: src) {
                validationMessage = LF("Permission denied: Cannot read source %@", String(describing: (src as NSString).lastPathComponent))
                showValidationError = true
                return false
            }
        }

        // Several loose files would each open their own hash list in the same
        // ascmhl/ folder, and the last one replaces the others. Quick Copy blocks
        // this too (QuickCopyFormModel.Blocker.multipleFiles).
        let looseFiles = config.includedSourcePaths.filter { path in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: path, isDirectory: &isDir) && !isDir.boolValue
        }
        if looseFiles.count > 1 {
            validationMessage = L("Several loose files can't be copied together yet — put them in a folder and add the folder, or copy the files one at a time.")
            showValidationError = true
            return false
        }

        func normalizedPath(_ path: String) -> String {
            URL(fileURLWithPath: path)
                .standardizedFileURL
                .resolvingSymlinksInPath()
                .path
        }

        // Prevent destinations inside sources (and exact matches).
        let normalizedSources = config.includedSourcePaths.map(normalizedPath)
        let normalizedDestinations = config.includedDestinationPaths.map(normalizedPath)
        for sourcePath in normalizedSources {
            var isDirectory: ObjCBool = false
            _ = fm.fileExists(atPath: sourcePath, isDirectory: &isDirectory)
            let sourceName = (sourcePath as NSString).lastPathComponent
            let sourcePrefix = sourcePath.hasSuffix("/") ? sourcePath : sourcePath + "/"
            for destPath in normalizedDestinations {
                if destPath == sourcePath {
                    validationMessage = LF("Source and destination are the same: %@", String(describing: sourceName))
                    showValidationError = true
                    return false
                }
                if isDirectory.boolValue, destPath.hasPrefix(sourcePrefix) {
                    let destName = (destPath as NSString).lastPathComponent
                    validationMessage = LF("Destination “%@” is inside source “%@”. Choose a destination outside the source folder.", String(describing: destName), String(describing: sourceName))
                    showValidationError = true
                    return false
                }
            }
        }
        
        // Validate destinations
        for dest in config.includedDestinationPaths {
            // A missing /Volumes/<name> means the drive is unplugged: say so before
            // trying to create the folder (macOS would answer "permission denied").
            if let driveName = DriveUtilities.disconnectedDriveName(for: dest) {
                validationMessage = DriveUtilities.driveNotConnectedMessage(driveName: driveName)
                showValidationError = true
                return false
            }
            let summary = DriveUtilities.summary(for: dest)
            if summary.isReadOnly == true {
                let formatLabel = summary.formatLabel.map { " (\($0))" } ?? ""
                validationMessage = LF("Destination is read-only%@: %@", String(describing: formatLabel), String(describing: dest))
                showValidationError = true
                return false
            }
            if !fm.fileExists(atPath: dest) {
                // Try to create it
                do {
                    try fm.createDirectory(atPath: dest, withIntermediateDirectories: true)
                } catch {
                    validationMessage = LF("Cannot create destination folder: %@\n%@", String(describing: dest), String(describing: error.localizedDescription))
                    showValidationError = true
                    return false
                }
            }
            
            // Check if destination is writable
            if !fm.isWritableFile(atPath: dest) {
                validationMessage = LF("Permission denied: Cannot write to %@", String(describing: (dest as NSString).lastPathComponent))
                showValidationError = true
                return false
            }
        }
        
        showValidationError = false
        return true
    }
    
    // Persistence
    func save() {
        storage.update(config)
        if config.selectedOrganizationPresetId != nil && !isSyncingFromPreset {
            updateSelectedPresetFromCurrent()
        }
    }
}

/// Generic card alerts the user dismissed, per movie, until the app quits.
@MainActor
final class GenericCardDismissals {
    static let shared = GenericCardDismissals()
    private var byConfig: [UUID: Set<String>] = [:]

    func keys(for configId: UUID) -> Set<String> { byConfig[configId] ?? [] }
    func set(_ keys: Set<String>, for configId: UUID) { byConfig[configId] = keys }
}
