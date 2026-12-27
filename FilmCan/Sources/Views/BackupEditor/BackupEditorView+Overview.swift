import SwiftUI
import Foundation

extension BackupEditorView {
    func overviewSection(isWide: Bool, isNarrow: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            nameRow(runSubtitle: runSubtitle(), stacked: isNarrow)

            if isWide {
                overviewRowLayout
            } else {
                overviewColumnLayout
            }

            SpeedAdviceSection(
                viewModel: viewModel,
                transferViewModel: transferViewModel,
                bytesToCopy: includedRequiredBytes,
                heldBytes: viewModel.config.forceRecopy ? [:] : storedCopyCredit,
                refreshToken: driveRefreshCounter
            )
        }
        // Lists read before a run say nothing of what it wrote.
        .onChange(of: transferViewModel.isTransferActive(for: viewModel.config.id)) { _ in
            manifestHeldBytes = nil
            refreshCatalogCredit()
        }
    }

    /// This movie's own run, not the one of another movie copying at the same time.
    var run: TransferViewModel { transferViewModel.runModel(for: viewModel.config.id) }

    // MARK: - Run subtitle (logic in `MainScreenSummary.swift`)

    private var subtitleSources: [FolderTreeBuilder.Source] {
        viewModel.includedSourcePaths.map { path in
            let isFolder = presence.kind(path) ?? .folder == .folder
            return FolderTreeBuilder.Source(
                path: path, isDirectory: isFolder, kind: viewModel.mediaKind(for: path),
                rollName: isFolder ? viewModel.assignedRollName(for: path) : nil)
        }
    }

    /// Same options as the Save To folder preview, so the count names the same folders.
    private var subtitleOptions: FolderTreeBuilder.Options {
        var o = FolderTreeBuilder.Options()
        let preset = previewOrganizationPreset
        o.preset = preset
        o.organizationActive = preset.map {
            $0.useFolderTemplate && !FolderTreeBuilder.isBlank($0.folderTemplate)
        } ?? false
        o.copyContents = viewModel.copyFolderContents
        o.date = viewModel.previewFolderDate
        o.metadata = previewShootMetadata
        o.mediaIndexPreset = preset
        o.pathExists = { [presence] in presence.exists($0) }
        return o
    }

    /// The sentence under Run Now. A running copy re-renders this view on every
    /// progress tick, so it touches no disk then: the sentence only says a copy runs.
    func runSubtitle() -> String {
        if isPreparingRun { return RunSubtitle.preparing }
        let destinations = viewModel.config.includedDestinationPaths
        if transferViewModel.isTransferActive(for: viewModel.config.id) {
            return RunSubtitle.text(sourceCount: 1, driveCount: destinations.count,
                                    newFoldersPerDrive: [], isRunning: true)
        }
        let listed = subtitleSources
        let sources = listed.filter { presence.exists($0.path) }
        let missing = listed.filter { source in !sources.contains { $0.path == source.path } }
            .map { ($0.path as NSString).lastPathComponent }
        if !missing.isEmpty, !destinations.isEmpty, !isShootDayMissing {
            return RunSubtitle.notConnected(missing, others: sources.count)
        }
        guard !sources.isEmpty, !destinations.isEmpty else {
            return RunSubtitle.text(sourceCount: sources.count, driveCount: destinations.count,
                                    newFoldersPerDrive: [], isRunning: false)
        }
        if isShootDayMissing {
            return RunSubtitle.text(sourceCount: sources.count, driveCount: destinations.count,
                                    newFoldersPerDrive: [], isRunning: false, dayMissing: true)
        }
        let options = subtitleOptions
        let perDrive = destinations.map { destination in
            RunSubtitle.newFolderCount(
                in: FolderTreeBuilder.lines(for: destination, sources: sources, options: options))
        }
        let sentence = RunSubtitle.text(sourceCount: sources.count, driveCount: destinations.count,
                                        newFoldersPerDrive: perDrive, isRunning: false,
                                        forceRecopy: viewModel.config.forceRecopy,
                                        duplicatePolicy: viewModel.config.duplicatePolicy)
        guard ShootDayStepper.usesShootDay(options.preset), let notice = viewModel.shootDayNotice() else { return sentence }
        return notice + " · " + sentence
    }

    /// Run would drop the day's folder level: the film uses `{day}` and none is set.
    var isShootDayMissing: Bool {
        ShootDayStepper.isDayMissing(previewOrganizationPreset, day: viewModel.effectiveShootDay())
    }

    private var overviewRowLayout: some View {
        let flow = sourceDriveNodesAndTotal()
        return HStack(alignment: .top, spacing: 12) {
            SourceListView(
                sources: Binding(
                    get: { viewModel.sourcePaths },
                    set: { viewModel.sourcePaths = $0 }
                ),
                refreshToken: driveRefreshCounter,
                forcedRefreshToken: forcedRefreshCounter,
                sourceSizes: previewInfo.sourceSizes,
                sourceItemCounts: previewInfo.sourceItemCounts,
                isLoading: previewInfo.isLoading,
                isTourHighlighted: appState.activeTourTargetId == "sourcePanel",
                showsTitle: false,
                headerView: AnyView(
                    FCCardHeader(title: "COPY FROM", dot: FilmCanTheme.brandYellow)
                ),
                footerView: sourcePreviewFooter,
                mediaKind: { viewModel.mediaKind(for: $0) },
                setMediaKind: { viewModel.setMediaKind($1, for: $0) },
                genericRollName: { path in
                    guard viewModel.isGenericSource(path) else { return nil }
                    let override = viewModel.rollNameOverride(for: path)
                    return viewModel.copyFolderContents && override == nil ? nil : (override ?? "")
                },
                setGenericRollName: { viewModel.setRollNameOverride($1, for: $0) },
                genericCardWarning: viewModel.genericCardWarning,
                resolveGenericCardWarning: { accept in
                    if accept { viewModel.acceptGenericCardWarning() } else { viewModel.dismissGenericCardWarning() }
                },
                cardSignature: { viewModel.detectedCard(for: $0) },
                rollNamePreview: { viewModel.rollNamePreview(for: $0) },
                setCardRole: { viewModel.setCardRole($1, for: $0) },
                isIncluded: { viewModel.isSourceIncluded($0) },
                setIncluded: { viewModel.setSourcesIncluded($0, $1) },
                isSelectionLocked: transferViewModel.isTransferActive(for: viewModel.config.id),
                runningSources: run.currentSources,
                healthNotices: run.sourceNotices(for: viewModel.config.id),
                requiredDestinations: viewModel.includedDestinationPaths
            )
            .frame(maxWidth: .infinity)
            .tourAnchor("sourcePanel")
            
            Color.clear
                .frame(width: 60)
                .anchorPreference(key: DriveAnchorPreferenceKey.self, value: .bounds) { bounds in
                    DriveAnchorData(flowFrame: bounds)
                }
            
            let verifyEnabled = viewModel.engineOptions.customVerifyEnabled

            DestinationListView(
                destinations: Binding(
                    get: { viewModel.destinations },
                    set: { viewModel.destinations = $0 }
                ),
                transferViewModel: transferViewModel,
                run: run,
                progress: run.progress,
                refreshToken: driveRefreshCounter,
                showsTitle: false,
                headerView: AnyView(
                    FCCardHeader(title: "SAVE TO", dot: FilmCanTheme.brandYellow)
                ),
                footerView: nil,
                isTourHighlighted: appState.activeTourTargetId == "destinationPanel",
                requiredBytes: includedRequiredBytes,
                heldBytes: viewModel.config.forceRecopy ? [:] : storedCopyCredit,
                recopiesAll: viewModel.config.forceRecopy,
                organizationPreset: previewOrganizationPreset,
                sourcePaths: viewModel.includedSourcePaths,
                mediaKind: { viewModel.mediaKind(for: $0) },
                rollName: { viewModel.assignedRollName(for: $0) },
                folderDate: viewModel.previewFolderDate,
                shootMetadata: previewShootMetadata,
                copyFolderContents: viewModel.copyFolderContents,
                configId: viewModel.config.id,
                postVerifyEnabled: verifyEnabled,
                fulfilledDestinations: fulfilledDestinationsForCurrentConfig(),
                isIncluded: { viewModel.isDestinationIncluded($0) },
                setIncluded: { viewModel.setDestinationsIncluded($0, $1) }
            )
            .frame(maxWidth: .infinity)
            .tourAnchor("destinationPanel")
        }
        .tourAnchor("flowArea")
        .coordinateSpace(name: "FlowSpace")
        .overlayPreferenceValue(DriveAnchorPreferenceKey.self) { anchors in
            GeometryReader { geo in
                if let flowFrame = anchors.flowFrame {
                    let frame = geo[flowFrame]
                    let sourceCenters = anchors.sources.mapValues { geo[$0].midY - frame.minY }
                    let destinationCenters = anchors.destinations.mapValues { geo[$0].midY - frame.minY }
                    FlowLinkView(
                        sources: flow.nodes,
                        destinations: destinationDriveNodes(),
                        totalBytes: flow.totalBytes,
                        destinationStoredDrives: anchors.storedDrives,
                        sourceCenters: sourceCenters,
                        destinationCenters: destinationCenters
                    )
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                }
            }
        }
    }

    private var overviewColumnLayout: some View {
        VStack(alignment: .leading, spacing: 12) {
            SourceListView(
                sources: Binding(
                    get: { viewModel.sourcePaths },
                    set: { viewModel.sourcePaths = $0 }
                ),
                refreshToken: driveRefreshCounter,
                forcedRefreshToken: forcedRefreshCounter,
                sourceSizes: previewInfo.sourceSizes,
                sourceItemCounts: previewInfo.sourceItemCounts,
                isLoading: previewInfo.isLoading,
                isTourHighlighted: appState.activeTourTargetId == "sourcePanel",
                showsTitle: false,
                headerView: AnyView(
                    FCCardHeader(title: "COPY FROM", dot: FilmCanTheme.brandYellow)
                ),
                footerView: sourcePreviewFooter,
                mediaKind: { viewModel.mediaKind(for: $0) },
                setMediaKind: { viewModel.setMediaKind($1, for: $0) },
                genericRollName: { path in
                    guard viewModel.isGenericSource(path) else { return nil }
                    let override = viewModel.rollNameOverride(for: path)
                    return viewModel.copyFolderContents && override == nil ? nil : (override ?? "")
                },
                setGenericRollName: { viewModel.setRollNameOverride($1, for: $0) },
                genericCardWarning: viewModel.genericCardWarning,
                resolveGenericCardWarning: { accept in
                    if accept { viewModel.acceptGenericCardWarning() } else { viewModel.dismissGenericCardWarning() }
                },
                cardSignature: { viewModel.detectedCard(for: $0) },
                rollNamePreview: { viewModel.rollNamePreview(for: $0) },
                setCardRole: { viewModel.setCardRole($1, for: $0) },
                isIncluded: { viewModel.isSourceIncluded($0) },
                setIncluded: { viewModel.setSourcesIncluded($0, $1) },
                isSelectionLocked: transferViewModel.isTransferActive(for: viewModel.config.id),
                runningSources: run.currentSources,
                healthNotices: run.sourceNotices(for: viewModel.config.id),
                requiredDestinations: viewModel.includedDestinationPaths
            )
            .frame(maxWidth: .infinity)
            .tourAnchor("sourcePanel")
            
            HStack {
                Spacer()
                Image(systemName: "arrow.down")
                    .font(.title3)
                    .foregroundColor(.secondary)
                Spacer()
            }
            
            let verifyEnabled = viewModel.engineOptions.customVerifyEnabled

            DestinationListView(
                destinations: Binding(
                    get: { viewModel.destinations },
                    set: { viewModel.destinations = $0 }
                ),
                transferViewModel: transferViewModel,
                run: run,
                progress: run.progress,
                refreshToken: driveRefreshCounter,
                showsTitle: false,
                headerView: AnyView(
                    FCCardHeader(title: "SAVE TO", dot: FilmCanTheme.brandYellow)
                ),
                footerView: nil,
                isTourHighlighted: appState.activeTourTargetId == "destinationPanel",
                requiredBytes: includedRequiredBytes,
                heldBytes: viewModel.config.forceRecopy ? [:] : storedCopyCredit,
                recopiesAll: viewModel.config.forceRecopy,
                organizationPreset: previewOrganizationPreset,
                sourcePaths: viewModel.includedSourcePaths,
                mediaKind: { viewModel.mediaKind(for: $0) },
                rollName: { viewModel.assignedRollName(for: $0) },
                folderDate: viewModel.previewFolderDate,
                shootMetadata: previewShootMetadata,
                copyFolderContents: viewModel.copyFolderContents,
                configId: viewModel.config.id,
                postVerifyEnabled: verifyEnabled,
                fulfilledDestinations: fulfilledDestinationsForCurrentConfig(),
                isIncluded: { viewModel.isDestinationIncluded($0) },
                setIncluded: { viewModel.setDestinationsIncluded($0, $1) }
            )
            .frame(maxWidth: .infinity)
            .tourAnchor("destinationPanel")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Bytes the checked sources need on each checked destination.
    private var includedRequiredBytes: Int64 { previewInfo.totalBytes }

    /// Per-card sizes cover every listed source; the totals only the checked ones.
    @discardableResult
    /// Returns the bytes to copy.
    func refreshPreview(bypassCache: Bool = false) -> Task<Int64, Never> {
        let sources = viewModel.sourcePaths
        let included = viewModel.includedSourcePaths
        let preset = previewOrganizationPreset
        previewInfo.isLoading = true

        return Task.detached(priority: .utility) {
            var (bytes, files, folders, sizes, itemCounts) = PreviewCalculator.calculateTotalsAndSizes(for: sources, preset: preset, bypassCache: bypassCache)
            if included.count != sources.count {
                (bytes, files, folders, _, _) = PreviewCalculator.calculateTotalsAndSizes(for: included, preset: preset)
            }
            let total = bytes
            await MainActor.run {
                // Another refresh started meanwhile with other cards or filters.
                guard viewModel.sourcePaths == sources, viewModel.includedSourcePaths == included,
                      PreviewCalculator.filters(of: previewOrganizationPreset)
                        == PreviewCalculator.filters(of: preset) else { return }
                previewInfo.totalBytes = bytes
                previewInfo.fileCount = files
                previewInfo.folderCount = folders
                previewInfo.sourceSizes = sizes
                previewInfo.sourceItemCounts = itemCounts
                previewInfo.isLoading = false
                refreshCatalogCredit()
            }
            return total
        }
    }

    /// What the drives already hold of this job.
    var storedCopyCredit: [String: Int64] {
        DestinationSpaceCheck.credit(manifest: manifestHeldBytes,
                                     partial: transferViewModel.partialHeldBytes(for: viewModel.config.id),
                                     catalog: catalogHeldBytes)
    }

    /// Where the next run will place each source: the same preset, shoot tokens, day,
    /// roll names and copy mode the folder preview and the run use.
    var runPlacement: DestinationSpaceCheck.RunPlacement {
        let sources = viewModel.includedSourcePaths
        var names: [String: String] = [:]
        for path in sources {
            if let name = viewModel.assignedRollName(for: path) { names[path] = name }
        }
        return DestinationSpaceCheck.RunPlacement(
            preset: previewOrganizationPreset,
            copyFolderContents: viewModel.config.copyFolderContents,
            date: Date(),
            metadata: previewShootMetadata,
            mediaKinds: Dictionary(uniqueKeysWithValues: sources.map { ($0, viewModel.mediaKind(for: $0)) }),
            rollNames: names)
    }

    /// Recomputes `catalogHeldBytes` off the main thread (clip keys and checksum lists
    /// read the drives): the Catalog's whole cards, or the files the checksum list on
    /// each destination already proves. Unknown until it returns: the bar then asks for
    /// the whole job.
    func refreshCatalogCredit() {
        let sources = viewModel.includedSourcePaths
        let destinations = viewModel.destinations
        let sizes = previewInfo.sourceSizes
        let movie = CardFacts.Movie(
            config: viewModel.config, id: viewModel.config.id, name: viewModel.config.name,
            assignments: RollNumberingStore.shared.state(for: viewModel.config.id).assignments)
        let listed = viewModel.sourcePaths
        let rolls = MediaCatalogStore.shared.rolls
        // The 6 s drive tick calls this: no checksum-list reads on drives a run is
        // writing to. The bar shows live progress then; the credit is kept as it was.
        let readsManifests = !transferViewModel.isTransferring
            && !transferViewModel.isTransferActive(for: viewModel.config.id)
        func isCurrent() -> Bool {
            viewModel.includedSourcePaths == sources && viewModel.destinations == destinations
        }
        catalogCreditTask?.cancel()
        catalogCreditTask = Task { @MainActor in
            let (clips, facts) = await Task.detached(priority: .utility) {
                var clips: [String: [String]] = [:]
                if !rolls.isEmpty {
                    for path in sources { clips[path] = CardFingerprint.keys(forSource: path) }
                }
                var facts = CardFacts.read(movie, sources: sources, clips: clips, rolls: rolls)
                facts.kinds = FilmDriveDetector.runMediaKinds(film: movie.config, sources: listed)
                return (clips, facts)
            }.value
            guard !Task.isCancelled, isCurrent() else { return }
            if viewModel.cardFacts != facts { viewModel.cardFacts = facts }
            // With the names and the day these cards get.
            let asOfNow = runPlacement
            let (held, continued, manifest) = await Task.detached(priority: .utility) {
                () -> ([String: Int64], Date?, [String: Int64]?) in
                var placement = asOfNow
                var continued: Date?
                if readsManifests, !rolls.isEmpty,
                   case .continueAt(let date, _) = EarlierFolderContinuation.decide(
                    sources: sources, destinations: destinations, rolls: rolls,
                    placement: asOfNow, now: asOfNow.date, clipKeys: { clips[$0] ?? [] }) {
                    placement.date = date
                    continued = date
                }
                var held: [String: Int64] = [:]
                if !rolls.isEmpty {
                    let cards = sources.map { path in
                        DestinationSpaceCheck.CardToCredit(
                            path: path, bytes: sizes[path] ?? 0, clipKeys: clips[path] ?? [],
                            mediaKind: placement.mediaKinds[path] ?? .camera)
                    }
                    held = DestinationSpaceCheck.catalogHeld(
                        cards: cards, destinations: destinations, rolls: rolls,
                        volumeUUID: { DriveUtilities.volumeUUID(for: $0) },
                        folderExists: { FileManager.default.fileExists(atPath: $0) },
                        plannedFolder: placement.rollFolder)
                }
                return (held, continued, readsManifests ? DestinationSpaceCheck.manifestHeld(
                    sources: sources, destinations: destinations, placement: placement) : nil)
            }.value
            // A newer refresh started meanwhile with other inputs: drop this one.
            guard !Task.isCancelled, isCurrent() else { return }
            catalogHeldBytes = held
            if readsManifests, viewModel.continuedFolderDate != continued { viewModel.continuedFolderDate = continued }
            manifestHeldBytes = manifest
        }
    }

    private func sourceDriveNodesAndTotal() -> (nodes: [FlowLinkView.FlowNode], totalBytes: Int64) {
        PerfSignpost.region("sourceDriveNodes") {
            var sizes: [String: Int64] = [:]
            var names: [String: String] = [:]
            var totals: [String: Int64] = [:]
            var available: [String: Int64] = [:]
            var order: [String] = []
            for source in viewModel.includedSourcePaths {
                let cached = DriveInfoCache.shared.info(for: source)
                let summary = cached.summary
                if sizes[summary.id] == nil {
                    order.append(summary.id)
                    sizes[summary.id] = 0
                    names[summary.id] = summary.name
                    if transferViewModel.isTransferActive(for: viewModel.config.id),
                       let snapshot = run.driveCapacitySnapshot[summary.id] {
                        totals[summary.id] = snapshot.totalBytes ?? 0
                        available[summary.id] = snapshot.availableBytes ?? 0
                    } else {
                        totals[summary.id] = cached.totalBytes ?? 0
                        available[summary.id] = cached.liveAvailableBytes ?? 0
                    }
                }
                // Green "to copy" amount must reflect the actual enumerated content
                // (excludes Trash, other files on the volume), not the whole-drive
                // used space. Fall back to drive-used only if content hasn't been
                // measured yet (e.g. preview still loading on a root volume).
                if let contentSize = previewInfo.sourceSizes[source] {
                    sizes[summary.id] = (sizes[summary.id] ?? 0) + contentSize
                } else if summary.isRoot,
                          (sizes[summary.id] ?? 0) == 0,
                          let total = totals[summary.id],
                          let avail = available[summary.id] {
                    sizes[summary.id] = max(total - avail, 0)
                }
            }
            let nodes = order.map { id in
                FlowLinkView.FlowNode(
                    id: id,
                    name: names[id] ?? L("Drive"),
                    sizeBytes: sizes[id] ?? 0,
                    totalBytes: totals[id],
                    availableBytes: available[id]
                )
            }
            let totalBytes = nodes.reduce(Int64(0)) { $0 + $1.sizeBytes }
            return (nodes, totalBytes)
        }
    }

    private func destinationDriveNodes() -> [FlowLinkView.FlowNode] {
        PerfSignpost.region("destinationDriveNodes") {
            var available: [String: Int64] = [:]
            var totals: [String: Int64] = [:]
            var names: [String: String] = [:]
            var held: [String: Int64] = [:]
            var order: [String] = []
            // Same credit as the Save To bar: a stopped run's verified part, or a card
            // the Catalog shows there. Force Recopy needs everything again.
            let credit = viewModel.config.forceRecopy ? [:] : storedCopyCredit
            var places: [String: Int64] = [:]
            for destination in viewModel.includedDestinationPaths {
                let cached = DriveInfoCache.shared.info(for: destination)
                let summary = cached.summary
                let need = DestinationSpaceCheck.DriveNeed(requiredBytes: includedRequiredBytes, held: [credit[destination] ?? 0])
                held[summary.id, default: 0] += need.held
                places[summary.id, default: 0] += 1
                if available[summary.id] == nil {
                    order.append(summary.id)
                    if transferViewModel.isTransferActive(for: viewModel.config.id),
                       let snapshot = run.driveCapacitySnapshot[summary.id] {
                        totals[summary.id] = snapshot.totalBytes ?? 0
                        available[summary.id] = snapshot.availableBytes ?? 0
                    } else {
                        totals[summary.id] = cached.totalBytes ?? 0
                        available[summary.id] = cached.liveAvailableBytes ?? 0
                    }
                    names[summary.id] = summary.name
                }
            }
            return order.map { id in
                FlowLinkView.FlowNode(
                    id: id,
                    name: names[id] ?? L("Drive"),
                    sizeBytes: 0,
                    totalBytes: totals[id],
                    availableBytes: available[id] ?? 0,
                    heldBytes: held[id] ?? 0,
                    copies: places[id] ?? 1
                )
            }
        }
    }

    private func fulfilledDestinationsForCurrentConfig() -> Set<String> {
        var fulfilled = viewModel.config.forceRecopy ? []
            : transferViewModel.destinationsHolding(previewInfo.totalBytes, for: viewModel.config.id)
        guard transferViewModel.isTransferActive(for: viewModel.config.id) else { return fulfilled }
        for result in run.results where result.success {
            fulfilled.insert(result.destination)
        }
        return fulfilled
    }
}
