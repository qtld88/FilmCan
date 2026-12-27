import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct SourceListView: View {
    @Binding var sources: [String]
    @ObservedObject private var driveCache = DriveInfoCache.shared
    var refreshToken: Int = 0
    /// Bumped by "Refresh Drives" only: the seal badges then read their card at once.
    var forcedRefreshToken: Int = 0
    var sourceSizes: [String: Int64] = [:]
    var sourceItemCounts: [String: Int] = [:]
    var isLoading: Bool = false
    var isTourHighlighted: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var dragPayload: String? = nil
    @State private var draggingDriveId: String? = nil
    @State private var draggingPath: String? = nil
    @State private var ejectErrorMessage: String? = nil
    var showsTitle: Bool = true
    var headerView: AnyView? = nil
    var footerView: AnyView? = nil
    /// When provided, each source row shows a Camera/Sound toggle (Netflix routing).
    var mediaKind: ((String) -> SourceMediaKind)? = nil
    var setMediaKind: ((String, SourceMediaKind) -> Void)? = nil
    /// Roll folder field of a generic-named card: nil ⇒ no field for that source.
    var genericRollName: ((String) -> String?)? = nil
    var setGenericRollName: ((String, String) -> Void)? = nil
    /// Contents-mode warning for a generic-named card; `true` accepts the suggestion.
    var genericCardWarning: GenericCardWarning? = nil
    var resolveGenericCardWarning: ((Bool) -> Void)? = nil
    /// Camera/sound card recognition badge, roll-name preview and per-drive correction.
    var cardSignature: ((String) -> CardSignature?)? = nil
    var rollNamePreview: ((String) -> String?)? = nil
    var setCardRole: ((String, CardRole?) -> Void)? = nil
    /// Checkbox per drive: unchecked drives stay listed, greyed, but are not backed up.
    var isIncluded: (String) -> Bool = { _ in true }
    var setIncluded: (([String], Bool) -> Void)? = nil
    var isSelectionLocked: Bool = false
    /// The cards of the copy under way; empty without one.
    var runningSources: [String] = []
    /// Source path → what the last run says of that card's reads.
    var healthNotices: [String: SourceHealthNotice] = [:]
    /// The ticked destinations of the movie: what each card should be backed up on.
    var requiredDestinations: [String] = []

    var body: some View {
        let _ = refreshToken
        VStack(alignment: .leading, spacing: 8) {
            if showsTitle {
                Text("Copy From")
                    .font(FCType.bodyStrong)
                    .foregroundColor(FilmCanTheme.textSecondary)
            }
            
            VStack(spacing: 8) {
                if let headerView {
                    headerView
                }
                if sources.isEmpty {
                    // EMPTY STATE - Big and obvious
                    emptyDropZone
                } else {
                    // Grouped by drive
                    driveBlocks
                }
                
                // A card taken off the list since still has its trouble said.
                SourceNoticeList(notices: healthNotices.filter { !sources.contains($0.key) }.map(\.value))

                // Add button (always visible)
                if !sources.isEmpty {
                    Button(action: addSource) {
                        HStack {
                            Image(systemName: "plus.circle.fill")
                                .foregroundColor(FilmCanTheme.accentText)
                            Text("Add more files or folders")
                                .font(FCType.body)
                        }
                    }
                    .buttonStyle(.borderless)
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
            .alert(
                LF("\"%@\" is a generic card name", String(describing: genericCardWarning?.name ?? "")),
                isPresented: Binding(
                    get: { genericCardWarning != nil },
                    set: { _ in }
                ),
                presenting: genericCardWarning
            ) { warning in
                Button(LF("Copy into \"%@\"", String(describing: warning.suggested))) { resolveGenericCardWarning?(true) }
                Button("Continue Anyway", role: .cancel) { resolveGenericCardWarning?(false) }
            } message: { _ in
                Text("Copying the contents puts every card's files in the same folder. If you copy several cards, their files will mix (C0001.MP4 exists on each card).")
            }
            .alert("Couldn't eject drive", isPresented: Binding(
                get: { ejectErrorMessage != nil },
                set: { if !$0 { ejectErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { ejectErrorMessage = nil }
            } message: {
                Text(ejectErrorMessage ?? "")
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
                Text("Drop files or folders here")
                    .font(FCType.cardTitle)
                    .foregroundColor(FilmCanTheme.textPrimary)
                Text("or")
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
            }
            
            Button("Browse Files…") {
                addSource()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 160)
    }
    
    private var driveBlocks: some View {
        let summaries = driveSummaries(for: sources)
        let numbers = MainScreenChrome.displayNumbers(for: summaries.map(\.id)) { id in
            summaries.first { $0.id == id }?.paths.contains { isIncluded($0.path) } ?? true
        }
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(summaries) { summary in
                let paths = summary.paths.map(\.path)
                let driveIncluded = paths.contains(where: isIncluded)
                HStack(alignment: .center, spacing: 12) {
                    DriveIncludeColumn(
                        number: numbers[summary.id],
                        isIncluded: driveIncluded,
                        isLocked: isSelectionLocked,
                        setIncluded: setIncluded.map { set in { set(paths, $0) } })
                    VStack(alignment: .leading, spacing: 8) {
                        // A source that is the whole drive already shows the drive name.
                        let isWholeDrive = summary.paths.count == 1 && summary.paths[0].isRoot
                        if !isWholeDrive || !driveIncluded {
                        HStack(spacing: 8) {
                            Image(systemName: DriveUtilities.driveIconName(isExternal: summary.isExternal, style: .filled))
                                .foregroundColor(FilmCanTheme.textSecondary)
                                .frame(width: 18)
                            Text(summary.name)
                                .font(FCType.meta)
                                .foregroundColor(FilmCanTheme.textSecondary)
                            if !driveIncluded {
                                Text("Not included")
                                    .font(FCType.meta)
                                    .foregroundColor(FilmCanTheme.textTertiary)
                            }
                            Spacer()
                            if summary.isConnected, let first = summary.paths.first?.path {
                                EjectButton(path: first, cards: sources,
                                            onError: { ejectErrorMessage = $0 })
                            }
                        }
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button("Remove drive from this movie") {
                                removeDriveGroup(summary.id)
                            }
                            .disabled(isSelectionLocked)
                            Button("Remove and eject drive from this movie") {
                                removeAndEjectDriveGroup(summary.id, paths: summary.paths)
                            }
                            .disabled(isSelectionLocked)
                            Button("Eject drive") {
                                ejectDriveGroup(paths: summary.paths)
                            }
                        }
                        }

                        if summary.isConnected {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(summary.paths) { source in
                                    sourceRow(source: source, isExternal: summary.isExternal,
                                              showsEject: isWholeDrive && driveIncluded)
                                }
                            }
                            .padding(.leading, isWholeDrive && driveIncluded ? 0 : 26)

                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(summary.paths) { source in
                                    sourceRow(source: source, isExternal: summary.isExternal)
                                }
                                Text(summary.connectionMessage.loc)
                                    .font(FCType.meta)
                                    .foregroundColor(FilmCanTheme.brandRed)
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
                    DriveAnchorData(sources: [summary.id: bounds])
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

    /// Picks which destination folder template the source uses (Camera vs Sound).
    private func mediaKindToggle(path: String, kind: SourceMediaKind,
                                 set: @escaping (String, SourceMediaKind) -> Void) -> some View {
        CameraSoundSwitch(kind: kind) { set(path, $0) }
            .disabled(isSelectionLocked)
            .opacity(isSelectionLocked ? 0.5 : 1)
    }

    @ViewBuilder
    private func cardBadgeRow(path: String, isDirectory: Bool) -> some View {
        let signature = isDirectory ? cardSignature?(path) : nil
        let preview = isDirectory ? rollNamePreview?(path) : nil
        if signature != nil || preview != nil {
            HStack(spacing: 6) {
                if let signature {
                    Text(LF("%@ card", String(describing: signature.brand.displayName)))
                        .font(FCType.meta)
                        .foregroundColor(FilmCanTheme.textPrimary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(FilmCanTheme.cardStrokeStrong))
                }
                if let preview {
                    Text("→ \(preview)")
                        .font(FCType.meta)
                        .foregroundColor(FilmCanTheme.textSecondary)
                }
            }
        }
    }

    private func sourceRow(source: SourcePath, isExternal: Bool, showsEject: Bool = false) -> some View {
        let metadata = getFileMetadata(source.path)
        let iconName = DriveUtilities.iconName(
            isExternal: isExternal,
            isRoot: source.isRoot,
            isDirectory: metadata.isDirectory,
            style: .filled,
            treatExternalAsDrive: false,
            treatRootAsDrive: true
        )
        
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: iconName)
                .foregroundColor(FilmCanTheme.textSecondary)
                .frame(width: 18)
            
            VStack(alignment: .leading, spacing: 3) {
                Text(metadata.name)
                    .font(FCType.bodyStrong)
                    .foregroundColor(FilmCanTheme.textPrimary)
                    .lineLimit(1)
                    .help(source.path)

                cardBadgeRow(path: source.path, isDirectory: metadata.isDirectory)

                if metadata.isDirectory, let genericRollName, let setGenericRollName,
                   let rollName = genericRollName(source.path) {
                    RollFolderField(value: rollName) { setGenericRollName(source.path, $0) }
                }

                HStack(spacing: 8) {
                    if let size = metadata.formattedSize {
                        Text(size)
                            .font(FCType.meta)
                            .foregroundColor(FilmCanTheme.textSecondary)
                    } else if isLoading {
                        Text("--")
                            .font(FCType.meta)
                            .foregroundColor(FilmCanTheme.textSecondary)
                    }
                    if metadata.isDirectory {
                        if let count = metadata.itemCount {
                            Text("•")
                                .foregroundColor(FilmCanTheme.textSecondary)
                            Text(LF("%@ items", String(describing: count)))
                                .font(FCType.meta)
                                .foregroundColor(FilmCanTheme.textSecondary)
                        } else if isLoading {
                            Text("•")
                                .foregroundColor(FilmCanTheme.textSecondary)
                            Text("-- items")
                                .font(FCType.meta)
                                .foregroundColor(FilmCanTheme.textSecondary)
                        }
                    }
                }
                
                if MainScreenChrome.showsPathLine(for: source.path) {
                    Text(source.path)
                        .font(FCType.meta)
                        .foregroundColor(FilmCanTheme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(source.path)
                }

                if RunSubtitle.joinsNextCopy([source.path].filter(isIncluded), running: isSelectionLocked ? runningSources : []) {
                    Text("Added during the copy: used from the next one")
                        .font(FCType.metaStrong)
                        .foregroundColor(FilmCanTheme.brandOrange)
                }

                CardSealBadge(sourcePath: source.path,
                              requiring: requiredDestinations,
                              isCopying: isSelectionLocked && isIncluded(source.path),
                              refreshToken: refreshToken,
                              forcedRefreshToken: forcedRefreshToken)

                if let notice = healthNotices[source.path] {
                    SourceNoticeList(notices: [notice], namesCard: false)
                }
            }

            Spacer()

            if let mediaKind, let setMediaKind {
                mediaKindToggle(path: source.path, kind: mediaKind(source.path), set: setMediaKind)
            }
            if showsEject {
                EjectButton(path: source.path, cards: sources, requiring: requiredDestinations,
                            onError: { ejectErrorMessage = $0 })
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            if let setCardRole {
                Group {
                Button("Camera card") { setCardRole(source.path, .camera) }
                Button("Sound card") { setCardRole(source.path, .sound) }
                Button("Not a card") { setCardRole(source.path, .notACard) }
                Button("Reset recognition") { setCardRole(source.path, nil) }
                }
                .disabled(isSelectionLocked)
                Divider()
            }
            Button("Choose a Folder on This Drive…") {
                chooseFolder(replacing: source.path)
            }
            .disabled(isSelectionLocked)
            Divider()
            Button("Remove source from this movie") {
                removeSource(source.path)
            }
            .disabled(isSelectionLocked)
            Button("Remove and eject source from this movie") {
                removeAndEjectSource(source.path)
            }
            .disabled(isSelectionLocked)
        }
        .overlay(
            dragPayload == "path:\(source.path)" ?
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.accentColor, lineWidth: 2)
                : nil
        )
        .onDrag {
            let payload = "path:\(source.path)"
            dragPayload = payload
            draggingPath = source.path
            return NSItemProvider(object: payload as NSString)
        }
        .onDrop(
            of: [.text],
            delegate: PathDropDelegate(
                targetPath: source.path,
                draggingPath: $draggingPath,
                moveAction: { fromPath, toPath in
                    withAnimation(.easeInOut(duration: 0.15)) {
                        movePath(fromPath: fromPath, toPath: toPath)
                    }
                }
            )
        )
    }
    
    private func getFileMetadata(_ path: String) -> FileMetadata {
        PerfSignpost.region("getFileMetadata") {
            let name = (path as NSString).lastPathComponent
            // Existence / directory flag / size from DriveInfoCache (off-main).
            // Cold miss returns a placeholder (pathExists=true, isDirectory=true);
            // the real values arrive on populate. Never stats on the main thread.
            let info = DriveInfoCache.shared.info(for: path)
            guard info.pathExists else {
                return FileMetadata(name: name, isDirectory: false)
            }

            if !info.isDirectory {
                if let sizeHint = sourceSizes[path] {
                    return FileMetadata(
                        name: name, isDirectory: false, size: sizeHint,
                        formattedSize: FilmCanFormatters.bytes(sizeHint, style: .file))
                }
                if let size = info.fileSize {
                    return FileMetadata(
                        name: name, isDirectory: false, size: size,
                        formattedSize: FilmCanFormatters.bytes(size, style: .file))
                }
                return FileMetadata(name: name, isDirectory: false)
            }

            if let sizeHint = sourceSizes[path] {
                let countHint = sourceItemCounts[path]
                return FileMetadata(
                    name: name, isDirectory: true, size: sizeHint,
                    formattedSize: FilmCanFormatters.bytes(sizeHint, style: .file),
                    itemCount: countHint)
            }
            return FileMetadata(name: name, isDirectory: true)
        }
    }

    private func driveSummaries(for sources: [String]) -> [SourceDriveSummary] {
        PerfSignpost.region("sourceListSummaries") {
        var summaries: [String: SourceDriveSummary] = [:]
        var order: [String] = []

        for path in sources {
            let cached = DriveInfoCache.shared.info(for: path)
            let summary = cached.summary
            let volumeId = summary.id
            let name = summary.name
            let isExternal = summary.isExternal
            let isRoot = summary.isRoot
            let entry = SourcePath(path: path, isRoot: isRoot)
            let connection = connectionStatus(for: path, summary: summary, cached: cached)

            if summaries[volumeId] == nil {
                order.append(volumeId)
                summaries[volumeId] = SourceDriveSummary(
                    id: volumeId,
                    name: name,
                    paths: [entry],
                    isExternal: isExternal,
                    isConnected: connection.isConnected,
                    connectionMessage: connection.message
                )
            } else if var existing = summaries[volumeId] {
                existing.paths.append(entry)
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
        return (false, L("Source path not found"))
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

    private func chooseFolder(replacing path: String) {
        guard let picked = FolderPick.chooseFolder(
            startingAt: path, message: L("Choose the folder to copy from")) else { return }
        let kind = mediaKind?(path)
        sources = FolderPick.replacing(path, with: picked, in: sources)
        if let kind, let setMediaKind { setMediaKind(picked, kind) }
    }

    private func removeSource(_ path: String) {
        if let index = sources.firstIndex(of: path) {
            sources.remove(at: index)
        }
    }

    private func removeDriveGroup(_ driveGroupId: String) {
        sources.removeAll { driveId(for: $0) == driveGroupId }
    }

    // Eject FIRST, then drop the config entry on success. Removing before the
    // device is gone lets the timer-based drive refresh re-add the still-mounted
    // card. If eject fails we keep the entry and surface why.
    private func removeAndEjectDriveGroup(_ driveGroupId: String, paths: [SourcePath]) {
        guard let firstPath = paths.first?.path else { return }
        // Read before the eject: an unmounted path no longer gives its drive's identifier.
        let listed = Set(sources.filter { driveId(for: $0) == driveGroupId })
        ejectVolume(for: firstPath) { sources.removeAll { listed.contains($0) } }
    }

    // Plain eject: keep the entry in the backup so it shows as offline once the
    // card is gone (summary.isConnected flips false on the unmount notification).
    private func ejectDriveGroup(paths: [SourcePath]) {
        guard let firstPath = paths.first?.path else { return }
        ejectVolume(for: firstPath)
    }

    private func removeAndEjectSource(_ path: String) {
        ejectVolume(for: path) { removeSource(path) }
    }

    private func ejectVolume(for path: String, onSuccess: (() -> Void)? = nil) {
        Task { @MainActor in
            switch await VolumeEjectFlow.eject(path: path, cards: sources, requiring: requiredDestinations) {
            case .ejected: onSuccess?()
            case .cancelled: break
            case .failed(let message): ejectErrorMessage = message
            }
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

    private struct CardSealBadge: View {
        let sourcePath: String
        let requiring: [String]
        let isCopying: Bool
        let refreshToken: Int
        let forcedRefreshToken: Int
        @StateObject private var model = CardSealBadgeModel()
        @State private var revision = 0
        @State private var seenForce = ""

        var body: some View {
            let force = "\(forcedRefreshToken)|\(revision)"
            VStack(alignment: .leading, spacing: 2) { content }
                .font(FCType.meta)
                .onReceive(NotificationCenter.default.publisher(for: .filmCanCardSealChanged)
                    .receive(on: RunLoop.main)) { _ in revision += 1 }
                .task(id: "\(sourcePath)|\(requiring.joined(separator: "|"))|\(isCopying)|\(refreshToken)|\(force)") {
                    let forced = force != seenForce
                    seenForce = force
                    await model.refresh(source: sourcePath, isCopying: isCopying, forced: forced,
                                        requiring: requiring)
                }
        }

        @ViewBuilder
        private var content: some View {
            switch model.state.shown(whileCopying: isCopying) {
            case .sealed:
                Label("Backed up & verified", systemImage: "checkmark.seal.fill")
                    .foregroundColor(.green)
                if let why = model.notOnCard {
                    Text(why.sentence)
                        .foregroundColor(FilmCanTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .broken(let added, let missing, let modified):
                let n = added.count + missing.count + modified.count
                Label(LFPlural(n, "%lld file changed since backup", "%lld files changed since backup"),
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
            case .partial(let leftOut):
                Label(LFPlural(leftOut, "Copied in part: %lld file left out by the filters",
                               "Copied in part: %lld files left out by the filters"),
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
            case .elsewhere:
                if let text = model.elsewhereText {
                    Label(text, systemImage: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .none:
                EmptyView()
            }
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
        let idsByPath = sources.map { driveId(for: $0) }
        let driveOrder = idsByPath.reduce(into: [String]()) { order, id in
            if order.last != id {
                order.append(id)
            }
        }
        let fromIndex = driveOrder.firstIndex(of: fromId) ?? 0
        let toIndex = driveOrder.firstIndex(of: toId) ?? 0
        let insertAfter = fromIndex < toIndex

        let fromPaths = zip(sources, idsByPath).filter { $0.1 == fromId }.map { $0.0 }
        var remaining = zip(sources, idsByPath).filter { $0.1 != fromId }.map { $0.0 }
        if insertAfter {
            let lastIndex = remaining.lastIndex { driveId(for: $0) == toId } ?? (remaining.count - 1)
            let insertIndex = min(lastIndex + 1, remaining.count)
            remaining.insert(contentsOf: fromPaths, at: insertIndex)
        } else {
            let firstIndex = remaining.firstIndex { driveId(for: $0) == toId } ?? remaining.count
            remaining.insert(contentsOf: fromPaths, at: firstIndex)
        }
        sources = remaining
    }

    private func movePath(fromPath: String, toPath: String) {
        guard fromPath != toPath,
              let fromIndex = sources.firstIndex(of: fromPath),
              let toIndex = sources.firstIndex(of: toPath) else { return }
        let fromDrive = driveId(for: fromPath)
        let toDrive = driveId(for: toPath)
        guard fromDrive == toDrive else { return }
        var updated = sources
        let item = updated.remove(at: fromIndex)
        let insertIndex = min(toIndex, updated.count)
        updated.insert(item, at: insertIndex)
        sources = updated
    }

    private func driveId(for path: String) -> String {
        DriveUtilities.driveId(for: path)
    }
    
    private func selectSource(at index: Int) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowsOtherFileTypes = true
        if panel.runModal() == .OK {
            let paths = panel.urls.map(\.path)
            if paths.count == 1 {
                if index < sources.count {
                    sources[index] = paths[0]
                }
            } else {
                if index < sources.count {
                    sources[index] = paths[0]
                }
                for path in paths.dropFirst() {
                    if !sources.contains(path) {
                        sources.append(path)
                    }
                }
            }
        }
    }
    
    private func addSource() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowsOtherFileTypes = true
        if panel.runModal() == .OK {
            for url in panel.urls where !sources.contains(url.path) {
                sources.append(url.path)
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
                        if !sources.contains(url.path) {
                            sources.append(url.path)
                        }
                    }
                }
            }
        }
        return true
    }
}

private struct FileMetadata {
    let name: String
    let isDirectory: Bool
    var size: Int64? = nil
    var formattedSize: String? = nil
    var itemCount: Int? = nil
}

private struct SourceDriveSummary: Identifiable {
    let id: String
    let name: String
    var paths: [SourcePath]
    let isExternal: Bool
    var isConnected: Bool
    var connectionMessage: String
}

private struct SourcePath: Identifiable {
    let id: String
    let path: String
    let isRoot: Bool

    init(path: String, isRoot: Bool) {
        self.path = path
        self.isRoot = isRoot
        self.id = path
    }
}
