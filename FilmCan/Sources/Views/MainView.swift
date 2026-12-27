import SwiftUI
import AppKit

extension Notification.Name {
    static let filmCanShowCatalogPane = Notification.Name("filmCanShowCatalogPane")
    static let filmCanToggleMovieSettings = Notification.Name("filmCanToggleMovieSettings")
    static let filmCanStepMovie = Notification.Name("filmCanStepMovie")
    static let filmCanToggleHistory = Notification.Name("filmCanToggleHistory")
}

struct MainView: View {
    enum RightPane { case none, history, catalog }

    @EnvironmentObject var appState: AppState
    @StateObject private var listViewModel = BackupListViewModel()
    @ObservedObject private var transferViewModel = TransferViewModel.shared
    @ObservedObject private var storage = ConfigurationStorage.shared
    @ObservedObject private var catalogStore = MediaCatalogStore.shared
    @ObservedObject private var rollStore = RollNumberingStore.shared
    @State private var rightPane: RightPane = .history
    @State private var demoError: String?
    /// What "Stop the demo" left on the demo drives because it is not from the demo.
    @State private var keptDemoFiles: [URL] = []
    @State private var showNewMovieChoice = false
    @State private var catalogDragStartWidth: Double?
    @AppStorage("catalogPaneWidth") private var catalogPaneWidth: Double = 380
    /// Shared with `BackupEditorView`: the movie settings panel is open.
    @AppStorage("movieSettingsPanelOpen") private var wantsMovieSettings = false
    @State private var showQuickTour: Bool = false
    @State private var quickTourIndex: Int = 0
    @State private var quickTourNameConfirmed: Bool = false
    @State private var quickTourInitialBackupIds: Set<UUID> = []
    @State private var lastTourCanAdvance: Bool = false
    @State private var showDonationPrompt: Bool = false
    @State private var donationPromptTransferCount: Int = 0
    @State private var pendingDonationPromptCheck: Bool = false
    @State private var isAttachedToDriveTicker = false
    @State private var hostWindow: NSWindow?
    @AppStorage("didShowQuickTour") private var didShowQuickTour: Bool = false
    @AppStorage("donationPromptSuppressed") private var donationPromptSuppressed: Bool = false
    @AppStorage("donationLastPromptCount") private var donationLastPromptCount: Int = 0
    @AppStorage("appearanceAccentHex") private var appearanceAccentHex: String = AppearanceDefaults.accentHex
    @AppStorage("appearanceAccentMode") private var appearanceAccentMode: String = AppearanceDefaults.accentMode
    @AppStorage("appearanceSuccessHex") private var appearanceSuccessHex: String = AppearanceDefaults.successHex
    @AppStorage("appearanceBackgroundHex") private var appearanceBackgroundHex: String = AppearanceDefaults.backgroundHex
    @AppStorage("appearanceSidebarHex") private var appearanceSidebarHex: String = AppearanceDefaults.sidebarHex
    @AppStorage("appearancePanelHex") private var appearancePanelHex: String = AppearanceDefaults.panelHex
    @AppStorage("appearanceTextHex") private var appearanceTextHex: String = AppearanceDefaults.textHex
    
    var body: some View {
        decoratedContent
            .frame(minWidth: MainWindowLayout.minimumWidth(rightPaneWidth: rightPaneWidth))
            .background(MainWindowReader(window: $hostWindow))
            .onAppear {
                if !didShowQuickTour {
                    startTour()
                }
                if !isAttachedToDriveTicker {
                    isAttachedToDriveTicker = true
                    DriveListTicker.shared.attach()
                }
                scheduleDonationPromptCheck()
            }
            .onDisappear {
                if isAttachedToDriveTicker {
                    isAttachedToDriveTicker = false
                    DriveListTicker.shared.detach()
                }
            }
            .onChange(of: canAdvanceTourStep) { completed in
                if showQuickTour && completed && !lastTourCanAdvance && currentTourStep.requirement != .none {
                    if currentTourStep.autoAdvance {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            advanceTour(by: 1)
                        }
                    }
                }
                lastTourCanAdvance = completed
            }
            .onChange(of: quickTourIndex) { _ in
                lastTourCanAdvance = canAdvanceTourStep
                updateTourSideEffects()
            }
            .onChange(of: showQuickTour) { _ in
                lastTourCanAdvance = canAdvanceTourStep
                updateTourSideEffects()
                if !showQuickTour && pendingDonationPromptCheck {
                    pendingDonationPromptCheck = false
                    evaluateDonationPrompt()
                }
            }
            .onChange(of: storage.configurations) { _ in
                guard showQuickTour, currentTourStep.requirement == .createdBackup else { return }
                if canAdvanceTourStep {
                    advanceTour(by: 1)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .filmCanNewMovie)) { _ in
                guard MainWindowTarget.shouldHandle(in: hostWindow) else { return }
                showNewMovieChoice = true
            }
            .sheet(isPresented: $showNewMovieChoice) {
                NewMovieChoice(appState: appState) { showNewMovieChoice = false }
            }
            // Here: the demo's banner is gone as soon as its movie is.
            .alert("Some copies in the demo drives are not from the demo. They were kept.", isPresented: Binding(
                get: { !keptDemoFiles.isEmpty }, set: { if !$0 { keptDemoFiles = [] } })
            ) {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(keptDemoFiles)
                    keptDemoFiles = []
                }
                Button("OK", role: .cancel) { keptDemoFiles = [] }
            }
            .onReceive(NotificationCenter.default.publisher(for: .filmCanToggleMovieSettings)) { _ in
                guard MainWindowTarget.shouldHandle(in: hostWindow), selectedConfig != nil else { return }
                toggleMovieSettings()
            }
            .onReceive(NotificationCenter.default.publisher(for: .filmCanStepMovie)) { note in
                guard MainWindowTarget.shouldHandle(in: hostWindow), let delta = note.object as? Int,
                      let id = MovieTabStep.target(from: appState.selectedConfigId,
                                                   in: listViewModel.filteredConfigurations.map(\.id), by: delta),
                      let config = listViewModel.filteredConfigurations.first(where: { $0.id == id }) else { return }
                NSApp.keyWindow?.makeFirstResponder(nil)
                appState.selectConfig(config)
            }
            .onReceive(NotificationCenter.default.publisher(for: .filmCanToggleHistory)) { _ in
                guard MainWindowTarget.shouldHandle(in: hostWindow) else { return }
                togglePane(.history)
            }
            .focusedSceneValue(\.mainWindowMenuState, MainWindowMenuState(
                hasMovie: selectedConfig != nil,
                isRunning: selectedConfig.map { transferViewModel.isTransferActive(for: $0.id) } ?? false,
                movieCount: listViewModel.filteredConfigurations.count))
            .onReceive(NotificationCenter.default.publisher(for: .filmCanShowCatalogPane)) { _ in
                guard MainWindowTarget.shouldHandle(in: hostWindow), rightPane != .catalog else { return }
                withAnimation(.easeInOut(duration: 0.2)) { rightPane = .catalog }
            }
            .onReceive(NotificationCenter.default.publisher(for: .filmCanRestartTour)) { _ in
                guard MainWindowTarget.shouldHandle(in: hostWindow) else { return }
                didShowQuickTour = false
                startTour()
            }
            .onReceive(NotificationCenter.default.publisher(for: .filmCanTourNameConfirmed)) { _ in
                guard MainWindowTarget.shouldHandle(in: hostWindow) else { return }
                guard showQuickTour, currentTourStep.requirement == .renamedBackup else { return }
                let name = selectedConfig?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                quickTourNameConfirmed = !name.isEmpty
            }
            .onReceive(NotificationCenter.default.publisher(for: .filmCanTourNameSubmitted)) { _ in
                guard MainWindowTarget.shouldHandle(in: hostWindow) else { return }
                guard showQuickTour, currentTourStep.requirement == .renamedBackup else { return }
                let name = selectedConfig?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !name.isEmpty else { return }
                quickTourNameConfirmed = true
                advanceTour(by: 1)
            }
            .sheet(isPresented: $showDonationPrompt, onDismiss: {
                recordDonationSkipIfNeeded()
            }) {
                DonationPromptView(
                    transferCount: donationPromptTransferCount,
                    onSkip: handleDonationSkip,
                    onDonated: handleDonationDonated
                )
            }
    }

    private var baseContent: some View {
        mainContent
            .background(FilmCanTheme.backgroundGradient)
            .background(WindowTitleSetter(title: windowTitle))
    }

    private var insetContent: some View {
        baseContent.safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                topBar
                StorageErrorBanner(
                    loadError: storage.lastLoadError,
                    saveError: storage.lastSaveError,
                    savingIsBlocked: storage.saveIsBlocked,
                    notices: storage.restoredNotices + [catalogStore.notice, rollStore.notice].compactMap { $0 }
                )
                DeliveryProblemBanner()
            }
        }
    }

    private var overlayContent: some View {
        insetContent
            .coordinateSpace(name: TourCoordinateSpace.name)
            .overlayPreferenceValue(TourAnchorPreferenceKey.self) { anchors in
                quickTourOverlay(anchors: anchors)
            }
    }

    private var decoratedContent: some View {
        overlayContent
            .accentColor(FilmCanTheme.brandYellow)
            .textSelection(.enabled)
            .id(appearanceSignature)
    }

    @ViewBuilder
    private var mainContent: some View {
        HStack(spacing: 0) {
            // With history or the catalog open the editor keeps room for its cards
            // (below ~500 pt its title and drive names broke letter by letter).
            editorPanel
                .frame(minWidth: rightPane == .none ? 0 : MainWindowLayout.editorMinWidthWithPane)
            switch rightPane {
            case .none:
                EmptyView()
            case .history:
                Divider()
                    .ignoresSafeArea()
                TransferHistoryView(transferViewModel: transferViewModel)
                    .frame(width: 250)
                    .transition(.move(edge: .trailing))
                    .tourAnchor("historyPanel")
            case .catalog:
                Divider()
                    .ignoresSafeArea()
                catalogPane
                    .transition(.move(edge: .trailing))
            }
        }
    }

    /// Width of the open history or catalog pane, 0 when none is open.
    private var rightPaneWidth: CGFloat {
        switch rightPane {
        case .none: return 0
        case .history: return 250
        case .catalog: return clampedCatalogWidth
        }
    }

    private var clampedCatalogWidth: CGFloat {
        CGFloat(min(max(catalogPaneWidth, 250), 420))
    }

    /// The Catalog follows the selected movie tab.
    private var catalogScope: CatalogScope? {
        CatalogScope.selected(in: appState)
    }

    private var catalogPane: some View {
        VStack(spacing: 0) {
            Text(catalogScope.map { LF("Catalog — %@", String(describing: $0.movieName)) } ?? L("Catalog — all movies"))
                .font(FCType.itemTitle)
                .foregroundColor(FilmCanTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            Divider().background(FilmCanTheme.cardStroke)
            CatalogView(paneWidth: clampedCatalogWidth, scope: catalogScope)
                .environmentObject(catalogStore)
        }
        .frame(width: clampedCatalogWidth)
        .background(FilmCanTheme.sidebar)
        .overlay(alignment: .leading) {
            Color.clear
                .frame(width: 6)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                }
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            let start = catalogDragStartWidth ?? Double(clampedCatalogWidth)
                            catalogDragStartWidth = start
                            catalogPaneWidth = min(max(start - Double(value.translation.width), 250), 420)
                        }
                        .onEnded { _ in catalogDragStartWidth = nil }
                )
                .accessibilityLabel("Resize catalog pane")
        }
    }

    private func togglePane(_ pane: RightPane) {
        withAnimation(.easeInOut(duration: 0.2)) {
            rightPane = (rightPane == pane) ? .none : pane
        }
    }

    @ViewBuilder
    private var editorPanel: some View {
        if let configId = appState.selectedConfigId,
           let config = appState.storage.configurations.first(where: { $0.id == configId }) {
            VStack(spacing: 0) {
                if DemoSession.isDemo(config.id) {
                    DemoBanner(canStop: !transferViewModel.isTransferActive(for: config.id), onStop: stopDemo)
                }
                BackupEditorView(
                    config: config,
                    transferViewModel: transferViewModel,
                    isHistoryVisible: rightPane != .none,
                    rightPaneWidth: rightPane == .catalog ? clampedCatalogWidth : 250,
                    onToggleHistory: { togglePane(.history) },
                    onCloseRightPane: {
                        withAnimation(.easeInOut(duration: 0.2)) { rightPane = .none }
                    }
                )
                .id(config.id)
            }
        } else {
            emptyStateView
        }
    }

    private var topBar: some View {
        HStack(spacing: 20) {
            BackupListView(
                viewModel: listViewModel,
                transferViewModel: transferViewModel,
                appState: appState,
                trailingInset: 0
            )

            HStack(spacing: 4) {
                movieSettingsButton
                historyButton
                catalogButton
            }
            .padding(.trailing, 8)
        }
        .frame(height: 44)
        .background(FilmCanTheme.sidebar)
        .overlay(alignment: .bottom) {
            Divider()
                .background(FilmCanTheme.cardStroke)
        }
    }

    @ViewBuilder
    private func quickTourOverlay(anchors: [String: CGRect]) -> some View {
        if showQuickTour {
            QuickTourView(
                isPresented: $showQuickTour,
                didShowTour: $didShowQuickTour,
                steps: QuickTourStep.defaultSteps,
                currentIndex: quickTourIndex,
                canAdvance: canAdvanceTourStep,
                anchors: anchors,
                onBack: { advanceTour(by: -1) },
                onNext: { advanceTour(by: 1) },
                onDone: finishTour,
                onSkip: { showQuickTour = false }
            )
        }
    }

    private var appearanceSignature: String {
        [
            appearanceAccentHex,
            appearanceAccentMode,
            appearanceSuccessHex,
            appearanceBackgroundHex,
            appearanceSidebarHex,
            appearancePanelHex,
            appearanceTextHex
        ].joined(separator: "|")
    }

    private var emptyStateView: some View {
        VStack(spacing: 24) {
            Spacer()
            
            Image(systemName: appState.storage.configurations.isEmpty ? "externaldrive.badge.questionmark" : "externaldrive.badge.plus")
                .font(.system(size: 80))
                .foregroundColor(FilmCanTheme.accentText.opacity(0.7))
            
            VStack(spacing: 8) {
                Text(appState.storage.configurations.isEmpty ? "No Movies Yet" : "No Movie Selected")
                    .font(FCType.display)
                Text(appState.storage.configurations.isEmpty
                    ? "Create your first movie to get started"
                    : "Select a movie tab above or create a new one")
                    .font(FilmCanFont.body(15))
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            
            HoverButton(action: { showNewMovieChoice = true }) {
                Label(appState.storage.configurations.isEmpty ? "Create First Movie" : "Create New Movie", systemImage: "plus.circle.fill")
                    .font(FCType.cardTitle)
                    .foregroundColor(FilmCanTheme.onAccent)
            }
            .buttonStyle(.borderedProminent)
            .tint(FilmCanTheme.brandYellow)
            .controlSize(.large)

            if !DemoSession.isRunning(storage: appState.storage) {
                VStack(spacing: 6) {
                    Button("Try with made-up cards", action: startDemo)
                        .controlSize(.large)
                    Text("Creates a demo movie with two made-up cards and two made-up drives, as folders on this Mac. The copy is real. \u{201C}Stop the demo\u{201D} removes everything it made.")
                        .font(FCType.meta)
                        .foregroundColor(FilmCanTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
            }
            
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
        .background(FilmCanTheme.backgroundGradient)
        .alert("The demo could not be prepared", isPresented: Binding(
            get: { demoError != nil }, set: { if !$0 { demoError = nil } })
        ) {
            Button("OK", role: .cancel) { demoError = nil }
        } message: {
            Text(demoError ?? "")
        }
    }

    private func startDemo() {
        do {
            let config = try DemoSession.start(storage: appState.storage, catalog: MediaCatalogStore.shared,
                                               rollStore: RollNumberingStore.shared,
                                               isCopying: { transferViewModel.isTransferActive(for: $0) })
            appState.selectedConfigId = config.id
        } catch {
            demoError = error.localizedDescription
        }
    }

    private func stopDemo() {
        let demoId = DemoSession.demoConfigId()
        let outcome = DemoSession.end(storage: appState.storage, catalog: MediaCatalogStore.shared,
                                      rollStore: RollNumberingStore.shared,
                                      isCopying: { transferViewModel.isTransferActive(for: $0) })
        if case .keptFiles(let kept) = outcome { keptDemoFiles = kept }
        if outcome != .copyRunning, appState.selectedConfigId == demoId {
            appState.selectedConfigId = appState.storage.configurations.first?.id
        }
    }

    private var catalogButton: some View {
        let atRisk = !MediaCatalog.atRisk(catalogStore.rolls).isEmpty
        let active = rightPane == .catalog
        return Button(action: { togglePane(.catalog) }) {
            Image(systemName: active ? "books.vertical.fill" : "books.vertical")
                .foregroundColor(active ? FilmCanTheme.textPrimary : FilmCanTheme.textSecondary)
                .font(.system(size: 13, weight: .semibold))
                .padding(6)
        }
        .frame(width: 28, height: 28)
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if atRisk {
                Circle().fill(FilmCanTheme.brandOrange).frame(width: 7, height: 7)
            }
        }
        .help("Catalog — where every roll is")
        .accessibilityLabel(active ? "Hide catalog" : "Show catalog")
        .accessibilityValue(atRisk ? "Some rolls are on one drive only" : "")
    }

    /// Opens the selected movie's settings in the side panel, in place of history or
    /// the catalog (one side pane at a time).
    private var movieSettingsButton: some View {
        let active = isMovieSettingsOpen
        return Button(action: toggleMovieSettings) {
            Image(systemName: "slider.horizontal.3")
                .symbolVariant(active ? .fill : .none)
                .foregroundColor(active ? FilmCanTheme.textPrimary : FilmCanTheme.textSecondary)
                .font(.system(size: 13, weight: .semibold))
                .padding(6)
        }
        .frame(width: 28, height: 28)
        .buttonStyle(.plain)
        .disabled(selectedConfig == nil)
        .help(SettingsWording.movieSettings.loc)
        .accessibilityLabel(active ? "Hide movie settings" : "Show movie settings")
        .tourAnchor("optionsTabs")
    }

    private var isMovieSettingsOpen: Bool {
        selectedConfig != nil
            && MovieSettingsPanel.isShown(wantsOpen: wantsMovieSettings, otherPaneOpen: rightPane != .none)
    }

    private func toggleMovieSettings() {
        withAnimation(.easeInOut(duration: 0.2)) {
            if isMovieSettingsOpen {
                wantsMovieSettings = false
            } else {
                rightPane = .none
                wantsMovieSettings = true
            }
        }
    }

    private var historyButton: some View {
        let active = rightPane == .history
        return Button(action: { togglePane(.history) }) {
            Image(systemName: active ? "clock.fill" : "clock")
                .foregroundColor(active ? FilmCanTheme.textPrimary : FilmCanTheme.textSecondary)
                .font(.system(size: 13, weight: .semibold))
                .padding(6)
        }
        .frame(width: 28, height: 28)
        .buttonStyle(.plain)
        .help("History")
        .accessibilityLabel(active ? "Hide history" : "Show history")
        .tourAnchor("historyButton")
    }

    private var currentTourStep: QuickTourStep {
        QuickTourStep.defaultSteps[min(max(quickTourIndex, 0), QuickTourStep.defaultSteps.count - 1)]
    }

    /// Hidden in the title bar; names the window in the Window menu and Mission Control.
    private var windowTitle: String {
        let name = selectedConfig?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "FilmCan" : name
    }

    private var selectedConfig: BackupConfiguration? {
        guard let configId = appState.selectedConfigId else { return nil }
        return appState.storage.configurations.first { $0.id == configId }
    }

    private var canAdvanceTourStep: Bool {
        switch currentTourStep.requirement {
        case .none:
            return true
        case .hasBackup:
            return !storage.configurations.isEmpty
        case .createdBackup:
            let ids = Set(storage.configurations.map { $0.id })
            return !ids.subtracting(quickTourInitialBackupIds).isEmpty
        case .renamedBackup:
            return quickTourNameConfirmed
        case .hasSource:
            return !(selectedConfig?.sourcePaths.isEmpty ?? true)
        case .hasDestination:
            return !(selectedConfig?.destinationPaths.isEmpty ?? true)
        }
    }

    private func startTour() {
        quickTourIndex = 0
        quickTourNameConfirmed = false
        quickTourInitialBackupIds = Set(storage.configurations.map { $0.id })
        showQuickTour = true
        lastTourCanAdvance = canAdvanceTourStep
        updateTourSideEffects()
    }

    private func finishTour() {
        didShowQuickTour = true
        showQuickTour = false
    }

    private func advanceTour(by delta: Int) {
        let next = min(max(quickTourIndex + delta, 0), QuickTourStep.defaultSteps.count - 1)
        quickTourIndex = next
        if currentTourStep.requirement == .renamedBackup {
            quickTourNameConfirmed = false
        }
        updateTourSideEffects()
    }

    private func updateTourSideEffects() {
        appState.activeTourTargetId = showQuickTour ? currentTourStep.targetId : nil
        if currentTourStep.targetId == "historyPanel", rightPane != .history {
            withAnimation(.easeInOut(duration: 0.2)) {
                rightPane = .history
            }
        }
    }

    private func scheduleDonationPromptCheck() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if showQuickTour {
                pendingDonationPromptCheck = true
                return
            }
            evaluateDonationPrompt()
        }
    }

    private func evaluateDonationPrompt() {
        guard !donationPromptSuppressed else { return }
        let count = storage.totalTransferCount
        guard count >= 3 else { return }
        let shouldPrompt = (count == 3) || (count % 100 == 0)
        guard shouldPrompt else { return }
        guard donationLastPromptCount != count else { return }
        donationPromptTransferCount = count
        showDonationPrompt = true
    }

    private func recordDonationSkipIfNeeded() {
        guard donationPromptTransferCount > 0 else { return }
        donationLastPromptCount = donationPromptTransferCount
    }

    private func handleDonationSkip() {
        recordDonationSkipIfNeeded()
        showDonationPrompt = false
    }

    private func handleDonationDonated() {
        donationPromptSuppressed = true
        recordDonationSkipIfNeeded()
        showDonationPrompt = false
    }
}

// MARK: - Hover Button

struct HoverButton<Label: View>: View {
    let action: () -> Void
    let label: () -> Label
    @State private var isHovered = false
    
    init(action: @escaping () -> Void, @ViewBuilder label: @escaping () -> Label) {
        self.action = action
        self.label = label
    }
    
    var body: some View {
        Button(action: action, label: label)
            .scaleEffect(isHovered ? 1.05 : 1.0)
            .animation(.easeInOut(duration: 0.15), value: isHovered)
            .onHover { hovering in isHovered = hovering }
    }
}

// MARK: - Results View

struct ResultsView: View {
    let results: [TransferResult]
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Image(systemName: results.allSatisfy { $0.success } ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.title)
                    .foregroundColor(results.allSatisfy { $0.success } ? FilmCanTheme.brandGreen : .orange)
                Text(results.allSatisfy { $0.success } ? "Backup Complete" : "Backup Completed with Issues")
                    .font(.title2)
                Spacer()
            }
            .padding()
            
            List(results) { result in
                HStack {
                    Image(systemName: result.success ? "checkmark.circle" : "xmark.circle")
                        .foregroundColor(result.success ? FilmCanTheme.brandGreen : .red)
                    VStack(alignment: .leading) {
                        Text(result.destination)
                            .font(.headline)
                        Text(result.summary.loc)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(result.formattedDuration.loc)
                        .foregroundColor(.secondary)
                }
            }
            
            HStack {
                Spacer()
                Button("Close") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .frame(width: 500, height: 400)
    }
}

enum MainWindowLayout {
    /// The editor alone stays readable down to this width (the window's minimum).
    static let windowMinWidth: CGFloat = 640
    /// Editor width kept when history or the catalog is open beside it.
    static let editorMinWidthWithPane: CGFloat = 500

    /// The window's minimum width. Set on the window's root view, not inside: an outer
    /// minimum replaces the inner ones, so a pane opened in a narrow window was cut off.
    static func minimumWidth(rightPaneWidth: CGFloat) -> CGFloat {
        guard rightPaneWidth > 0 else { return windowMinWidth }
        return max(windowMinWidth, editorMinWidthWithPane + rightPaneWidth + 1)
    }
}
