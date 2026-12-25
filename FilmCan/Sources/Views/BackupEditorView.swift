import SwiftUI
import Foundation

struct BackupEditorView: View {
    let config: BackupConfiguration
    @StateObject var viewModel: BackupEditorViewModel
    @StateObject var organizationModel: OrganizationEditorModel
    @ObservedObject var transferViewModel: TransferViewModel
    let isHistoryVisible: Bool
    let onToggleHistory: () -> Void
    /// Closes the history / catalog pane: the movie settings panel takes its place.
    let onCloseRightPane: () -> Void
    @EnvironmentObject var appState: AppState
    /// The user asked for the movie settings panel (kept across movies and launches).
    @AppStorage("movieSettingsPanelOpen") var wantsMovieSettings = false



    @State var showFolderPicker = false
    @State var folderPickerMode: FolderPickerMode = .destination
    @State var previewInfo = PreviewInfo()
    /// Bytes of this job each destination holds per the Catalog (survives a relaunch).
    @State var catalogHeldBytes: [String: Int64] = [:]
    /// Files the checksum list on each destination already proves (`manifestHeld`).
    @State var manifestHeldBytes: [String: Int64] = [:]
    @State var isEditingName = false
    @FocusState var isNameFocused: Bool
    @State var optionsAvailableWidth: CGFloat = 0
    @State var showSpaceWarning = false
    @State var spaceWarningMessage = ""
    @State var showDuplicateNameWarning = false
    @State var duplicateNameWarningMessage = ""
    @State var showEarlierCopyWarning = false
    @State var earlierCopyWarningMessage = ""
    /// True while the Run checks read the cards off the main thread.
    @State var isPreparingRun = false
    @State var showSettingsExport = false
    @State var settingsExportDocument = JSONExportDocument(data: Data())
    /// Which groups of the movie settings panel are open (see `MovieSettingsSections`).
    @AppStorage("movieSettingsOpenGroups") var openSettingsGroups = MovieSettingsSections.defaultStored
    @State var hostWindow: NSWindow?
    @State var didLoadDestinations = false
    // Defer the options card mount one runloop after the editor appears so a
    // Film-tab switch (.id(config.id) rebuilds the whole editor) paints the
    // overview instantly; the heavy options tree fades in next frame.
    @State var optionsReady = false
    @State var netflixValidation: NetflixValidationInfo?
    @State var lastDriveRefresh: Date = .distantPast
    @State var driveScanGate = DriveScanGate()
    @State var driveRefreshCounter: Int = 0
    @State var forcedRefreshCounter: Int = 0
    @ObservedObject private var driveCache = DriveInfoCache.shared
    let optionToggleWidth: CGFloat = 60
    let optionMenuWidth: CGFloat = 140
    let optionTextWidth: CGFloat = 320
    let basicOptionTextWidth: CGFloat = 268
    let optionSpacing: CGFloat = 20
    let optionIconWidth: CGFloat = 32
    let historyPanelWidth: CGFloat

    enum OptionsTab: String, CaseIterable, Identifiable {
        case basic, source, destinations, logs

        var id: String { rawValue }

        /// Key remembered for an open group of the movie settings panel.
        var sectionKey: String {
            switch self {
            case .basic: return "basic"
            case .source: return "source"
            case .destinations: return "destinations"
            case .logs: return "logs"
            }
        }

        var shortTitle: String { MovieSettingsSections.title(sectionKey) }
    }
    
    enum FolderPickerMode {
        case destination, customLog
    }
    
    init(
        config: BackupConfiguration,
        transferViewModel: TransferViewModel,
        isHistoryVisible: Bool,
        rightPaneWidth: CGFloat = 250,
        onToggleHistory: @escaping () -> Void,
        onCloseRightPane: @escaping () -> Void = {}
    ) {
        self.onCloseRightPane = onCloseRightPane
        self.historyPanelWidth = rightPaneWidth
        self.config = config
        let vm = BackupEditorViewModel(config: config)
        _viewModel = StateObject(wrappedValue: vm)
        _organizationModel = StateObject(wrappedValue: OrganizationEditorModel(viewModel: vm))
        self.transferViewModel = transferViewModel
        self.isHistoryVisible = isHistoryVisible
        self.onToggleHistory = onToggleHistory
    }
    
    private func editorDidAppear() {
        // The panel was left open: it wins over the history pane a new window starts with.
        if wantsMovieSettings && isHistoryVisible { onCloseRightPane() }
        DispatchQueue.main.async { optionsReady = true }
        refreshPreview()
        DriveInfoCache.shared.prime(viewModel.sourcePaths + viewModel.destinations)
        viewModel.refreshAutoDetectedSources()
        viewModel.refreshMediaKinds()
        viewModel.refreshAutoDetectedSoundSources()
        viewModel.refreshAutoDetectedCards()
        viewModel.refreshAutoDetectedDestinations()
        viewModel.refreshGenericCards()
        viewModel.enforceCustomEngineDefaultsIfNeeded()
    }

    // Each binding captures the prompt it was built for, so a late dismissal write
    // answers that prompt (never a newer one) and the engine is always resumed.
    private var duplicatePromptBinding: Binding<DuplicatePrompt?> {
        let shown = transferViewModel.activeDuplicatePrompt?.id
        return Binding(
            get: { transferViewModel.activeDuplicatePrompt },
            set: { if $0 == nil, let shown { transferViewModel.dismissDuplicatePrompt(id: shown) } }
        )
    }

    private var rollIdentityPromptBinding: Binding<RollIdentityPrompt?> {
        let shown = transferViewModel.activeRollIdentityPrompt?.id
        return Binding(
            get: { transferViewModel.activeRollIdentityPrompt },
            set: { if $0 == nil, let shown { transferViewModel.dismissRollIdentityPrompt(id: shown) } }
        )
    }

    private var unreadablePromptBinding: Binding<Bool> {
        let shown = transferViewModel.pendingUnreadableFiles
        return Binding(
            get: { !transferViewModel.pendingUnreadableFiles.isEmpty },
            set: { if !$0 { transferViewModel.dismissUnreadablePrompt(paths: shown) } }
        )
    }

    var body: some View {
        GeometryReader { proxy in
            editorContent(proxy: proxy)
        }
        .background(MainWindowReader(window: $hostWindow))
        .sheet(isPresented: $showFolderPicker) {
            FolderPickerSheet(mode: folderPickerMode) { path in
                switch folderPickerMode {
                case .destination:
                    viewModel.addDestination(path)
                case .customLog:
                    viewModel.customLogPath = path
                }
            }
        }
        .sheet(item: duplicatePromptBinding) { prompt in
            DuplicatePromptSheet(
                prompt: prompt,
                onDecision: { action, applyToAll, counterTemplate in
                    transferViewModel.submitDuplicateResolution(
                        action: action,
                        applyToAll: applyToAll,
                        counterTemplate: counterTemplate
                    )
                },
                onCancel: {
                    transferViewModel.cancelRunFromDuplicatePrompt()
                }
            )
        }
        .sheet(item: rollIdentityPromptBinding) { prompt in
            RollIdentitySheet(prompt: prompt) { isResume in
                transferViewModel.submitRollIdentity(isResume: isResume)
            }
        }
        .sheet(item: $transferViewModel.alreadyBackedUp) { info in
            AlreadyBackedUpSheet(
                info: info,
                onVerify: { await transferViewModel.verifyAlreadyBackedUp($0) },
                onDone: { transferViewModel.alreadyBackedUp = nil }
            )
        }
        .sheet(isPresented: unreadablePromptBinding) {
            UnreadableFilesSheet(
                paths: transferViewModel.pendingUnreadableFiles,
                onContinue: { transferViewModel.resolveUnreadable(proceed: true) },
                onCancel: { transferViewModel.resolveUnreadable(proceed: false) }
            )
        }
        .sheet(item: $netflixValidation) { info in
            NetflixValidationSheet(
                info: info,
                onAutoFix: { netflixValidation = nil; autoFixNetflixNames() },
                onRunAnyway: { netflixValidation = nil; startTransfer(skipNetflixValidation: true) },
                onCancel: { netflixValidation = nil }
            )
        }
        .alert(UIStrings.Alerts.validationTitle, isPresented: $viewModel.showValidationError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.validationMessage.loc)
        }
        .alert(UIStrings.Alerts.insufficientSpaceTitle, isPresented: $showSpaceWarning) {
            Button(UIStrings.Alerts.insufficientSpaceCancel.loc, role: .cancel) {}
            Button(UIStrings.Alerts.insufficientSpaceContinue.loc, role: .destructive) {
                beginTransfer()
            }
        } message: {
            Text(spaceWarningMessage.loc)
        }
        .alert("Sources with the same name", isPresented: $showDuplicateNameWarning) {
            Button("Cancel", role: .cancel) {}
            Button("Continue") { startTransfer(skipDuplicateNameWarning: true) }
        } message: {
            Text(duplicateNameWarningMessage.loc)
        }
        .alert("Card already copied under another name", isPresented: $showEarlierCopyWarning) {
            Button("Cancel", role: .cancel) {}
            Button("Copy Anyway") {
                startTransfer(skipDuplicateNameWarning: true, skipEarlierCopyWarning: true)
            }
        } message: {
            Text(earlierCopyWarningMessage.loc)
        }
        .onAppear(perform: editorDidAppear)
        .onChange(of: viewModel.sourcePaths) { _ in refreshPreview() }
        .onChange(of: viewModel.config.excludedSourcePaths) { _ in refreshPreview() }
        .onChange(of: viewModel.sourceAutoDetectEnabled) { enabled in
            if enabled {
                viewModel.refreshAutoDetectedSources()
            }
        }
        .onChange(of: viewModel.sourceAutoDetectPatterns) { _ in
            if viewModel.sourceAutoDetectEnabled {
                viewModel.refreshAutoDetectedSources()
            }
        }
        .onChange(of: viewModel.soundAutoDetectEnabled) { enabled in
            if enabled {
                viewModel.refreshAutoDetectedSoundSources()
            }
        }
        .onChange(of: viewModel.soundAutoDetectPatterns) { _ in
            if viewModel.soundAutoDetectEnabled {
                viewModel.refreshAutoDetectedSoundSources()
            }
        }
        .onChange(of: viewModel.soundDayFolderAutoDetect) { _ in
            if viewModel.soundAutoDetectEnabled {
                viewModel.refreshAutoDetectedSoundSources()
            }
            if viewModel.cardAutoDetectEnabled {
                viewModel.refreshAutoDetectedCards()
            }
        }
        .onChange(of: viewModel.cardAutoDetectEnabled) { enabled in
            if enabled {
                viewModel.refreshAutoDetectedCards()
            }
        }
        .onChange(of: viewModel.destinationAutoDetectEnabled) { enabled in
            if enabled {
                viewModel.refreshAutoDetectedDestinations()
            }
        }
        .onChange(of: viewModel.destinationAutoDetectPatterns) { _ in
            if viewModel.destinationAutoDetectEnabled {
                viewModel.refreshAutoDetectedDestinations()
            }
        }
        .onChange(of: viewModel.organizationPresets) { _ in
            viewModel.syncFromSelectedPresetIfNeeded()
        }
        .onChange(of: config) { updated in
            PerfSignpost.region("onChange.config") {
                viewModel.syncFromStorage(updated)
            }
            organizationModel.objectWillChange.send()
        }
        .onReceive(NotificationCenter.default.publisher(for: .filmCanHotkeyRunNow)) { _ in
            guard MainWindowTarget.shouldHandle(in: hostWindow) else { return }
            guard !transferViewModel.isTransferActive(for: viewModel.config.id) else { return }
            startTransfer()
        }
        // "Run Now" of a tab: its editor may be new and not know its window yet.
        .onReceive(AppState.shared.$runRequest) { _ in DispatchQueue.main.async { takeRunRequest() } }
        .onChange(of: hostWindow) { _ in takeRunRequest() }
        .onReceive(NotificationCenter.default.publisher(for: .filmCanHotkeyAddSource)) { _ in
            guard MainWindowTarget.shouldHandle(in: hostWindow) else { return }
            presentAddSourcePanel()
        }
        .onReceive(NotificationCenter.default.publisher(for: .filmCanHotkeyAddDestination)) { _ in
            guard MainWindowTarget.shouldHandle(in: hostWindow) else { return }
            presentAddDestinationPanel()
        }
        .onReceive(NotificationCenter.default.publisher(for: .filmCanHotkeyRefreshDrives)) { _ in
            guard MainWindowTarget.shouldHandle(in: hostWindow) else { return }
            refreshAllDriveData(force: true, includePreview: true)
        }
        // Clips may have landed while another app was in front.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard MainWindowTarget.shouldHandle(in: hostWindow) else { return }
            refreshPreview()
        }
        .onReceive(NotificationCenter.default.publisher(for: .filmCanVolumeMounted)) { note in
            guard let volume = note.object as? String,
                  viewModel.sourcePaths.contains(where: { $0 == volume || $0.hasPrefix(volume + "/") }) else { return }
            refreshPreview()
        }
        .onChange(of: PreviewCalculator.filters(of: previewOrganizationPreset)) { _ in refreshPreview() }
        .onReceive(NotificationCenter.default.publisher(for: .filmCanDriveListChanged)) { _ in
            refreshAllDriveData(includePreview: false)
            refreshCatalogCredit()
        }
        .onReceive(MediaCatalogStore.shared.$rolls.dropFirst()) { _ in refreshCatalogCredit() }
        .onChange(of: viewModel.destinations) { _ in refreshCatalogCredit() }
    }

    private func takeRunRequest() {
        guard hostWindow != nil, MainWindowTarget.shouldHandle(in: hostWindow),
              AppState.shared.runRequest == viewModel.config.id else { return }
        AppState.shared.runRequest = nil
        guard !transferViewModel.isTransferActive(for: viewModel.config.id) else { return }
        startTransfer()
    }

    @ViewBuilder
    private func editorContent(proxy: GeometryProxy) -> some View {
        let historyWidth = isHistoryVisible ? historyPanelWidth : 0
        let showsSettings = isMovieSettingsShown
        let settingsWidth = showsSettings ? MovieSettingsPanel.width(editorWidth: proxy.size.width) : 0
        let contentWidth = max(proxy.size.width - 48 - historyWidth - settingsWidth, 0)
        let isOverviewWide = contentWidth >= 750
        let contentPadding: CGFloat = contentWidth < 520 ? 12 : 24

        let sideBySide = MovieSettingsPanel.isSideBySide(editorWidth: proxy.size.width)
        HStack(spacing: 0) {
            // In a window too narrow for both, the panel takes the editor's place.
            if !showsSettings || sideBySide {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        overviewSection(isWide: isOverviewWide, isNarrow: contentWidth < 460)
                    }
                    .padding(contentPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onTapGesture {
                    if isEditingName {
                        confirmEditingName()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // The settings sit beside the cards and drives, so the folder preview stays
            // in view and follows every change.
            if showsSettings {
                if sideBySide { Divider() }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        movieSettingsPanelHeader
                        if optionsReady {
                            optionsSection()
                        } else {
                            optionsMountPlaceholder
                        }
                    }
                    .padding(.vertical, 16)
                    // Pinned to the panel's width so nothing wider can spill over the editor.
                    .frame(width: settingsWidth, alignment: .leading)
                }
                .frame(width: settingsWidth)
                .frame(maxHeight: .infinity)
                // The rows are sized from the panel's own width. Measuring the content
                // instead fed back: content too wide once stayed too wide.
                .onAppear { optionsAvailableWidth = settingsWidth }
                .onChange(of: settingsWidth) { optionsAvailableWidth = $0 }
                .transition(.move(edge: .trailing))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(FilmCanTheme.backgroundGradient)
        .onChange(of: isHistoryVisible) { visible in
            // One side pane at a time: opening history or the catalog closes the settings.
            if visible { wantsMovieSettings = false }
        }
    }

    var isMovieSettingsShown: Bool {
        MovieSettingsPanel.isShown(wantsOpen: wantsMovieSettings, otherPaneOpen: isHistoryVisible)
    }

    func openMovieSettings() {
        if isHistoryVisible { onCloseRightPane() }
        withAnimation(.easeInOut(duration: 0.2)) { wantsMovieSettings = true }
    }

    func closeMovieSettings() {
        withAnimation(.easeInOut(duration: 0.2)) { wantsMovieSettings = false }
    }

    private var movieSettingsPanelHeader: some View {
        HStack {
            Text(SettingsWording.movieSettings.loc)
                .font(FCType.cardTitle)
                .foregroundColor(FilmCanTheme.textPrimary)
            Spacer()
            Button(action: closeMovieSettings) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close movie settings")
        }
        .padding(.horizontal, 16)
    }

    private var optionsMountPlaceholder: some View {
        HStack {
            Spacer()
            ProgressView()
                .controlSize(.small)
            Spacer()
        }
        .frame(height: 80, alignment: .center)
    }
}
