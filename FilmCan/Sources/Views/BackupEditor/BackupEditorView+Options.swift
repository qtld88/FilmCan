import SwiftUI
import Foundation

extension BackupEditorView {
    var selectedOrganizationPreset: OrganizationPreset? {
        let presets = viewModel.organizationPresets
        guard let id = viewModel.selectedOrganizationPresetId else { return nil }
        return presets.first { $0.id == id }
    }

    /// Preset for the destination-path preview: the effective preset with the user's
    /// edited Camera/Sound folder templates applied (matching the run-time resolver).
    var previewOrganizationPreset: OrganizationPreset? {
        guard var preset = effectiveOrganizationPreset else { return nil }
        if preset.name == OrganizationPreset.netflixIngestName {
            let cam = viewModel.cameraFolderTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cam.isEmpty { preset.folderTemplate = viewModel.cameraFolderTemplate }
            let snd = viewModel.soundFolderTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
            if !snd.isEmpty { preset.soundFolderTemplate = viewModel.soundFolderTemplate }
        }
        return preset
    }

    var previewShootMetadata: ShootMetadata {
        ShootMetadata(episode: viewModel.episode, day: viewModel.effectiveShootDay(),
                      unit: viewModel.unit, cameraFormat: viewModel.cameraFormat,
                      movie: viewModel.config.name)
    }

    var effectiveOrganizationPreset: OrganizationPreset? {
        if let preset = selectedOrganizationPreset { return preset }
        let local = viewModel.localOrganizationPreset
        let hasTemplate = local.useFolderTemplate
            && !local.folderTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasRename = local.useRenameTemplate
            && !local.renameTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasPatterns = hasCustomFilterPatterns(local)
        let hasCustomDate = local.useCustomDate
        guard hasTemplate || hasRename || hasPatterns || hasCustomDate else { return nil }
        return local
    }

    private var customDateStatusText: String? {
        guard let preset = effectiveOrganizationPreset, preset.useCustomDate else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = localizedDateFormat(english: "dd/MM/yyyy HH:mm", chinese: "yyyy/MM/dd HH:mm")
        return LF("Custom date is set on %@", String(describing: formatter.string(from: preset.customDate)))
    }

    private var isLocalOrganizationPreset: Bool {
        viewModel.selectedOrganizationPresetId == nil
    }

    private func hasCustomFilterPatterns(_ preset: OrganizationPreset) -> Bool {
        SourceFilterMatching.hasCustomFilterPatterns(
            include: preset.includePatterns,
            exclude: preset.excludePatterns,
            copyOnly: preset.copyOnlyPatterns
        )
    }

    
    private func optionRow(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>,
        textWidth: CGFloat? = nil,
        helpText: String? = nil,
        info: InfoPopoverContent? = nil
    ) -> some View {
        let resolvedTextWidth = resolvedTextWidth(textWidth ?? optionTextWidth)
        let row = HStack(spacing: optionSpacing) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(iconColor)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title.loc)
                        .font(FCType.itemTitle)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    if let info {
                        InfoPopoverButton(content: info)
                    }
                }
                if !subtitle.isEmpty {
                    Text(subtitle.loc)
                        .font(FCType.meta)
                        .foregroundColor(FilmCanTheme.textSecondary)
                }
            }
            .frame(width: resolvedTextWidth, alignment: .leading)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .scaleEffect(0.8)
                .tint(FilmCanTheme.toggleTint)
                .frame(width: optionToggleWidth, alignment: .leading)
        }
        if let helpText {
            return AnyView(row.help(helpText.loc))
        }
        return AnyView(row)
    }

    private func disclosureCard<Content: View>(
        title: String,
        icon: String? = nil,
        iconColor: Color = .secondary,
        width: CGFloat? = nil,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        DisclosureGroup(isExpanded: isExpanded) {
            content()
                .padding(.top, 12)
        } label: {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .foregroundColor(iconColor)
                }
                Text(title.loc)
                    .font(icon == nil ? FCType.cardTitle : FCType.itemTitle)
                    .foregroundColor(FilmCanTheme.textPrimary)
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture { isExpanded.wrappedValue.toggle() }
        }
        .fcCardSurface(role: .data)
        .frame(width: width, alignment: .leading)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }

    /// The movie settings, stacked: one folding group per area (Copy & Verify, Source,
    /// Destinations, Logs & Reports), each opened or closed on its title.
    func optionsSection() -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().background(FilmCanTheme.cardStroke)
            ForEach(OptionsTab.allCases) { tab in
                settingsGroup(tab)
                Divider().background(FilmCanTheme.cardStroke)
            }
            exportButton
                .padding(.horizontal, MovieSettingsSections.contentInset)
                .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { if isGroupOpen(.destinations) { scheduleDestinationsLoad() } }
    }

    func isGroupOpen(_ tab: OptionsTab) -> Bool {
        MovieSettingsSections.isOpen(tab.sectionKey, stored: openSettingsGroups)
    }

    private func toggleGroup(_ tab: OptionsTab) {
        withAnimation(.easeInOut(duration: 0.15)) {
            openSettingsGroups = MovieSettingsSections.toggling(tab.sectionKey, in: openSettingsGroups)
        }
        if isGroupOpen(.destinations) { scheduleDestinationsLoad() }
    }

    @ViewBuilder
    private func settingsGroup(_ tab: OptionsTab) -> some View {
        let open = isGroupOpen(tab)
        VStack(alignment: .leading, spacing: 0) {
            Button { toggleGroup(tab) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(FilmCanTheme.textTertiary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .frame(width: 12)
                    Text(tab.shortTitle.loc)
                        .font(FCType.itemTitle)
                        .foregroundColor(open ? FilmCanTheme.textPrimary : FilmCanTheme.textSecondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, MovieSettingsSections.contentInset)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tab.shortTitle.loc)
            .accessibilityValue(open ? L("Open") : L("Closed"))
            .help(open ? LF("Close %@", tab.shortTitle.loc) : LF("Open %@", tab.shortTitle.loc))

            groupContent(tab)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, MovieSettingsSections.contentInset)
                .padding(.bottom, open ? 14 : 0)
                .frame(height: open ? nil : 0, alignment: .top)
                .clipped()
                .opacity(open ? 1 : 0)
                .allowsHitTesting(open)
                .accessibilityHidden(!open)
        }
    }

    @ViewBuilder
    private func groupContent(_ tab: OptionsTab) -> some View {
        switch tab {
        case .basic:
            if isGroupOpen(.basic) {
                BasicOptionsView(viewModel: viewModel, availableWidth: effectiveOptionsWidth)
            }
        case .source:
            if isGroupOpen(.source) {
                SourceOptionsView(viewModel: viewModel, availableWidth: effectiveOptionsWidth)
            }
        case .logs:
            if isGroupOpen(.logs) {
                LogsOptionsView(viewModel: viewModel, availableWidth: effectiveOptionsWidth)
            }
        case .destinations:
            // Destinations carries the heavy organization editor: built one runloop after
            // it is first opened (spinner meanwhile), then kept mounted so folding it
            // closed and open again costs nothing.
            if didLoadDestinations {
                DestinationsOptionsView(model: organizationModel, viewModel: viewModel, availableWidth: effectiveOptionsWidth, destinationCount: viewModel.destinations.count)
            } else if isGroupOpen(.destinations) {
                destinationsLoadingPlaceholder
            }
        }
    }

    private var exportButton: some View {
        Button("Export Movie Settings\u{2026}") { exportMovieSettings() }
            .help("Saves this movie's settings to a file another movie can start from.")
            .fileExporter(
                isPresented: $showSettingsExport,
                document: settingsExportDocument,
                contentType: MovieSettingsFile.contentType,
                defaultFilename: viewModel.config.name
            ) { result in
                if case .failure(let error) = result {
                    viewModel.validationMessage = LF("Failed to export settings: %@", String(describing: error.localizedDescription))
                    viewModel.showValidationError = true
                }
            }
    }

    private func exportMovieSettings() {
        do {
            settingsExportDocument = JSONExportDocument(
                data: try AppState.shared.settingsFileData(for: viewModel.config))
            showSettingsExport = true
        } catch {
            viewModel.validationMessage = LF("Failed to export settings: %@", String(describing: error.localizedDescription))
            viewModel.showValidationError = true
        }
    }

    private var destinationsLoadingPlaceholder: some View {
        HStack {
            Spacer()
            ProgressView()
                .controlSize(.small)
            Spacer()
        }
        .frame(height: 120, alignment: .center)
    }

    /// Defer mounting the heavy Destinations editor to the next runloop so the tab
    /// selection (highlight + expand + spinner) paints first — the click feels
    /// instant even though the form's layout cost is unchanged.
    private func scheduleDestinationsLoad() {
        guard !didLoadDestinations else { return }
        DispatchQueue.main.async { didLoadDestinations = true }
    }

    /// Width the rows of a group may use: inside the group's inset, never the panel's
    /// outer width (sizing rows from the outer width pushed them past the edge).
    private var effectiveOptionsWidth: CGFloat {
        MovieSettingsSections.contentWidth(panelWidth: optionsAvailableWidth)
    }

    private func resolvedTextWidth(_ base: CGFloat) -> CGFloat {
        let available = effectiveOptionsWidth
        guard available > 0 else { return base }
        let minWidth: CGFloat = 180
        let reserved = optionIconWidth + optionToggleWidth + optionSpacing * 2 + 24
        let maxForText = max(minWidth, available - reserved)
        return min(base, maxForText)
    }

    private func resolvedMenuWidth(_ base: CGFloat, textWidth: CGFloat) -> CGFloat {
        let available = effectiveOptionsWidth
        guard available > 0 else { return base }
        let minWidth: CGFloat = 120
        let reserved = optionIconWidth + optionSpacing * 2 + textWidth + 16
        let maxForMenu = max(minWidth, available - reserved)
        return min(base, maxForMenu)
    }

    /// `stacked`: the editor column is too narrow for one line, so the title and
    /// day go on top and the buttons under them, instead of truncating the title.
    @ViewBuilder
    func nameRow(runSubtitle: String, stacked: Bool = false) -> some View {
        if stacked {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    nameTitle
                    nameRowShootDay
                    Spacer(minLength: 0)
                }
                HStack(spacing: 12) {
                    Spacer(minLength: 0)
                    nameRowControls(runSubtitle: runSubtitle)
                }
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 12) {
                nameTitle
                nameRowShootDay
                Spacer()
                nameRowControls(runSubtitle: runSubtitle)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var nameTitle: some View {
        HStack(spacing: 8) {
            if isEditingName {
                // A bare TextField takes all the free width and pushes the day
                // stepper to the far right. Size it to its text instead, using a
                // hidden copy of the name, so the stepper stays next to the title.
                Text(viewModel.name.isEmpty ? L("Movie name") : viewModel.name)
                    .font(FilmCanFont.title(24))
                    .lineLimit(1)
                    .padding(.trailing, 12)
                    .hidden()
                    .overlay(alignment: .leading) {
                        TextField("Movie name", text: $viewModel.name)
                            .textFieldStyle(.plain)
                            .focused($isNameFocused)
                            .font(FilmCanFont.title(24))
                            .foregroundColor(FilmCanTheme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .onSubmit { confirmEditingName(shouldAdvanceTour: true) }
                            .onChange(of: isNameFocused) { focused in
                                if !focused { confirmEditingName() }
                            }
                    }
            } else {
                Text(viewModel.name.isEmpty ? L("Untitled Movie") : viewModel.name)
                    .font(FilmCanFont.title(24))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundColor(viewModel.name.isEmpty ? FilmCanTheme.textTertiary : FilmCanTheme.textPrimary)
                    .textSelection(.disabled)
                    .highPriorityGesture(
                        TapGesture(count: 2).onEnded { startEditingName() }
                    )
            }
        }
        .tourAnchor("backupName")
    }

    @ViewBuilder
    private var nameRowShootDay: some View {
        if ShootDayStepper.usesShootDay(previewOrganizationPreset) {
            ShootDayStepperView(day: viewModel.effectiveShootDay()) { newDay in
                viewModel.setShootDay(newDay)
            }
            .disabled(transferViewModel.isTransferActive(for: viewModel.config.id))
        }
    }

    @ViewBuilder
    private func nameRowControls(runSubtitle: String) -> some View {
        if let customDateStatusText {
            Text(customDateStatusText)
                .font(FCType.meta)
                .foregroundColor(.accentColor)
        }

        Button(action: {
            refreshAllDriveData(force: true)
        }) {
            // A narrow window keeps only the icon rather than breaking the words.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    Text("Refresh Drives")
                        .font(FCType.bodyStrong)
                        .lineLimit(1)
                        .fixedSize()
                    refreshDrivesIcon
                }
                refreshDrivesIcon
            }
            .foregroundColor(FilmCanTheme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .background(FilmCanTheme.card)
        .cornerRadius(8)
        .help("Refresh Drives")

        if transferViewModel.isTransferActive(for: viewModel.config.id) {
            StopRunButton(isStopping: run.isCancellingAll,
                          severalDestinations: viewModel.destinations.count > 1,
                          pendingVerifyFiles: run.progress.perDestProgress
                              .map(\.pendingVerifyFiles).max() ?? 0,
                          onStop: { transferViewModel.cancelAll(for: viewModel.config.id) },
                          onStopNow: { run.abandonPendingVerification() })
        } else {
            Button(action: { startTransfer() }) {
                VStack(spacing: 1) {
                    Text("Run Now")
                    Text(runSubtitle.loc)
                        .font(FilmCanFont.body(10))
                        .opacity(0.75)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .buttonStyle(FCPrimaryButtonStyle())
            .disabled(isPreparingRun)
            .help(runSubtitle)
        }
    }

    private var refreshDrivesIcon: some View {
        Image(systemName: "arrow.clockwise")
            .font(.system(size: 12, weight: .semibold))
    }

    func startEditingName() {
        isEditingName = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            isNameFocused = true
        }
    }

    func confirmEditingName(shouldAdvanceTour: Bool = false) {
        finishEditingName()
        NotificationCenter.default.post(name: .filmCanTourNameConfirmed, object: nil)
        if shouldAdvanceTour {
            let trimmedName = viewModel.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedName.isEmpty {
                NotificationCenter.default.post(name: .filmCanTourNameSubmitted, object: nil)
            }
        }
    }
    
    func finishEditingName() {
        isEditingName = false
        isNameFocused = false
    }

    
    var sourcePreviewHeader: AnyView? {
        nil
    }
    
    var sourcePreviewFooter: AnyView? {
        guard !viewModel.sourcePaths.isEmpty else { return nil }
        let fileCount = previewInfo.fileCount
        let folderCount = displayFolderCount
        let sizeLabel = previewInfo.isLoading
            ? "--"
            : (previewInfo.totalBytes > 0 ? FilmCanFormatters.bytes(previewInfo.totalBytes, style: .decimal) : "--")
        let fileLabel = previewInfo.isLoading
            ? L("-- files")
            : LFPlural(fileCount, "%lld file", "%lld files")
        let folderLabel = previewInfo.isLoading
            ? L("-- folders")
            : LFPlural(folderCount, "%lld folder", "%lld folders")
        return AnyView(
            VStack(alignment: .leading, spacing: 6) {
                Divider()
                VStack(spacing: 2) {
                    Text(sizeLabel)
                        .font(FilmCanFont.title(20))
                        .foregroundColor(FilmCanTheme.textPrimary)
                    Text("\(fileLabel) • \(folderLabel)")
                        .font(FCType.body)
                        .foregroundColor(FilmCanTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .foregroundColor(FilmCanTheme.textPrimary)
        )
    }

    private var displayFolderCount: Int {
        guard !viewModel.copyFolderContents else { return previewInfo.folderCount }
        let fm = FileManager.default
        let selectedFolderCount = viewModel.sourcePaths.reduce(0) { count, path in
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                return count + 1
            }
            return count
        }
        return previewInfo.folderCount + selectedFolderCount
    }
}
