import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Root

struct QuickCopyWindowView: View {
    @ObservedObject var session: QuickCopySession

    var body: some View {
        ZStack {
            FilmCanTheme.background.ignoresSafeArea()
            switch session.phase {
            case .setup:
                QuickCopySetupView(session: session)
            case .running, .finished:
                QuickCopyProgressView(session: session, worker: session.worker)
            }
        }
        .foregroundColor(FilmCanTheme.textPrimary)
        .accentColor(FilmCanTheme.brandYellow)
        .tint(FilmCanTheme.brandYellow)
    }
}

// MARK: - Shared bits

private enum QCPanelStyle {
    /// Copy From / Save To: the data cards, headed loud.
    case data(icon: String? = nil, accent: Color? = nil)
    /// Settings: recessed and darker — reads as "how", not "what".
    case settings
}

private struct QCPanel<Content: View>: View {
    let title: String
    var trailing: String?
    var style: QCPanelStyle = .settings
    @ViewBuilder var content: Content

    var body: some View {
        switch style {
        case .data(let icon, let accent):
            FCCard(title: title, trailing: trailing, role: .data, dot: icon == nil ? FilmCanTheme.brandYellow : nil,
                   icon: icon, accent: accent ?? FilmCanTheme.brandYellow) { content }
        case .settings:
            FCCard(title: title, trailing: trailing, role: .settings, icon: "slider.horizontal.3") { content }
        }
    }
}

/// Accepts Finder file/folder drops and hands the paths over in one batch.
/// Highlights the card with a dashed yellow border while a drag hovers it.
private struct QCFileDrop: ViewModifier {
    let onPaths: ([String]) -> Void
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: FCRadius.card)
                    .strokeBorder(FilmCanTheme.brandYellow, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .opacity(isTargeted ? 1 : 0)
                    .allowsHitTesting(false)
            )
            .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
                load(providers)
                return true
            }
    }

    private func load(_ providers: [NSItemProvider]) {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [Int: URL] = [:]
        for (index, provider) in providers.enumerated()
        where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                lock.lock(); urls[index] = url; lock.unlock()
            }
        }
        group.notify(queue: .main) {
            let paths = urls.sorted { $0.key < $1.key }.map { $0.value.standardizedFileURL.path }
            if !paths.isEmpty { onPaths(paths) }
        }
    }
}

private extension View {
    func qcFileDrop(_ onPaths: @escaping ([String]) -> Void) -> some View {
        modifier(QCFileDrop(onPaths: onPaths))
    }
}

private struct QCChipFlow: View {
    let chips: [String]

    var body: some View {
        QCWrapLayout(spacing: 6) {
            ForEach(chips, id: \.self) { chip in
                Text(chip.loc)
                    .font(FCType.metaStrong)
                    .foregroundColor(FilmCanTheme.textPrimary)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(FilmCanTheme.background.opacity(0.7)))
            }
        }
    }
}

private struct QCWrapLayout: Layout {
    var spacing: CGFloat

    private func place(_ subviews: Subviews, in width: CGFloat) -> (positions: [CGPoint], size: CGSize) {
        var positions: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (positions, CGSize(width: maxX, height: y + rowHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, in: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = place(subviews, in: bounds.width)
        for (view, point) in zip(subviews, result.positions) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
}

private struct QCSettingRow<Control: View>: View {
    let label: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack {
            Text(label.loc).font(FCType.body).foregroundColor(FilmCanTheme.textSecondary)
            Spacer()
            control.labelsHidden().frame(maxWidth: 220, alignment: .trailing)
        }
    }
}

// MARK: - Setup

struct QuickCopySetupView: View {
    @ObservedObject var session: QuickCopySession

    private var totalBytes: Int64 { session.totalBytes }

    private var totalSize: String {
        totalBytes > 0 ? FilmCanFormatters.bytes(totalBytes) : ""
    }

    private func capacityLegend(info: DriveCapacityInfo, free: Int64, total: Int64,
                                alreadyThere: Bool) -> some View {
        let used = max(total - free, 0)
        let toCopy = alreadyThere ? min(totalBytes, used) : min(totalBytes, free)
        let usedOther = alreadyThere ? used - toCopy : used
        let left = alreadyThere ? free : max(free - toCopy, 0)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                legendItem(info.usedColor, LF("%@ used", String(describing: FilmCanFormatters.bytes(usedOther))))
                legendItem(info.backupSegmentColor,
                           LF(alreadyThere ? "%@ already there" : "%@ to copy", FilmCanFormatters.bytes(toCopy)))
                legendItem(info.freeColor, LF("%@ left", String(describing: FilmCanFormatters.bytes(left))))
            }
            if info.notEnoughSpace {
                Label("Not enough space", systemImage: "exclamationmark.triangle.fill")
                    .font(FCType.metaStrong).foregroundColor(FilmCanTheme.dangerText)
            }
        }
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text.loc).font(FCType.meta).foregroundColor(FilmCanTheme.textTertiary)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Each side scrolls on its own: a long list of cards never hides the settings
            // or Save To.
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    scrollingIfNeeded { sourcesPanel }
                    settingsPanel
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                }
                .frame(minWidth: 300, idealWidth: 340, maxWidth: 380)
                flowArrow
                scrollingIfNeeded { destinationsPanel }
                    .frame(minWidth: 340, maxWidth: .infinity)
            }
            .padding(16)
            .frame(maxHeight: .infinity, alignment: .top)
            Divider()
            footer
        }
        .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { _ in
            session.refreshCapacities()
        }
    }

    private func scrollingIfNeeded<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let view = content()
        return ViewThatFits(in: .vertical) {
            view
            ScrollView { view }
        }
    }

    private var flowArrow: some View {
        Image(systemName: "arrow.right")
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(FilmCanTheme.textTertiary)
            .padding(.top, 40)
    }

    // Copy From
    private var sourcesPanel: some View {
        QCPanel(title: "COPY FROM",
                trailing: LFPlural(session.form.items.count, "%lld item", "%lld items")
                    + (totalSize.isEmpty ? "" : " · \(totalSize)"),
                style: .data()) {
            ForEach(Array(session.form.items.enumerated()), id: \.element.id) { index, item in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(index + 1)")
                        .font(FCType.metaStrong)
                        .foregroundColor(FilmCanTheme.onAccent)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(FilmCanTheme.brandYellow))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Label(item.name, systemImage: item.kind == .sound ? "waveform" : "sdcard.fill")
                                .font(FCType.itemTitle).lineLimit(1).truncationMode(.middle)
                                .help(item.name)
                            Spacer(minLength: 4)
                            if let bytes = session.sizes[item.path] {
                                Text(FilmCanFormatters.bytes(bytes))
                                    .font(FCType.meta).foregroundColor(FilmCanTheme.textSecondary)
                                    .fixedSize()
                            }
                        }
                        HStack(spacing: 8) {
                            Text(item.path).font(FCType.meta)
                                .foregroundColor(FilmCanTheme.textTertiary)
                                .lineLimit(1).truncationMode(.middle)
                                .help(item.path)
                            Spacer(minLength: 4)
                            if session.form.showsMediaKind {
                                CameraSoundSwitch(kind: item.kind) { session.form.setKind($0, for: item.path) }
                            }
                            EjectButton(path: item.path, cards: session.form.items.map(\.path),
                                        onEjected: { session.removeEjectedVolume(containing: item.path) },
                                        onError: session.showEjectError)
                            Button { session.removeSource(item.path) } label: { Image(systemName: "xmark") }
                                .accessibilityLabel("Remove source")
                                .buttonStyle(.plain).foregroundColor(FilmCanTheme.textSecondary)
                                .help("Remove source")
                        }
                        if let rollName = session.form.rollFolderFieldValue(for: item) {
                            RollFolderField(value: rollName) {
                                session.form.setRollNameOverride($0, for: item.path)
                            }
                        }
                    }
                }
            }
            Button { session.addSourceViaPanel() } label: {
                Label("Add source", systemImage: "plus")
            }
            .buttonStyle(.plain).foregroundColor(FilmCanTheme.accentText)
            .help("Or drop files and folders on this card")
        }
        .qcFileDrop { session.addSources($0) }
        .alert(
            LF("\"%@\" is a generic card name", String(describing: session.form.pendingGenericWarning.map { GenericCardName.baseName($0.name) } ?? "")),
            isPresented: Binding(
                get: { session.form.pendingGenericWarning != nil },
                set: { _ in }),
            presenting: session.form.pendingGenericWarning
        ) { item in
            Button(LF("Copy into \"%@\"", String(describing: session.form.suggestedRollName(for: item)))) {
                session.form.acceptGenericWarning()
            }
            Button("Continue Anyway", role: .cancel) { session.form.dismissGenericWarning() }
        } message: { _ in
            Text("Copying the contents puts every card's files in the same folder. If you copy several cards, their files will mix (C0001.MP4 exists on each card).")
        }
    }

    // Copy To
    private var destinationsPanel: some View {
        QCPanel(title: "SAVE TO", style: .data()) {
            ForEach(Array(session.form.destinations.enumerated()), id: \.element) { index, path in
                let connected = session.form.pathExists(path)
                let capacity = connected ? session.capacities[path] ?? (total: nil, available: nil) : (total: nil, available: nil)
                if index > 0 { Divider().padding(.vertical, 2) }
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label((path as NSString).lastPathComponent, systemImage: "externaldrive.fill")
                            .font(FCType.itemTitle).lineLimit(1)
                            .foregroundColor(connected ? nil : FilmCanTheme.textTertiary)
                        if !connected {
                            Text("Not connected").font(FCType.meta).foregroundColor(FilmCanTheme.brandOrange)
                        } else if let total = capacity.total, let free = capacity.available, total > 0 {
                            let held = session.holdsBackup(at: path)
                            let info = DriveCapacityInfo(requiredBytes: totalBytes, available: free, total: total,
                                                         treatBackupAsUsed: held)
                            DriveCapacityBar(info: info, requiredBytes: totalBytes)
                                .padding(.vertical, 2)
                            capacityLegend(info: info, free: free, total: total, alreadyThere: held)
                        } else {
                            Text(path).font(FCType.meta).foregroundColor(FilmCanTheme.textTertiary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                    Spacer()
                    if connected {
                        EjectButton(path: path,
                                    onEjected: { session.removeEjectedVolume(containing: path) },
                                    onError: session.showEjectError)
                    }
                    Button { session.removeDestination(path) } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Remove destination")
                        .buttonStyle(.plain).foregroundColor(FilmCanTheme.textSecondary)
                        .help("Remove destination")
                }
                if connected, !sharedTree { folderTree(for: path, autoEdit: path == session.form.connectedDestinations.first) }
            }
            Button { session.addDestinationViaPanel() } label: {
                Label("Add destination", systemImage: "plus")
            }
            .buttonStyle(.plain).foregroundColor(FilmCanTheme.accentText)
            .help("Or drop folders or drives on this card")
            if sharedTree, let first = session.form.connectedDestinations.first {
                Divider().padding(.vertical, 2)
                Text("Folders on every drive")
                    .font(FCType.metaStrong).foregroundColor(FilmCanTheme.textSecondary)
                folderTree(for: first, autoEdit: true)
            }
        }
        .qcFileDrop { session.addDestinations($0) }
    }

    /// One tree stands for every destination unless they would differ (a folder that
    /// exists on one drive only changes the "new" highlight).
    private var sharedTree: Bool {
        let destinations = session.form.connectedDestinations
        guard let first = destinations.first else { return false }
        let reference = session.form.treePreview(for: first)
        return destinations.dropFirst().allSatisfy { session.form.treePreview(for: $0) == reference }
    }

    // Settings
    private var settingsPanel: some View {
        QCPanel(title: "SETTINGS") {
            QCSettingRow(label: "Movie") {
                Picker("", selection: Binding(
                    get: { session.form.selectedFilmId },
                    set: { session.selectFilm($0) })) {
                    Text("No movie").tag(UUID?.none)
                    ForEach(session.form.savedFilms) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
            .help("A movie loads its folder settings and files this copy under it in history and the catalog. A change made here is for this copy only.")
            if let chips = session.form.presetChips {
                QCChipFlow(chips: chips).help(session.form.presetChipsHelp ?? "")
                if let note = session.form.presetChipsHelp {
                    Text(note)
                        .font(FCType.meta)
                        .foregroundColor(FilmCanTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Edit in FilmCan") {
                    QuickCopyCoordinator.shared.showMainWindow(film: session.form.selectedFilmId)
                }
                    .buttonStyle(.link)
            } else {
                QCSettingRow(label: "Verification") {
                    Picker("", selection: $session.form.verification) {
                        ForEach(VerifyMode.allCases) { Text($0.displayName.loc).tag($0) }
                    }
                }
                QCSettingRow(label: "If file exists") {
                    Picker("", selection: $session.form.duplicatePolicy) {
                        ForEach(OrganizationPreset.DuplicatePolicy.allCases.filter { $0 != .ask }) {
                            Text($0.displayName.loc).tag($0)
                        }
                    }
                }
                QCSettingRow(label: "Copy") {
                    Picker("", selection: $session.form.copyFolderContents) {
                        Text("The folder").tag(false)
                        Text("Its contents").tag(true)
                    }
                }
                QCSettingRow(label: SettingsWording.folderLayout) {
                    Picker("", selection: $session.form.organization) {
                        ForEach(QuickCopyFormModel.OrganizationMode.allCases) {
                            Text($0.displayName.loc).tag($0)
                        }
                    }
                }
            }
            if session.form.organizationActive {
                if session.form.showsProjectField {
                    QCSettingRow(label: SettingsWording.episode) {
                        TextField(SettingsWording.episode, text: $session.form.project).textFieldStyle(.roundedBorder)
                    }
                }
                if session.form.showsDayField {
                    QCSettingRow(label: "Shoot day (optional)") {
                        TextField(SettingsWording.shootDay, text: $session.form.day).textFieldStyle(.roundedBorder)
                    }
                }
            }
        }
    }

    /// Folders the copy will create under `destination`. Renames are shared by every
    /// destination; only the first one opens an empty required name by itself.
    private func folderTree(for destination: String, autoEdit: Bool) -> some View {
        let form = session.form
        return FolderTreePreview(
            lines: form.treePreview(for: destination),
            editing: FolderTreeEditing(
                autoEdit: autoEdit,
                copyContents: form.effectiveCopyFolderContents,
                copyModeEdited: form.copyFolderContentsOverride != nil,
                isEdited: { form.isFolderNameEdited(root: $0.isRoot, kind: $0.mediaKind) },
                onSetCopyContents: { session.form.setCopyFolderContents($0) },
                onResetCopyMode: { session.form.copyFolderContentsOverride = nil },
                onRename: { line, name in session.form.setFolderName(name, root: line.isRoot, kind: line.mediaKind) },
                onReset: { line in
                    if line.isRoot { session.form.rootFolderName = nil }
                    else if let kind = line.mediaKind { session.form.mediaFolderNames[kind] = nil }
                }))
    }

    // Footer
    private var footer: some View {
        let blocker = session.runBlocker
        return HStack {
            if let message = blocker?.message {
                Text(message).font(FCType.meta)
                    .foregroundColor(blocker?.isNextStep == true ? FilmCanTheme.textPrimary : FilmCanTheme.dangerText)
                    .lineLimit(2)
            } else if let warning = session.form.missingDestinationWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(FCType.meta).foregroundColor(FilmCanTheme.brandOrange)
                    .lineLimit(2)
            }
            Spacer()
            Button("Cancel") { session.window?.performClose(nil) }
                .keyboardShortcut(.cancelAction)
            Button("Run Now") { session.run() }
                .buttonStyle(FCPrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(blocker != nil)
        }
        .padding(12)
    }
}

// MARK: - Progress / result

struct QuickCopyProgressView: View {
    @ObservedObject var session: QuickCopySession
    @ObservedObject var worker: TransferViewModel

    private var destinations: [String] { session.runDestinations }
    private var skippedNames: String {
        session.form.destinations.filter { !destinations.contains($0) }
            .map { ($0 as NSString).lastPathComponent }.joined(separator: listSeparator)
    }
    /// Results are on screen (the run's tail may still be writing history etc.).
    private var finished: Bool { session.resultsComplete }
    private var fullyFinished: Bool { session.phase == .finished }

    static func endTitle(_ results: [TransferResult]) -> String {
        let failed = results.filter { !$0.success }
        if failed.isEmpty { return L("Finished") }
        if failed.count < results.count { return L("Finished, not on every drive") }
        let stopped = failed.allSatisfy { $0.destinationResults.first?.failureReason == .userCancel }
        return stopped ? L("Stopped") : L("Failed")
    }

    private func result(for destination: String) -> TransferResult? {
        worker.results.last { $0.destination == destination }
    }

    /// Where the engine put each source, once the destination has its result.
    private func rollFolders(for destination: String) -> [String: String] {
        guard let dest = result(for: destination)?.destinationResults.first else { return [:] }
        return dest.plannedRollFolders.merging(dest.rollFolders) { $1 }
    }

    private func shownFolders(for destination: String) -> [String] {
        let written = session.form.writtenFolders(rollFolders(for: destination))
        return written.isEmpty ? session.form.copyFolders(for: destination) : written
    }

    private var anySuccess: Bool { worker.results.contains { $0.success } }

    private var allActiveDestsVerifying: Bool {
        let active = worker.progress.perDestProgress.filter { dest in
            guard destinations.contains(dest.id) else { return false }
            if case .active = dest.status { return true }
            return false
        }
        return !active.isEmpty && active.allSatisfy(\.isVerifyOnly)
    }

    private func cardAccent(for destination: String) -> Color {
        if let info = worker.alreadyBackedUp {
            return color(QuickCopyResultText.alreadyBackedUp(warnings: info.reserves).tone)
        }
        if let result = result(for: destination) {
            return color(text(for: result).tone)
        }
        return finished ? FilmCanTheme.brandRed : FilmCanTheme.brandYellow
    }

    private func text(for result: TransferResult) -> QuickCopyResultText {
        QuickCopyResultText.of(result, verification: session.form.effectiveVerification,
                               unreadableNote: worker.unreadableNote)
    }

    private func color(_ tone: QuickCopyResultText.Tone) -> Color {
        switch tone {
        case .good: return FilmCanTheme.brandGreen
        case .warning: return FilmCanTheme.brandOrange
        case .danger: return FilmCanTheme.brandRed
        }
    }

    @ViewBuilder
    private func headline(_ text: QuickCopyResultText) -> some View {
        switch text.tone {
        case .good:
            Label(text.headline, systemImage: "checkmark.circle.fill").foregroundColor(FilmCanTheme.successText)
        case .warning:
            Label(text.headline, systemImage: "exclamationmark.triangle.fill").foregroundColor(FilmCanTheme.brandOrange)
        case .danger:
            Label(text.headline, systemImage: "exclamationmark.octagon.fill").foregroundColor(FilmCanTheme.dangerText)
        }
    }

    @ViewBuilder
    private func lines(_ text: QuickCopyResultText) -> some View {
        ForEach(Array(text.lines.enumerated()), id: \.offset) { _, line in
            if line.isAlert {
                Label(line.text, systemImage: "exclamationmark.octagon.fill")
                    .font(FCType.meta).foregroundColor(FilmCanTheme.dangerText)
            } else {
                Text(line.text).font(FCType.meta).foregroundColor(FilmCanTheme.brandOrange)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    if !fullyFinished { DriveFlushBanner(activeDests: worker.progress.perDestProgress) }
                    SourceNoticeList(notices: Array(worker.sourceNotices(for: nil).values))
                    ForEach(destinations, id: \.self) { destination in
                        destinationCard(destination)
                    }
                    if !skippedNames.isEmpty {
                        Label(LF("Not connected, nothing copied there: %@", String(describing: skippedNames)),
                              systemImage: "exclamationmark.triangle.fill")
                            .font(FCType.meta).foregroundColor(FilmCanTheme.brandOrange)
                    }
                }
                .padding(16)
            }
            Divider()
            footer
        }
        .sheet(item: duplicatePromptBinding) { prompt in
            DuplicatePromptSheet(
                prompt: prompt,
                onDecision: { action, applyToAll, counterTemplate in
                    worker.submitDuplicateResolution(
                        action: action,
                        applyToAll: applyToAll,
                        counterTemplate: counterTemplate
                    )
                },
                onCancel: {
                    worker.cancelRunFromDuplicatePrompt()
                }
            )
            .interactiveDismissDisabled()
        }
        .sheet(item: rollIdentityPromptBinding) { prompt in
            RollIdentitySheet(prompt: prompt) { isResume in
                worker.submitRollIdentity(isResume: isResume)
            }
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: unreadablePromptBinding) {
            UnreadableFilesSheet(
                paths: worker.pendingUnreadableFiles,
                sources: worker.promptSources,
                onContinue: { worker.resolveUnreadable(proceed: true) },
                onCancel: { worker.resolveUnreadable(proceed: false) }
            )
        }
    }

    // Each binding captures the prompt it was built for, so a late dismissal write
    // answers that prompt (never a newer one) and the engine is always resumed.
    private var duplicatePromptBinding: Binding<DuplicatePrompt?> {
        let shown = worker.activeDuplicatePrompt?.id
        return Binding(
            get: { worker.activeDuplicatePrompt },
            set: { if $0 == nil, let shown { worker.dismissDuplicatePrompt(id: shown) } }
        )
    }

    private var rollIdentityPromptBinding: Binding<RollIdentityPrompt?> {
        let shown = worker.activeRollIdentityPrompt?.id
        return Binding(
            get: { worker.activeRollIdentityPrompt },
            set: { if $0 == nil, let shown { worker.dismissRollIdentityPrompt(id: shown) } }
        )
    }

    private var unreadablePromptBinding: Binding<Bool> {
        let shown = worker.pendingUnreadableFiles
        return Binding(
            get: { !worker.pendingUnreadableFiles.isEmpty },
            set: { if !$0 { worker.dismissUnreadablePrompt(paths: shown) } }
        )
    }

    private var header: some View {
        HStack {
            if finished && !fullyFinished {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Finalizing…").font(FilmCanFont.title(18))
                }
            } else {
                Text(fullyFinished ? Self.endTitle(worker.results) : (allActiveDestsVerifying ? L("Verifying…") : L("Copying…")))
                    .font(FilmCanFont.title(18))
            }
            Spacer()
            Text(LFPlural(session.form.items.count, "%lld item", "%lld items") + " → " + LFPlural(destinations.count, "%lld destination", "%lld destinations"))
                .font(FCType.meta).foregroundColor(FilmCanTheme.textSecondary)
        }
    }

    @ViewBuilder
    private func destinationCard(_ destination: String) -> some View {
        let name = (destination as NSString).lastPathComponent
        QCPanel(title: name, style: .data(icon: "externaldrive.fill", accent: cardAccent(for: destination))) {
            ForEach(shownFolders(for: destination), id: \.self) { folder in
                Button { openInFinder(folder, under: destination) } label: {
                    Label(folder, systemImage: "folder")
                        .font(FCType.meta).lineLimit(1).truncationMode(.middle)
                }
                .buttonStyle(.link)
                .help("Open in Finder")
            }
            if let info = worker.alreadyBackedUp {
                let text = QuickCopyResultText.alreadyBackedUp(warnings: info.reserves)
                headline(text)
                lines(text)
            } else if let result = result(for: destination) {
                resultRow(result)
            } else if finished {
                let fallback = worker.results.first(where: { !$0.success })?.errorMessage
                Label(fallback ?? L("Not completed"), systemImage: "xmark.circle.fill")
                    .foregroundColor(FilmCanTheme.dangerText)
            } else {
                let live = worker.progress.perDestProgress.sharedTimingRow(for: destination)
                    ?? DestProgress(id: destination, displayName: name, status: .preparing,
                                    verifyMode: session.form.effectiveVerification)
                InlineFanOutProgress(progress: live, showPill: true,
                                     multiDestination: destinations.count > 1)
            }
        }
    }

    @ViewBuilder
    private func resultRow(_ result: TransferResult) -> some View {
        let text = text(for: result)
        if result.success {
            VStack(alignment: .leading, spacing: 4) {
                FanOutProgressBar(copyFraction: 1, verifyFraction: 1, status: .complete)
                headline(text)
                Text(LFPlural(result.filesTransferred, "%lld file copied", "%lld files copied")
                     + (result.filesSkipped > 0
                        ? clauseSeparator + LF("%@ already there", String(describing: result.filesSkipped)) : ""))
                    .font(FCType.meta).foregroundColor(FilmCanTheme.textSecondary)
                lines(text)
            }
        } else {
            let stopped = text.tone == .warning
            Label(text.headline, systemImage: stopped ? "stop.circle.fill" : "xmark.circle.fill")
                .foregroundColor(stopped ? FilmCanTheme.brandOrange : FilmCanTheme.dangerText)
            lines(text)
        }
    }

    private var footer: some View {
        HStack {
            if finished {
                Button("Show in Finder") { revealInFinder() }
                    .disabled(!(anySuccess || worker.alreadyBackedUp != nil))
                Button("Back to settings") { session.backToSetup() }
                    .disabled(!fullyFinished)
                Spacer()
                Button("Close") { session.window?.performClose(nil) }
                    .buttonStyle(FCPrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!fullyFinished)
            } else {
                let pending = worker.progress.perDestProgress.map(\.pendingVerifyFiles).max() ?? 0
                if session.stopRequested, !session.stopNowRequested, pending > 0 {
                    Text(DestinationListView.stoppingMessage(pendingVerifyFiles: pending,
                                                             destinationCount: destinations.count))
                        .font(FCType.metaStrong)
                        .foregroundColor(FilmCanTheme.textSecondary)
                }
                Spacer()
                if session.stopRequested, !session.stopNowRequested, pending > 0 {
                    Button("Stop Now") { session.stopNow() }
                        .tint(FilmCanTheme.dangerText)
                }
                Button(session.stopRequested ? L("Stopping…") : L("Stop")) { session.stop() }
                    .disabled(session.stopRequested)
            }
        }
        .padding(12)
    }

    /// Before the copy creates it, the folder may not exist yet: open the nearest
    /// existing parent, never above the destination.
    private func openInFinder(_ folder: String, under destination: String) {
        var path = folder
        while !FileManager.default.fileExists(atPath: path), path.count > destination.count {
            path = (path as NSString).deletingLastPathComponent
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    private func revealInFinder() {
        let destination: String
        if worker.alreadyBackedUp != nil {
            guard let first = destinations.first else { return }
            destination = first
        } else {
            guard let ok = worker.results.first(where: { $0.success }) else { return }
            destination = ok.destination
        }
        let path = session.form.revealPath(for: destination, rollFolders: rollFolders(for: destination))
        let target = FileManager.default.fileExists(atPath: path) ? path : destination
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: target)])
    }
}
