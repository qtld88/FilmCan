import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct DestinationListView: View {
    @Binding var destinations: [String]
    @ObservedObject var transferViewModel: TransferViewModel
    /// This movie's own run (`runModel(for:)`): its bars, results and Stop buttons.
    @ObservedObject var run: TransferViewModel
    @ObservedObject var progress: TransferProgress
    @ObservedObject private var driveCache = DriveInfoCache.shared
    var refreshToken: Int = 0
    @State private var isDropTargeted: Bool = false
    @State private var dragPayload: String? = nil
    @State private var draggingDriveId: String? = nil
    @State private var draggingPath: String? = nil
    @State private var knownDestinations: Set<String> = []
    @State private var repairFailure: String? = nil
    @State private var repairRefusedOtherCard = false
    @State private var ejectErrorMessage: String? = nil
    var showsTitle: Bool = true
    var headerView: AnyView? = nil
    var footerView: AnyView? = nil
    var isTourHighlighted: Bool = false
    var requiredBytes: Int64 = 0
    /// Bytes of this job each destination already holds.
    var heldBytes: [String: Int64] = [:]
    @ObservedObject private var presence = PathPresence.shared
    /// “Force re-copy”: nothing counts as already there.
    var recopiesAll = false
    var organizationPreset: OrganizationPreset? = nil
    var sourcePaths: [String] = []
    /// Camera/Sound tag per source path, so the preview shows the Camera_Media /
    /// Sound_Media path the source will actually land in.
    var mediaKind: (String) -> SourceMediaKind = { _ in .camera }
    /// Roll folder given to a generic-named card (Untitled_01), shown in the folder tree.
    var rollName: (String) -> String? = { _ in nil }
    /// Date in the folder names: today, or the day of a copy going on after midnight.
    var folderDate = TodayClock.shared.today
    var shootMetadata: ShootMetadata = .empty
    var copyFolderContents: Bool = true
    var configId: UUID
    var postVerifyEnabled: Bool = false
    var fulfilledDestinations: Set<String> = []
    /// Checkbox per drive: unchecked drives stay listed, greyed, but get no copy.
    var isIncluded: (String) -> Bool = { _ in true }
    var setIncluded: (([String], Bool) -> Void)? = nil
    @ObservedObject private var todayClock = TodayClock.shared
    @State private var showExistingFolders = false
    @State private var openExistingTrees: Set<String> = []
    private var isActiveTransfer: Bool {
        transferViewModel.isTransferActive(for: configId)
    }
    
    var body: some View {
        let _ = refreshToken
        VStack(alignment: .leading, spacing: 8) {
            if showsTitle {
                Text("Save To")
                    .font(FCType.bodyStrong)
                    .foregroundColor(FilmCanTheme.textSecondary)
            }
            
            VStack(spacing: 8) {
                if let headerView {
                    headerView
                }
                if destinations.isEmpty {
                    // EMPTY STATE - Big and obvious
                    emptyDropZone
                } else {
                    // Grouped by drive
                    driveBlocks
                }

                if isActiveTransfer {
                    DriveFlushBanner(activeDests: progress.perDestProgress)
                } else if showsFailedDestRetryPanel {
                    failedDestRetryPanel
                }

                // Add button (always visible)
                if !destinations.isEmpty {
                    Button(action: addDestination) {
                        HStack {
                            Image(systemName: "plus.circle.fill")
                                .foregroundColor(FilmCanTheme.accentText)
                            Text("Add another destination")
                                .font(FCType.body)
                        }
                    }
                    .buttonStyle(.borderless)
                }

                if sharedTree, let first = treeDestinations.first {
                    let sharedLines = treeLines(for: first)
                    if MainScreenChrome.treeStartsCollapsed(sharedLines) {
                        // Nothing new to create: one line, the tree is a click away.
                        DisclosureGroup(isExpanded: $showExistingFolders) {
                            FolderTreePreview(lines: sharedLines)
                        } label: {
                            Text("Folders already on every drive")
                                .font(FCType.metaStrong)
                                .foregroundColor(FilmCanTheme.textSecondary)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Folders on every drive")
                                .font(FCType.metaStrong)
                                .foregroundColor(FilmCanTheme.textSecondary)
                            FolderTreePreview(lines: sharedLines)
                        }
                    }
                }
                
                if let footerView {
                    footerView
                }
            }
            .fcCardSurface(
                role: .data,
                strokeColor: isDropTargeted || isTourHighlighted ? FilmCanTheme.brandYellow : nil,
                lineWidth: isDropTargeted || isTourHighlighted ? 2 : FCStroke.hairline,
                dash: isDropTargeted ? [6, 4] : []
            )
            .shadow(color: isTourHighlighted ? FilmCanTheme.brandYellow.opacity(0.35) : .clear, radius: 10)
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers: providers)
            }
            .onAppear {
                knownDestinations = Set(destinations)
            }
            .onChange(of: destinations) { newValue in
                let updated = Set(newValue)
                let added = updated.subtracting(knownDestinations)
                if !added.isEmpty {
                    for path in added {
                        run.resetDestinationPresentation(for: path)
                    }
                }
                knownDestinations = updated
            }
            .alert("Couldn't eject drive", isPresented: Binding(
                get: { ejectErrorMessage != nil },
                set: { if !$0 { ejectErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { ejectErrorMessage = nil }
            } message: {
                Text((ejectErrorMessage ?? "").loc)
            }
        }
    }

    private var emptyDropZone: some View {
        VStack(spacing: 16) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 56))
                .foregroundColor(FilmCanTheme.accentText.opacity(isDropTargeted ? 1.0 : 0.6))
                .opacity(isDropTargeted ? 1.0 : 0.8)
                .scaleEffect(isDropTargeted ? 1.1 : 1.0)
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isDropTargeted)
            
            VStack(spacing: 4) {
                Text("Drop destination folder here")
                    .font(FCType.cardTitle)
                    .foregroundColor(FilmCanTheme.textPrimary)
                Text("or")
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
            }
            
            Button("Browse Folders…") {
                addDestination()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 160)
    }
    
    private var driveBlocks: some View {
        let summaries = driveSummaries(for: destinations)
        let fulfilled = fulfilledDestinationsForCurrentConfig()
        let numbers = MainScreenChrome.displayNumbers(for: summaries.map(\.id)) { id in
            summaries.first { $0.id == id }?.paths.contains { isIncluded($0.path) } ?? true
        }
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(summaries) { summary in
                let paths = summary.paths.map(\.path)
                let driveIncluded = paths.contains(where: isIncluded)
                // The last run's result alone is not enough: after a layout change the
                // files would go to folders that do not exist yet.
                let copied = paths.filter(isIncluded)
                let stored = copied.filter {
                    !isActiveTransfer && fulfilled.contains($0) && MainScreenChrome.treeStartsCollapsed(treeLines(for: $0))
                }
                let backupStoredOnDrive = !copied.isEmpty && stored.count == copied.count
                // After a Stop, only the part not yet verified there is still to copy;
                // a card the drive holds verified needs nothing.
                let need = DestinationSpaceCheck.DriveNeed(
                    requiredBytes: requiredBytes,
                    held: copied.map { stored.contains($0) ? requiredBytes : heldBytes[$0] ?? 0 })
                HStack(alignment: .center, spacing: 12) {
                    DriveIncludeColumn(
                        number: numbers[summary.id],
                        isIncluded: driveIncluded,
                        isLocked: isActiveTransfer,
                        setIncluded: setIncluded.map { set in { set(paths, $0) } })
                    VStack(alignment: .leading, spacing: 8) {
                        // The drive menu covers the header row, not only the shared-drive
                        // note under it (often empty, so right-click did nothing: QA G7).
                        VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: DriveUtilities.driveIconName(isExternal: summary.isExternal, style: .filled))
                                .foregroundColor(FilmCanTheme.textSecondary)
                                .frame(width: 18)
                            Text(driveIncluded ? summary.name : LF("%@ · Not included", String(describing: summary.name)))
                                .font(FCType.itemTitle)
                                .foregroundColor(FilmCanTheme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(summary.name)
                            Spacer()
                            if summary.isConnected, let first = summary.paths.first?.path {
                                EjectButton(path: first, onError: { ejectErrorMessage = $0 })
                            }
                        }
                        sharedDriveNote(paths: paths)
                        if RunSubtitle.joinsNextCopy(paths.filter(isIncluded), running: isActiveTransfer ? run.allDestinations : []) {
                            Text("Added during the copy: used from the next one")
                                .font(FCType.metaStrong)
                                .foregroundColor(FilmCanTheme.brandOrange)
                                .padding(.leading, 26)
                        }
                        }
                        .contentShape(Rectangle())
                        .contextMenu {
                            if summary.paths.count == 1, let only = summary.paths.first?.path {
                                Button("Choose a Folder on This Drive…") {
                                    chooseFolder(replacing: only)
                                }
                                .disabled(isActiveTransfer)
                                Divider()
                            }
                            Button("Remove drive from this movie") {
                                removeDriveGroup(summary.id)
                            }
                            .disabled(isActiveTransfer)
                            Button("Remove and eject drive from this movie") {
                                removeAndEjectDriveGroup(summary.id, paths: summary.paths)
                            }
                            .disabled(isActiveTransfer)
                            Button("Eject drive") {
                                ejectDriveGroup(paths: summary.paths)
                            }
                        }
                    
                        if summary.isConnected {
                            destinationCapacityBlock(
                                summary: summary,
                                requiredBytes: need.toCopy,
                                heldBytes: need.held
                            )
                            .padding(.leading, 26)
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(summary.paths) { destination in
                                    destinationPathRow(destination: destination, isExternal: summary.isExternal,
                                                       sharesDrive: summary.paths.count > 1)
                                }
                            }
                            .padding(.leading, 26)

                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(summary.paths) { destination in
                                    destinationPathRow(destination: destination, isExternal: summary.isExternal,
                                                       sharesDrive: summary.paths.count > 1)
                                }
                                Text(summary.connectionMessage.loc)
                                    .font(FCType.meta)
                                    .foregroundColor(FilmCanTheme.dangerText)
                            }
                            .padding(.leading, 26)
                        }
                    }
                    .opacity(driveIncluded ? 1 : FCDrive.notIncludedOpacity)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: FCRadius.inner)
                        .fill(FilmCanTheme.card)
                        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: FCRadius.inner)
                        .stroke(FilmCanTheme.cardStroke, lineWidth: 1)
                )
                .cornerRadius(FCRadius.inner)
                .anchorPreference(key: DriveAnchorPreferenceKey.self, value: .bounds) { bounds in
                    DriveAnchorData(destinations: [summary.id: bounds],
                                    storedDrives: backupStoredOnDrive ? [summary.id] : [])
                }
                .onDrag {
                    let payload = "drive:\(summary.id)"
                    dragPayload = payload
                    draggingDriveId = summary.id
                    return NSItemProvider(object: payload as NSString)
                }
                .onDrop(
                    of: [.text],
                    delegate: DriveDropDelegate(
                        targetId: summary.id,
                        draggingId: $draggingDriveId,
                        moveAction: { fromId, toId in
                            withAnimation(.easeInOut(duration: 0.15)) {
                                moveDriveGroup(fromId: fromId, toId: toId)
                            }
                        }
                    )
                )
            }
        }
    }

    private func destinationPathRow(destination: DestinationPath, isExternal: Bool,
                                    sharesDrive: Bool = false) -> some View {
        let icon = DriveUtilities.iconName(
            isExternal: isExternal,
            isRoot: destination.isRoot,
            isDirectory: true,
            style: .filled,
            treatExternalAsDrive: false,
            treatRootAsDrive: true
        )
        let displayPaths = destinationDisplayPaths(destinationRoot: destination.path)
        let presentation = run.destinationPresentation(
            for: destination.path,
            configId: configId,
            progress: progress
        )
        let rootLabel = destinationRootLabel(destination.path)
        let isFanOutActive = !progress.perDestProgress.isEmpty
        let showProgress = presentation.shouldShowInfo && !isFanOutActive
        let status = presentation.status
        let progressLabelWidth: CGFloat = 120
        let percentLabelWidth: CGFloat = 42
        // A row on a shared drive always shows: it carries that destination's own
        // checkbox and name, so each place a run writes to is visible and choosable.
        let rowHasContent = sharesDrive || !destination.isRoot || treeSources.isEmpty || showProgress
            || (!sharedTree && isIncluded(destination.path))
        let pathIncluded = isIncluded(destination.path)
        return VStack(alignment: .leading, spacing: 6) {
            if rowHasContent || status != .pending {
            HStack(spacing: 10) {
                placeCheckbox(path: destination.path, shown: sharesDrive)
                statusOrDriveIcon(status: status, systemIcon: icon)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 4) {
                    placeTitle(destination: destination, sharesDrive: sharesDrive)
                    if treeSources.isEmpty {
                        Text("→ \(rootLabel)")
                            .font(FCType.meta)
                            .foregroundColor(FilmCanTheme.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else if !sharedTree, isIncluded(destination.path) {
                        let lines = treeLines(for: destination.path)
                        if MainScreenChrome.treeStartsCollapsed(lines) {
                            // Same rule as the shared tree: nothing new here, one line.
                            DisclosureGroup(isExpanded: Binding(
                                get: { openExistingTrees.contains(destination.path) },
                                set: { open in
                                    if open { openExistingTrees.insert(destination.path) }
                                    else { openExistingTrees.remove(destination.path) }
                                })) {
                                FolderTreePreview(lines: lines)
                            } label: {
                                Text("Folders already on this drive")
                                    .font(FCType.metaStrong)
                                    .foregroundColor(FilmCanTheme.textSecondary)
                            }
                        } else if let twin = sameFoldersDestination(as: destination.path) {
                            let open = openExistingTrees.contains(destination.path)
                            let newCount = lines.filter(\.isNew).count
                            if open { FolderTreePreview(lines: lines) }
                            Button {
                                if open { openExistingTrees.remove(destination.path) }
                                else { openExistingTrees.insert(destination.path) }
                            } label: {
                                Label(LF("Same folders as %@ · %@ new", (twin as NSString).lastPathComponent, String(describing: newCount)),
                                      systemImage: open ? "chevron.down" : "chevron.right")
                                    .font(FCType.metaStrong)
                                    .foregroundColor(FilmCanTheme.textSecondary)
                            }
                            .buttonStyle(.borderless)
                        } else {
                            let open = openExistingTrees.contains(destination.path)
                            let compact = MainScreenChrome.newBranches(lines)
                            FolderTreePreview(lines: open || compact.hidden == 0 ? lines : compact.lines)
                            if compact.hidden > 0 {
                                Button {
                                    if open { openExistingTrees.remove(destination.path) }
                                    else { openExistingTrees.insert(destination.path) }
                                } label: {
                                    Label(open ? L("Show only the new folders")
                                                : LFPlural(compact.hidden, "%lld folder already there", "%lld folders already there"),
                                          systemImage: open ? "chevron.down" : "chevron.right")
                                        .font(FCType.metaStrong)
                                        .foregroundColor(FilmCanTheme.textSecondary)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                    ForEach(displayPaths) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            if showProgress {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 8) {
                                        Text(copyLabelText(for: destination.path, source: item.source))
                                            .font(FCType.metaStrong)
                                            .foregroundColor(FilmCanTheme.textSecondary)
                                            .lineLimit(1)
                                            .frame(width: progressLabelWidth, alignment: .leading)
                                        ProgressView(value: progressValue(
                                            for: destination.path,
                                            source: item.source
                                        ))
                                        .progressViewStyle(ThickLinearProgressStyle(
                                            height: 6,
                                            fill: progressTintColor(for: status)
                                        ))
                                        .frame(maxWidth: .infinity)

                                        let percentText = progressPercentText(
                                            for: destination.path,
                                            source: item.source
                                        )
                                        Text(percentText ?? "")
                                            .font(FCType.metaStrong)
                                            .foregroundColor(FilmCanTheme.textSecondary)
                                            .frame(width: percentLabelWidth, alignment: .trailing)
                                            .opacity(percentText == nil ? 0 : 1)
                                    }

                                    if shouldShowVerificationRow(
                                        for: destination.path,
                                        source: item.source,
                                        showProgress: showProgress
                                    ) {
                                        HStack(spacing: 8) {
                                            Text(verificationLabelText(for: destination.path, source: item.source))
                                                .font(FCType.metaStrong)
                                                .foregroundColor(FilmCanTheme.textSecondary)
                                                .lineLimit(1)
                                                .frame(width: progressLabelWidth, alignment: .leading)
                                            ProgressView(value: verificationProgressValue(
                                                for: destination.path,
                                                source: item.source,
                                                showProgress: showProgress
                                            ))
                                                .progressViewStyle(ThickLinearProgressStyle(
                                                    height: 6,
                                                    fill: FilmCanTheme.brandBlue
                                                ))
                                                .frame(maxWidth: .infinity)

                                            let verifyPercent = verificationPercentText(
                                                for: destination.path,
                                                source: item.source,
                                                showProgress: showProgress
                                            )
                                            Text(verifyPercent ?? "")
                                                .font(FCType.metaStrong)
                                                .foregroundColor(FilmCanTheme.textSecondary)
                                                .frame(width: percentLabelWidth, alignment: .trailing)
                                                .opacity(verifyPercent == nil ? 0 : 1)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                
                Spacer()
            }
            }

            if let caption = run.lastBackupCaption(for: destination.path, configId: configId) {
                Text(caption)
                    .font(FCType.metaStrong)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .padding(.leading, 28)
            }

            if isFanOutActive {
                if !run.hidesFinishedRow(for: destination.path, configId: configId),
                   let destProg = progress.perDestProgress.sharedTimingRow(for: destination.path) {
                    InlineFanOutProgress(progress: destProg, showPill: true,
                                         multiDestination: progress.perDestProgress.count > 1)
                        .padding(.leading, 28)
                    resultNotes(presentation).padding(.leading, 28)
                }
            } else if showProgress {
                transferInfoRow(for: destination.path, presentation: presentation)
                    .padding(.leading, 28)
            }
        }
        .opacity(sharesDrive && !pathIncluded ? FCDrive.notIncludedOpacity : 1)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Choose a Folder on This Drive…") {
                chooseFolder(replacing: destination.path)
            }
            .disabled(isActiveTransfer)
            Divider()
            Button("Remove destination from this movie") {
                removeDestination(destination.path)
            }
            .disabled(isActiveTransfer)
            Button("Remove and eject destination from this movie") {
                removeAndEjectDestination(destination.path)
            }
            .disabled(isActiveTransfer)
        }
        .overlay(
            dragPayload == "path:\(destination.path)" ?
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.accentColor, lineWidth: 2)
                : nil
        )
        .onDrag {
            let payload = "path:\(destination.path)"
            dragPayload = payload
            draggingPath = destination.path
            return NSItemProvider(object: payload as NSString)
        }
        .onDrop(
            of: [.text],
            delegate: PathDropDelegate(
                targetPath: destination.path,
                draggingPath: $draggingPath,
                moveAction: { fromPath, toPath in
                    withAnimation(.easeInOut(duration: 0.15)) {
                        movePath(fromPath: fromPath, toPath: toPath)
                    }
                }
            )
        )
    }

    private var treeSources: [FolderTreeBuilder.Source] {
        sourcePaths.map { path in
            let isFolder = presence.kind(path) ?? .folder == .folder
            return FolderTreeBuilder.Source(path: path, isDirectory: isFolder, kind: mediaKind(path),
                                            rollName: isFolder ? rollName(path) : nil)
        }
    }

    private var treeOptions: FolderTreeBuilder.Options {
        var o = FolderTreeBuilder.Options()
        o.preset = organizationPreset
        o.organizationActive = organizationPreset.map {
            $0.useFolderTemplate && !FolderTreeBuilder.isBlank($0.folderTemplate)
        } ?? false
        o.copyContents = copyFolderContents
        o.date = folderDate
        o.metadata = shootMetadata
        o.mediaIndexPreset = organizationPreset
        o.pathExists = { [presence] in presence.exists($0) }
        return o
    }

    private func treeLines(for destination: String) -> [FolderTreeLine] {
        FolderTreeBuilder.lines(for: destination, sources: treeSources, options: treeOptions)
    }

    /// Destinations that will receive the copy (unchecked drives get none).
    private var treeDestinations: [String] {
        let included = destinations.filter(isIncluded)
        return included.isEmpty ? destinations : included
    }

    /// An earlier destination whose tree has the same folders (only the "new" marks
    /// differ): this one's tree is then folded into one line pointing at it.
    private func sameFoldersDestination(as path: String) -> String? {
        let shape = treeLines(for: path).map { "\($0.depth)/\($0.name)" }
        for other in treeDestinations {
            if other == path { return nil }
            if treeLines(for: other).map({ "\($0.depth)/\($0.name)" }) == shape { return other }
        }
        return nil
    }

    /// One tree stands for every destination unless they would differ (a folder that
    /// exists on one drive only changes the "new" highlight).
    private var sharedTree: Bool {
        guard !treeSources.isEmpty, let first = treeDestinations.first else { return false }
        let reference = treeLines(for: first)
        return treeDestinations.dropFirst().allSatisfy { treeLines(for: $0) == reference }
    }

    /// Own checkbox for one place on a drive that holds several destinations.
    @ViewBuilder
    private func placeCheckbox(path: String, shown: Bool) -> some View {
        if shown, let setIncluded {
            let included = isIncluded(path)
            Toggle("", isOn: Binding(get: { included }, set: { setIncluded([path], $0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(isActiveTransfer)
                .help(included
                      ? "Copied here — uncheck to skip only this folder on the drive"
                      : "Not included — check to also copy here")
        }
    }

    /// Name of a destination row: the folder's name, or "Top of the drive" for the
    /// drive itself when it shares the card with folders on it.
    @ViewBuilder
    private func placeTitle(destination: DestinationPath, sharesDrive: Bool) -> some View {
        let skipped = sharesDrive && !isIncluded(destination.path)
        let name: String? = destination.isRoot
            ? (sharesDrive ? L("Top of the drive") : nil)
            : (destination.path as NSString).lastPathComponent
        if let name {
            Text(skipped ? LF("%@ · Not included", String(describing: name)) : name)
                .font(FCType.bodyStrong)
                .foregroundColor(FilmCanTheme.textPrimary)
                .lineLimit(1)
        }
    }

    /// Several destinations on one drive share a card; say so, or a run writes to
    /// places nobody expected. Empty for a drive with a single destination.
    @ViewBuilder
    private func sharedDriveNote(paths: [String]) -> some View {
        if paths.count > 1 {
            let included = paths.filter { isIncluded($0) }.count
            Text(Self.placesOnDriveText(included: included, total: paths.count))
                .font(FCType.metaStrong)
                .foregroundColor(FilmCanTheme.brandOrange)
                .padding(.leading, 26)
        }
    }

    /// Note on a drive card that holds several destinations, e.g. "Copies to 2 folders
    /// on this drive". Each folder gets the whole backup, so it also needs the space.
    static func placesOnDriveText(included: Int, total: Int) -> String {
        if included == total {
            return LF("Copies to %@ folders on this drive — each gets the full backup", String(describing: total))
        }
        if included == 0 {
            return LF("%@ folders on this drive, none checked", String(describing: total))
        }
        return LF("Copies to %@ of %@ folders on this drive", String(describing: included), String(describing: total))
    }

    private func destinationRootLabel(_ path: String) -> String {
        let trimmed = displayPath(path).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.isEmpty ? "/" : trimmed + "/"
    }

    private func displayPath(_ path: String) -> String {
        let volumesPrefix = "/Volumes/"
        guard path.hasPrefix(volumesPrefix) else { return path }
        let rest = String(path.dropFirst(volumesPrefix.count))
        return "/" + rest
    }

    private struct DestinationDisplayPath: Identifiable {
        let id: String
        let source: String
        let path: String
    }

    private func destinationDisplayPaths(destinationRoot: String) -> [DestinationDisplayPath] {
        guard !sourcePaths.isEmpty else {
            return [DestinationDisplayPath(id: destinationRoot, source: "", path: displayPath(destinationRoot))]
        }
        var paths: [DestinationDisplayPath] = []
        paths.reserveCapacity(sourcePaths.count)
        for (index, source) in sourcePaths.enumerated() {
            let finalPath = resolveDestinationPath(
                destinationRoot: destinationRoot,
                sourcePath: source,
                counter: index + 1
            )
            let display = displayPath(finalPath)
            let id = destinationRoot + "||" + source
            paths.append(DestinationDisplayPath(id: id, source: source, path: display))
        }
        return paths
    }

    private func resolveDestinationPath(
        destinationRoot: String,
        sourcePath: String,
        counter: Int
    ) -> String {
        if let preset = organizationPreset {
            let resolved = OrganizationTemplate.resolve(
                preset: preset,
                sourcePath: sourcePath,
                destinationRoot: destinationRoot,
                counter: counter,
                date: folderDate,
                metadata: shootMetadata,
                mediaKind: mediaKind(sourcePath)
            )
            let base: String
            if resolved.folderPath.isEmpty {
                base = destinationRoot
            } else {
                base = (destinationRoot as NSString).appendingPathComponent(resolved.folderPath)
            }
            if copyFolderContents {
                return base
            }
            return (base as NSString).appendingPathComponent(resolved.renamedItem)
        }
        let name = (sourcePath as NSString).lastPathComponent
        if copyFolderContents {
            return destinationRoot
        }
        return (destinationRoot as NSString).appendingPathComponent(name)
    }

    /// Shown after Stop. While copied files are still being checked, says how many.
    static func stoppingMessage(pendingVerifyFiles: Int, destinationCount: Int) -> String {
        if pendingVerifyFiles > 0 {
            return LF("Checking %@ before stopping…", UIStrings.files(pendingVerifyFiles))
        }
        return destinationCount > 1 ? L("Stopping the backups properly…") : L("Stopping the backup properly…")
    }

    /// Shown only when a repair is possible: a destination of THIS movie's last run
    /// failed (not stopped by the user) and another one of the same run succeeded.
    private var showsFailedDestRetryPanel: Bool {
        guard run.lastRunConfigId == configId else { return false }
        let results = latestFanOutDestResults
        return results.contains(where: { $0.success })
            && results.contains(where: { !$0.success && $0.failureReason != .userCancel })
    }

    private var failedDestRetryPanel: some View {
        FailedDestRetryPanel(
            results: latestFanOutDestResults,
            repair: run.repair,
            onStop: { transferViewModel.stopRepair(for: configId) },
            cardIsMounted: { await transferViewModel.runCardIsMounted(for: configId) },
            onRepair: { failed, sibling, choice in
                Task { @MainActor in
                    let repaired = await transferViewModel.repairFailedDest(failed: failed, sibling: sibling, choice: choice,
                                                                            of: configId)
                    // Nil: the user stopped it.
                    if !repaired, let problem = transferViewModel.runModel(for: configId).repairProblem {
                        var otherCard = false
                        if choice == .fromSource {
                            otherCard = !(await transferViewModel.runCardIsMounted(for: configId))
                        }
                        repairRefusedOtherCard = otherCard
                        repairFailure = problem
                    }
                }
            }
        )
        .padding(.top, 4)
        .alert(
            "Repair did not finish",
            isPresented: Binding(
                get: { repairFailure != nil },
                set: { if !$0 { repairFailure = nil } }
            )
        ) {
            Button("OK", role: .cancel) { repairFailure = nil }
        } message: {
            if repairRefusedOtherCard {
                Text(L("The card in the reader is not the one this backup copied, or its files changed. Insert the right card, or repair from the other drive."))
            } else {
                Text(repairFailure ?? "")
            }
        }
    }

    /// Per-destination results of the last run (`results` is reset at each run start).
    private var latestFanOutDestResults: [DestResult] {
        Self.runDestResults(run.results)
    }

    /// Every pass of the run, not only the last one: sequential copy runs one pass per
    /// destination with its own start/end times, so grouping by time kept only the
    /// last drive and the Retry panel never had a sibling to repair from.
    static func runDestResults(_ results: [TransferResult]) -> [DestResult] {
        var order: [String] = []
        var byPath: [String: DestResult] = [:]
        for dr in results.flatMap(\.destinationResults) {
            if byPath[dr.destinationPath] == nil { order.append(dr.destinationPath) }
            byPath[dr.destinationPath] = dr
        }
        return order.compactMap { byPath[$0] }
    }

    private func destinationCapacityBlock(
        summary: DriveSummary,
        requiredBytes: Int64,
        heldBytes: Int64
    ) -> some View {
        let info = DriveCapacityInfo(
            requiredBytes: requiredBytes,
            available: summary.availableBytes,
            total: summary.totalBytes,
            heldBytes: heldBytes
        )
        return VStack(alignment: .leading, spacing: 4) {
            DriveCapacityBar(info: info, requiredBytes: requiredBytes)
            if info.hasTotal, summary.totalBytes != nil, summary.availableBytes != nil {
                capacityLegend(info: info, availableBytes: summary.availableBytes)
            }
            if info.notEnoughSpace {
                Label("Not enough space", systemImage: "exclamationmark.triangle.fill")
                    .font(FCType.metaStrong)
                    .foregroundColor(FilmCanTheme.dangerText)
            }
        }
    }

    private func capacityLegend(info: DriveCapacityInfo, availableBytes: Int64?) -> some View {
        func pct(_ value: Int) -> String { value == 0 ? "<1%" : "\(value)%" }
        let showsToCopy = info.neededBytes > 0 || info.heldBytes == 0
        var help = [LF("%@ used", String(describing: pct(info.usedPercent)))]
        if info.heldBytes > 0 { help.append(LF("%@ already there", String(describing: pct(info.heldPercent)))) }
        if showsToCopy { help.append(LF("%@ to copy", String(describing: pct(info.backupPercent)))) }
        help.append(LF("%@ left", String(describing: pct(info.freePercent))))
        return HStack(spacing: 10) {
            legendItem(info.usedColor, LF("%@ used", String(describing: FilmCanFormatters.bytes(info.usedOtherBytes))))
            if info.heldBytes > 0 {
                HStack(spacing: 4) {
                    StripedDot(color: info.heldColor).frame(width: 6, height: 6)
                    Text(LF("%@ already there", FilmCanFormatters.bytes(info.heldBytes)))
                        .font(FCType.meta)
                        .foregroundColor(FilmCanTheme.textSecondary)
                }
            }
            if showsToCopy {
                legendItem(info.backupSegmentColor, LF("%@ to copy", String(describing: FilmCanFormatters.bytes(info.neededBytes))))
            }
            legendItem(info.freeColor, info.notEnoughSpace
                ? LF("%@ free", FilmCanFormatters.bytes(availableBytes ?? 0))
                : LF("%@ left", String(describing: FilmCanFormatters.bytes(info.freeAfterBytes))))
        }
        .help(help.joined(separator: " · "))
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text.loc)
                .font(FCType.meta)
                .foregroundColor(FilmCanTheme.textSecondary)
        }
    }

    private func fulfilledDestinationsForCurrentConfig() -> Set<String> {
        var fulfilled = fulfilledDestinations
        guard isActiveTransfer else {
            if run.activeConfigId == configId, !recopiesAll {
                for row in progress.perDestProgress where row.holdsBackup(of: requiredBytes) {
                    fulfilled.insert(row.id)
                }
            }
            return fulfilled
        }
        for result in run.results where result.success {
            fulfilled.insert(result.destination)
        }
        return fulfilled
    }

    // MARK: - Transfer Status

    private func transferResult(for destination: String) -> TransferResult? {
        run.results.last { $0.destination == destination }
    }

    private func transferInfoRow(
        for destination: String,
        presentation: TransferViewModel.DestinationPresentation
    ) -> some View {
        let failureText = presentation.failureMessage
        let failureDetails = failureDetails(for: destination)
        let showCancel = presentation.canCancel
        return VStack(alignment: .leading, spacing: 10) {
            if let failureText {
                HStack(alignment: .top, spacing: 10) {
                    Text(failureText.loc)
                        .font(FCType.cardTitle)
                        .foregroundColor(FilmCanTheme.dangerText)
                        .multilineTextAlignment(.leading)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                    if let failureDetails {
                        InfoPopoverButton(content: failureDetails)
                    }
                    Spacer()
                    if showCancel {
                        Button("Cancel") { run.cancelDestination(destination) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            } else if showCancel {
                HStack {
                    Spacer()
                    Button("Cancel") { run.cancelDestination(destination) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            resultNotes(presentation)
            HStack(spacing: 16) {
                Label(presentation.progressText.loc, systemImage: "externaldrive")
                    .font(FCType.body)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .frame(width: 160, alignment: .leading)
                Label(presentation.speedText.loc, systemImage: "speedometer")
                    .font(FCType.body)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .frame(width: 140, alignment: .leading)
                Label(presentation.etaText.loc, systemImage: "clock")
                    .font(FCType.body)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .frame(width: 120, alignment: .leading)
            }
            .padding(.leading, 24)
        }
    }

    /// What the user must know about a finished destination: a card history that
    /// disagrees (red), an unwritten checksum list, a worn card.
    @ViewBuilder
    private func resultNotes(_ presentation: TransferViewModel.DestinationPresentation) -> some View {
        if let alert = presentation.alertMessage {
            Label(alert, systemImage: "exclamationmark.octagon.fill")
                .font(FCType.body)
                .foregroundColor(FilmCanTheme.dangerText)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let note = run.unreadableNote, presentation.status == .done {
            Label(note, systemImage: "exclamationmark.triangle.fill")
                .font(FCType.body)
                .foregroundColor(FilmCanTheme.brandOrange)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let warning = presentation.warningMessage, !warning.isEmpty {
            Label(warning, systemImage: "exclamationmark.triangle")
                .font(FCType.body)
                .foregroundColor(FilmCanTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func failureDetails(for destination: String) -> InfoPopoverContent? {
        guard let result = transferResult(for: destination),
              let message = result.errorMessage,
              !message.isEmpty,
              !result.errors.isEmpty else {
            return nil
        }
        let limit = 8
        let normalized = result.errors.prefix(limit).map(normalizeFailureLine(_:))
        let extraCount = result.errors.count - normalized.count
        var notes = normalized
        if extraCount > 0 {
            notes.append(LF("…and %@ more", String(describing: extraCount)))
        }
        return InfoPopoverContent(
            title: "Failure details",
            description: message,
            notes: notes
        )
    }

    private func normalizeFailureLine(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = trimmed.range(of: ": source=") {
            return String(trimmed[..<range.lowerBound])
        }
        if let space = trimmed.firstIndex(of: " ") {
            let suffix = trimmed[trimmed.index(after: space)...]
            return String(suffix)
        }
        return trimmed
    }

    private func progressValue(for destination: String, source: String) -> Double {
        if source.isEmpty {
            if let value = run.destinationProgress[destination] {
                return min(max(0, value), 1)
            }
            if transferResult(for: destination)?.success == true {
                return 1
            }
            return 0
        }
        let value = run.progressForPath(destination: destination, source: source)
        return min(max(0, value), 1)
    }

    private func progressPercentText(for destination: String, source: String) -> String? {
        let value = progressValue(for: destination, source: source)
        let percent = Int(round(value * 100))
        return "\(percent)%"
    }

    private func copyLabelText(for destination: String, source: String) -> String {
        let value = progressValue(for: destination, source: source)
        if value >= 1 {
            return L("Copied")
        }

        if isActiveTransfer,
           let activeSource = run.activeSource(for: destination),
           !source.isEmpty,
           activeSource == source,
           let live = run.liveProgress(for: destination) {
            let total = max(live.filesTotal, 0)
            let completed = min(max(live.filesCompleted, 0), total)
            if total > 0, completed < total {
                let currentIndex = min(completed + 1, total)
                return LF("Copying %@/%@", String(describing: currentIndex), String(describing: total))
            }
            return LF("Copying %@/%@", String(describing: completed), String(describing: total))
        }

        if isActiveTransfer,
           !source.isEmpty,
           let activeSource = run.activeSource(for: destination),
           activeSource != source {
            return L("Waiting")
        }

        if transferResult(for: destination)?.success == true {
            return value >= 1 ? L("Copied") : L("Waiting")
        }
        return L("Copying")
    }

    private func shouldShowVerificationRow(for destination: String, source: String, showProgress: Bool) -> Bool {
        guard isActiveTransfer else { return false }
        guard let activeSource = run.activeSource(for: destination) else { return false }
        if !source.isEmpty && activeSource != source {
            return false
        }
        let liveHasStarted = run.liveProgress(for: destination)?.verificationHasStarted ?? false
        let wantsVerificationRow = postVerifyEnabled || liveHasStarted
        guard wantsVerificationRow else { return false }
        return showProgress
    }

    private func verificationProgressValue(for destination: String, source: String, showProgress: Bool) -> Double {
        guard shouldShowVerificationRow(for: destination, source: source, showProgress: showProgress) else { return 0 }
        guard let live = run.liveProgress(for: destination) else { return 0 }
        return min(max(0, live.verificationWeightedProgress), 1)
    }

    private func verificationPercentText(for destination: String, source: String, showProgress: Bool) -> String? {
        guard shouldShowVerificationRow(for: destination, source: source, showProgress: showProgress) else { return nil }
        guard let live = run.liveProgress(for: destination) else { return nil }
        guard live.verificationHasStarted else { return nil }
        guard live.verificationBytesTotal > 0 || live.verificationFilesTotal > 0 else { return nil }
        let percent = Int(round(live.verificationWeightedProgress * 100))
        return "\(percent)%"
    }

    private func verificationLabelText(for destination: String, source: String) -> String {
        guard shouldShowVerificationRow(for: destination, source: source, showProgress: true),
              let live = run.liveProgress(for: destination) else {
            return L("Will verify")
        }
        if !live.verificationHasStarted {
            return L("Will verify")
        }
        let total = max(live.verificationFilesTotal, 0)
        let completed = min(max(live.verificationFilesCompleted, 0), total)
        if !live.verificationIsActive && !live.copyingDone && completed < total {
            let waitingIndex = min(completed + 1, total)
            return LF("Waiting for %@/%@", String(describing: waitingIndex), String(describing: total))
        }
        let inProgress = (completed == 0 && live.verificationBytesCompleted > 0) ? 1 : 0
        let done = min(completed + inProgress, total)
        return LF("Verifying %@/%@", String(describing: done), String(describing: total))
    }

    private func statusIndicator(_ status: TransferViewModel.DestinationPresentation.Status) -> some View {
        switch status {
        case .pending:
            return AnyView(Image(systemName: "circle")
                .foregroundColor(Color(nsColor: .tertiaryLabelColor)))
        case .active:
            return AnyView(ProgressView().progressViewStyle(.circular).controlSize(.mini))
        case .done:
            return AnyView(Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(FilmCanTheme.brandGreen))
        case .failed:
            return AnyView(Image(systemName: "xmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(FilmCanTheme.brandRed))
        case .paused:
            return AnyView(Image(systemName: "stop.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(FilmCanTheme.brandOrange))
        }
    }

    private func statusOrDriveIcon(
        status: TransferViewModel.DestinationPresentation.Status,
        systemIcon: String
    ) -> some View {
        if status == .pending {
            return AnyView(
                Image(systemName: systemIcon)
                    .foregroundColor(FilmCanTheme.textSecondary)
            )
        }
        return AnyView(statusIndicator(status))
    }

    private func progressTintColor(for status: TransferViewModel.DestinationPresentation.Status) -> Color {
        switch status {
        case .failed:
            return FilmCanTheme.brandRed
        case .paused:
            return FilmCanTheme.brandOrange
        case .pending:
            return FilmCanTheme.textTertiary
        case .active, .done:
            return FilmCanTheme.brandGreen
        }
    }

    private struct ThickLinearProgressStyle: ProgressViewStyle {
        let height: CGFloat
        let fill: Color

        func makeBody(configuration: Configuration) -> some View {
            let value = configuration.fractionCompleted ?? 0
            return GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: height / 2)
                        .fill(Color(nsColor: .tertiaryLabelColor).opacity(0.35))
                    RoundedRectangle(cornerRadius: height / 2)
                        .fill(fill)
                        .frame(width: proxy.size.width * CGFloat(value))
                }
            }
            .frame(height: height)
        }
    }

    private func driveSummaries(for destinations: [String]) -> [DriveSummary] {
        PerfSignpost.region("destListSummaries") {
        var summaries: [String: DriveSummary] = [:]
        var order: [String] = []

        for path in destinations {
            // All metadata from DriveInfoCache (off-main). Cold miss returns a
            // placeholder with nil capacity ("—") until the populate fills it in;
            // never a synchronous disk stat on the main thread.
            let cached = DriveInfoCache.shared.info(for: path)
            let summary = cached.summary
            let volumeId = summary.id
            let name = summary.name
            let isExternal = summary.isExternal
            var total: Int64? = cached.totalBytes
            var available: Int64? = cached.liveAvailableBytes

            if isActiveTransfer,
               let snapshot = run.driveCapacitySnapshot[summary.id] {
                total = snapshot.totalBytes
                available = snapshot.availableBytes
            }

            let isRoot = summary.isRoot
            let entry = DestinationPath(path: path, isRoot: isRoot)

            let connection = connectionStatus(for: path, summary: summary, cached: cached)

            if summaries[volumeId] == nil {
                order.append(volumeId)
                summaries[volumeId] = DriveSummary(
                    id: volumeId,
                    name: name,
                    availableBytes: available,
                    totalBytes: total,
                    paths: [entry],
                    isExternal: isExternal,
                    isConnected: connection.isConnected,
                    connectionMessage: connection.message
                )
            } else if var existing = summaries[volumeId] {
                existing.paths.append(entry)
                if existing.availableBytes == nil, let available {
                    existing.availableBytes = available
                }
                if existing.totalBytes == nil, let total {
                    existing.totalBytes = total
                }
                existing.isConnected = existing.isConnected || connection.isConnected
                if existing.connectionMessage.isEmpty {
                    existing.connectionMessage = connection.message
                }
                summaries[volumeId] = existing
            }
        }
        
        return order.compactMap { summaries[$0] }
        }
    }

    private func connectionStatus(for path: String, summary: DriveUtilities.Summary, cached: DriveInfoSnapshot) -> (isConnected: Bool, message: String) {
        if VolumesInUse.volumeRoot(for: path) != nil {
            if cached.rootExists {
                if summary.isReadOnly == true {
                    let formatLabel = summary.formatLabel.map { " (\($0))" } ?? ""
                    return (true, LF("Read-only%@", String(describing: formatLabel)))
                }
                return (true, "")
            }
            return (false, L("Drive not connected"))
        }
        if cached.pathExists {
            if summary.isReadOnly == true {
                let formatLabel = summary.formatLabel.map { " (\($0))" } ?? ""
                return (true, LF("Read-only%@", String(describing: formatLabel)))
            }
            return (true, "")
        }
        return (false, L("Destination path not found"))
    }

    private func removeDestination(_ path: String) {
        if let index = destinations.firstIndex(of: path) {
            destinations.remove(at: index)
        }
    }

    private func removeDriveGroup(_ driveGroupId: String) {
        destinations.removeAll { driveId(for: $0) == driveGroupId }
    }

    // Eject FIRST, then drop the config entry on success. Removing before the
    // device is gone lets the timer-based drive refresh re-add the still-mounted
    // card. If eject fails we keep the entry and surface why.
    private func removeAndEjectDriveGroup(_ driveGroupId: String, paths: [DestinationPath]) {
        guard let firstPath = paths.first?.path else { return }
        // Read before the eject: an unmounted path no longer gives its drive's identifier.
        let listed = Set(destinations.filter { driveId(for: $0) == driveGroupId })
        ejectVolume(for: firstPath) { destinations.removeAll { listed.contains($0) } }
    }

    // Plain eject: keep the entry in the backup so it shows as offline once the
    // card is gone (summary.isConnected flips false on the unmount notification).
    private func ejectDriveGroup(paths: [DestinationPath]) {
        guard let firstPath = paths.first?.path else { return }
        ejectVolume(for: firstPath)
    }

    private func removeAndEjectDestination(_ path: String) {
        ejectVolume(for: path) { removeDestination(path) }
    }

    private func ejectVolume(for path: String, onSuccess: (() -> Void)? = nil) {
        Task { @MainActor in
            switch await VolumeEjectFlow.eject(path: path) {
            case .ejected: onSuccess?()
            case .cancelled: break
            case .failed(let message): ejectErrorMessage = message
            }
        }
    }

    private func handleDriveDrop(providers: [NSItemProvider], targetDriveId: String) -> Bool {
        for provider in providers {
            if provider.canLoadObject(ofClass: NSString.self) {
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    guard let text = object as? String, text.hasPrefix("drive:") else { return }
                    let fromId = String(text.dropFirst("drive:".count))
                    DispatchQueue.main.async {
                        moveDriveGroup(fromId: fromId, toId: targetDriveId)
                    }
                }
                return true
            }
        }
        return false
    }

    private struct DriveDropDelegate: DropDelegate {
        let targetId: String
        @Binding var draggingId: String?
        let moveAction: (String, String) -> Void

        func dropEntered(info: DropInfo) {
            guard let draggingId, draggingId != targetId else { return }
            moveAction(draggingId, targetId)
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            DropProposal(operation: .move)
        }

        func performDrop(info: DropInfo) -> Bool {
            draggingId = nil
            return true
        }

        func dropExited(info: DropInfo) {
            // no-op
        }
    }

    private struct PathDropDelegate: DropDelegate {
        let targetPath: String
        @Binding var draggingPath: String?
        let moveAction: (String, String) -> Void

        func dropEntered(info: DropInfo) {
            guard let draggingPath, draggingPath != targetPath else { return }
            moveAction(draggingPath, targetPath)
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            DropProposal(operation: .move)
        }

        func performDrop(info: DropInfo) -> Bool {
            draggingPath = nil
            return true
        }
    }

    private func handlePathDrop(providers: [NSItemProvider], targetPath: String) -> Bool {
        for provider in providers {
            if provider.canLoadObject(ofClass: NSString.self) {
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    guard let text = object as? String, text.hasPrefix("path:") else { return }
                    let fromPath = String(text.dropFirst("path:".count))
                    DispatchQueue.main.async {
                        movePath(fromPath: fromPath, toPath: targetPath)
                    }
                }
                return true
            }
        }
        return false
    }

    private func moveDriveGroup(fromId: String, toId: String) {
        guard fromId != toId else { return }
        let idsByPath = destinations.map { driveId(for: $0) }
        let driveOrder = idsByPath.reduce(into: [String]()) { order, id in
            if order.last != id {
                order.append(id)
            }
        }
        let fromIndex = driveOrder.firstIndex(of: fromId) ?? 0
        let toIndex = driveOrder.firstIndex(of: toId) ?? 0
        let insertAfter = fromIndex < toIndex

        let fromPaths = zip(destinations, idsByPath).filter { $0.1 == fromId }.map { $0.0 }
        var remaining = zip(destinations, idsByPath).filter { $0.1 != fromId }.map { $0.0 }
        if insertAfter {
            let lastIndex = remaining.lastIndex { driveId(for: $0) == toId } ?? (remaining.count - 1)
            let insertIndex = min(lastIndex + 1, remaining.count)
            remaining.insert(contentsOf: fromPaths, at: insertIndex)
        } else {
            let firstIndex = remaining.firstIndex { driveId(for: $0) == toId } ?? remaining.count
            remaining.insert(contentsOf: fromPaths, at: firstIndex)
        }
        destinations = remaining
    }

    private func movePath(fromPath: String, toPath: String) {
        guard fromPath != toPath,
              let fromIndex = destinations.firstIndex(of: fromPath),
              let toIndex = destinations.firstIndex(of: toPath) else { return }
        let fromDrive = driveId(for: fromPath)
        let toDrive = driveId(for: toPath)
        guard fromDrive == toDrive else { return }
        var updated = destinations
        let item = updated.remove(at: fromIndex)
        let insertIndex = min(toIndex, updated.count)
        updated.insert(item, at: insertIndex)
        destinations = updated
    }

    private func driveId(for path: String) -> String {
        DriveUtilities.driveId(for: path)
    }

    private func chooseFolder(replacing path: String) {
        guard let picked = FolderPick.chooseFolder(
            startingAt: path, message: L("Choose the folder to save to")) else { return }
        destinations = FolderPick.replacing(path, with: picked, in: destinations)
    }

    private func addDestination() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            if !destinations.contains(url.path) {
                destinations.append(url.path)
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    DispatchQueue.main.async {
                        var isDir: ObjCBool = false
                        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                           isDir.boolValue,
                           !destinations.contains(url.path) {
                            destinations.append(url.path)
                        }
                    }
                }
            }
        }
        return true
    }
}

private struct DriveSummary: Identifiable {
    let id: String
    let name: String
    var availableBytes: Int64?
    var totalBytes: Int64?
    var paths: [DestinationPath]
    let isExternal: Bool
    var isConnected: Bool
    var connectionMessage: String
}

private struct DestinationPath: Identifiable {
    let id: String
    let path: String
    let isRoot: Bool

    init(path: String, isRoot: Bool) {
        self.path = path
        self.isRoot = isRoot
        self.id = path
    }
}
