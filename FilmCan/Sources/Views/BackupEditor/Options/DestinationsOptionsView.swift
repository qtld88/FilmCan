import SwiftUI

struct DestinationsOptionsView: View {
    @ObservedObject var model: OrganizationEditorModel
    // Plain (UNobserved) reference — passed down to the auto-detect child only.
    // The heavy org body must NOT subscribe to viewModel, so a viewModel publish
    // (e.g. the 6s drive refresh) skips this view; the nested
    // DestinationAutoDetectSection observes viewModel and updates on its own.
    let viewModel: BackupEditorViewModel
    let availableWidth: CGFloat
    /// Destination count for the Netflix readiness hint, passed as a value so an
    /// unrelated viewModel publish (unchanged count) doesn't rebuild this view.
    let destinationCount: Int

    @State private var showRenameOnlyPatterns = false
    @State private var isFolderDropTargeted = false
    @State private var isRenameDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            netflixMetadataSection
            DestinationAutoDetectSection(viewModel: viewModel, availableWidth: availableWidth)
            organizationOptionsContent
        }
    }

    // MARK: - Netflix Metadata

    @ViewBuilder
    private var netflixMetadataSection: some View {
        let netflix = model.isNetflixPresetSelected
        let showEpisode = netflix || model.activeTemplatesContain("{episode}")
        let showDay = netflix || model.activeTemplatesContain("{day}")
        let showUnit = netflix || model.activeTemplatesContain("{unit}")
        let showFormat = netflix || model.activeTemplatesContain("{cameraFormat}")
        if showEpisode || showDay || showUnit || showFormat {
            VStack(alignment: .leading, spacing: 8) {
                Text("Shoot metadata")
                    .font(FCType.itemTitle)
                    .foregroundColor(FilmCanTheme.textPrimary)
                if showEpisode {
                    netflixMetaField(netflix ? "Episode / Block" : "Project", placeholder: "EP103 / B01",
                                     text: model.binding(\.episode))
                }
                if showDay {
                    netflixMetaField("Day", placeholder: "Day05 / D05",
                                     text: model.binding(\.day))
                }
                if showUnit {
                    netflixMetaField("Unit", placeholder: "MU / 2U",
                                     text: model.binding(\.unit))
                }
                if showFormat {
                    netflixMetaField("Camera format", placeholder: "ARRI / RED (optional)",
                                     text: model.binding(\.cameraFormat))
                }

                if netflix {
                    folderTemplatesSection
                    netflixReadinessHint
                }
            }
            .padding(.bottom, 8)
        }
    }

    private func netflixMetaField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: OptionsLayout.spacing) {
            Text(label.loc)
                .font(FCType.body)
                .foregroundColor(FilmCanTheme.textSecondary)
                .frame(width: 130, alignment: .leading)
            TextField(placeholder.loc, text: text)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
        }
    }

    /// Editable Camera and Sound destination sub-paths for the Netflix preset. The
    /// roll folder is appended automatically; tokens {date} {episode} {day} {unit}
    /// {cameraFormat} are supported.
    private var folderTemplatesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(SettingsWording.folderLayout.loc)
                    .font(FCType.itemTitle)
                    .foregroundColor(FilmCanTheme.textPrimary)
                InfoPopoverButton(content: InfoPopoverContent(
                    title: SettingsWording.folderLayout,
                    description: "Where each source lands at the destination, by media type. The roll folder is appended automatically.",
                    notes: ["Camera sources use the Camera folder; Sound-tagged sources use the Sound folder.",
                            "Tokens: {date} {episode} {day} {unit} {cameraFormat}.",
                            "Netflix defaults: Camera_Media/{cameraFormat} and Sound_Media."]
                ))
            }
            .padding(.top, 4)
            netflixMetaField("Camera folder", placeholder: "{date}_{episode}_{day}_{unit}/Camera_Media/{cameraFormat}",
                             text: model.binding(\.cameraFolderTemplate))
            netflixMetaField("Sound folder", placeholder: "{date}_{episode}_{day}_{unit}/Sound_Media",
                             text: model.binding(\.soundFolderTemplate))
        }
    }

    @ViewBuilder
    private var netflixReadinessHint: some View {
        let count = destinationCount
        HStack(spacing: 6) {
            Image(systemName: count < 3 ? "exclamationmark.triangle.fill" : "info.circle")
                .foregroundColor(count < 3 ? .orange : FilmCanTheme.textTertiary)
            Text(LFPlural(count,
                          "Netflix recommends ≥3 copies on ≥2 media types, with ≥1 off-site. You have %lld destination.",
                          "Netflix recommends ≥3 copies on ≥2 media types, with ≥1 off-site. You have %lld destinations."))
                .font(FCType.meta)
                .foregroundColor(FilmCanTheme.textSecondary)
        }
        .padding(.top, 2)
    }

    // MARK: - Organization options

    private var organizationOptionsContent: some View {
        Group {
            if let presetBinding = model.editingOrganizationPresetBinding {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: OptionsLayout.spacing) {
                        Image(systemName: "folder")
                            .font(.title3)
                            .foregroundColor(FilmCanTheme.textSecondary)
                            .frame(width: OptionsLayout.iconWidth)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(SettingsWording.folderLayout.loc)
                                    .font(FCType.itemTitle)
                                    .foregroundColor(FilmCanTheme.textPrimary)
                                InfoPopoverButton(
                                    content: InfoPopoverContent(
                                        title: SettingsWording.folderLayout,
                                        description: "Creates the folder structure inside the destination.",
                                        notes: [
                                            "Use \"/\" for subfolders.",
                                            "Example: `ARRI/{sourceDriveName}/DAY_{date}/CARD_{source}`."
                                        ]
                                    )
                                )
                            }
                        }
                        .frame(width: optionsResolvedTextWidth(OptionsLayout.textWidth, availableWidth: availableWidth), alignment: .leading)
                        Toggle("", isOn: presetBinding.useFolderTemplate)
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .controlSize(.small)
                            .scaleEffect(0.8)
                            .tint(FilmCanTheme.toggleTint)
                            .frame(width: OptionsLayout.toggleWidth, alignment: .leading)
                    }

                    Group {
                        let treeState = model.folderTreeState
                        if let structure = treeState.structure {
                            FolderStructureEditor(structure: structure) { model.setFolderStructure($0) }
                        } else {
                            Text(treeState.explanation ?? "")
                                .font(FCType.meta)
                                .foregroundColor(FilmCanTheme.textSecondary)
                        }
                    }
                    .padding(.leading, OptionsLayout.iconWidth + OptionsLayout.spacing)

                    if presetBinding.useFolderTemplate.wrappedValue {
                        Text("The same layout as text")
                            .font(FCType.meta)
                            .foregroundColor(FilmCanTheme.textSecondary)
                            .padding(.leading, OptionsLayout.iconWidth + OptionsLayout.spacing)
                        TextField("RUSHES/DAY_{counter}_{date}/CARD_{source}", text: presetBinding.folderTemplate)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                            .onDrop(of: [.text], isTargeted: $isFolderDropTargeted) { providers in
                                model.handleTokenDrop(providers: providers, into: presetBinding.folderTemplate)
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isFolderDropTargeted ? Color.accentColor : Color.clear, lineWidth: 1)
                            )
                            .padding(.leading, OptionsLayout.iconWidth + OptionsLayout.spacing)
                        TokenFlowLayout(spacing: 10) {
                            ForEach(model.tokenList, id: \.token) { entry in
                                TokenChip(text: entry.token)
                                    .help(entry.description.loc)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, OptionsLayout.iconWidth + OptionsLayout.spacing)
                    }

                    HStack(spacing: OptionsLayout.spacing) {
                        Image(systemName: "doc.text")
                            .font(.title3)
                            .foregroundColor(FilmCanTheme.textSecondary)
                            .frame(width: OptionsLayout.iconWidth)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(SettingsWording.renameFiles.loc)
                                    .font(FCType.itemTitle)
                                    .foregroundColor(FilmCanTheme.textPrimary)
                                InfoPopoverButton(
                                    content: InfoPopoverContent(
                                        title: SettingsWording.renameFiles,
                                        description: "Renames each copied item before it is placed in the destination.",
                                        notes: [
                                            "Use tokens like `{filename}` and `{counter}`.",
                                            "Combine with Rename only patterns to target specific files."
                                        ]
                                    )
                                )
                            }
                        }
                        .frame(width: optionsResolvedTextWidth(OptionsLayout.textWidth, availableWidth: availableWidth), alignment: .leading)
                        Toggle("", isOn: presetBinding.useRenameTemplate)
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .controlSize(.small)
                            .scaleEffect(0.8)
                            .tint(FilmCanTheme.toggleTint)
                            .frame(width: OptionsLayout.toggleWidth, alignment: .leading)
                    }

                    if presetBinding.useRenameTemplate.wrappedValue {
                        TextField("{filename}{ext}", text: presetBinding.renameTemplate)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                            .onDrop(of: [.text], isTargeted: $isRenameDropTargeted) { providers in
                                model.handleTokenDrop(providers: providers, into: presetBinding.renameTemplate)
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isRenameDropTargeted ? Color.accentColor : Color.clear, lineWidth: 1)
                            )
                            .padding(.leading, OptionsLayout.iconWidth + OptionsLayout.spacing)
                        TokenFlowLayout(spacing: 10) {
                            ForEach(model.tokenList, id: \.token) { entry in
                                TokenChip(text: entry.token)
                                    .help(entry.description.loc)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, OptionsLayout.iconWidth + OptionsLayout.spacing)

                        DisclosureGroup(isExpanded: $showRenameOnlyPatterns) {
                            PatternEditor(
                                title: "",
                                placeholder: "*.mp4",
                                patterns: presetBinding.renameOnlyPatterns,
                                showsTitle: false
                            )
                        } label: {
                            HStack {
                                Text("Rename only patterns (optional)")
                                InfoPopoverButton(
                                    content: InfoPopoverContent(
                                        title: "Rename only patterns",
                                        description: "Only rename files that match these patterns.",
                                        notes: [
                                            "Example: `*.mp4` to rename only proxies.",
                                            "ARRI filename example: `A001C001_240101_0010.MOV`."
                                        ]
                                    )
                                )
                                Spacer()
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { showRenameOnlyPatterns.toggle() }
                        }
                        .padding(.leading, OptionsLayout.iconWidth + OptionsLayout.spacing)
                    }

                    HStack(spacing: OptionsLayout.spacing) {
                        Image(systemName: "calendar")
                            .font(.title3)
                            .foregroundColor(FilmCanTheme.textSecondary)
                            .frame(width: OptionsLayout.iconWidth)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(SettingsWording.customDateInNames.loc)
                                    .font(FCType.itemTitle)
                                    .foregroundColor(FilmCanTheme.textPrimary)
                                InfoPopoverButton(
                                    content: InfoPopoverContent(
                                        title: SettingsWording.customDateInNames,
                                        description: "Use a specific date for {date}, {time}, and {datetime}.",
                                        pros: [
                                            "Keeps folder names aligned with shoot day",
                                            "Helps re-ingests match previous structure"
                                        ],
                                        cons: [
                                            "Easy to forget to turn off"
                                        ]
                                    )
                                )
                            }
                        }
                        .frame(width: optionsResolvedTextWidth(OptionsLayout.textWidth, availableWidth: availableWidth), alignment: .leading)
                        Toggle("", isOn: presetBinding.useCustomDate)
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .controlSize(.small)
                            .scaleEffect(0.8)
                            .tint(FilmCanTheme.toggleTint)
                            .frame(width: OptionsLayout.toggleWidth, alignment: .leading)
                    }

            if presetBinding.useCustomDate.wrappedValue {
                DatePicker(
                    "Date",
                    selection: presetBinding.customDate,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.field)
                .padding(.leading, OptionsLayout.iconWidth + OptionsLayout.spacing)
            }

                }
                .padding(.bottom, 16)
            } else {
                Text("This movie has no folder settings yet.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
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

            optionsRow(
                icon: "externaldrive",
                iconColor: FilmCanTheme.textSecondary,
                title: "Auto-detect destinations",
                subtitle: "",
                isOn: $viewModel.destinationAutoDetectEnabled,
                textWidth: OptionsLayout.basicTextWidth,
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
                        showsTitle: false
                    )
                }
                .padding(.leading, OptionsLayout.iconWidth + OptionsLayout.spacing)
                .padding(.top, 4)
            }
        }
    }
}
