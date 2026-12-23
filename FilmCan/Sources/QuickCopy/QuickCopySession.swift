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
        didSet { refreshGenericRollNames() }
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

    let worker = TransferViewModel(isBackgroundWorker: true)
    weak var window: NSWindow?
    var windowClosed = false
    /// Called on the main actor when the run ends (success, failure or stop).
    var onFinished: (() -> Void)?

    private let storage: ConfigurationStorage
    private let defaults: UserDefaults
    private var workerObserver: AnyCancellable?
    private var dayObserver: AnyCancellable?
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
        form.destinations = (defaults.stringArray(forKey: Self.lastDestinationsKey) ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) }
        form.savedFilms = storage.configurations
        if let raw = defaults.string(forKey: Self.lastFilmKey),
           let filmId = UUID(uuidString: raw),
           let film = form.savedFilms.first(where: { $0.id == filmId }) {
            form.selectFilm(filmId, drives: Self.drives(for: film))
        }
        self.form = form
        self.form.existingRollNames = { [weak self] path in self?.existingRollNames(for: path) ?? [] }
        refreshGenericRollNames()

        workerObserver = worker.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        // A window left open past midnight must preview the date the run will use.
        dayObserver = TodayClock.shared.$today.dropFirst().sink { [weak self] day in
            self?.form.today = day
        }
        loadSizes()
        refreshCapacities()
    }

    /// Picks a movie and adds its mounted cards and destinations to the form.
    func selectFilm(_ id: UUID?) {
        guard phase == .setup else { return }
        let before = Set(form.items.map(\.path))
        form.selectFilm(id, drives: Self.drives(for: form.savedFilms.first { $0.id == id }))
        loadSizes(for: form.items.filter { !before.contains($0.path) })
        refreshCapacities()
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
        form = updated
        loadSizes(for: form.items.filter { !before.contains($0.path) })
        if form.destinations != destinationsBefore { refreshCapacities() }
    }

    private func existingRollNames(for path: String) -> [String] {
        GenericRollNameScanner.existingNames(
            source: path, destinations: form.destinations, preset: form.runPreset(),
            date: form.today, metadata: form.shootMetadata,
            mediaKind: form.items.first { $0.path == path }?.kind ?? .camera)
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
        panel.prompt = "Add"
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
        panel.prompt = "Add"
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
        alert.messageText = "Couldn't eject drive"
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
        refreshCapacities()
    }

    /// Total bytes of the selection, once every item's size is known (0 until then).
    var totalBytes: Int64 {
        form.items.compactMap { sizes[$0.path] }.reduce(0, +)
    }

    /// Why Run is disabled: the form's own blockers, then a connected destination too small.
    var runBlocker: QuickCopyFormModel.Blocker? {
        if let blocker = form.blocker { return blocker }
        let short = QuickCopyFormModel.destinationsShortOfSpace(
            form.connectedDestinations, totalBytes: totalBytes, capacities: capacities,
            holdsBackup: holdsBackup(at:))
        return short.isEmpty ? nil : .notEnoughSpace(short)
    }

    /// The last run in this window put exactly this selection, at these paths, on the
    /// drive, and the folders are still there: the bar says "already there", not "to copy".
    func holdsBackup(at destination: String) -> Bool {
        guard let held = heldBackups[destination], held.bytes > 0, held.bytes == totalBytes,
              held.paths == form.relativePaths(for: destination) else { return false }
        return MainScreenChrome.treeStartsCollapsed(form.treePreview(for: destination))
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
        guard phase == .setup, runBlocker == nil else { return }
        form.editedRollNames.formUnion(form.rollNameOverrides.keys)
        TodayClock.shared.refresh()
        form.today = TodayClock.shared.today

        defaults.set(form.destinations, forKey: Self.lastDestinationsKey)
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
        for item in items ?? form.items {
            let path = item.path
            Task { @MainActor [weak self] in
                let bytes = await Task.detached(priority: .utility) {
                    PreviewCalculator.calculateTotalsAndSizes(for: [path]).0
                }.value
                self?.sizes[path] = bytes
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
