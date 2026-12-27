import AppKit
import Combine
import Foundation

/// State of ONE Quick Copy window: the form, the background worker and the
/// setup → running → finished lifecycle.
@MainActor
final class QuickCopySession: ObservableObject, Identifiable {

    enum Phase { case setup, running, finished }

    static let lastDestinationsKey = "quickCopy.lastDestinations"
    static let lastFilmKey = "quickCopy.lastFilmId"

    let id = UUID()
    @Published var form: QuickCopyFormModel {
        didSet {
            refreshGenericRollNames()
            formChanged()
        }
    }
    @Published private(set) var phase: Phase = .setup
    /// Set when the user asked to stop; drives the "Stopping…" button state.
    @Published private(set) var stopRequested = false
    /// Set by Stop Now: verification of the files already copied is dropped.
    @Published private(set) var stopNowRequested = false
    /// Total bytes per selected item, filled in off the main thread.
    @Published private(set) var sizes: [String: Int64] = [:]
    /// Read on a timer, not on every redraw: free space includes purgeable space
    /// that macOS reclaims at any moment, so per-redraw reads made the bars jump
    /// whenever an unrelated control changed.
    @Published private(set) var capacities: [String: (total: Int64?, available: Int64?)] = [:]
    /// Mounted volume of each destination: folders on one drive share its free space.
    private var volumes: [String: String] = [:]
    /// Bytes of the selection each destination already holds, from the checksum lists on
    /// the drives. Nil while they are being read: Run is not refused for space meanwhile.
    @Published private(set) var heldOnDrive: [String: Int64]?
    private var heldKey: HeldKey?
    private var heldTask: Task<Void, Never>?
    private var sizeFilters: [[String]] = []
    /// `roll.json` of the folders already looked at, so typing does not read them again.
    private var rollIdentities: [String: RollIdentity?] = [:]
    /// What numbering needs to know of each card, read once until the drives change.
    private var cardFacts: [String: (key: String, signature: CardSignature?)] = [:]

    /// The card last seen at each path, to notice another one mounted at the same place.
    private struct CardIdentity {
        let volumeUUID: String?
        let clips: [String]

        func isAnother(than old: CardIdentity) -> Bool {
            if let a = volumeUUID, let b = old.volumeUUID, a != b { return true }
            return !clips.isEmpty && !old.clips.isEmpty && CardFingerprint.matchingClipCount(old.clips, clips) == 0
        }
    }
    private var cards: [String: CardIdentity] = [:]
    private var isCheckingCards = false
    private var needsCardRecheck = false

    let worker = TransferViewModel(isBackgroundWorker: true)
    weak var window: NSWindow?
    var windowClosed = false
    /// Called on the main actor when the run ends (success, failure or stop).
    var onFinished: (() -> Void)?

    private let storage: ConfigurationStorage
    private let defaults: UserDefaults
    private var workerObserver: AnyCancellable?
    private var dayObserver: AnyCancellable?
    private var storageObserver: AnyCancellable?
    private var stopTask: Task<Void, Never>?
    /// Destinations the current run writes to: those connected when Run was clicked.
    private(set) var runDestinations: [String] = []
    /// What the run wrote: each destination's item paths, and the selection's size.
    private var runPlan: (paths: [String: [String]], bytes: Int64)?
    /// Destinations the last finished run left complete, with what it put there.
    private var heldBackups: [String: (paths: [String], bytes: Int64)] = [:]
    /// Republished so the window redraws when a destination is unplugged or comes back.
    @Published private var knownMissing: [String] = []
    private var driveObserver: AnyCancellable?
    private var isCheckingDrives = false
    private var needsDriveRecheck = false

    init(paths: [String],
         storage: ConfigurationStorage? = nil,
         defaults: UserDefaults = .standard) {
        let storage = storage ?? ConfigurationStorage.shared
        self.storage = storage
        self.defaults = defaults

        var form = QuickCopyFormModel(items: QuickCopyFormModel.items(for: paths))
        form.savedPresets = storage.organizationPresets
        // Quick Copy keeps its own "last used" keys — never the main app's lastUsedConfigId.
        let remembered = (defaults.stringArray(forKey: Self.lastDestinationsKey) ?? [])
            .filter(Self.isWorthKeeping)
        form.destinations = remembered
        form.savedFilms = storage.configurations
        form.shootDay = { film in
            MainActor.assumeIsolated {
                ShootDayCounter.day(of: film, state: RollNumberingStore.shared.state(for: film.id))
            }
        }
        if let raw = defaults.string(forKey: Self.lastFilmKey),
           let filmId = UUID(uuidString: raw),
           let film = form.savedFilms.first(where: { $0.id == filmId }) {
            form.selectFilm(filmId, drives: Self.drives(for: film), missing: Self.missingDestinations(of: film))
            form.attachToFilm(remembered)
        }
        self.form = form
        self.form.existingRollNames = { [weak self] path in self?.existingRollNames(for: path) ?? [] }
        self.form.ownRollName = { [weak self] path in self?.ownRollName(for: path) }
        self.form.numberedRollNames = { [weak self] film, items in self?.numberedRollNames(film, items) ?? [:] }
        refreshGenericRollNames()

        workerObserver = worker.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        // A window left open past midnight must preview the date the run will use.
        // A copy under way keeps the date it started with: its folders carry it.
        dayObserver = TodayClock.shared.$today.dropFirst().sink { [weak self] day in
            guard let self, self.phase == .setup else { return }
            self.form.today = day
            self.reloadFilms()
        }
        // "Edit in FilmCan": the change must reach this window.
        storageObserver = storage.objectWillChange
            .debounce(for: .milliseconds(200), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.reloadFilms() }
        sizeFilters = PreviewCalculator.filters(of: form.runPreset())
        self.form.shootDay = { [weak self] film in
            MainActor.assumeIsolated {
                let state = RollNumberingStore.shared.state(for: film.id)
                return self?.knownDay(film, state) ?? ShootDayCounter.day(of: film, state: state)
            }
        }
        loadSizes()
        refreshCapacities()
        formChanged()
        Task { [weak self] in await self?.checkCards() }
    }

    /// Cards already copied for the movie keep their day, as in the run.
    private func knownDay(_ film: BackupConfiguration, _ state: RollNumberingStore.ConfigState) -> String? {
        guard film.dayAutoAdvance, state.dayTypedAt == nil else { return nil }
        return ShootDayCounter.dayAlreadyCopied(
            cards: form.items.map { cards[$0.path]?.clips ?? [] }, movie: film.id, named: film.name,
            rolls: MediaCatalogStore.shared.rolls)
    }

    /// Reads which card is at each path, off the main thread. Another card than the one seen
    /// there gets its own name, kind and size.
    func checkCards() async {
        guard !isCheckingCards else {
            needsCardRecheck = true
            return
        }
        isCheckingCards = true
        defer { isCheckingCards = false }
        repeat {
            needsCardRecheck = false
            let paths = form.items.filter(\.isDirectory).map(\.path)
            let read = await Task.detached(priority: .utility) {
                var read: [String: CardIdentity] = [:]
                // An empty slot says nothing yet: the card may come back.
                for path in paths where FileManager.default.fileExists(atPath: path) {
                    read[path] = CardIdentity(volumeUUID: FanOutCopier.sourceVolumeUUID(path),
                                              clips: CardFingerprint.keys(forSource: path))
                }
                return read
            }.value
            // The copy under way keeps its names; the check runs again when the window is free.
            guard phase == .setup else {
                cards.merge(read) { old, _ in old }
                return
            }
            let changed = paths.filter { path in
                guard let new = read[path], let old = cards[path] else { return false }
                return new.isAnother(than: old)
            }
            cards.merge(read) { _, new in new }
            cardFacts = [:]
            rollIdentities = [:]
            var updated = form
            for path in changed {
                updated.forgetCard(at: path)
                sizes[path] = nil
            }
            updated.reloadFilms(form.savedFilms, presets: form.savedPresets)
            form = updated
            if !changed.isEmpty {
                heldBackups = [:]
                heldKey = nil
                formChanged()
                loadSizes(for: form.items.filter { changed.contains($0.path) })
            }
        } while needsCardRecheck
    }

    /// Picks a movie and adds its mounted cards and destinations to the form.
    func selectFilm(_ id: UUID?) {
        guard phase == .setup else { return }
        let before = Set(form.items.map(\.path))
        let film = form.savedFilms.first { $0.id == id }
        form.selectFilm(id, drives: Self.drives(for: film), missing: Self.missingDestinations(of: film))
        loadSizes(for: form.items.filter { !before.contains($0.path) })
        refreshCapacities()
    }

    /// Takes the movies as they are now in the main window. Before a copy only.
    private func reloadFilms() {
        guard phase == .setup else { return }
        let before = form.selectedFilm
        var updated = form
        updated.reloadFilms(storage.configurations, presets: storage.organizationPresets)
        form = updated
        guard let film = form.selectedFilm, film != before else { return }
        Task { await refreshFilmDrives() }
    }

    // MARK: Following the movie's drives

    /// Called when the window opens. Balanced by `stopFollowingDrives()` when it closes.
    func startFollowingDrives() {
        guard driveObserver == nil else { return }
        driveObserver = NotificationCenter.default.publisher(for: .filmCanDriveListChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in await self?.refreshFilmDrives() }
            }
        DriveListTicker.shared.attach()
    }

    func stopFollowingDrives() {
        guard driveObserver != nil else { return }
        driveObserver = nil
        DriveListTicker.shared.detach()
    }

    /// Reads the drives off the main thread (it scans cards), then updates the form
    /// unless the movie changed or the copy started meanwhile.
    /// A drive plugged in or out during a check is not lost: the check runs once more.
    func refreshFilmDrives() async {
        guard !isCheckingDrives else {
            needsDriveRecheck = true
            return
        }
        isCheckingDrives = true
        defer { isCheckingDrives = false }
        repeat {
            needsDriveRecheck = false
            noteMissingDestinations()
            await checkFilmDrivesOnce()
            await checkCards()
        } while needsDriveRecheck
    }

    private func noteMissingDestinations() {
        guard phase == .setup else { return }
        let missing = form.missingDestinations
        guard missing != knownMissing else { return }
        knownMissing = missing
        refreshCapacities()
    }

    private func checkFilmDrivesOnce() async {
        guard phase == .setup, let film = form.selectedFilm else { return }
        let added = form.filmAddedSources
        let (drives, gone) = await Task.detached(priority: .utility) {
            (Self.drives(for: film), Set(added.filter { !FileManager.default.fileExists(atPath: $0) }))
        }.value
        guard phase == .setup, form.selectedFilmId == film.id else { return }
        let before = Set(form.items.map(\.path))
        let destinationsBefore = form.destinations
        var updated = form
        guard updated.updateFilmDrives(drives, gone: gone) else { return }
        cardFacts = [:]
        form = updated
        loadSizes(for: form.items.filter { !before.contains($0.path) })
        if form.destinations != destinationsBefore { refreshCapacities() }
    }

    /// A movie's destinations that are not connected right now.
    private nonisolated static func missingDestinations(of film: BackupConfiguration?) -> [String] {
        (film?.includedDestinationPaths ?? []).filter { !FileManager.default.fileExists(atPath: $0) }
    }

    /// The folder where an earlier copy put this same card, if a destination has one.
    private func ownRollName(for path: String) -> String? {
        GenericRollNameScanner.ownName(
            source: path, volumeUUID: FanOutCopier.sourceVolumeUUID(path),
            names: existingRollNames(for: path), destinations: form.destinations, preset: form.runPreset(),
            date: form.today, metadata: form.shootMetadata,
            mediaKind: form.items.first { $0.path == path }?.kind ?? .camera,
            identity: { [weak self] folder in
                if let known = self?.rollIdentities[folder] { return known }
                let read = RollIdentityStore.read(rollFolder: folder)
                self?.rollIdentities[folder] = .some(read)
                return read
            })
    }

    private func existingRollNames(for path: String) -> [String] {
        GenericRollNameScanner.existingNames(
            source: path, destinations: form.destinations, preset: form.runPreset(),
            date: form.today, metadata: form.shootMetadata,
            mediaKind: form.items.first { $0.path == path }?.kind ?? .camera)
    }

    /// Same rule as `TransferViewModel.applyRollNumberingAndDay`, without saving: the
    /// numbers are taken when the copy starts.
    private func numberedRollNames(_ film: BackupConfiguration, _ items: [QuickCopyFormModel.Item]) -> [String: String] {
        for item in items where item.isDirectory && cardFacts[item.path] == nil {
            cardFacts[item.path] = (RollNumberer.cardKey(forPath: item.path), CameraCardDetector.detect(rootPath: item.path))
        }
        var taken = RollNumberingStore.shared.state(for: film.id).assignments
        for path in form.editedRollNames {
            if let name = form.rollNameOverrides[path], let key = cardFacts[path]?.key { taken[key] = name }
        }
        return RollNumberer.assign(
            sources: items.map(\.path), isDirectory: { path in items.contains { $0.path == path && $0.isDirectory } },
            kinds: Dictionary(items.map { ($0.path, $0.kind) }, uniquingKeysWith: { first, _ in first }),
            settings: film.rollNumbering, existing: taken,
            keyFor: { self.cardFacts[$0]?.key ?? $0 },
            isAnotherCard: { path, name in
                !self.form.editedRollNames.contains(path) && RollNumberer.isAnotherCard(
                    clips: self.cards[path]?.clips ?? [], rollName: name, movie: film.id, named: film.name,
                    rolls: MediaCatalogStore.shared.rolls)
            },
            signatureFor: { self.cardFacts[$0]?.signature }).names
    }

    private func refreshGenericRollNames() {
        guard phase == .setup else { return }
        var updated = form
        updated.refreshGenericRollNames()
        if updated.rollNameOverrides != form.rollNameOverrides {
            form.rollNameOverrides = updated.rollNameOverrides
        }
    }

    /// The movie's mounted sources (kind from the movie, else guessed) and destinations.
    private nonisolated static func drives(for film: BackupConfiguration?) -> (sources: [QuickCopyFormModel.Item], destinations: [String]) {
        guard let film else { return ([], []) }
        let detected = FilmDriveDetector.detect(film: film)
        let kinds = Dictionary(detected.sources.map { ($0.path, $0.kind) }, uniquingKeysWith: { first, _ in first })
        let items = QuickCopyFormModel.items(for: detected.sources.map(\.path)).map { item -> QuickCopyFormModel.Item in
            var item = item
            if let kind = kinds[item.path] ?? nil { item.kind = kind }
            return item
        }
        return (items, detected.destinations.filter(isDirectory))
    }

    func refreshCapacities() {
        volumes = Dictionary(form.destinations.map { path in
            (path, FilmDriveDetector.volumeRoot(path)?.path ?? path)
        }, uniquingKeysWith: { first, _ in first })
        capacities = Dictionary(form.destinations.map { ($0, DriveUtilities.capacity(for: $0)) },
                                uniquingKeysWith: { first, _ in first })
    }

    /// True as soon as every destination has its result (or the run was already
    /// backed up) — before `startTransfer` has finished history/notifications.
    var resultsComplete: Bool {
        phase == .finished
            || worker.alreadyBackedUp != nil
            || (!runDestinations.isEmpty
                && runDestinations.allSatisfy { d in worker.results.contains { $0.destination == d } })
    }

    var isRunning: Bool { phase == .running && !resultsComplete }

    // MARK: Setup actions

    func addDestinationViaPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L("Add")
        guard panel.runModal() == .OK else { return }
        addDestinations(panel.urls.map(\.path))
    }

    /// Folders only; dropped files are ignored. Duplicates are skipped.
    func addDestinations(_ paths: [String]) {
        guard phase == .setup else { return }
        for path in paths where !form.destinations.contains(path) && Self.isDirectory(path) {
            form.destinations.append(path)
        }
        refreshCapacities()
    }

    func addSourceViaPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L("Add")
        guard panel.runModal() == .OK else { return }
        addSources(panel.urls.map(\.path))
    }

    func addSources(_ paths: [String]) {
        guard phase == .setup else { return }
        let known = Set(form.items.map(\.path))
        var seen = Set<String>()
        let fresh = paths.filter { !known.contains($0) && FileManager.default.fileExists(atPath: $0) && seen.insert($0).inserted }
        guard !fresh.isEmpty else { return }
        let added = QuickCopyFormModel.items(for: fresh)
        form.items.append(contentsOf: added)
        loadSizes(for: added)
        Task { [weak self] in await self?.checkCards() }
    }

    /// Not for a folder deleted from a drive that is there. An unplugged drive stays, "Not connected".
    nonisolated static func isWorthKeeping(_ path: String) -> Bool {
        let exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
        return exists(path) || DestinationSpaceCheck.existingFolder(for: path, fileExists: exists) == nil
    }

    private nonisolated static func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    func removeSource(_ path: String) {
        form.items.removeAll { $0.path == path }
    }

    func removeDestination(_ path: String) {
        form.destinations.removeAll { $0 == path }
    }

    /// After an eject the whole drive is gone: drop every source and destination on it.
    func removeEjectedVolume(containing path: String) {
        guard let root = VolumesInUse.volumeRoot(for: path) else { return }
        let onVolume = { (other: String) in VolumesInUse.volumeRoot(for: other) == root }
        form.items.removeAll { onVolume($0.path) }
        form.destinations.removeAll(where: onVolume)
    }

    func showEjectError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Couldn't eject drive")
        alert.informativeText = message
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    /// Same form, fresh results. A re-run resumes from the on-disk manifest.
    func backToSetup() {
        guard phase == .finished else { return }
        rememberHeldBackups()
        worker.results = []
        worker.alreadyBackedUp = nil
        worker.progress.resetProgress()
        stopRequested = false
        stopNowRequested = false
        phase = .setup
        rollIdentities = [:]
        heldKey = nil
        form.today = TodayClock.shared.today
        reloadFilms()
        refreshCapacities()
        Task { [weak self] in await self?.checkCards() }
    }

    // MARK: What the drives already hold

    private struct HeldKey: Equatable {
        let sources: [String]
        let destinations: [String]
        let preset: OrganizationPreset?
        let contents: Bool
        let date: Date
        let metadata: ShootMetadata
        let kinds: [String: SourceMediaKind]
        let rollNames: [String: String]
    }

    /// Reads again what depends on the form: the sizes when the filters changed, and what
    /// each connected destination already holds.
    private func formChanged() {
        guard phase == .setup else { return }
        let preset = form.runPreset()
        let filters = PreviewCalculator.filters(of: preset)
        if filters != sizeFilters {
            sizeFilters = filters
            loadSizes()
        }
        let key = HeldKey(sources: form.items.map(\.path), destinations: form.connectedDestinations, preset: preset,
                          contents: form.effectiveCopyFolderContents, date: form.today, metadata: form.shootMetadata,
                          kinds: Dictionary(form.items.map { ($0.path, $0.kind) }, uniquingKeysWith: { a, _ in a }),
                          rollNames: form.rollNameOverrides)
        guard key != heldKey else { return }
        heldKey = key
        heldOnDrive = nil
        heldTask?.cancel()
        heldTask = Task { [weak self] in
            // Typing changes the folders at every key.
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            let rolls = MediaCatalogStore.shared.rolls
            let (held, continued) = await Task.detached(priority: .utility) { () -> ([String: Int64], Date?) in
                var continued: Date?
                var placement = DestinationSpaceCheck.RunPlacement(
                    preset: key.preset, copyFolderContents: key.contents, date: key.date,
                    metadata: key.metadata, mediaKinds: key.kinds, rollNames: key.rollNames)
                // A copy continued after midnight finds its files in the folder it started in.
                if case .continueAt(let date, _) = EarlierFolderContinuation.decide(
                    sources: key.sources, destinations: key.destinations, rolls: rolls,
                    placement: placement, now: Date()) {
                    placement.date = date
                    continued = date
                }
                return (DestinationSpaceCheck.manifestHeld(
                    sources: key.sources, destinations: key.destinations, placement: placement), continued)
            }.value
            guard let self, self.heldKey == key else { return }
            self.heldOnDrive = held
            if self.phase == .setup, self.form.continuedDate != continued { self.form.continuedDate = continued }
        }
    }

    /// Total bytes of the selection, once every item's size is known (0 until then).
    var totalBytes: Int64 {
        form.items.compactMap { sizes[$0.path] }.reduce(0, +)
    }

    /// Why Run is disabled: the form's own blockers, then a connected destination too small.
    var runBlocker: QuickCopyFormModel.Blocker? {
        if let blocker = form.blocker { return blocker }
        let heldOnDrive = form.copiesEverythingAgain ? [:] : self.heldOnDrive
        guard let heldOnDrive else { return nil }
        let short = QuickCopyFormModel.destinationsShortOfSpace(
            form.connectedDestinations, totalBytes: totalBytes, capacities: capacities,
            held: heldOnDrive, volumeKey: { volumes[$0] ?? $0 },
            promised: { key in SpacePromises.shared.bytes(onVolume: key) { DestinationSpaceCheck.liveProbe($0)?.volumeKey } },
            holdsBackup: holdsBackup(at:))
        return short.isEmpty ? nil : .notEnoughSpace(short)
    }

    /// The checksum list on the drive covers the whole selection, or the last run in this
    /// window put exactly this selection there and the folders are still there: the bar
    /// says "already there", not "to copy".
    func holdsBackup(at destination: String) -> Bool {
        if form.copiesEverythingAgain { return false }
        if totalBytes > 0, (heldOnDrive?[destination] ?? 0) >= totalBytes { return true }
        guard let held = heldBackups[destination], held.bytes > 0, held.bytes == totalBytes,
              held.paths == form.relativePaths(for: destination) else { return false }
        // The "contents of" line stands for files, not for a folder that can exist.
        return !form.treePreview(for: destination).contains { $0.isNew && $0.role != .contents }
    }

    private func rememberHeldBackups() {
        guard let plan = runPlan else { return }
        runPlan = nil
        let skippedAll = Set(worker.alreadyBackedUp?.destinations ?? [])
        for destination in runDestinations {
            let ok = skippedAll.contains(destination)
                || worker.results.contains { $0.destination == destination && $0.success }
            heldBackups[destination] = ok ? (plan.paths[destination] ?? [], plan.bytes) : nil
        }
    }

    // MARK: Run / stop

    /// The copy to start, limited to the destinations connected right now. Read once, so
    /// a drive plugged in during the copy cannot join it halfway.
    func prepareRunConfiguration() -> BackupConfiguration? {
        let connected = form.connectedDestinations
        guard !connected.isEmpty else { return nil }
        runDestinations = connected
        var config = form.makeConfiguration()
        config.destinationPaths = connected
        return config
    }

    func run() {
        guard phase == .setup else { return }
        RollNameDrafts.flush()
        cardFacts = [:]   // another card may be mounted at the same place since
        reloadFilms()
        guard runBlocker == nil else { return }
        form.editedRollNames.formUnion(form.rollNameOverrides.keys)
        TodayClock.shared.refresh()
        form.today = TodayClock.shared.today

        defaults.set(form.destinationsToRemember, forKey: Self.lastDestinationsKey)
        defaults.set(form.selectedFilmId?.uuidString, forKey: Self.lastFilmKey)

        guard let config = prepareRunConfiguration() else { return }
        runPlan = (Dictionary(runDestinations.map { ($0, form.relativePaths(for: $0)) },
                              uniquingKeysWith: { first, _ in first }), totalBytes)
        let preset = form.runPreset()
        let recordAs = form.selectedFilm.map { (id: $0.id, name: $0.name) }
        phase = .running

        Task { [weak self, worker] in
            await worker.startTransfer(config: config, organizationPresetOverride: preset,
                                       recordAs: recordAs)
            self?.finish()
        }
    }

    /// Stops the copy. Deletes nothing; re-running the Quick Copy resumes from the
    /// on-disk manifest and copies only what is missing.
    func stop() {
        guard isRunning else { return }
        stopRequested = true
        worker.cancelAll()
        unblockPendingPrompts()
        guard stopTask == nil else { return }
        // `startTransfer` resets the cancel flag and the engine service may not exist
        // yet, so a single cancel can be lost: re-assert until the run ends.
        stopTask = Task { [weak self] in
            while self?.reassertStop() == true {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    /// Stop Now, after Stop: drops the checks of files already copied. They stay
    /// on the drive, out of the checksum list; the next run checks them.
    func stopNow() {
        guard stopRequested, isRunning else { return }
        stopNowRequested = true
        worker.abandonPendingVerification()
    }

    private func reassertStop() -> Bool {
        guard phase == .running, !Task.isCancelled else { return false }
        if isRunning {
            worker.cancelAll()
            if stopNowRequested { worker.abandonPendingVerification() }
            unblockPendingPrompts()
        }
        return true
    }

    /// A pending prompt holds a continuation inside the engine: answer it so the
    /// cancel cannot hang.
    private func unblockPendingPrompts() {
        if worker.activeRollIdentityPrompt != nil {
            worker.submitRollIdentity(isResume: true)
        }
        if !worker.pendingUnreadableFiles.isEmpty {
            worker.resolveUnreadable(proceed: false)
        }
        if worker.activeDuplicatePrompt != nil {
            worker.submitDuplicateResolution(action: .skip, applyToAll: true)
        }
    }

    private func finish() {
        stopTask?.cancel()
        stopTask = nil
        phase = .finished
        onFinished?()
    }

    // MARK: Sizes

    private func loadSizes(for items: [QuickCopyFormModel.Item]? = nil) {
        let preset = form.runPreset()
        let filters = PreviewCalculator.filters(of: preset)
        for item in items ?? form.items {
            let path = item.path
            Task { @MainActor [weak self] in
                let bytes = await Task.detached(priority: .utility) {
                    PreviewCalculator.calculateTotalsAndSizes(for: [path], preset: preset).0
                }.value
                guard let self, self.sizeFilters == filters else { return }
                self.sizes[path] = bytes
            }
        }
    }
}

#if DEBUG
extension QuickCopySession {
    func applyDemo(_ settings: DemoSettings) {
        form.destinations = settings.quickCopyDestinations.filter { FileManager.default.fileExists(atPath: $0) }
        refreshCapacities()
        runDestinations = form.destinations
        guard settings.state != .setup else { return }
        worker.applyDemoRun(configId: nil,
                            sources: form.items.map(\.path),
                            destinations: form.destinations,
                            verifyMode: form.effectiveVerification,
                            settings: settings)
        phase = settings.state == .done ? .finished : .running
    }
}
#endif
