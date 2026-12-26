import SwiftUI

/// Destinations: which drives are added on their own, the folders on them, and the names.
struct DestinationsOptionsView: View {
    @ObservedObject var model: OrganizationEditorModel
    // Plain (UNobserved) reference — passed down to the small sections only.
    // The folder editor must NOT subscribe to viewModel, so a viewModel publish
    // (e.g. the 6s drive refresh) skips it; the nested sections observe viewModel
    // and update on their own.
    let viewModel: BackupEditorViewModel
    let availableWidth: CGFloat
    /// Destination count for the Netflix readiness hint, passed as a value so an
    /// unrelated viewModel publish (unchanged count) doesn't rebuild this view.
    let destinationCount: Int

    @State private var showRenameOnlyPatterns = false
    @State private var pendingStart: FolderStructure.StartingPoint?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DestinationAutoDetectSection(viewModel: viewModel, availableWidth: availableWidth)
            if let preset = model.editingOrganizationPresetBinding {
                OptionsSectionTitle("Folders and files")
                startFromRow
                folderLayoutRows(preset)
                renameRows(preset)
            }
            NamingOptionsSection(viewModel: viewModel, model: model, availableWidth: availableWidth)
            if model.isNetflixPresetSelected { netflixReadinessHint }
        }
        .padding(.bottom, 4)
    }

    // MARK: Start from

    private var startFromRow: some View {
        OptionsControlRow(
            icon: "square.grid.2x2",
            title: SettingsWording.startFrom,
            info: InfoPopoverContent(
                title: SettingsWording.startFrom,
                description: "Ready-made folders for this movie. You can change them afterwards.",
                options: FolderStructure.startingPoints.map { .init($0.title, good: [$0.detail]) },
                notes: ["Netflix Ingest also turns on the name checks, the ASC MHL checksum list and the Reports folder."]
            ),
            availableWidth: availableWidth
        ) {
            Menu {
                ForEach(FolderStructure.startingPoints) { point in
                    Button(point.title) { choose(point) }
                }
            } label: {
                OptionsMenuLabel(text: model.startFromTitle, availableWidth: availableWidth)
            }
            .buttonStyle(.plain)
            .disabled(!model.canStartFrom)
            .accessibilityLabel(SettingsWording.startFrom)
            .accessibilityValue(model.startFromTitle)
        }
        .alert(
            pendingStart.map { LF("Use \u{201C}%@\u{201D}?", $0.title) } ?? "",
            isPresented: Binding(get: { pendingStart != nil }, set: { if !$0 { pendingStart = nil } }),
            presenting: pendingStart
        ) { point in
            Button("Replace", role: .destructive) { model.start(from: point) }
            Button("Cancel", role: .cancel) {}
        } message: { point in
            Text(Self.replacing(point, isNetflix: model.isNetflixPresetSelected))
        }
    }

    private func choose(_ point: FolderStructure.StartingPoint) {
        guard point.title != model.startFromTitle else { return }
        if model.startingAsksFirst(point) { pendingStart = point } else { model.start(from: point) }
    }

    static func replacing(_ point: FolderStructure.StartingPoint, isNetflix: Bool) -> String {
        let kept = L("Backups already made stay where they are.")
        if point.id == FolderStructure.netflixStartingPointId {
            return L("Replaces this movie's folders, names, file filters, copy and verification choices, and log settings with the Netflix Ingest ones. ") + kept
        }
        if isNetflix {
            return L("Replaces this movie's folders and turns off the Netflix name checks. ") + kept
        }
        return L("Replaces the folders you set up for this movie. ") + kept
    }

    // MARK: Folder layout

    @ViewBuilder
    private func folderLayoutRows(_ preset: Binding<OrganizationPreset>) -> some View {
        OptionsToggleRow(
            icon: "folder",
            title: SettingsWording.folderLayout,
            isOn: preset.useFolderTemplate,
            info: InfoPopoverContent(
                title: SettingsWording.folderLayout,
                description: "The folders created on each destination. Each card then gets its own folder inside.",
                notes: [
                    "Use \"/\" for subfolders.",
                    "Example: `ARRI/{sourceDriveName}/DAY_{date}/CARD_{source}`."
                ]
            ),
            availableWidth: availableWidth
        )

        VStack(alignment: .leading, spacing: 10) {
            let treeState = model.folderTreeState
            if let structure = treeState.structure {
                FolderStructureEditor(structure: structure) { model.setFolderStructure($0) }
            } else {
                Text(treeState.explanation ?? "")
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
            }
            if preset.useFolderTemplate.wrappedValue {
                FolderTextFields(viewModel: viewModel, model: model)
            }
        }
        .optionsIndented()
    }

    // MARK: Rename files

    @ViewBuilder
    private func renameRows(_ preset: Binding<OrganizationPreset>) -> some View {
        OptionsToggleRow(
            icon: "doc.text",
            title: SettingsWording.renameFiles,
            isOn: preset.useRenameTemplate,
            info: InfoPopoverContent(
                title: SettingsWording.renameFiles,
                description: "Gives another name to what you add to Copy From: the folder of a card, or a file added on its own.",
                notes: [
                    "Clips inside a card always keep their names.",
                    "Use tokens like `{filename}` and `{date}`."
                ]
            ),
            availableWidth: availableWidth
        )

        if preset.useRenameTemplate.wrappedValue {
            VStack(alignment: .leading, spacing: 10) {
                RenameTextField(viewModel: viewModel, text: preset.renameTemplate, tokens: model.tokenList)
                DisclosureGroup(isExpanded: $showRenameOnlyPatterns) {
                    PatternEditor(
                        title: "",
                        placeholder: "A*",
                        patterns: preset.renameOnlyPatterns,
                        showsTitle: false
                    )
                } label: {
                    HStack {
                        Text("Rename only patterns (optional)")
                            .font(FCType.itemTitle)
                            .foregroundColor(FilmCanTheme.textPrimary)
                        InfoPopoverButton(
                            content: InfoPopoverContent(
                                title: "Rename only patterns",
                                description: "Only rename the cards, folders or loose files whose name matches one of these patterns.",
                                notes: ["Example: `A*` renames cards A001 and A002, not B001."]
                            )
                        )
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { showRenameOnlyPatterns.toggle() }
                }
            }
            .optionsIndented()
        }
    }

    // MARK: Netflix

    private var netflixReadinessHint: some View {
        let count = destinationCount
        return HStack(spacing: 6) {
            Image(systemName: count < 3 ? "exclamationmark.triangle.fill" : "info.circle")
                .foregroundColor(count < 3 ? .orange : FilmCanTheme.textTertiary)
            Text(LFPlural(count,
                          "Netflix recommends \u{2265}3 copies on \u{2265}2 media types, with \u{2265}1 off-site. You have %lld destination.",
                          "Netflix recommends \u{2265}3 copies on \u{2265}2 media types, with \u{2265}1 off-site. You have %lld destinations."))
                .font(FCType.meta)
                .foregroundColor(FilmCanTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The folder layout as text, one line for cards and one for sound, with the real result.
private struct FolderTextFields: View {
    @ObservedObject var viewModel: BackupEditorViewModel
    @ObservedObject var model: OrganizationEditorModel

    var body: some View {
        TokenFields(
            fields: [
                .init(title: "Folders for cards, as text", placeholder: "{movie}/{day}/Camera",
                      text: model.binding(\.cardsFolderText), preview: viewModel.folderPreview(.camera)),
                .init(title: "Folders for sound (empty: with the cards)", placeholder: "{movie}/{day}/Sound",
                      text: model.binding(\.soundFolderText), preview: viewModel.folderPreview(.sound))
            ],
            tokens: model.tokenList)
    }
}

private struct RenameTextField: View {
    @ObservedObject var viewModel: BackupEditorViewModel
    @Binding var text: String
    let tokens: [(token: String, description: String)]

    var body: some View {
        TokenFields(fields: [.init(title: nil, placeholder: "{filename}{ext}", text: $text,
                                   preview: viewModel.renamePreview(), known: OrganizationTemplate.fileTokens)],
                    tokens: tokens)
    }
}

/// The destination auto-detect rows. Split into its own view that observes
/// `viewModel` so that toggling/editing it updates live, WITHOUT making the heavy
/// `DestinationsOptionsView` (which observes only the org model) depend on
/// `viewModel` — a viewModel publish (e.g. the 6s drive refresh) re-renders only
/// this small section, not the whole organization editor.
struct DestinationAutoDetectSection: View {
    @ObservedObject var viewModel: BackupEditorViewModel
    let availableWidth: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let destinationAutoDetectInfo = InfoPopoverContent(
                title: "Auto-detect destinations",
                description: "Scans connected drives and automatically adds destinations whose names or subfolders match your patterns.",
                pros: [
                    "Hands-free destination selection",
                    "Avoids missing a backup drive"
                ],
                cons: [
                    "Broad patterns can add the wrong drive",
                    "May select a drive with low space"
                ]
            )

            OptionsToggleRow(
                icon: "externaldrive",
                title: "Auto-detect destinations",
                isOn: $viewModel.destinationAutoDetectEnabled,
                info: destinationAutoDetectInfo,
                availableWidth: availableWidth
            )

            if viewModel.destinationAutoDetectEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("Drive and folder names to detect")
                            .font(FCType.itemTitle)
                            .foregroundColor(FilmCanTheme.textPrimary)
                        InfoPopoverButton(
                            content: InfoPopoverContent(
                                title: "Drive and folder names to detect",
                                description: "Enter a drive name or a drive/folder path (Drive/Folder). Files are ignored. Wildcards (*) are supported.",
                                notes: [
                                    "ARRI card example for backup drives: `ARRI_BACKUP*`.",
                                    "Drive folder path example: `MEDIA/ARRI` matches MEDIA/ARRI.",
                                    "File names like `A001C001_240101_0010.MOV` are matched in file patterns, not here."
                                ]
                            )
                        )
                    }
                    PatternEditor(
                        title: "",
                        placeholder: "BACKUP\nRAID*\nMEDIA*/Projects",
                        patterns: Binding(
                            get: { viewModel.destinationAutoDetectPatterns },
                            set: { viewModel.destinationAutoDetectPatterns = $0 }
                        ),
                        showsTitle: false,
                        draft: viewModel.ruleDraft("destination")
                    )
                }
                .optionsIndented()
                .padding(.top, 4)
            }
        }
    }
}
