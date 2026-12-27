import Foundation
import Combine
import SwiftUI

@MainActor
class TransferViewModel: ObservableObject {
    static let shared = TransferViewModel()

    @AppStorage("notifyOnComplete") private var notifyOnComplete: Bool = true
    @AppStorage("notifyOnError") private var notifyOnError: Bool = true
    @AppStorage("ntfyEnabled") private var ntfyEnabled: Bool = false
    @AppStorage("ntfyURL") private var ntfyURL: String = ""
    @AppStorage("ntfyTitleTemplate") private var ntfyTitleTemplate: String = NotificationSettings.defaultTitleTemplate
    @AppStorage("ntfyMessageTemplate") private var ntfyMessageTemplate: String = NotificationSettings.defaultMessageTemplate
    @AppStorage("webhookEnabled") private var webhookEnabled: Bool = false
    @AppStorage("webhookURL") private var webhookURL: String = ""
    @AppStorage("webhookIncludeFullPaths") private var webhookIncludeFullPaths: Bool = false
    @AppStorage("historyRetentionLimit") private var historyRetentionLimit: Int = 200
    
    @Published var isTransferring: Bool = false
    @Published var activeConfigId: UUID? = nil
    /// The movie `results` belong to (kept after the run ends, unlike `activeConfigId`).
    @Published var lastRunConfigId: UUID? = nil
    @Published var progress = TransferProgress()
    @Published var results: [TransferResult] = []
    @Published var currentDestinationIndex: Int = 0
    @Published var shouldCancelCurrentOnly: Bool = false
    @Published var isCancellingAll: Bool = false
    @Published var currentSources: [String] = []
    @Published var currentDestination: String = ""
    @Published var allDestinations: [String] = []
    @Published var isParallelRun: Bool = false
    @Published var cancelledDestinations: Set<String> = []
    /// Set when a Run found everything already backed up (nothing to copy). The
    /// UI shows an "already backed up" popup instead of adding a history card.
    @Published var alreadyBackedUp: AlreadyBackedUpInfo? = nil {
        didSet {
            guard alreadyBackedUp == nil, !waitingBackedUp.isEmpty else { return }
            // The sheet on screen closes before the next one opens.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, self.alreadyBackedUp == nil, !self.waitingBackedUp.isEmpty else { return }
                self.alreadyBackedUp = self.waitingBackedUp.removeFirst()
            }
        }
    }
    /// Other movies that ended the same way while that sheet was open.
    private var waitingBackedUp: [AlreadyBackedUpInfo] = []
    /// Repairs (Retry) under way; Run waits for them.
    @Published private(set) var repairsRunning = 0
    /// The repair writing for this model's run.
    @Published private(set) var repair: (destination: String, progress: RepairControl.Progress, isStopping: Bool)?
    private var repairControl: RepairControl?
    /// Why the last repair did not finish; nil when the user stopped it.
    private(set) var repairProblem: String?
    @Published var verifiedDestinationsByConfig: [UUID: Set<String>] = [:]
    /// Planned size of the run that verified `verifiedDestinationsByConfig`.
    private var verifiedJobBytesByConfig: [UUID: Int64] = [:]
    /// Bytes of the job a destination holds verified after a run that did not finish
    /// there (Stop, lost drive). Credited by the space check and the capacity bar.
    @Published private(set) var partialHeldBytesByConfig: [UUID: [String: Int64]] = [:]
    /// The cards behind the credit above and behind the last run's results.
    private var verifiedWitnessByConfig: [UUID: CardWitness] = [:]
    /// Start of the run behind `verifiedWitnessByConfig`, as its history entry has it.
    private var verifiedRunStartByConfig: [UUID: Date] = [:]
    private var partialWitnessByConfig: [UUID: [String: CardWitness]] = [:]
    private var runWitnessByConfig: [UUID: CardWitness] = [:]
    private struct Holding {
        /// The witness's cards are selected and hold their files.
        let there: Bool
        /// `there`, and nothing else is selected.
        let exact: Bool
        /// Another card, or other files, are selected.
        let contradicted: Bool
    }
    /// What the last read of the cards found. No entry: not read yet, so no credit.
    @Published private var holdingByConfig: [UUID: [CardWitness: Holding]] = [:]
    private var witnessSelections: [UUID: [String]] = [:]
    private var witnessGenerations: [UUID: Int] = [:]
    /// Volume UUID of each drive the last run finished on, and those replaced since.
    private var runVolumeIds: [String: String] = [:]
    @Published private var destinationsOnOtherDrives: Set<String> = []
    private var witnessObservers = Set<AnyCancellable>()
    @Published var destinationProgress: [String: Double] = [:]
    @Published var pathProgress: [String: Double] = [:]
    @Published var destinationLiveProgress: [String: DestinationLiveProgress] = [:]
    @Published var activeSourceByDestination: [String: String] = [:]
    @Published var driveCapacitySnapshot: [String: DriveCapacitySnapshot] = [:]
    @Published private(set) var activeTransferConfigIds: Set<UUID> = []
    @Published private(set) var tabProgressByConfig: [UUID: Double] = [:]

    struct DriveCapacitySnapshot {
        let totalBytes: Int64?
        let availableBytes: Int64?
    }

    struct DestinationLiveProgress {
        let isRunning: Bool
        let isCancelled: Bool
        let isPaused: Bool
        let phase: TransferPhase
        let copyingDone: Bool
        let filesCompleted: Int
        let filesTotal: Int
        let bytesCompleted: Int64
        let cumulativeBytes: Int64
        let totalBytes: Int64
        let speedBytesPerSecond: Double
        let estimatedTimeRemaining: TimeInterval?
        let verificationHasStarted: Bool
        let verificationIsActive: Bool
        let verificationPhase: VerificationPhase
        let verificationFilesCompleted: Int
        let verificationFilesTotal: Int
        let verificationBytesCompleted: Int64
        let verificationBytesTotal: Int64
        let verificationWeightedProgress: Double
    }
    
    // Not @Published: never reassigned, and view refresh is driven by the
    // objectWillChange bridge in init. Accessed only via the forwarders below.
    private let duplicates = DuplicatePromptCoordinator()
    private var duplicatesObserver: AnyCancellable?

    private let historyRecorder = HistoryRecorder()
    private var config: BackupConfiguration?
    private var transferStartTime: Date?
    /// The clock a run is stamped with; a test passes its own.
    var now: () -> Date = { Date() }
    private var lastRunContext: RunContext?
    /// What the last run set out to do, so a repair can complete its records.
    private struct LastRun {
        let config: BackupConfiguration
        let withoutMovie: Bool
        let sources: [String]
        let destinations: [String]
        /// What the cards held, for the records: `cardPlan` when a pass failed early.
        let plan: RunPlan?
        /// Nil as soon as one pass never produced a plan: nothing is then sealed.
        let sealPlan: RunPlan?
        /// The files of every pass that enumerated: what a repair recognises the card by.
        let cardPlan: RunPlan?
        /// Volume UUID per source path, read while the card was still the run's.
        let volumeUUIDs: [String: String]
        let preset: OrganizationPreset?
        let mediaKinds: [String: SourceMediaKind]
        let startedAt: Date
        /// The date the run's folders were named with.
        let folderDate: Date
        /// Destination → the log of the run.
        let logFiles: [String: String]
    }
    private var lastRun: LastRun?
    /// Items of the cards this run left out because they could not be read (the user agreed).
    @Published private(set) var ignoredUnreadable: Set<String> = []
    /// Per-destination results of the last fan-out pass that threw before copying.
    private var lastFailedRunResults: [TransferResult] = []
    #if DEBUG
    /// Test seam: adjusts the engine configuration of every pass.
    var _testAdjustConfig: ((inout FanOutCopier.Configuration) -> Void)?
    #endif
    private var isPausingAll: Bool = false
    /// The device behind a path (a test gives its own).
    var physicalDrive: PhysicalDrive.Lookup = PhysicalDrive.lookup
    private var activeServices: [TransferService] = []
    private var duplicatePromptCancelled: Bool = false
    private var destinationProgressCancellables: [String: AnyCancellable] = [:]
    private var progressBinding: AnyCancellable? = nil
    private var currentService: TransferService? = nil
    private let isBackgroundWorker: Bool
    private var concurrentWorkers: [UUID: TransferViewModel] = [:]
    /// The last run of a movie that copied alongside another one: its tab keeps showing it.
    private var finishedRuns: [UUID: TransferViewModel] = [:]
    /// What the tab of a movie that has not run shows.
    private lazy var blankRun = TransferViewModel(isBackgroundWorker: true)
    /// A movie tab shows "Preparing" at once; Quick Copy has its own rows.
    private var seedsPreparingRows: Bool
    private var concurrentWorkerCancellables: [UUID: Set<AnyCancellable>] = [:]

    private let partialHeldStore: PartialHeldStore

    init(isBackgroundWorker: Bool = false, partialHeldStore: PartialHeldStore = .standard) {
        self.isBackgroundWorker = isBackgroundWorker
        self.seedsPreparingRows = !isBackgroundWorker
        self.partialHeldStore = partialHeldStore
        if !isBackgroundWorker { restorePartialHeld() }
        duplicatesObserver = duplicates.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        // A mount is the only event that can put another drive under a verified path.
        mountObserver = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didMountNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.pruneVerifiedDestinationsOnOtherDrives() }
        observeCards()
    }

    /// Reads the witnesses again when a movie's ticked sources change (also at launch)
    /// and when a volume comes or goes.
    private func observeCards() {
        AppState.shared.storage.$configurations
            .map { Dictionary($0.map { ($0.id, $0.includedSourcePaths) }, uniquingKeysWith: { a, _ in a }) }
            .removeDuplicates()
            .sink { [weak self] selections in self?.sourcesDidChange(selections) }
            .store(in: &witnessObservers)
        let workspace = NSWorkspace.shared.notificationCenter
        Publishers.Merge3(workspace.publisher(for: NSWorkspace.didMountNotification),
                          workspace.publisher(for: NSWorkspace.didUnmountNotification),
                          workspace.publisher(for: NSWorkspace.didRenameVolumeNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                for configId in self.witnessedConfigs { self.scheduleWitnessRefresh(configId) }
            }
            .store(in: &witnessObservers)
    }

    private var witnessedConfigs: Set<UUID> {
        Set(verifiedWitnessByConfig.keys).union(partialWitnessByConfig.keys).union(runWitnessByConfig.keys)
    }

    private func sourcesDidChange(_ selections: [UUID: [String]]) {
        for configId in witnessedConfigs {
            guard let selection = selections[configId], selection != witnessSelections[configId] else { continue }
            witnessSelections[configId] = selection
            // No credit until the cards are read again. A card taken out does not make the
            // finished rows blink.
            holdingByConfig[configId] = holdingByConfig[configId]?.reduce(into: [:]) { kept, item in
                guard item.key.knows(selection) else { return }
                kept[item.key] = Holding(there: false, exact: false, contradicted: item.value.contradicted)
            }
            scheduleWitnessRefresh(configId)
        }
    }

    private func scheduleWitnessRefresh(_ configId: UUID) {
        Task { [weak self] in
            guard let self, let selection = self.witnessSelections[configId] else { return }
            await self.refreshCardWitnesses(for: configId, selection: selection)
        }
    }
    
    /// `organizationPresetOverride`: a fully-built preset for this run (Quick Copy).
    /// When nil the preset is resolved from the config + stored presets as usual.
    /// `recordAs`: the saved film a Quick Copy run is filed under in history and the
    /// catalog. Only the records carry it — the run itself keeps the temporary config,
    /// because a stored id would make the lookup below swap in the film's own sources.
    /// `rollNameFallbacks`: roll names for sources that get none from numbering or a
    /// generic-card name (Netflix auto-fix). Applied at the destination only.
    func startTransfer(config: BackupConfiguration,
                       organizationPresetOverride: OrganizationPreset? = nil,
                       recordAs: (id: UUID, name: String)? = nil,
                       rollNameFallbacks: [String: String] = [:]) async {
        if !isBackgroundWorker, isTransferring, activeConfigId != config.id {
            startConcurrentTransfer(config: config, rollNameFallbacks: rollNameFallbacks)
            return
        }
        if !isBackgroundWorker, concurrentWorkers[config.id] != nil {
            return
        }
        // Another movie's failed drive and its Retry stay in this model until dealt with.
        if !isBackgroundWorker, !isTransferring, let shown = lastRunConfigId, shown != config.id,
           results.contains(where: { !$0.success }) {
            startConcurrentTransfer(config: config, rollNameFallbacks: rollNameFallbacks)
            return
        }
        // This movie is already starting or running here: a second Run does nothing.
        if !isBackgroundWorker, isTransferring, activeConfigId == config.id {
            return
        }
        let storedConfig = AppState.shared.storage.configurations
            .first(where: { $0.id == config.id }) ?? config
        let included = storedConfig.restrictedToIncluded()
        // Claim the run before the first suspension below, so a second Run (or another
        // movie's Run, which goes to a concurrent worker) sees this one as started.
        activeConfigId = included.id
        isTransferring = true
        // Reset here only: a Stop pressed while the drives are read below must stay.
        isCancellingAll = false
        shouldCancelCurrentOnly = false
        cancelledDestinations = []
        currentService = nil
        activeServices = []
        if !isBackgroundWorker {
            activeTransferConfigIds.insert(included.id)
            finishedRuns[included.id] = nil
        }
        // Drive facts (card keys, camera detection, capacities, IOKit) are read off the
        // main thread, then used at the same steps as before.
        let probe = await Self.probeRun(sources: included.sourcePaths,
                                        destinations: included.destinationPaths,
                                        detectCameras: included.rollNumbering.enabled,
                                        readsClips: included.rollNumbering.enabled || included.dayAutoAdvance)
        // Roll numbers and the shoot day are fixed before anything else reads the config,
        // and saved before the copy starts, so a cancelled run resumes into the same roll.
        // A card that is not there is left out and named in the result; the others are copied.
        var running = included
        let notConnected = included.sourcePaths.filter { probe.missing.contains($0) }
        if notConnected.count < included.sourcePaths.count {
            running.sourcePaths.removeAll { notConnected.contains($0) }
        }
        let numbersOf = recordAs ?? (id: included.id, name: included.name)
        let (numbered, countedDay) = applyRollNumberingAndDay(to: running, movie: numbersOf, probe: probe)
        let activeConfig = numbered
            .withGenericRollNames(keyFor: { probe.cardKey(for: $0) })
            .withRollNameFallbacks(rollNameFallbacks)
        self.config = activeConfig
        activeConfigId = activeConfig.id
        // Every run (main, concurrent worker, Quick Copy) passes here: hold its drives
        // so neither the app nor Finder can eject them until the run has fully ended.
        let volumeLease = VolumesInUse.shared.acquire(
            paths: activeConfig.sourcePaths + activeConfig.destinationPaths)
        defer { VolumesInUse.shared.release(volumeLease) }
        // Left behind only if the process dies mid-run; read back at the next launch.
        let recordedAs = Self.recordConfig(activeConfig, recordAs: recordAs)
        let runMarker = InterruptedRunJournal.shared.begin(.init(
            configId: recordedAs.id, configName: recordedAs.name, startedAt: Date(),
            sources: activeConfig.sourcePaths, destinations: activeConfig.destinationPaths,
            options: TransferOptionsSnapshot(config: activeConfig, presetName: nil)))
        defer { InterruptedRunJournal.shared.end(runMarker) }
        if !isBackgroundWorker {
            activeTransferConfigIds.insert(activeConfig.id)
            tabProgressByConfig[activeConfig.id] = 0
            progressBinding?.cancel()
            progressBinding = trackTabProgress(of: progress, configId: activeConfig.id)
        }
        driveCapacitySnapshot = probe.capacity
        for path in activeConfig.destinationPaths { noteDrive(probe.volumeIds[path], at: path) }
        verifiedDestinationsByConfig.removeValue(forKey: activeConfig.id)
        verifiedWitnessByConfig[activeConfig.id] = nil
        runWitnessByConfig[activeConfig.id] = nil
        runVolumeIds = [:]
        destinationsOnOtherDrives = []
        transferStartTime = now()
        ignoredUnreadable = []
        NotificationSecrets.shared.prepare(for: makeNotificationSettings(for: activeConfig.id))
        // Reset progress before starting new transfer
        progress.resetProgress()
        isTransferring = true
        results = []
        lastRunConfigId = activeConfig.id
        destinationProgress.removeAll()
        pathProgress.removeAll()
        destinationLiveProgress.removeAll()
        activeSourceByDestination.removeAll()
        clearProgressObservers()
        currentDestinationIndex = 0
        isPausingAll = false
        currentSources = activeConfig.sourcePaths
        currentDestination = ""
        allDestinations = activeConfig.destinationPaths
        isParallelRun = activeConfig.runInParallel
        duplicates.reset()
        duplicatePromptCancelled = false

        // Seed a Preparing row per destination so each card shows immediate
        // feedback during the engine pre-flight (orphan clean, source enumeration,
        // resume-MHL scan, writability probe) — which can run >10s on slow disks
        // before the first byte moves. The engine's first real progress emit
        // overwrites these by id.
        if seedsPreparingRows {
            let prepVerifyMode = activeConfig.engineOptions.verificationMode
            progress.perDestProgress = activeConfig.destinationPaths.map { destPath in
                DestProgress(
                    id: destPath,
                    displayName: (destPath as NSString).lastPathComponent,
                    status: .preparing,
                    verifyMode: prepVerifyMode
                )
            }
        }

        // Mark as used — only configs that live in storage. A temporary config
        // (Quick Copy) would point the main app's last-used tab at an id that
        // does not exist.
        if AppState.shared.storage.configurations.contains(where: { $0.id == activeConfig.id }) {
            AppState.shared.storage.markAsUsed(activeConfig)
        }
        
        let destinations = activeConfig.destinationPaths
        let organizationPreset = organizationPresetOverride ?? resolveOrganizationPreset(for: activeConfig)
        let sources = activeConfig.sourcePaths

        // Stop Spotlight from thrashing the card and backup drives during the
        // run. Opt-out via Settings › General. Best-effort; never blocks a backup.
        if SpotlightIndexing.shouldDisable() {
            for path in sources + destinations {
                SpotlightIndexing.disableIndexing(forVolumeContaining: path)
            }
        }

        // A copy started before midnight goes on in its folder: only the folder date moves.
        let continuation = await Self.earlierFolder(
            sources: sources, destinations: destinations, rolls: MediaCatalogStore.shared.rolls,
            placement: .init(preset: organizationPreset, copyFolderContents: activeConfig.copyFolderContents,
                             metadata: ShootMetadata(config: activeConfig),
                             mediaKinds: effectiveSourceMediaKinds(for: activeConfig, sources: sources),
                             rollNames: activeConfig.runRollNames),
            now: transferStartTime ?? now())
        var folderDate = transferStartTime ?? now()
        if case .continueAt(let date, _) = continuation { folderDate = date }

        do {
            currentSources = sources

            // Decide whether to fan out to all destinations at once or copy them
            // one at a time, per the configured destination copy mode.
            let copySequentially = shouldCopyDestinationsSequentially(
                mode: activeConfig.destinationCopyMode,
                destinations: destinations,
                probe: probe
            )

            // Run the fan-out engine either once (all dests) or once per dest.
            let destinationGroups: [[String]] = copySequentially
                ? destinations.map { [$0] }
                : [destinations]

            // Speed note after the copy: only for a movie's own run (not Quick Copy).
            let measuresSpeed = recordAs == nil
                && AppState.shared.storage.configurations.contains(where: { $0.id == activeConfig.id })
            if measuresSpeed { SpeedNoteStore.shared.set(nil, for: activeConfig.id) }
            let runStart = Date()
            let promptsBefore = promptsAsked
            var passSeconds: [String: TimeInterval] = [:]

            progress.copiesInTurn = copySequentially
            if copySequentially, let first = destinations.first {
                progress.perDestProgress = Self.rowsInTurn(progress.perDestProgress, starting: first)
            }

            var perDestResults: [TransferResult] = []
            var groupPlans: [RunPlan?] = []
            var stoppedPlans: [RunPlan] = []
            var unplannedDestinations = Set<String>()
            var sharedCards = SequentialCardHealth()
            for group in destinationGroups {
                // Sequential: a destination stopped while it was still waiting (its own
                // Stop, or Stop Backups) is not copied but still ends cancelled, on its
                // card and in history. The running one is the current destination (Stop
                // on it cancels the current pass only).
                let notStarted = Self.destinationsStoppedBeforeStart(
                    group: group, cancellingAll: isCancellingAll,
                    cancelledDestinations: cancelledDestinations)
                if !notStarted.isEmpty {
                    for destination in notStarted {
                        let skipped = Self.cancelledBeforeStartResult(
                            destination: destination, configName: activeConfig.name,
                            startedAt: transferStartTime ?? Date())
                        markCancelledBeforeStart(destination)
                        results.append(skipped)
                        perDestResults.append(skipped)
                    }
                    continue
                }
                if group.count == 1 {
                    currentDestination = group[0]
                    if copySequentially {
                        progress.perDestProgress = Self.rowsInTurn(progress.perDestProgress, starting: group[0])
                    }
                }
                let passStart = Date()
                defer {
                    if group.count == 1 { passSeconds[group[0]] = Date().timeIntervalSince(passStart) }
                }
                lastFailedRunResults = []
                let fanOutResult = await runFanOut(
                    destinations: group,
                    sources: sources,
                    config: activeConfig,
                    organizationPreset: organizationPreset,
                    folderDate: folderDate,
                    probe: probe
                )
                groupPlans.append(fanOutResult.runPlan)
                if fanOutResult.runPlan == nil {
                    unplannedDestinations.formUnion(group)
                    if let service = currentService as? CustomCopierService { stoppedPlans.append(service.lastRunPlan) }
                }
                if copySequentially, let service = currentService as? CustomCopierService {
                    let unproven = sharedCards.afterPass(
                        health: service.lastSourceHealth, accepted: service.lastAcceptedOnOneRead)
                    if !unproven.isEmpty {
                        await Task.detached { SequentialCardHealth.list(unproven) }.value
                    }
                }
                endRows(as: fanOutResult.destinationResults)
                let exploded = explodeFanOutResult(fanOutResult, configName: activeConfig.name)
                // If exploded is empty the fan-out threw before producing per-dest
                // results (e.g. insufficient disk space): one failed result per
                // destination, so the error surfaces in history for every drive.
                let thrown = lastFailedRunResults.isEmpty ? [fanOutResult] : lastFailedRunResults
                let groupResults: [TransferResult] = exploded.isEmpty ? thrown : exploded
                let replacedIds = Set(thrown.map(\.id)).union([fanOutResult.id])
                results.removeAll(where: { replacedIds.contains($0.id) })
                results.append(contentsOf: groupResults)
                perDestResults.append(contentsOf: groupResults)
            }

            currentDestination = ""
            // The break before a new shoot day is counted from the end of the copy.
            if let countedDay { Self.noteCopyEnded(day: countedDay, movie: numbersOf.id, at: now()) }

            // One plan for the run: nil as soon as one pass never produced one (the
            // engine failed before it enumerated), so nothing is sealed or called verified.
            let runPlan: RunPlan? = groupPlans.isEmpty || groupPlans.contains(where: { $0 == nil })
                ? nil : RunPlan.merged(groupPlans.compactMap { $0 })
            let passPlans = groupPlans.compactMap { $0 }
            let cardPlan: RunPlan? = passPlans.isEmpty ? nil : RunPlan.merged(passPlans)
            let effectiveKinds = effectiveSourceMediaKinds(for: activeConfig, sources: sources)

            // Before history, log, notifications and report read the results. `cardPlan`:
            // a pass that failed early must not hide it from the destinations that worked.
            if let warning = Self.leftOutWarning(cardPlan, sources: sources) {
                for i in perDestResults.indices where perDestResults[i].success {
                    perDestResults[i].warningMessage = BackupLogWriter.mergeWarning(
                        perDestResults[i].warningMessage, warning)
                    if let j = results.firstIndex(where: { $0.id == perDestResults[i].id }) {
                        results[j].warningMessage = perDestResults[i].warningMessage
                    }
                }
            }

            if running.sourcePaths.count < included.sourcePaths.count {
                let names = notConnected.map { ($0 as NSString).lastPathComponent }.joined(separator: listSeparator)
                let warning = LF("Not connected when the backup started, so not copied: %@", names)
                for i in perDestResults.indices where perDestResults[i].success {
                    perDestResults[i].warningMessage = BackupLogWriter.mergeWarning(
                        perDestResults[i].warningMessage, warning)
                    if let j = results.firstIndex(where: { $0.id == perDestResults[i].id }) {
                        results[j].warningMessage = perDestResults[i].warningMessage
                    }
                }
            }

            for i in perDestResults.indices {
                guard let note = Self.folderNote(continuation, destination: perDestResults[i].destination)
                else { continue }
                perDestResults[i].warningMessage = BackupLogWriter.mergeWarning(
                    perDestResults[i].warningMessage, note)
                if let j = results.firstIndex(where: { $0.id == perDestResults[i].id }) {
                    results[j].warningMessage = perDestResults[i].warningMessage
                }
            }

            if CardSealService.isSealable(configId: activeConfig.id) {
                let drive = physicalDrive
                let onOwnDrive = await Task.detached(priority: .utility) {
                    sources.filter {
                        PhysicalDrive.holdsOriginalAndCopies(original: $0, copies: destinations, lookup: drive)
                    }
                }.value
                if !onOwnDrive.isEmpty {
                    let names = onOwnDrive.map { ($0 as NSString).lastPathComponent }.joined(separator: listSeparator)
                    let warning = LF("The copy of %@ is on the same drive as the original: if that drive fails or is erased, both are lost. It is not marked as backed up. Copy it to another drive too.", names)
                    for i in perDestResults.indices where perDestResults[i].success {
                        perDestResults[i].warningMessage = BackupLogWriter.mergeWarning(
                            perDestResults[i].warningMessage, warning)
                        if let j = results.firstIndex(where: { $0.id == perDestResults[i].id }) {
                            results[j].warningMessage = perDestResults[i].warningMessage
                        }
                    }
                }
                await sealVerifiedSources(
                    sources: sources,
                    plannedDestinations: destinations,
                    results: perDestResults,
                    plan: runPlan,
                    seen: RunPlan.merged(passPlans + stoppedPlans),
                    preset: organizationPreset
                )
            }

            let wallSeconds = Date().timeIntervalSince(runStart)
            let cancelled = isCancellingAll || perDestResults.count < destinations.count
            if measuresSpeed, !cancelled, promptsAsked == promptsBefore,
               !perDestResults.isEmpty, perDestResults.allSatisfy({ $0.success }),
               (perDestResults.map(\.bytesTransferred).max() ?? 0) >= SpeedNote.minBytes {
                let results = perDestResults.map { (path: $0.destination, bytes: $0.bytesTransferred, success: $0.success) }
                let rereads = activeConfig.engineOptions.verificationMode != .off
                let sequential = copySequentially
                let seconds = passSeconds
                let configId = activeConfig.id
                let sourcePaths = sources
                // Drive facts read off the main thread: a slow volume must not stall the window.
                let note = await Task.detached(priority: .utility) { () -> String? in
                    let measure = SpeedRunMeasure(
                        sources: sourcePaths.map { SpeedAdviceProbe.drive(path: $0, role: .source) },
                        destinations: results.map { result in
                            SpeedRunMeasure.Dest(
                                drive: SpeedAdviceProbe.drive(path: result.path, role: .destination),
                                bytes: result.bytes,
                                seconds: sequential ? (seconds[result.path] ?? 0) : 0,
                                success: result.success)
                        },
                        sequential: sequential,
                        wallSeconds: wallSeconds,
                        rereads: rereads,
                        cancelled: false)
                    return SpeedNote.sentence(for: measure)
                }.value
                SpeedNoteStore.shared.set(note, for: configId)
            }

            // Destinations a run did not finish keep what it verified there; a finished
            // destination is credited in full just below.
            runWitnessByConfig[activeConfig.id] = cardPlan.map {
                CardWitness.from(plan: $0, sources: sources, filter: .init(organizationPreset))
            }
            if let runPlan {
                recordPartialHeld(perDestResults.flatMap(\.destinationResults),
                                  plan: runPlan, for: activeConfig.id)
            }

            // Destinations that now hold this backup: their capacity bar counts it as
            // stored, and the next Run does not warn "Insufficient Space" for them.
            let heldBackup = Set(perDestResults.filter(\.success).map(\.destination))
            if !heldBackup.isEmpty {
                setVerifiedDestinations(
                    heldBackup.union(verifiedDestinationsByConfig[activeConfig.id] ?? []),
                    for: activeConfig.id,
                    jobBytes: perDestResults.filter(\.success).map(\.totalBytes).max(),
                    witness: runWitnessByConfig[activeConfig.id])
                verifiedRunStartByConfig[activeConfig.id] = perDestResults.map(\.startTime).min()
            }

            // Re-run of an already-complete backup: every destination skipped
            // every file (nothing copied). Don't add a history card — show an
            // "already backed up" popup instead.
            let nothingCopied = !perDestResults.isEmpty
                && perDestResults.allSatisfy {
                    $0.success && $0.filesTransferred == 0 && $0.filesSkipped > 0
                        // Files compared for the first time are work done: history, log and report.
                        && $0.destinationResults.allSatisfy { $0.adoptedFileNames.isEmpty && $0.provedLaterFiles.isEmpty }
                        // An alert or a card that read badly is kept in the records.
                        && ($0.alertMessage ?? "").isEmpty
                        && SourceHealthNotice.notices(for: $0.sourceHealth).isEmpty
                }
            if nothingCopied {
                let ids = Set(perDestResults.map { $0.id })
                results.removeAll { ids.contains($0.id) }
                alreadyBackedUp = AlreadyBackedUpInfo(
                    sources: sources,
                    destinations: perDestResults.map { $0.destination },
                    fileCount: perDestResults.map { $0.filesSkipped }.max() ?? 0,
                    date: folderDate,
                    rollNames: activeConfig.runRollNames,
                    preset: organizationPreset,
                    metadata: ShootMetadata(config: activeConfig),
                    mediaKinds: effectiveKinds,
                    copyFolderContents: activeConfig.copyFolderContents,
                    rollFolders: Dictionary(perDestResults.compactMap { result in
                        result.destinationResults.first.map { (result.destination, $0.plannedRollFolders) }
                    }, uniquingKeysWith: { $1 }),
                    warnings: Self.warningsToShow(perDestResults),
                    leftOut: BackupReport.leftOutNames(runPlan, roots: sources),
                    configId: activeConfig.id,
                    movie: activeConfig.name
                )
                // Everything was there already: this run may be the first to prove it.
                await MediaCatalogStore.shared.record(
                    config: Self.recordConfig(activeConfig, recordAs: recordAs), sources: sources,
                    results: perDestResults, runDate: transferStartTime ?? Date(),
                    plan: runPlan, mediaKinds: effectiveKinds,
                    withoutMovie: Self.isWithoutMovie(activeConfig, recordAs: recordAs))
                // `cardPlan`: a pass that failed early must not hide what was left out.
                await announce(perDestResults, sources: sources, config: activeConfig, plan: runPlan)
            } else {
                // Log files are written off the main thread; the run waits for them
                // (history and notifications read the log path) as before.
                perDestResults = await BackupLogWriter.writeFanOutLogsOffMain(
                    config: activeConfig,
                    sources: sources,
                    results: perDestResults,
                    preset: organizationPreset,
                    notCopied: (runPlan ?? cardPlan)?.ignoredUnreadable ?? [],
                    startedAt: transferStartTime ?? Date(),
                    folderDate: folderDate
                )
                let recordConfig = Self.recordConfig(activeConfig, recordAs: recordAs)
                let volumeUUIDs = await Task.detached(priority: .utility) { () -> [String: String] in
                    var out: [String: String] = [:]
                    for source in sources { out[source] = MediaCatalogStore.volumeInfo(for: source).uuid }
                    return out
                }.value
                lastRun = LastRun(config: recordConfig, withoutMovie: Self.isWithoutMovie(activeConfig, recordAs: recordAs),
                                  sources: sources, destinations: destinations,
                                  plan: runPlan ?? cardPlan, sealPlan: runPlan, cardPlan: cardPlan,
                                  volumeUUIDs: volumeUUIDs,
                                  preset: organizationPreset, mediaKinds: effectiveKinds,
                                  startedAt: transferStartTime ?? Date(), folderDate: folderDate,
                                  logFiles: Dictionary(perDestResults.compactMap { r in r.logFilePath.map { (r.destination, $0) } },
                                                       uniquingKeysWith: { $1 }))
                await recordHistory(
                    config: recordConfig,
                    sources: sources,
                    results: perDestResults,
                    preset: organizationPreset,
                    mediaKinds: effectiveKinds,
                    // The run's own tokens: a Quick Copy filed under a film keeps its own.
                    shootMetadata: ShootMetadata(config: activeConfig),
                    plan: cardPlan
                )
                await MediaCatalogStore.shared.record(
                    config: recordConfig, sources: sources,
                    results: perDestResults, runDate: transferStartTime ?? Date(),
                    plan: cardPlan, mediaKinds: effectiveKinds, unplanned: unplannedDestinations,
                    withoutMovie: Self.isWithoutMovie(activeConfig, recordAs: recordAs))
                await announce(perDestResults, sources: sources, config: activeConfig, plan: cardPlan)
                if activeConfig.reportEnabled {
                    // One PDF per destination that holds a roll of this run, log on or off.
                    Self.writeReports(perDestResults, config: activeConfig, preset: organizationPreset, sources: sources,
                                      plan: cardPlan, mediaKinds: effectiveKinds,
                                      startedAt: transferStartTime ?? Date(), folderDate: folderDate)
                }
            }
        }

        // Read before the run reads as over, so its credit and "Complete" show at once.
        // A drive that went silent is never asked: the run would wait for it.
        let finished = results.filter(\.success).map(\.destination)
        runVolumeIds = await Task.detached(priority: .userInitiated) {
            var out: [String: String] = [:]
            for path in finished { out[path] = DriveUtilities.volumeUUID(for: path) }
            return out
        }.value
        await refreshCardWitnesses(
            for: activeConfig.id,
            selection: AppState.shared.storage.configurations
                .first(where: { $0.id == activeConfig.id })?.includedSourcePaths ?? activeConfig.sourcePaths)

        isTransferring = false
        driveCapacitySnapshot.removeAll()
        currentService = nil
        if !isBackgroundWorker {
            activeTransferConfigIds.remove(activeConfig.id)
        }
    }

    /// `keepingFailures`: a failed drive, its reason and its Retry stay until it is repaired
    /// or the movie is copied again. A repair under way always keeps its run.
    func clearLastRun(for configId: UUID?, keepingFailures: Bool = false) {
        let run = configId.map(runModel(for:)) ?? self
        if run.repairControl != nil { return }
        if keepingFailures, run.results.contains(where: { !$0.success }) { return }
        if let configId { finishedRuns[configId] = nil }
        guard !isTransferring else { return }
        if let configId, activeTransferConfigIds.contains(configId) {
            return
        }
        if let configId, activeConfigId != configId {
            return
        }
        let targetId = configId ?? activeConfigId
        results = []
        cancelledDestinations = []
        currentDestination = ""
        allDestinations = []
        progress.resetProgress()
        activeConfigId = nil
        destinationProgress.removeAll()
        pathProgress.removeAll()
        destinationLiveProgress.removeAll()
        activeSourceByDestination.removeAll()
        driveCapacitySnapshot.removeAll()
        clearProgressObservers()
        progressBinding?.cancel()
        currentService = nil
        // The drives that hold the backup stay known: Refresh Drives calls this, and
        // dropping them made the next Run warn "Insufficient Space" on full drives that
        // already hold everything (QA 2026-12-11 #17 after repair). A drive swapped
        // under the same path is dropped by `pruneVerifiedDestinationsOnOtherDrives`.
        if let targetId {
            tabProgressByConfig.removeValue(forKey: targetId)
        }
    }

    func isTransferActive(for configId: UUID) -> Bool {
        if activeConfigId == configId, isTransferring {
            return true
        }
        if activeTransferConfigIds.contains(configId) {
            return true
        }
        if let worker = concurrentWorkers[configId], worker.isTransferring {
            return true
        }
        return false
    }

    /// The run a movie's tab shows: its own, never the one of another movie saving to
    /// the same drive. Running or stopping alongside another copy, else the run of this
    /// model, else the last one it did alongside another copy.
    func runModel(for configId: UUID) -> TransferViewModel {
        if let worker = concurrentWorkers[configId] { return worker }
        if lastRunConfigId == configId { return self }
        return finishedRuns[configId] ?? blankRun
    }

    func tabProgress(for configId: UUID) -> Double {
        if activeConfigId == configId, isTransferring {
            return progress.jobFraction
        }
        if let worker = concurrentWorkers[configId], worker.isTransferring {
            return worker.progress.jobFraction
        }
        return tabProgressByConfig[configId] ?? 0
    }

    /// `progress` is a class mutated in place, so `@Published progress` never fires
    /// during a run and the movie tabs (which observe this view model, not the
    /// progress object) never redrew their bar. Mirror the job fraction into
    /// `tabProgressByConfig`, twice a second and only when it moved, so tabs follow.
    private func trackTabProgress(of progress: TransferProgress, configId: UUID) -> AnyCancellable {
        progress.objectWillChange
            .throttle(for: .milliseconds(500), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self, weak progress] _ in
                guard let self, let progress else { return }
                let value = progress.jobFraction
                let previous = self.tabProgressByConfig[configId] ?? -1
                if abs(value - previous) >= 0.005 || (value >= 1 && previous < 1) {
                    self.tabProgressByConfig[configId] = value
                }
            }
    }

    func hasActiveTransfers() -> Bool {
        if isTransferring { return true }
        if !activeTransferConfigIds.isEmpty { return true }
        return concurrentWorkers.values.contains(where: { $0.isTransferring })
    }

    private func startConcurrentTransfer(config: BackupConfiguration, rollNameFallbacks: [String: String]) {
        let activeConfig = AppState.shared.storage.configurations
            .first(where: { $0.id == config.id }) ?? config
        let configId = activeConfig.id
        guard concurrentWorkers[configId] == nil else { return }

        let worker = TransferViewModel(isBackgroundWorker: true, partialHeldStore: partialHeldStore)
        worker.seedsPreparingRows = true
        worker.lastRunConfigId = configId
        worker.partialHeldBytesByConfig[configId] = partialHeldBytesByConfig[configId]
        worker.verifiedVolumeIds = verifiedVolumeIds
        worker.partialWitnessByConfig[configId] = partialWitnessByConfig[configId]
        verifiedDestinationsByConfig.removeValue(forKey: configId)
        verifiedWitnessByConfig[configId] = nil
        runWitnessByConfig[configId] = nil
        registerConcurrentWorker(worker, configId: configId)

        Task { [weak self, worker] in
            await worker.startTransfer(config: activeConfig, rollNameFallbacks: rollNameFallbacks)
            self?.finishConcurrentTransfer(configId: configId, worker: worker)
        }
    }

    func registerConcurrentWorker(_ worker: TransferViewModel, configId: UUID) {
        concurrentWorkers[configId] = worker
        finishedRuns[configId] = nil
        activeTransferConfigIds.insert(configId)
        tabProgressByConfig[configId] = 0

        var cancellables = Set<AnyCancellable>()
        worker.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        trackTabProgress(of: worker.progress, configId: configId)
            .store(in: &cancellables)
        concurrentWorkerCancellables[configId] = cancellables
    }

    /// The worker stays registered until its run has really ended, stopped or not: until
    /// then the movie shows "Stopping…" and cannot start a second copy to the same folders.
    func finishConcurrentTransfer(configId: UUID, worker: TransferViewModel) {
        guard concurrentWorkers[configId] === worker else { return }
        tabProgressByConfig[configId] = worker.progress.jobFraction
        activeTransferConfigIds.remove(configId)
        concurrentWorkerCancellables[configId]?.forEach { $0.cancel() }
        concurrentWorkerCancellables.removeValue(forKey: configId)
        concurrentWorkers.removeValue(forKey: configId)
        finishedRuns[configId] = worker
        takeOverHeldCopies(of: worker, for: configId)
        // The sheet reads this model only.
        if let info = worker.alreadyBackedUp {
            worker.alreadyBackedUp = nil
            if alreadyBackedUp == nil { alreadyBackedUp = info } else { waitingBackedUp.append(info) }
        }
    }

    /// What that run proved on each drive, for the capacity bars and the space check.
    private func takeOverHeldCopies(of worker: TransferViewModel, for configId: UUID) {
        for (path, id) in worker.verifiedVolumeIds { noteDrive(id, at: path) }
        partialHeldBytesByConfig[configId] = worker.partialHeldBytesByConfig[configId]
        partialWitnessByConfig[configId] = worker.partialWitnessByConfig[configId]
        holdingByConfig[configId] = worker.holdingByConfig[configId]
        witnessSelections[configId] = worker.witnessSelections[configId]
        if let held = worker.verifiedDestinationsByConfig[configId] {
            verifiedRunStartByConfig[configId] = worker.verifiedRunStartByConfig[configId]
            setVerifiedDestinations(held, for: configId, jobBytes: worker.verifiedJobBytesByConfig[configId],
                                    witness: worker.verifiedWitnessByConfig[configId]
                                        ?? worker.runWitnessByConfig[configId])
        }
    }

    /// Seal each source card once the run is fully verified (best-effort — a seal
    /// write failure is logged and never affects the backup result). The seal lists
    /// the files the engine copied and checked, not a fresh walk of the card.
    private func sealVerifiedSources(sources: [String],
                                     plannedDestinations: [String],
                                     results: [TransferResult],
                                     plan: RunPlan?,
                                     seen: RunPlan,
                                     preset: OrganizationPreset?) async {
        // Before any other rule: a run that failed seals nothing, and must still unmark.
        for source in sources where CardSealService.isFailing(source: source, results: results)
            || CardSealService.hasAlert(source: source, results: results) {
            let entries = CardSealService.entries(of: seen, source: source)
            await Task.detached {
                CardSealService.withdrawFailing(source: URL(fileURLWithPath: source), entries: entries)
            }.value
        }
        guard let plan,
              CardSealService.shouldSeal(plannedDestinations: plannedDestinations,
                                         results: results, plan: plan)
        else { return }
        let verified = CardSealService.provenDestinations(results, plan: plan).sorted()
        // Only drives that have just answered: a silent one would hold the run.
        let volumes = await Task.detached(priority: .utility) {
            var out: [String: String] = [:]
            for path in verified { out[path] = DriveUtilities.volumeUUID(for: path) }
            return out
        }.value
        let mhlRef = results.first(where: { $0.hashListPath != nil })?.hashListPath
        var sealed: [String] = []
        for source in sources {
            let planned = plan.files(inRoot: source)
            // A loose file has no card to seal.
            guard let first = planned.first, first.isDirectoryRoot else { continue }
            if let refusal = CardSealService.healthRefusal(source: source, results: results) {
                DebugLog.warn(refusal)
                continue
            }
            // A filtered run never replaces the seal of an earlier complete backup.
            if (plan.leftOutByFilters[source] ?? 0) > 0,
               await CardSealService.evaluate(source: URL(fileURLWithPath: source)) == .sealed {
                continue
            }
            let entries = CardSealService.entries(of: plan, source: source)
            let earlier = await CardSealService.earlierDestinations(
                source: URL(fileURLWithPath: source), covering: entries)
            let copies = Set(verified).union(earlier.paths).sorted()
            let drive = physicalDrive
            if await Task.detached(priority: .utility, operation: {
                PhysicalDrive.holdsOriginalAndCopies(original: source, copies: copies, lookup: drive)
            }).value {
                DebugLog.warn("\(source) is not sealed: its only copy is on its own drive")
                await Task.detached {
                    CardSealService.withdrawFailing(source: URL(fileURLWithPath: source), entries: entries)
                }.value
                continue
            }
            do {
                try await CardSealService.seal(
                    source: URL(fileURLWithPath: source),
                    entries: entries,
                    preset: preset,
                    destinationsVerified: copies,
                    destinationVolumes: earlier.volumes.filter { !verified.contains($0.key) }
                        .merging(volumes) { $1 },
                    mhlRef: mhlRef
                )
                sealed.append(source)
            } catch {
                DebugLog.warn("Card seal failed for \(source): \(error)")
            }
        }
        if !sealed.isEmpty { await VolumeFlush.flush(volumesOf: sealed) }
    }

    /// `jobBytes`: planned size of the run that proved them; nil (History › Verify)
    /// gives no space credit, so the pre-run space check stays as strict as before.
    func setVerifiedDestinations(_ destinations: Set<String>, for configId: UUID, jobBytes: Int64? = nil,
                                 witness: CardWitness? = nil) {
        if let witness { verifiedWitnessByConfig[configId] = witness }
        verifiedDestinationsByConfig[configId] = destinations
        verifiedJobBytesByConfig[configId] = jobBytes
        for dest in destinations where verifiedVolumeIds[dest] == nil {
            verifiedVolumeIds[dest] = DriveUtilities.volumeUUID(for: dest)
        }
    }

    /// The drive mounted at `destination` now. Another one than before: what the first one
    /// holds says nothing about it.
    func noteDrive(_ volumeId: String?, at destination: String) {
        guard let volumeId else { return }
        if let was = verifiedVolumeIds[destination], was != volumeId {
            verifiedDestinationsByConfig = verifiedDestinationsByConfig.mapValues { $0.subtracting([destination]) }
            for id in partialHeldBytesByConfig.keys where partialHeldBytesByConfig[id]?[destination] != nil {
                partialHeldBytesByConfig[id]?[destination] = nil
                partialWitnessByConfig[id]?[destination] = nil
                savePartialHeld(for: id)
            }
        }
        verifiedVolumeIds[destination] = volumeId
    }

    /// "Check data" read one destination again: only that one gains or loses its
    /// "holds the backup" mark.
    func noteDataCheck(of destination: String, confirmed: Bool, for configId: UUID) {
        var holding = verifiedDestinationsByConfig[configId] ?? []
        if confirmed { holding.insert(destination) } else { holding.remove(destination) }
        setVerifiedDestinations(holding, for: configId, jobBytes: verifiedJobBytesByConfig[configId])
        guard !confirmed else { return }
        partialHeldBytesByConfig[configId]?.removeValue(forKey: destination)
        savePartialHeld(for: configId)
        clearLastRun(for: configId)
    }

    /// The same from the history: a confirmed check gives its mark back only to the run
    /// behind the current credit. An older one may be about another card, or other clips.
    func noteDataCheck(of entry: TransferHistoryEntry, destination: String, confirmed: Bool) {
        guard let configId = entry.configId else { return }
        // The history keeps whole seconds.
        if !confirmed, let current = runModel(for: configId).results.map(\.startTime).min() ?? verifiedRunStartByConfig[configId],
           abs(current.timeIntervalSince(entry.startedAt)) >= 1 { return }
        if confirmed {
            guard let witness = verifiedWitnessByConfig[configId], witness.selectsExactly(entry.sources),
                  let start = verifiedRunStartByConfig[configId],
                  abs(start.timeIntervalSince(entry.startedAt)) < 1 else { return }
        }
        noteDataCheck(of: destination, confirmed: confirmed, for: configId)
    }

    /// Volume UUID each verified destination path was on when it was recorded.
    private var verifiedVolumeIds: [String: String] = [:]
    private var mountObserver: AnyCancellable?

    /// A verified path now on another drive (same mount name reused) no longer holds
    /// the backup: no "stored" bar, and the space check applies to it again.
    func pruneVerifiedDestinationsOnOtherDrives() {
        let pruned = Self.prunedVerified(verifiedDestinationsByConfig, recorded: verifiedVolumeIds,
                                         current: DriveUtilities.volumeUUID(for:))
        if pruned != verifiedDestinationsByConfig { verifiedDestinationsByConfig = pruned }
    }

    /// Drops a path only when a different, known volume is mounted there; an
    /// unmounted drive keeps its entry (plugging the same drive back keeps it valid).
    nonisolated static func prunedVerified(_ byConfig: [UUID: Set<String>], recorded: [String: String],
                                           current: (String) -> String?) -> [UUID: Set<String>] {
        byConfig.mapValues { paths in
            paths.filter { path in
                guard let was = recorded[path], let now = current(path) else { return true }
                return was == now
            }
        }
    }

    /// Reads the cards behind this movie's credit and last run, off the main thread.
    /// `selection`: the movie's ticked sources.
    func refreshCardWitnesses(for configId: UUID, selection: [String]) async {
        witnessSelections[configId] = selection
        let generation = (witnessGenerations[configId] ?? 0) + 1
        witnessGenerations[configId] = generation
        var witnesses = Set((partialWitnessByConfig[configId] ?? [:]).values)
        if let w = verifiedWitnessByConfig[configId] { witnesses.insert(w) }
        if let w = runWitnessByConfig[configId] { witnesses.insert(w) }
        guard !witnesses.isEmpty else { return }
        let recorded = runVolumeIds
        let (holding, swapped) = await Task.detached(priority: .userInitiated) {
            var holding: [CardWitness: Holding] = [:]
            for witness in witnesses {
                let read = witness.reading(selection: selection)
                holding[witness] = Holding(there: read.stillThere,
                                           exact: read.stillThere && witness.selectsExactly(selection),
                                           contradicted: read.contradicted)
            }
            let swapped = recorded.filter { path, was in
                DriveUtilities.volumeUUID(for: path).map { $0 != was } ?? false
            }
            return (holding, Set(swapped.keys))
        }.value
        guard witnessGenerations[configId] == generation else { return }
        holdingByConfig[configId] = holding
        destinationsOnOtherDrives = swapped
    }

    private func verifiedCardsAreSelected(_ configId: UUID) -> Bool {
        guard let witness = verifiedWitnessByConfig[configId] ?? runWitnessByConfig[configId] else { return true }
        return holdingByConfig[configId]?[witness]?.exact == true
    }

    private func lastRunIsCurrent(_ configId: UUID) -> Bool {
        guard let witness = runWitnessByConfig[configId] else { return true }
        return holdingByConfig[configId]?[witness]?.contradicted == false
    }

    /// Source path → what the last run says of that card. Another card now in its place
    /// does not get it.
    func sourceNotices(for configId: UUID?) -> [String: SourceHealthNotice] {
        if let configId, let witness = runWitnessByConfig[configId],
           holdingByConfig[configId]?[witness]?.contradicted == true { return [:] }
        return SourceHealthNotice.bySource(results)
    }

    /// A destination that succeeded for something else than what is selected now, or on
    /// another drive than the one now there, is not shown as done.
    func hidesFinishedRow(for destination: String, configId: UUID?) -> Bool {
        guard let configId, !isTransferActive(for: configId) else { return false }
        // An "already backed up" run keeps its rows but no result.
        let succeeded = results.last { $0.destination == destination }?.success
            ?? (progress.perDestProgress.sharedTimingRow(for: destination)?.status == .complete)
        guard succeeded else { return false }
        return !lastRunIsCurrent(configId) || destinationsOnOtherDrives.contains(destination)
    }

    /// Names the cards of a failed destination's run when they are not the selected ones.
    func lastBackupCaption(for destination: String, configId: UUID?) -> String? {
        guard let configId, !isTransferActive(for: configId),
              results.last(where: { $0.destination == destination })?.success == false,
              !lastRunIsCurrent(configId), let witness = runWitnessByConfig[configId] else { return nil }
        return LF("Last backup: %@", witness.cardNames.joined(separator: listSeparator))
    }

    /// Destinations that hold a selection of this size. A selection larger than the run
    /// that proved them (clips added to the card since) is not all there.
    func destinationsHolding(_ requiredBytes: Int64, for configId: UUID) -> Set<String> {
        if !verifiedCardsAreSelected(configId) { return [] }
        if let proven = verifiedJobBytesByConfig[configId], requiredBytes > proven { return [] }
        return verifiedDestinationsByConfig[configId] ?? []
    }

    /// Bytes of this movie's job each destination already holds: the whole job where
    /// it was verified, the verified part where a run stopped or failed there.
    func heldBytes(for configId: UUID) -> [String: Int64] {
        var held = partialHeldBytes(for: configId)
        let bytes = verifiedJobBytesByConfig[configId] ?? 0
        guard bytes > 0, verifiedCardsAreSelected(configId) else { return held }
        for dest in verifiedDestinationsByConfig[configId] ?? [] { held[dest] = bytes }
        return held
    }

    /// Verified bytes left by runs that did not finish, on drives still the same ones.
    func partialHeldBytes(for configId: UUID) -> [String: Int64] {
        (partialHeldBytesByConfig[configId] ?? [:]).filter { dest, _ in
            guard let witness = partialWitnessByConfig[configId]?[dest],
                  holdingByConfig[configId]?[witness]?.there == true else { return false }
            guard let was = verifiedVolumeIds[dest], let now = DriveUtilities.volumeUUID(for: dest) else { return true }
            return was == now
        }
    }

    /// This run's word replaces the earlier one for every destination it reached:
    /// a finished destination drops its partial entry, an unfinished one gets what
    /// it now holds (the resumed files count, they are in `verifiedSourcePaths`).
    private func recordPartialHeld(_ destResults: [DestResult], plan: RunPlan, for configId: UUID) {
        var map = partialHeldBytesByConfig[configId] ?? [:]
        var witnesses = partialWitnessByConfig[configId] ?? [:]
        for dr in destResults {
            map.removeValue(forKey: dr.destinationPath)
            witnesses.removeValue(forKey: dr.destinationPath)
        }
        let witness = CardWitness.from(plan: plan)
        for (dest, bytes) in DestinationSpaceCheck.partialHeld(destResults, plan: plan) {
            map[dest] = bytes
            witnesses[dest] = witness
            if verifiedVolumeIds[dest] == nil { verifiedVolumeIds[dest] = DriveUtilities.volumeUUID(for: dest) }
        }
        partialHeldBytesByConfig[configId] = map.isEmpty ? nil : map
        partialWitnessByConfig[configId] = witnesses.isEmpty ? nil : witnesses
        savePartialHeld(for: configId)
    }

    /// Credit left by stopped runs before this launch, with the drive it was on.
    private func restorePartialHeld() {
        for (configId, stored) in partialHeldStore.load() {
            let entries = stored.filter { $0.value.witness != nil }
            guard !entries.isEmpty else { continue }
            partialHeldBytesByConfig[configId] = entries.mapValues(\.bytes)
            partialWitnessByConfig[configId] = entries.compactMapValues(\.witness)
            for (dest, entry) in entries where verifiedVolumeIds[dest] == nil {
                if let id = entry.volumeId { verifiedVolumeIds[dest] = id }
            }
        }
    }

    private func savePartialHeld(for configId: UUID) {
        let map = partialHeldBytesByConfig[configId]?.reduce(into: [String: PartialHeldStore.Entry]()) {
            $0[$1.key] = .init(bytes: $1.value, volumeId: verifiedVolumeIds[$1.key],
                               witness: partialWitnessByConfig[configId]?[$1.key])
        }
        partialHeldStore.save(map, for: configId)
    }

    func clearVerifiedDestinations(for configId: UUID) {
        verifiedDestinationsByConfig.removeValue(forKey: configId)
        verifiedJobBytesByConfig.removeValue(forKey: configId)
        partialHeldBytesByConfig.removeValue(forKey: configId)
        verifiedWitnessByConfig.removeValue(forKey: configId)
        partialWitnessByConfig.removeValue(forKey: configId)
        partialHeldStore.save(nil, for: configId)
    }

    func resetDestinationPresentation(for destination: String) {
        results.removeAll { $0.destination == destination }
        cancelledDestinations.remove(destination)
        destinationProgress.removeValue(forKey: destination)
        destinationLiveProgress.removeValue(forKey: destination)
        activeSourceByDestination.removeValue(forKey: destination)
        let prefix = destination + "||"
        pathProgress = pathProgress.filter { key, _ in !key.hasPrefix(prefix) }
        if currentDestination == destination && !isTransferring {
            currentDestination = ""
        }
    }

    func progressForPath(destination: String, source: String) -> Double {
        let key = progressKey(destination: destination, source: source)
        return pathProgress[key] ?? 0
    }

    func liveProgress(for destination: String) -> DestinationLiveProgress? {
        destinationLiveProgress[destination]
    }

    func activeSource(for destination: String) -> String? {
        activeSourceByDestination[destination]
    }

    private func progressKey(destination: String, source: String) -> String {
        return destination + "||" + source
    }

    private func clearProgressObservers() {
        destinationProgressCancellables.values.forEach { $0.cancel() }
        destinationProgressCancellables.removeAll()
    }

    private func trackProgress(service: TransferService, destination: String, source: String) {
        destinationProgress[destination] = 0
        activeSourceByDestination[destination] = source
        let key = progressKey(destination: destination, source: source)
        pathProgress[key] = 0
        destinationProgressCancellables[destination] = service.progress.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let serviceProgress = service.progress
                let value = serviceProgress.overallProgress
                self.destinationProgress[destination] = value
                self.pathProgress[key] = value
                self.destinationLiveProgress[destination] = Self.snapshot(from: serviceProgress)
            }
    }

    private static func snapshot(from progress: TransferProgress) -> DestinationLiveProgress {
        DestinationLiveProgress(
            isRunning: progress.isRunning,
            isCancelled: progress.isCancelled,
            isPaused: progress.isPaused,
            phase: progress.phase,
            copyingDone: progress.copyingDone,
            filesCompleted: progress.filesCompleted,
            filesTotal: progress.filesTotal,
            bytesCompleted: progress.bytesCompleted,
            cumulativeBytes: progress.cumulativeBytes,
            totalBytes: progress.totalBytes,
            speedBytesPerSecond: progress.speedBytesPerSecond,
            estimatedTimeRemaining: progress.estimatedTimeRemaining,
            verificationHasStarted: progress.verificationHasStarted,
            verificationIsActive: progress.verificationIsActive,
            verificationPhase: progress.verificationPhase,
            verificationFilesCompleted: progress.verificationFilesCompleted,
            verificationFilesTotal: progress.verificationFilesTotal,
            verificationBytesCompleted: progress.verificationBytesCompleted,
            verificationBytesTotal: progress.verificationBytesTotal,
            verificationWeightedProgress: progress.verificationWeightedProgress
        )
    }

    // Only the main view model is bound to the sheets, so it also shows the
    // prompts of concurrent workers: one run's prompts at a time, its own first.
    private var promptOwner: TransferViewModel {
        if duplicates.hasActivePrompt { return self }
        return concurrentWorkers.values.first(where: { $0.duplicates.hasActivePrompt }) ?? self
    }

    private var allPromptCoordinators: [DuplicatePromptCoordinator] {
        [duplicates] + concurrentWorkers.values.map(\.duplicates)
    }

    /// The movie and the sources of the question on screen.
    var promptMovie: String? { promptOwner.config?.name }
    var promptSources: [String] { promptOwner.config?.sourcePaths ?? [] }

    var activeDuplicatePrompt: DuplicatePrompt? { promptOwner.duplicates.activeDuplicatePrompt }

    var pendingUnreadableFiles: [String] { promptOwner.duplicates.pendingUnreadableFiles }

    var activeRollIdentityPrompt: RollIdentityPrompt? { promptOwner.duplicates.activeRollIdentityPrompt }

    // Dismiss-by-identity: a stale sheet binding writing nil after its prompt was
    // already answered must not answer whichever prompt is showing now.
    func dismissDuplicatePrompt(id: UUID) {
        allPromptCoordinators.forEach { $0.dismissDuplicatePrompt(id: id) }
    }

    func dismissRollIdentityPrompt(id: UUID) {
        allPromptCoordinators.forEach { $0.dismissRollIdentityPrompt(id: id) }
    }

    func dismissUnreadablePrompt(paths: [String]) {
        promptOwner.duplicates.dismissUnreadablePrompt(paths: paths)
    }

    /// Counts questions put to the user during runs; a run that waited on one is not
    /// timed for the speed note.
    private var promptsAsked = 0

    /// Someone at the Mac answers at once; a question still open after this many seconds
    /// is announced on the active channels.
    static var waitingAlertDelay: TimeInterval = 10
    /// Replaced in tests.
    var sendWaitingAlert: ((_ question: String) -> Void)?

    private func whileWaiting<Answer>(on question: String, _ ask: () async -> Answer) async -> Answer {
        promptsAsked += 1
        let alert = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.waitingAlertDelay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if let sendWaitingAlert { return sendWaitingAlert(question) }
            guard let config else { return }
            NSApp.requestUserAttention(.criticalRequest)
            NotificationDispatcher.sendWaiting(movie: config.name, question: question,
                                               settings: makeNotificationSettings(for: config.id))
        }
        defer { alert.cancel() }
        return await ask()
    }

    func resolveRollIdentity(prompt: RollIdentityPrompt) async -> Bool {
        await whileWaiting(on: LF("Another card named \"%@\" is already there.", String(describing: prompt.rollName))) {
            await duplicates.resolveRollIdentity(prompt: prompt)
        }
    }

    func resolveUnreadable(paths: [String]) async -> Bool {
        // One drive after another: the answer given for the first one holds for the others.
        guard !Set(paths).isSubset(of: ignoredUnreadable) else { return true }
        let question = paths.contains(where: LeftOutItem.isLink)
            ? LFPlural(paths.count, "%lld item on the card cannot be copied.", "%lld items on the card cannot be copied.")
            : LFPlural(paths.count, "%lld item on the card cannot be read.", "%lld items on the card cannot be read.")
        let goOn = await whileWaiting(on: question) {
            await withCheckedContinuation { continuation in
                duplicates.setUnreadableContinuation(continuation, paths: paths)
            }
        }
        if goOn { ignoredUnreadable.formUnion(paths) } else { isCancellingAll = true }
        return goOn
    }

    /// "2 items could not be read and were not copied.", nil when the run left none out.
    var unreadableNote: String? {
        ignoredUnreadable.isEmpty ? nil : LeftOutItem.note(Array(ignoredUnreadable))
    }

    @MainActor
    func submitRollIdentity(isResume: Bool) {
        promptOwner.duplicates.submitRollIdentity(isResume: isResume)
    }

    func resolveDuplicate(prompt: DuplicatePrompt) async -> DuplicateResolution {
        let place = DestinationSpaceCheck.driveName(for: prompt.destinationPath)
        return await whileWaiting(on: LF("\"%@\" is already on %@ and is different.", String(describing: prompt.destinationName), String(describing: place))) {
            await duplicates.resolveDuplicate(prompt: prompt)
        }
    }

    @MainActor
    func submitDuplicateResolution(
        action: OrganizationPreset.DuplicatePolicy,
        applyToAll: Bool,
        counterTemplate: String? = nil
    ) {
        promptOwner.duplicates.submitDuplicateResolution(action: action, applyToAll: applyToAll, counterTemplate: counterTemplate)
    }

    private func resolveOrganizationPreset(for config: BackupConfiguration) -> OrganizationPreset? {
        if let id = config.selectedOrganizationPresetId,
           var preset = AppState.shared.storage.organizationPresets.first(where: { $0.id == id }) {
            // The Camera/Sound folder templates are user-editable on the config for the
            // Netflix preset; let them drive routing.
            if preset.name == OrganizationPreset.netflixIngestName {
                let cam = config.cameraFolderTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cam.isEmpty { preset.folderTemplate = config.cameraFolderTemplate }
                let snd = config.soundFolderTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
                if !snd.isEmpty { preset.soundFolderTemplate = config.soundFolderTemplate }
            }
            return preset
        }
        let hasTemplate = config.offOrganizationUseFolderTemplate
            && !config.offOrganizationFolderTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasRename = config.offOrganizationUseRenameTemplate
            && !config.offOrganizationRenameTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasPatterns = SourceFilterMatching.hasCustomFilterPatterns(
            include: config.offOrganizationIncludePatterns,
            exclude: config.offOrganizationExcludePatterns,
            copyOnly: config.offOrganizationCopyOnlyPatterns
        )
        let hasCustomDate = config.offOrganizationUseCustomDate
        guard hasTemplate || hasRename || hasPatterns || hasCustomDate else { return nil }
        return OrganizationPreset.ownSettings(of: config)
    }

    /// Apply automatic roll numbering and the shoot-day counter to this run's copy of the
    /// config. State lives in `RollNumberingStore` (not the config) so a stale editor save
    /// can never overwrite it.
    /// `movie`: whose numbers these are. A Quick Copy runs a config of its own for a movie.
    /// Cards already copied keep their shoot day and do not count. `countedDay`: the day of
    /// a run that does.
    private func applyRollNumberingAndDay(to stored: BackupConfiguration, movie: (id: UUID, name: String),
                                          probe: RunProbe) -> (config: BackupConfiguration, countedDay: String?) {
        guard stored.dayAutoAdvance || stored.rollNumbering.enabled else { return (stored, nil) }
        var config = stored
        let store = RollNumberingStore.shared
        let rolls = MediaCatalogStore.shared.rolls
        var state = store.state(for: movie.id)
        var countedDay: String?

        if config.dayAutoAdvance {
            let known = ShootDayCounter.dayAlreadyCopied(
                cards: config.sourcePaths.map { probe.clipKeys[$0] ?? [] }, movie: movie.id, named: movie.name, rolls: rolls)
            if let known, state.dayTypedAt == nil {
                config.day = known
            } else {
                config.day = ShootDayCounter.day(of: config, state: state, now: now())
                if known == nil {
                    state.noteCopy(of: config.day, at: now())
                    countedDay = config.day
                }
            }
        }

        if config.rollNumbering.enabled {
            let kinds = effectiveSourceMediaKinds(for: config, sources: config.sourcePaths)
            // Names already shown or typed in the Quick Copy window.
            let chosen = config.runRollNames
            for (path, name) in chosen where probe.isDirectory[path] == true {
                state.give(name, to: probe.cardKey(for: path))
            }
            let result = RollNumberer.assign(
                sources: config.sourcePaths,
                isDirectory: { probe.isDirectory[$0] ?? false },
                kinds: kinds,
                settings: config.rollNumbering,
                existing: state.assignments,
                keyFor: { probe.cardKey(for: $0) },
                isAnotherCard: { path, name in
                    chosen[path] == nil && RollNumberer.isAnotherCard(
                        clips: probe.clipKeys[path] ?? [], rollName: name, movie: movie.id, named: movie.name, rolls: rolls)
                },
                signatureFor: { probe.signatures[$0] })
            config.runRollNames = result.names
            state.assignments = result.assignments
        }

        store.update(state, for: movie.id)
        return (config, countedDay)
    }

    private static func noteCopyEnded(day: String, movie: UUID, at end: Date) {
        var state = RollNumberingStore.shared.state(for: movie)
        // Typed over meanwhile: that day is the user's.
        guard state.currentDay == day, state.dayTypedAt == nil else { return }
        state.lastRunDate = end
        RollNumberingStore.shared.update(state, for: movie)
    }

    /// Per-source Camera/Sound tags for the run: explicit tags from the config,
    /// plus any source a Sound auto-detect rule picks.
    private func effectiveSourceMediaKinds(
        for config: BackupConfiguration, sources: [String]
    ) -> [String: SourceMediaKind] {
        FilmDriveDetector.runMediaKinds(film: config, sources: sources)
    }

    /// One message per destination, on every active channel.
    private func announce(_ results: [TransferResult], sources: [String],
                          config: BackupConfiguration, plan: RunPlan?) async {
        let settings = makeNotificationSettings(for: config.id)
        let totals = await messageTotals(plan: plan, sources: sources)
        let leftOut = plan?.ignoredUnreadable ?? []
        let links = leftOut.filter(LeftOutItem.isLink).count
        let sources = plan?.sourcesWithFiles(sources) ?? sources
        await NotificationDispatcher.sendSource(
            sources: sources, config: config, results: results, settings: settings,
            summaryFor: { result, fullPaths in
                NotificationSummaryBuilder.destinationSummary(
                    sources: sources, config: config, result: result,
                    totalFiles: totals.files, totalBytes: totals.bytes,
                    ignoredUnreadable: leftOut.count - links,
                    ignoredLinks: links,
                    settings: settings, fullPaths: fullPaths)
            })
    }

    /// Files and bytes of the same set: what the run set out to back up, whatever part of
    /// it was already there or failed. Without a plan the engine never listed the cards.
    private func messageTotals(plan: RunPlan?, sources: [String]) async -> (files: Int, bytes: Int64) {
        if let plan { return (plan.files.count, plan.files.reduce(0) { $0 + $1.size }) }
        let files = await countVisibleFiles(sources: sources)
        let bytes = await Task.detached(priority: .utility) {
            PreviewCalculator.calculateTotalsAndSizes(for: sources).0
        }.value
        return (files, bytes)
    }

    private static func folderNote(_ outcome: EarlierFolderContinuation.Outcome,
                                   destination: String) -> String? {
        switch outcome {
        case .none:
            return nil
        case .continueAt(_, let folders):
            guard let names = folders[destination] else { return nil }
            return LF("Continued in %@, where this backup had started.",
                      names.joined(separator: listSeparator))
        case .mention(let lines):
            return lines[destination]?.joined(separator: "\n")
        }
    }

    /// The demo movie never sends a phone or webhook message.
    private func makeNotificationSettings(for configId: UUID) -> NotificationSettings {
        let settings = makeNotificationSettings()
        return DemoSession.isDemo(configId) ? DemoSession.muted(settings) : settings
    }

    private func makeNotificationSettings() -> NotificationSettings {
        // Generated phone topic or the user's own topic URL: see `PhonePush`.
        let ntfyTarget = PhonePush.target()
        return NotificationSettings(
            notifyOnComplete: notifyOnComplete, notifyOnError: notifyOnError,
            ntfyEnabled: ntfyEnabled, ntfyURL: ntfyTarget?.url ?? "",
            ntfyTitleTemplate: ntfyTitleTemplate, ntfyMessageTemplate: ntfyMessageTemplate,
            webhookEnabled: webhookEnabled, webhookURL: webhookURL,
            webhookIncludeFullPaths: webhookIncludeFullPaths,
            ntfySendsToken: ntfyTarget?.sendsToken ?? true)
    }

    func cancelRunFromDuplicatePrompt() {
        let owner = promptOwner
        if owner !== self, let workerId = concurrentWorkers.first(where: { $0.value === owner })?.key {
            cancelAll(for: workerId)
            return
        }
        duplicatePromptCancelled = true
        stopThisRun()
        duplicates.submitDuplicateResolution(action: .skip, applyToAll: true, counterTemplate: nil)
    }

    @MainActor
    func resolveUnreadable(proceed: Bool) {
        promptOwner.duplicates.resolveUnreadable(proceed: proceed)
    }

    /// Re-verify an already-backed-up config against its hash lists (the same
    /// check as "Check data" in History). Runs off the main thread.
    func verifyAlreadyBackedUp(_ info: AlreadyBackedUpInfo) async -> BackedUpCheck {
        let check = await DriveWork.shared.hold(info.destinations) {
            await Task.detached(priority: .utility) { Self.verifyBackedUp(info) }.value
        }
        if let configId = info.configId {
            for dest in check.failedDestinations { noteDataCheck(of: dest, confirmed: false, for: configId) }
        }
        return check
    }

    /// Reads every roll the run placed and checks the files against its newest readable
    /// list, ASC MHL or simple. The folder is the one the engine used ("A001-2" when A001
    /// belongs to another card); without it, the run's names, preset, tokens and
    /// Camera/Sound routing give it. Blocking: call off the main thread.
    nonisolated static func verifyBackedUp(_ info: AlreadyBackedUpInfo) -> BackedUpCheck {
        let fm = FileManager.default
        let dirSources = info.sources.filter { path in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
        }
        let names = FanOutCopier.plannedRootNames(directorySources: dirSources, rollNames: info.rollNames)
        var check = BackedUpCheck()
        var damagedByDest: [String: [MHLEntry]] = [:]
        func add(_ report: HashListVerifier.Report, base: String, dest: String) {
            check.mismatchedNames += HashListVerifier.displayNames(report.mismatchedEntries, base: base)
            check.missingNames += HashListVerifier.displayNames(report.missingEntries, base: base)
            if !HashListVerifier.noteDamaged(report, base: base) { check.notNoted = true }
            let damaged = report.mismatchedEntries + report.missingEntries
            if !damaged.isEmpty {
                damagedByDest[dest, default: []] += damaged
                check.failedDestinations.insert(dest)
            }
            check.total += report.total
            check.missing += report.missing
            check.mismatched += report.mismatched
            check.otherAlgorithm += report.otherAlgorithm
            check.unread += report.unread
        }
        for dest in info.destinations {
            var unread: [String] = []
            // Flat rolls ("Copy folder contents only") of several cards share one folder
            // and one manifest: verify each folder once, with the old per-card ascmhl/
            // of rolls written before the fix merged in (newest place wins).
            var flatEntriesByFolder: [String: [String: (entry: MHLEntry, listed: Date)]] = [:]
            var seenFolders = Set<String>()
            for src in info.sources {
                let isDir = dirSources.contains(src)
                let rootName = names[src] ?? (src as NSString).lastPathComponent
                let assigned = isDir
                    && info.rollNames[src].flatMap(OrganizationTemplate.rollNameAsWritten) != nil
                let computed = FanOutCopier.resolveRollFolder(
                    destRoot: dest, rootName: rootName,
                    rootPath: src, isDirectoryRoot: isDir, preset: info.preset,
                    copyFolderContents: info.copyFolderContents,
                    date: info.date, metadata: info.metadata, mediaKind: info.mediaKinds[src] ?? .camera,
                    rollNameIsAssigned: assigned)
                let rollFolder = info.rollFolders[dest]?[src] ?? computed
                if isDir, rollFolder == computed,
                   FanOutCopier.isFlatRoll(rootName: rootName, rootPath: src,
                                           copyFolderContents: info.copyFolderContents,
                                           rollNameIsAssigned: assigned) {
                    let legacy = FanOutCopier.resolveDestFilePath(
                        destRoot: dest, rootName: rootName, rootPath: src, relPath: "",
                        preset: info.preset, copyFolderContents: info.copyFolderContents,
                        date: info.date, metadata: info.metadata,
                        mediaKind: info.mediaKinds[src] ?? .camera, rollNameIsAssigned: assigned)
                    var merged = flatEntriesByFolder[rollFolder] ?? [:]
                    // This card's own list only: another card can share the folder.
                    let simple = [rollFolder, dest].map {
                        SimpleMHLWriter.listURL(destRoot: dest, rollFolder: $0, rollName: rootName)
                    }
                    var read = false
                    for lists in [rollFolder, legacy].map({
                        ASCMHLChain.manifestFilesNewestFirst(ascmhlDir: FanOutCopier.ascMHLDir(rollFolder: $0))
                    }) + [simple] {
                        guard let (list, entries) = lists.lazy.compactMap({ url in
                            HashListVerifier.readEntries(url: url).map { (url, $0) }
                        }).first else { continue }
                        read = true
                        let listed = HashListVerifier.modified(list)
                        for e in entries where merged[e.relPath].map({ $0.listed < listed }) ?? true {
                            merged[e.relPath] = (e, listed)
                        }
                    }
                    if !read { unread.append(rootName) }
                    flatEntriesByFolder[rollFolder] = merged
                    continue
                }
                guard seenFolders.insert(rollFolder).inserted else { continue }
                // A damaged newest generation falls back to the previous readable one.
                if let list = HashListVerifier.newestList(rollFolder: rollFolder, destination: dest),
                   let entries = HashListVerifier.readEntries(url: list),
                   let report = HashListVerifier.verify(entries: entries, base: rollFolder) {
                    add(report, base: rollFolder, dest: dest)
                } else {
                    unread.append((rollFolder as NSString).lastPathComponent)
                }
            }
            for (folder, entries) in flatEntriesByFolder {
                if let report = HashListVerifier.verify(entries: entries.values.map(\.entry), base: folder) {
                    add(report, base: folder, dest: dest)
                }
            }
            let drive = (dest as NSString).lastPathComponent
            check.unchecked += unread.map { LF("%@ on %@", String(describing: $0), String(describing: drive)) }
        }
        for (dest, damaged) in damagedByDest {
            for source in info.sources {
                CardSealService.withdraw(source: URL(fileURLWithPath: source), holding: damaged, destination: dest)
            }
        }
        return check
    }

    /// The destinations of a pass that is not run because the user stopped them
    /// before it started: all of them after Stop Backups, or a waiting destination
    /// stopped on its own (sequential copy).
    nonisolated static func destinationsStoppedBeforeStart(
        group: [String], cancellingAll: Bool, cancelledDestinations: Set<String>
    ) -> [String] {
        if cancellingAll { return group }
        if group.count == 1, cancelledDestinations.contains(group[0]) { return group }
        return []
    }

    /// The result of a destination the user stopped before its turn came (sequential
    /// copy): nothing was written there, it is a cancellation.
    nonisolated static func cancelledBeforeStartResult(destination: String, configName: String,
                                                       startedAt: Date) -> TransferResult {
        let message = DestFailureReason.userCancel.displayMessage
        var result = TransferResult(
            configurationName: configName, destination: destination,
            startTime: startedAt, endTime: Date(), success: false,
            errorMessage: message, warningMessage: nil,
            filesTransferred: 0, bytesTransferred: 0, totalBytes: 0, filesSkipped: 0,
            errors: [message], hashListPath: nil, wasVerified: false)
        result.destinationResults = [DestResult(
            destinationPath: destination,
            displayName: (destination as NSString).lastPathComponent,
            success: false, failureReason: .userCancel)]
        return result
    }

    private func endRows(as destResults: [DestResult]) {
        progress.perDestProgress = Self.rows(progress.perDestProgress, endedAs: destResults)
        progress.syncFromPerDest()
    }

    /// A drive that ended on a failure shows it on its card, even when the engine had
    /// nothing to say about it there: a Stop during a file it did not need, a lost drive
    /// whose live re-read failed first.
    nonisolated static func rows(_ rows: [DestProgress], endedAs results: [DestResult]) -> [DestProgress] {
        rows.map { row in
            guard let ended = results.first(where: { $0.destinationPath == row.id }), !ended.success,
                  let reason = ended.failureReason else { return row }
            var row = row
            row.status = mergedStatus(previous: row.status, incoming: .failed(reason))
            return row
        }
    }

    /// One drive after the other: `next` gets ready, those after it wait.
    nonisolated static func rowsInTurn(_ rows: [DestProgress], starting next: String) -> [DestProgress] {
        rows.map { row in
            guard row.status == .preparing || row.status == .pending else { return row }
            var row = row
            row.status = row.id == next ? .preparing : .pending
            return row
        }
    }

    /// Flip a waiting destination's card to "cancelled".
    private func markCancelledBeforeStart(_ destination: String) {
        let cancelled = DestStatus.failed(.userCancel)
        if let idx = progress.perDestProgress.firstIndex(where: { $0.id == destination }) {
            progress.perDestProgress[idx].status = cancelled
        } else {
            progress.perDestProgress.append(DestProgress(
                id: destination, displayName: (destination as NSString).lastPathComponent,
                status: cancelled))
        }
        progress.syncFromPerDest()
    }

    static func manifestUnsealedWarning(_ reason: String?) -> String? {
        HistoryRecorder.manifestUnsealedWarning(reason)
    }

    /// A failed destination keeps its checksum-list path only if the file is there:
    /// QA 2026-12-11 #8 found history pointing at a list never written on a drive
    /// that vanished mid-run.
    nonisolated static func recordedHashListPath(
        _ path: String?, success: Bool,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> String? {
        guard let path else { return nil }
        return success || fileExists(path) ? path : nil
    }

    /// The alerts and warnings of a run, each sentence once.
    nonisolated static func warningsToShow(_ results: [TransferResult]) -> [String] {
        var seen = Set<String>()
        return results.flatMap { [$0.alertMessage, DestinationPresentation.warningText(for: $0)] }
            .compactMap { $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// One sentence per card the movie's filters left files of out.
    static func leftOutWarning(_ plan: RunPlan?, sources: [String]) -> String? {
        let sentences = sources.compactMap { source -> String? in
            guard let count = plan?.leftOutByFilters[source], count > 0 else { return nil }
            return LFPlural(count,
                            "%lld file on %@ was left out by this movie's filters and has no copy from this backup.",
                            "%lld files on %@ were left out by this movie's filters and have no copy from this backup.",
                            (source as NSString).lastPathComponent)
        }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    static func unsealedWarning(_ dr: DestResult) -> String? {
        HistoryRecorder.manifestUnsealedWarning(
            dr.success ? dr.manifestUnsealedReason : nil, verified: dr.verifyMode != .off)
    }

    /// Every warning of a destination that succeeded or not: an unsealed manifest, and
    /// a card history that was not continued.
    static func destinationWarning(_ dr: DestResult) -> String? {
        let parts = [unsealedWarning(dr), mismatchWarning(dr), keptUnverifiedWarning(dr.keptUnverifiedFiles), notRereadWarning(dr.sourceNotRereadFiles)]
            .compactMap { $0 } + dr.historyNotes
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private static func firstNames(_ files: [String], _ limit: Int = 5) -> String {
        files.prefix(limit).joined(separator: listSeparator)
            + (files.count > limit ? LF(", and %@ more", String(describing: files.count - limit)) : "")
    }

    /// Why a destination failed; a name conflict says which clips are not there.
    private static func failureText(_ dr: DestResult) -> String? {
        let files = dr.conflictFiles.sorted { $0.key < $1.key }.flatMap { $0.value.sorted() }
        guard dr.failureReason == .conflict, !files.isEmpty else { return dr.failureReason?.displayMessage }
        return LF("A different file with the same name is already there: %@", firstNames(files, 3))
    }

    /// Clips that did not pass the check, unless the cause shown already names the only one.
    static func mismatchWarning(_ dr: DestResult) -> String? {
        let files = dr.mismatchedFiles
        guard !files.isEmpty else { return nil }
        if files.count == 1, case .clipFailed = dr.failureReason { return nil }
        return LF("%@ did not pass the check, not counted as copied: %@. Run again to copy them.",
                  UIStrings.files(files.count), firstNames(files))
    }

    /// Paranoid kept these copies: the card could not be read again to check them.
    static func keptUnverifiedWarning(_ files: [String]) -> String? {
        guard !files.isEmpty else { return nil }
        return LF("The card could not be read again after the copy. %@ kept on this drive but not verified: %@. Connect the card and run again to check.",
                  UIStrings.files(files.count), firstNames(files))
    }

    /// Fast kept these files: the card failed its second read, the destination matched.
    static func notRereadWarning(_ files: [String]) -> String? {
        guard !files.isEmpty else { return nil }
        return LF("The card could not be read a second time for %@ file(s): %@. Each copy matches the checksum read during the copy.",
                  String(describing: files.count), firstNames(files))
    }

    func explodeFanOutResult(_ fanOut: TransferResult, configName: String) -> [TransferResult] {
        fanOut.destinationResults.map { dr in
            var dr = dr
            // A drive that stopped answering is not looked at: it would hold the window.
            let silent = dr.failureReason == .timeout
            func onDisk(_ path: String?) -> String? {
                silent ? nil : Self.recordedHashListPath(path, success: dr.success)
            }
            dr.mhlPath = onDisk(dr.mhlPath)
            dr.mhlPaths = dr.mhlPaths.compactMap(onDisk)
            let failure = Self.failureText(dr)
            var r = TransferResult(
                configurationName: configName,
                destination: dr.destinationPath,
                startTime: fanOut.startTime,
                endTime: fanOut.endTime,
                success: dr.success,
                errorMessage: dr.success ? nil : failure,
                warningMessage: Self.destinationWarning(dr),
                alertMessage: dr.historyErrors.isEmpty ? nil : dr.historyErrors.joined(separator: " "),
                filesTransferred: dr.filesWritten,
                bytesTransferred: dr.bytesTransferred,
                totalBytes: max(dr.bytesPlanned, dr.bytesTransferred),
                filesSkipped: dr.filesAlreadyThere,
                errors: dr.success ? [] : [failure ?? L("Failed")]
                    + dr.keptUnverifiedFiles.map { LF("Kept, not verified: %@", String(describing: $0)) },
                hashListPath: dr.mhlPath,
                // Fast and Paranoid both read every destination file back from disk.
                wasVerified: dr.success && dr.verifyMode != .off
            )
            // Truthful "transferred items" list: exactly the files copied this run,
            // not the (cumulative) hash list which also carries forward prior entries.
            r.transferredPaths = dr.writtenFileNames
            r.hashListPaths = dr.mhlPaths
            r.hashRoots = Set(dr.plannedRollFolders.merging(dr.rollFolders, uniquingKeysWith: { $1 }).values).sorted()
            r.destinationResults = [dr]
            r.sourceHealth = fanOut.sourceHealth
            return r
        }
    }

    // MARK: - Fan-out engine

    /// Decide whether destinations are written one at a time.
    ///
    /// `.automatic` defaults to parallel fan-out (the fast path) and only falls
    /// back to sequential for concrete reasons: a network destination, or two
    /// destinations that live on the *same physical volume* (parallel writes to
    /// one drive thrash it). It deliberately does NOT gate on the "solid state"
    /// volume flag — macOS reports that unreliably for external USB/Thunderbolt
    /// SSDs (often false), which previously forced fast SSDs into slow sequential
    /// copies. A single destination is always one group (nothing to serialize).
    private func shouldCopyDestinationsSequentially(
        mode: DestinationCopyMode,
        destinations: [String],
        probe: RunProbe
    ) -> Bool {
        // Drives are only probed when the answer depends on them.
        guard mode == .automatic, destinations.count > 1 else {
            return DestinationCopyPlan.isSequential(
                mode: mode,
                destinations: destinations.map { _ in DriveInfo(isSSD: false, bus: .unknown, filesystem: .unknown,
                                                               isInternal: false, isExFAT: false, isNetwork: false,
                                                               volumeUUID: nil) })
        }
        return DestinationCopyPlan.isSequential(
            mode: mode,
            destinations: destinations.map { probe.info(for: $0) })
    }

    private func runFanOut(
        destinations: [String],
        sources: [String],
        config: BackupConfiguration,
        organizationPreset: OrganizationPreset?,
        folderDate: Date,
        probe: RunProbe
    ) async -> TransferResult {
        let service = CustomCopierService()
        currentService = service
        activeServices = [service]
        #if DEBUG
        service._testAdjustConfig = _testAdjustConfig
        #endif
        defer { activeServices = [] }

        let verifyMode = config.engineOptions.verificationMode
        let fanOutDests: [DestWriter.Config] = destinations.map { destPath in
            let info = probe.info(for: destPath)
            return DestWriter.Config(
                destPath: destPath,
                displayName: (destPath as NSString).lastPathComponent,
                verifyMode: verifyMode,
                requiresFullFsync: DriveSpeedClassifier.requiresFullFsync(info),
                chunkSize: nil
            )
        }
        // The engine's progress rows do not carry the flag; the exFAT banner reads it.
        let fullFsyncDests = Set(fanOutDests.filter(\.requiresFullFsync).map(\.destPath))

        do {
            defer {
                self.activeSourceByDestination.removeAll()
            }
            let result = try await service.runCopyFanOut(
                sources: sources,
                fanOutDestinations: fanOutDests,
                configName: config.name,
                organizationPreset: organizationPreset,
                copyFolderContents: config.copyFolderContents,
                duplicatePolicy: config.duplicatePolicy,
                duplicateCounterTemplate: config.duplicateCounterTemplate,
                duplicateResolver: (config.duplicatePolicy == .ask || config.duplicatePolicy == .verify)
                    ? { @Sendable [weak self] prompt async -> DuplicateResolution in
                        guard let self else {
                            return DuplicateResolution(action: .skip, applyToAll: false, counterTemplate: nil)
                        }
                        return await self.resolveDuplicate(prompt: prompt)
                    }
                    : nil,
                verifyMode: verifyMode,
                dryRun: false,
                forceRecopy: config.forceRecopy,
                shootMetadata: ShootMetadata(episode: config.episode, day: config.day,
                                             unit: config.unit, cameraFormat: config.cameraFormat,
                                             movie: config.name),
                sourceMediaKinds: effectiveSourceMediaKinds(for: config, sources: sources),
                rollNames: config.runRollNames,
                hashListStyle: config.hashListStyle,
                reVerifyExistingOnResume: config.reVerifyExistingOnResume,
                runDate: folderDate,
                unreadableHandler: { [weak self] paths async -> Bool in
                    guard let self else { return false }
                    return await self.resolveUnreadable(paths: paths)
                },
                rollIdentityHandler: { [weak self] query async -> Bool in
                    guard let self else { return true }
                    let prompt = RollIdentityPrompt(
                        rollName: query.rollName,
                        recommendation: query.recommendation,
                        sourceVolumeName: query.sourceVolumeName,
                        recordedVolumeName: query.recordedVolumeName,
                        recordedLastSeen: query.recordedLastSeen,
                        proposedNewName: query.proposedNewName)
                    return await self.resolveRollIdentity(prompt: prompt)
                },
                progressHandler: { [weak self] progresses in
                    guard let self else { return }
                    Task { @MainActor in
                        // Merge by id rather than replace: in sequential copy mode
                        // each runFanOut call only reports its own destination, and
                        // a wholesale replace would drop the already-finished dests'
                        // rows (losing their completed state in the UI).
                        Self.mergeProgress(into: &self.progress.perDestProgress,
                                           incoming: progresses,
                                           fullFsyncDests: fullFsyncDests)
                        self.progress.syncFromPerDest()
                        for prog in progresses {
                            let copyFraction = prog.progressFraction
                            let verifyFraction: Double
                            if prog.verifyBytesTotal > 0 {
                                verifyFraction = min(Double(prog.verifyBytesCompleted) / Double(prog.verifyBytesTotal), 1.0)
                            } else {
                                verifyFraction = 0
                            }
                            let blended: Double
                            if prog.verifyBytesTotal > 0 {
                                blended = copyFraction * 0.5 + verifyFraction * 0.5
                            } else {
                                blended = copyFraction
                            }
                            self.destinationProgress[prog.id] = blended
                        }
                    }
                }
            )
            results.append(result)
            return result
        } catch {
            var failed = Self.failedRunResults(error: error, configName: config.name,
                                               destinations: destinations,
                                               startedAt: transferStartTime ?? Date(),
                                               // What the engine saw of the card before it stopped
                                               // still reaches history and notifications.
                                               sourceHealth: service.lastSourceHealth,
                                               silent: service.lastSilentDestinations)
            if config.reportEnabled, !(error is CancellationError) {
                for i in failed.indices { failed[i].warningMessage = L("The backup stopped early: no report was written.") }
            }
            lastFailedRunResults = failed
            progress.perDestProgress = Self.rows(progress.perDestProgress, afterRefusedRun: failed)
            progress.syncFromPerDest()
            results.append(contentsOf: failed)
            return failed.first ?? TransferResult(
                configurationName: config.name, destination: "", startTime: transferStartTime ?? Date(),
                endTime: Date(), success: false, errorMessage: error.localizedDescription,
                warningMessage: nil, filesTransferred: 0, bytesTransferred: 0, totalBytes: 0,
                filesSkipped: 0, errors: [error.localizedDescription], hashListPath: nil, wasVerified: false)
        }
    }

    /// The engine stopped before copying: one failed result per destination, so
    /// history and the cards show every drive. An error that names a destination
    /// (no space, not writable) goes to that one; the others read "Not started".
    nonisolated static func failedRunResults(error: Swift.Error, configName: String,
                                             destinations: [String], startedAt: Date,
                                             sourceHealth: [String: SourceHealth] = [:],
                                             silent: Set<String> = []) -> [TransferResult] {
        if !silent.isEmpty {
            // Marked like a drive given up in a run that ends: nothing is written on it.
            return failedRunResults(error: error, configName: configName, destinations: destinations,
                                    startedAt: startedAt, sourceHealth: sourceHealth).map { result in
                guard silent.contains(result.destination) else { return result }
                var gone = DestResultBuilder(destPath: result.destination,
                                             displayName: (result.destination as NSString).lastPathComponent,
                                             verifyMode: .off)
                gone.markSilent()
                var result = result
                result.errorMessage = DestFailureReason.timeout.displayMessage
                result.errors = [DestFailureReason.timeout.displayMessage]
                result.destinationResults = [gone.build()]
                return result
            }
        }
        // "Cancel" at the unreadable-files question: the user's choice, not a failure.
        if error is CancellationError {
            return destinations.map { destination in
                var result = cancelledBeforeStartResult(destination: destination, configName: configName,
                                                        startedAt: startedAt)
                result.sourceHealth = sourceHealth
                return result
            }
        }
        let message = error.localizedDescription
        var culprit: String?
        if let engineError = error as? FanOutCopier.Error {
            switch engineError {
            case .insufficientSpace(let path, _, _), .destinationUnwritable(let path),
                 .destinationInsideSource(let path, _), .rollFolderBusy(let path):
                // Longest match: a destination nested in another one is the culprit itself.
                culprit = destinations.filter { $0 == path || path.hasPrefix($0 + "/") }
                    .max { $0.count < $1.count }
            default:
                break
            }
        }
        return destinations.map { destination in
            let text = (culprit == nil || culprit == destination) ? message : LF("Not started: %@", String(describing: message))
            return failedRunResult(message: text, configName: configName, destination: destination,
                                   startedAt: startedAt, sourceHealth: sourceHealth)
        }
    }

    /// The live rows after the engine threw: each one shows why, a cause already there is kept.
    nonisolated static func rows(_ rows: [DestProgress], afterRefusedRun results: [TransferResult]) -> [DestProgress] {
        rows.map { row in
            guard let result = results.first(where: { $0.destination == row.id }) else { return row }
            var row = row
            let cancelled = result.destinationResults.first?.failureReason == .userCancel
            let reason: DestFailureReason = cancelled ? .userCancel : .notStarted(result.errorMessage ?? L("Not started"))
            row.status = mergedStatus(previous: row.status, incoming: .failed(reason))
            return row
        }
    }

    /// Merge by id rather than replace: in sequential copy mode each runFanOut call
    /// only reports its own destination, and a wholesale replace would drop the
    /// already-finished dests' rows. Copy/verify bytes are clamped to a per-dest
    /// running max so the bars never step backward (emits from concurrent producers
    /// can arrive out of order); a failed state bypasses the clamp so a cancel or
    /// verify failure still surfaces. Each row gets its drive's F_FULLFSYNC flag.
    nonisolated static func mergeProgress(into rows: inout [DestProgress],
                                          incoming: [DestProgress],
                                          fullFsyncDests: Set<String>) {
        for var prog in incoming {
            prog.requiresFullFsync = fullFsyncDests.contains(prog.id)
            if let idx = rows.firstIndex(where: { $0.id == prog.id }) {
                let prev = rows[idx]
                if case .failed = prog.status {} else {
                    prog.bytesCompleted = max(prog.bytesCompleted, prev.bytesCompleted)
                    prog.verifyBytesCompleted = max(prog.verifyBytesCompleted, prev.verifyBytesCompleted)
                }
                prog.status = mergedStatus(previous: prev.status, incoming: prog.status)
                rows[idx] = prog
            } else {
                rows.append(prog)
            }
        }
    }

    nonisolated static func failedRunResult(message: String, configName: String, destination: String,
                                            startedAt: Date,
                                            sourceHealth: [String: SourceHealth]) -> TransferResult {
        var failed = TransferResult(
            configurationName: configName,
            destination: destination,
            startTime: startedAt,
            endTime: Date(),
            success: false,
            errorMessage: message,
            warningMessage: nil,
            filesTransferred: 0,
            bytesTransferred: 0,
            totalBytes: 0,
            filesSkipped: 0,
            errors: [message],
            hashListPath: nil,
            wasVerified: false
        )
        failed.sourceHealth = sourceHealth
        return failed
    }

    /// `.complete` and `.failed` are sticky within a run: progress emits reach the
    /// main actor through unordered Tasks, so a stale `.active` can land after the
    /// final `.complete` (card stuck at 99%) or after a `.failed` (red card turned
    /// back into a running one). Only a failure overrides `.complete`; a failure
    /// keeps its first cause, except that a lost drive replaces "Verification
    /// mismatch" (the re-read can fail a moment before the volume disappears).
    nonisolated static func mergedStatus(previous: DestStatus, incoming: DestStatus) -> DestStatus {
        switch previous {
        case .failed(.verify), .failed(.ioError), .failed(.notAllowed):
            // What a lost drive looks like before it is known to be gone.
            if case .failed(.driveDisconnected) = incoming { return incoming }
            return previous
        case .failed:
            return previous
        case .complete:
            if case .failed = incoming { return incoming }
            return .complete
        default:
            return incoming
        }
    }

    private func countVisibleFiles(sources: [String]) async -> Int {
        await HistoryRecorder.countVisibleFiles(sources: sources)
    }

    /// A Quick Copy no movie was picked for: its config lives as long as its window.
    static func isWithoutMovie(_ config: BackupConfiguration, recordAs: (id: UUID, name: String)?) -> Bool {
        recordAs == nil && config.isQuickCopy
    }

    /// The config history and the catalog are written with: the run's own, or the
    /// film a Quick Copy was filed under (its id and name only).
    nonisolated static func recordConfig(_ config: BackupConfiguration,
                                         recordAs: (id: UUID, name: String)?) -> BackupConfiguration {
        guard let owner = recordAs else { return config }
        var record = config
        record.id = owner.id
        record.name = owner.name
        return record
    }

    private func recordHistory(
        config: BackupConfiguration,
        sources: [String],
        results: [TransferResult],
        preset: OrganizationPreset?,
        mediaKinds: [String: SourceMediaKind],
        shootMetadata: ShootMetadata? = nil,
        plan: RunPlan? = nil
    ) async {
        guard !results.isEmpty else { return }
        let ctx = await historyRecorder.record(
            config: config,
            sources: sources,
            results: results,
            preset: preset,
            transferStartTime: transferStartTime,
            retentionLimit: historyRetentionLimit,
            shootMetadata: shootMetadata,
            mediaKinds: mediaKinds,
            plan: plan
        )
        lastRunContext = ctx
    }

    func cancel() {
        currentService?.cancel()
    }

    func pauseAll() {
        if !isBackgroundWorker {
            if let selectedConfigId = AppState.shared.selectedConfigId,
               let worker = concurrentWorkers[selectedConfigId] {
                worker.pauseAll()
                return
            }
        }
        isPausingAll = true
        if isParallelRun {
            activeServices.forEach { $0.pause() }
            progress.isPaused = true
            progress.isRunning = false
        } else {
            currentService?.pause()
        }
    }

    func cancelDestination(_ destination: String) {
        if !isBackgroundWorker,
           let selectedConfigId = AppState.shared.selectedConfigId,
           let worker = concurrentWorkers[selectedConfigId] {
            worker.cancelDestination(destination)
            return
        }
        if isParallelRun {
            stopThisRun()
            return
        }

        if destination == currentDestination {
            cancelCurrentOnly()
        } else {
            cancelledDestinations.insert(destination)
        }
    }
    
    func cancelCurrentOnly() {
        if !isBackgroundWorker,
           let selectedConfigId = AppState.shared.selectedConfigId,
           let worker = concurrentWorkers[selectedConfigId] {
            worker.cancelCurrentOnly()
            return
        }
        shouldCancelCurrentOnly = true
        currentService?.cancel()
    }
    
    /// Every copy of every movie: Quit only.
    func cancelAll() {
        concurrentWorkers.values.forEach { $0.cancelAll() }
        stopThisRun()
    }

    private func stopThisRun() {
        isCancellingAll = true
        shouldCancelCurrentOnly = true
        if isParallelRun {
            activeServices.forEach { $0.cancel() }
        } else {
            currentService?.cancel()
        }
        duplicates.close()
    }

    /// Stop on one movie: the copies of the other movies go on.
    func cancelAll(for configId: UUID) {
        if let worker = concurrentWorkers[configId] {
            worker.stopThisRun()
        } else if activeConfigId == configId {
            stopThisRun()
        }
    }

    /// Stop Now, after Stop: drop the verification still running or queued. The
    /// files it would have checked keep their names and stay out of the manifest.
    func abandonPendingVerification() {
        if isParallelRun {
            activeServices.forEach { $0.abandonVerification() }
        } else {
            currentService?.abandonVerification()
        }
    }

    /// Repair a failed destination by copying each file from a verified
    /// sibling destination's MHL hash list. Caller picks the sibling
    /// (typically the fastest surviving dest, via FailedDestRetryPanel).
    /// Returns a per-file result: (fileName, success).
    @discardableResult
    func retryFailedDestinationFromSibling(
        failed: DestResult,
        sibling: DestResult
    ) async -> [(fileName: String, success: Bool)] {
        let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: sibling)
        return outcome.perFile
    }

    /// User-facing entry-point invoked by `FailedDestRetryPanel`'s onRepair closure.
    /// Branches on the chosen repair source. Mutates `results` so the UI flips the
    /// failed dest entry to `.success == true` when every file lands and verifies,
    /// then completes the run's records: history, catalog, card seal.
    /// Returns `true` only when ALL files repaired successfully.
    @discardableResult
    func repairFailedDest(
        failed: DestResult,
        sibling: DestResult,
        choice: RetryRepairSheet.RepairChoice,
        of configId: UUID? = nil
    ) async -> Bool {
        // The run of a movie that copied alongside another one: its own model holds it.
        if let configId, case let owner = runModel(for: configId), owner !== self {
            repairsRunning += 1
            let relay = owner.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            defer {
                relay.cancel()
                repairsRunning -= 1
            }
            let repaired = await owner.repairFailedDest(failed: failed, sibling: sibling, choice: choice)
            takeOverHeldCopies(of: owner, for: configId)
            return repaired
        }
        // Two repairs at once would write the same lists.
        guard repairControl == nil else { return false }
        let control = RepairControl(destination: failed.destinationPath) { [weak self] progress in
            Task { @MainActor [weak self] in
                guard let self, self.repairControl?.destination == failed.destinationPath else { return }
                self.repair?.progress = progress
            }
        }
        repairControl = control
        repair = (failed.destinationPath, .init(), false)
        repairProblem = LF("Some files could not be copied or verified on \u{201C}%@\u{201D}. This destination is still incomplete. Check that the drive is connected, then try again or repair from the source card.",
                           (failed.destinationPath as NSString).lastPathComponent)
        repairsRunning += 1
        defer {
            repairsRunning -= 1
            repairControl = nil
            repair = nil
            if control.isStopped { repairProblem = nil }
        }
        var held = [failed.destinationPath]
        if choice == .fromSibling { held.append(sibling.destinationPath) }
        else { held += lastRun?.sources ?? currentSources }
        guard let repaired = await DriveWork.shared.hold(held, {
            await repair(failed: failed, sibling: sibling, choice: choice, control: control)
        }) else { return false }
        let answered = [Self.mismatchWarning(failed), Self.keptUnverifiedWarning(failed.keptUnverifiedFiles)]
            .compactMap { $0 }
        patchDestResultToSuccess(repaired, answered: answered)
        await recordRepair(of: repaired, failed: failed, answered: answered)
        return true
    }

    /// Keeps what already landed; Retry goes on from there.
    func stopRepair(for configId: UUID) { runModel(for: configId).stopRepair() }

    private func stopRepair() {
        repair?.isStopping = true
        repairControl?.stop()
    }

    /// The failed destination as it stands once every file landed; nil when one did not.
    private func repair(failed: DestResult, sibling: DestResult,
                        choice: RetryRepairSheet.RepairChoice, control: RepairControl) async -> DestResult? {
        var repaired = failed
        repaired.success = true
        repaired.failureReason = nil
        repaired.filesFailedAfterCopy = 0
        repaired.conflictFiles = [:]
        repaired.keptUnverifiedFiles = []
        repaired.mismatchedFiles = []
        switch choice {
        case .fromSibling:
            let outcome = await Task.detached(priority: .userInitiated) {
                await RepairCoordinator.repairFromSibling(failed: failed, sibling: sibling, control: control)
            }.value
            if let refusal = outcome.refusal { repairProblem = refusal }
            guard outcome.allOK else { return nil }
            repaired.filesTransferred = outcome.fileCount
            repaired.manifestUnsealedReason = outcome.listProblem
            // Each file was read back against the sibling's checksum.
            repaired.verifiedSourcePaths.formUnion(sibling.verifiedSourcePaths)
            // Same names as on the sibling, counter names included.
            repaired.flatRollFiles.merge(sibling.flatRollFiles) { $1 }
            repaired.plannedRollFiles.merge(sibling.plannedRollFiles) { $1 }
        case .fromSource:
            let run = lastRun
            let sources = run?.sources ?? currentSources
            guard !sources.isEmpty else { return nil }
            // Nothing is written unless the card in the reader is the one the run copied.
            if let run {
                guard let plan = run.cardPlan,
                      await Self.cardsMounted(plan, sources: sources).count == sources.count
                else { return nil }
            }
            let context = lastRunContext
            let outcome = await RepairCoordinator.repairFromSource(
                failed: failed,
                sources: sources,
                organizationPreset: context?.preset,
                copyFolderContents: context?.copyFolderContents ?? false,
                duplicatePolicy: context?.duplicatePolicy ?? .ask,
                duplicateCounterTemplate: context?.settings?.duplicateCounterTemplate ?? "_001",
                sourceMediaKinds: context?.sourceMediaKinds ?? [:],
                hashListStyle: context?.hashListStyle ?? .ascMHL,
                rollNames: context?.rollNames ?? [:],
                shootMetadata: context?.shootMetadata ?? .empty,
                runDate: lastRun?.folderDate,
                control: control
            )
            // Whatever the outcome: a card that failed now is not to be trusted.
            noteRepairHealth(outcome.sourceHealth)
            guard outcome.allOK, let done = outcome.recovered?.destinationResults.first else { return nil }
            // The card may have been swapped between the check and the copy.
            if let plan = run?.cardPlan,
               !RunCard.covers(original: plan, repair: outcome.recovered?.runPlan) { return nil }
            repaired.filesTransferred = done.filesTransferred + done.filesSkipped
            repaired.manifestUnsealedReason = done.manifestUnsealedReason
            repaired.sourceNotRereadFiles = done.sourceNotRereadFiles
            repaired.verifiedSourcePaths.formUnion(done.verifiedSourcePaths)
            repaired.rollFolders.merge(done.rollFolders) { $1 }
            repaired.plannedRollFolders.merge(done.plannedRollFolders) { $1 }
            repaired.flatRollFiles.merge(done.flatRollFiles) { $1 }
            repaired.plannedRollFiles.merge(done.plannedRollFiles) { $1 }
        }
        let folders = Set(repaired.plannedRollFolders.merging(repaired.rollFolders, uniquingKeysWith: { $1 }).values)
        let lists = folders.sorted().compactMap {
            HashListVerifier.newestList(rollFolder: $0, destination: failed.destinationPath)?.path
        }
        if !lists.isEmpty {
            repaired.mhlPaths = lists
            repaired.mhlPath = lists.first
        }
        return repaired
    }

    /// In the background, one report per drive, side by side: a slow drive or RAW clips on one
    /// never hold the others. Returns once the drives are held.
    static func writeReports(_ results: [TransferResult], config: BackupConfiguration, preset: OrganizationPreset?,
                             sources: [String], plan: RunPlan?, mediaKinds: [String: SourceMediaKind],
                             startedAt: Date, folderDate: Date, repairedAt: Date? = nil) {
        let reported = results.filter { result in
            guard let dest = result.destinationResults.first else { return false }
            return dest.failureReason != .timeout && !dest.reportFolders.isEmpty
        }
        guard !reported.isEmpty else { return }
        let storage = AppState.shared.storage
        let job = ReportJobs.shared.begin(destinations: reported.map(\.destination))
        Task {
            let problems = await withTaskGroup(of: String?.self) { group in
                for result in reported {
                    group.addTask {
                        await ReportJobs.shared.write(result.destination, of: job) {
                            let pdf = await BackupReportWriter.generate(
                                result: result, config: config, preset: preset, sources: sources, plan: plan,
                                mediaKinds: mediaKinds, startedAt: startedAt, folderDate: folderDate,
                                repairedAt: repairedAt)
                            let name = result.destinationResults.first?.displayName ?? result.destination
                            let problem = pdf == nil
                                ? LF("The PDF report for %@ could not be written.", name)
                                : ReportArchive.archive(pdfPath: pdf, result: result, config: config).problem
                            await storage.recordReport(path: pdf, problem: problem,
                                                       destination: result.destination, startTime: result.startTime)
                            return problem
                        }
                    }
                }
                return await group.reduce(into: [String]()) { if let problem = $1 { $0.append(problem) } }
            }
            ReportArchive.setLastProblem(problems.first)
            ReportJobs.shared.end(job)
        }
    }

    /// The report and the log of the failed run say what the repair brought. The first report stays.
    private func recordRepairInPapers(of repaired: DestResult, failed: DestResult, run: LastRun, result: TransferResult) {
        var result = result
        result.logFilePath = run.logFiles[repaired.destinationPath]
        if let log = result.logFilePath {
            let files = repaired.filesTransferred, mode = repaired.verifyMode
            Task.detached(priority: .utility) { BackupLogWriter.noteRepair(logFile: log, files: files, verifyMode: mode) }
        }
        guard run.config.reportEnabled else { return }
        var dest = repaired
        // What this drive did not hold before the repair was copied by it.
        for source in run.sources {
            let planned = run.cardPlan?.files(inRoot: source) ?? []
            guard let names = repaired.plannedRollFiles[source], names.count == planned.count else { continue }
            let brought = zip(planned, names).filter { !failed.verifiedSourcePaths.contains($0.0.sourcePath) }.map(\.1)
            dest.transferredByRoot[source] = Set(dest.transferredByRoot[source] ?? []).union(brought).sorted()
        }
        result.destinationResults = [dest]
        Self.writeReports([result], config: run.config, preset: run.preset, sources: run.sources, plan: run.cardPlan,
                          mediaKinds: run.mediaKinds, startedAt: run.startedAt, folderDate: run.folderDate,
                          repairedAt: Date())
    }

    private func noteRepairHealth(_ health: [String: SourceHealth]) {
        for index in results.indices {
            for (root, seen) in health {
                results[index].sourceHealth[root, default: SourceHealth()].add(seen)
            }
        }
    }

    /// Without this the drive stayed "FAILED" in History and missing in the Catalog, and
    /// the card was never sealed, although nothing was left to copy.
    private func recordRepair(of repaired: DestResult, failed: DestResult, answered: [String]) async {
        guard let run = lastRun,
              let result = results.last(where: { $0.destination == repaired.destinationPath }) else { return }
        let lists = repaired.mhlPaths
        let samples = await Task.detached(priority: .utility) {
            HistoryDataCheck.samples(ofLists: lists)
        }.value
        AppState.shared.storage.recordRepair(
            destination: repaired.destinationPath, startTime: result.startTime,
            filesHeld: repaired.filesTransferred, hashListPaths: repaired.mhlPaths,
            verified: repaired.verifyMode != .off,
            sourceHealth: result.sourceHealth,
            listWarning: [Self.unsealedWarning(repaired),
                          Self.notRereadWarning(repaired.sourceNotRereadFiles),
                          Self.leftOutWarning(run.cardPlan, sources: run.sources)]
                .compactMap { $0 }.reduce(nil) { BackupLogWriter.mergeWarning($0, $1) },
            answeredWarnings: answered,
            hashListSamples: samples)
        recordRepairInPapers(of: repaired, failed: failed, run: run, result: result)
        // The card may be gone or replaced: the catalog gets what the run knew of it.
        var cards: [String: MediaCatalogStore.CardIdentity] = [:]
        for source in run.sources {
            cards[source] = .init(
                clipKeys: CardFingerprint.keys(ofPlanned: run.cardPlan?.files(inRoot: source) ?? []),
                volumeUUID: run.volumeUUIDs[source])
        }
        await MediaCatalogStore.shared.record(
            config: run.config, sources: run.sources, results: [result],
            runDate: run.startedAt, plan: run.plan, mediaKinds: run.mediaKinds,
            repairedCards: cards, withoutMovie: run.withoutMovie)
        if CardSealService.isSealable(configId: run.config.id), let plan = run.sealPlan {
            let mounted = await Self.cardsMounted(plan, sources: run.sources)
            if !mounted.isEmpty {
                await sealVerifiedSources(sources: mounted, plannedDestinations: run.destinations,
                                          results: results, plan: plan, seen: run.cardPlan ?? plan,
                                          preset: run.preset)
            }
        }
    }

    /// The sources where the run's card is still mounted, read off the main thread.
    private nonisolated static func cardsMounted(_ plan: RunPlan, sources: [String]) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            sources.filter { RunCard.isMounted(plan, source: $0) }
        }.value
    }

    /// Whether a repair from the source can read the card the run copied.
    func runCardIsMounted(for configId: UUID?) async -> Bool {
        if let configId, case let owner = runModel(for: configId), owner !== self {
            return await owner.runCardIsMounted(for: nil)
        }
        guard let run = lastRun, let plan = run.cardPlan, !run.sources.isEmpty else { return false }
        return await Self.cardsMounted(plan, sources: run.sources).count == run.sources.count
    }

    /// QA 2026-12-11 #9: after a successful repair the card stayed red ("I/O error")
    /// and the drive was not counted as holding the backup.
    private func markRepaired(destPath: String, plannedBytes: Int64) {
        if let i = progress.perDestProgress.firstIndex(where: { $0.id == destPath }) {
            progress.perDestProgress[i] = Self.repairedProgress(progress.perDestProgress[i])
            progress.syncFromPerDest()
        }
        guard let configId = lastRunConfigId ?? activeConfigId else { return }
        let bytes = Swift.max(verifiedJobBytesByConfig[configId] ?? 0, plannedBytes)
        setVerifiedDestinations(
            (verifiedDestinationsByConfig[configId] ?? []).union([destPath]), for: configId,
            jobBytes: bytes > 0 ? bytes : nil)
    }

    nonisolated static func repairedProgress(_ p: DestProgress) -> DestProgress {
        var r = p
        r.status = .complete
        r.failureReason = nil
        r.bytesCompleted = r.bytesTotal
        r.verifyBytesCompleted = r.verifyBytesTotal
        r.currentFile = ""
        r.speedBytesPerSecond = 0
        r.estimatedTimeRemaining = nil
        return r
    }

    /// Find the most recent TransferResult whose `destinationResults` contains the failed
    /// dest, and replace that entry with the repaired one. UI re-renders via
    /// @Published `results`.
    private func patchDestResultToSuccess(_ repaired: DestResult, answered: [String]) {
        for resultIndex in results.indices.reversed() {
            if let destIdx = results[resultIndex].destinationResults
                .firstIndex(where: { $0.destinationPath == repaired.destinationPath }) {
                results[resultIndex].destinationResults[destIdx] = repaired
                // Recompute parent overall success
                let stillFailing = results[resultIndex].destinationResults.contains(where: { !$0.success })
                results[resultIndex].success = !stillFailing
                if !stillFailing {
                    results[resultIndex].errorMessage = nil
                }
                results[resultIndex].warningMessage = BackupLogWriter.withoutWarnings(
                    answered, in: results[resultIndex].warningMessage)
                let leftOut = Self.leftOutWarning(lastRun?.cardPlan, sources: lastRun?.sources ?? [])
                for warning in [Self.unsealedWarning(repaired),
                                Self.notRereadWarning(repaired.sourceNotRereadFiles),
                                leftOut].compactMap({ $0 }) {
                    results[resultIndex].warningMessage = BackupLogWriter.mergeWarning(
                        results[resultIndex].warningMessage, warning)
                }
                markRepaired(destPath: repaired.destinationPath, plannedBytes: repaired.bytesPlanned)
                return
            }
        }
    }
}
