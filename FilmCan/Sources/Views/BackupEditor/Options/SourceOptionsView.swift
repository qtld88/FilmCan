import SwiftUI

/// Source: which cards are added on their own, and which files are copied.
struct SourceOptionsView: View {
    @ObservedObject var viewModel: BackupEditorViewModel
    let availableWidth: CGFloat

    @State var showCopyOnlyPatterns = false
    @State var showIncludePatterns = false
    @State var showExcludePatterns = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionsSectionTitle("Detection")

            OptionsToggleRow(
                icon: "sdcard",
                title: "Recognize cards by content",
                isOn: $viewModel.cardAutoDetectEnabled,
                info: InfoPopoverContent(
                    title: "Recognize cards by content",
                    description: "Recognizes a card from the folders the camera writes (ARRI, RED, Sony, Canon, Panasonic, Blackmagic, DJI, GoPro) or a sound card holding only WAV/BWF files, and adds it to the sources. Right-click a source to correct a wrong guess; FilmCan remembers it for that drive.",
                    pros: ["No patterns to maintain", "Sound cards are tagged Sound"],
                    cons: ["A card that is still empty is not recognized"]
                ),
                availableWidth: availableWidth
            )

            let sourceAutoDetectInfo = InfoPopoverContent(
                title: "Add camera drives by name",
                description: "Scans connected drives and automatically adds sources whose names or subfolders match your patterns.",
                pros: [
                    "Hands-free source selection",
                    "Faster ingest when multiple cards are connected"
                ],
                cons: [
                    "Broad patterns can pick up unintended drives",
                    "May add partial sources if a card is still writing"
                ]
            )

            OptionsToggleRow(
                icon: "externaldrive",
                title: "Add camera drives by name",
                isOn: $viewModel.sourceAutoDetectEnabled,
                info: sourceAutoDetectInfo,
                availableWidth: availableWidth
            )

            if viewModel.sourceAutoDetectEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("Camera drive and folder names to detect")
                            .font(FCType.itemTitle)
                            .foregroundColor(FilmCanTheme.textPrimary)
                        InfoPopoverButton(
                            content: InfoPopoverContent(
                                title: "Camera drive and folder names to detect",
                                description: "Enter a drive name or a drive/folder path (Drive/Folder). Files are ignored. Wildcards (*) are supported.",
                                notes: [
                                    "ARRI cards named A001, A002: use `A*`.",
                                    "ARRI folder example: `A*/CLIPS` matches `A001/CLIPS`.",
                                    "File names like `A001C001_240101_0010.MOV` are matched in file patterns, not here.",
                                    "`{jour}` stands for the folder of the day, e.g. `CARD*/{jour}`."
                                ]
                            )
                        )
                    }
                    PatternEditor(
                        title: "",
                        placeholder: "A*\nA*/CLIPS\nCAM_A",
                        patterns: Binding(
                            get: { viewModel.sourceAutoDetectPatterns },
                            set: { viewModel.sourceAutoDetectPatterns = $0 }
                        ),
                        showsTitle: false,
                        draft: viewModel.ruleDraft("source")
                    )
                }
                .optionsIndented()
                .padding(.top, 4)
            }

            OptionsToggleRow(
                icon: "waveform",
                title: "Add sound drives by name",
                isOn: $viewModel.soundAutoDetectEnabled,
                info: InfoPopoverContent(
                    title: "Add sound drives by name",
                    description: "Tags a source as Sound (filed under Sound_Media when the movie uses Netflix Ingest) when its drive or folder name matches one of these patterns.",
                    pros: ["No need to flip each sound card to Sound by hand"],
                    cons: ["A broad pattern could mis-tag a camera card as sound"]
                ),
                availableWidth: availableWidth
            )

            if viewModel.soundAutoDetectEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("Sound drive and folder names to detect")
                            .font(FCType.itemTitle)
                            .foregroundColor(FilmCanTheme.textPrimary)
                        InfoPopoverButton(
                            content: InfoPopoverContent(
                                title: "Sound drive and folder names to detect",
                                description: "The full name of a drive, or a drive/folder path (Drive/Folder). Wildcards (*) are supported. Capital letters do not matter.",
                                notes: [
                                    "Sound recorders: `SOUND*`, `MIXPRE*`, `ZOOM*`, `F8*`, `TASCAM*`.",
                                    "A plain word matches that exact name only: `SOUND` does not match `SOUND_01`, `SOUND*` does.",
                                    "`{jour}` stands for the folder of the day: `688*/PROJECT/{jour}` or `688*/*/HAWAII/{jour}`. Recognized names: `26Y11M09`, `20261109`, `2026-11-09`, `261109`. No folder for today ⇒ the latest earlier day."
                                ]
                            )
                        )
                    }
                    PatternEditor(
                        title: "",
                        placeholder: "SOUND*\nMIXPRE*\nZOOM*",
                        patterns: Binding(
                            get: { viewModel.soundAutoDetectPatterns },
                            set: { viewModel.soundAutoDetectPatterns = $0 }
                        ),
                        showsTitle: false,
                        draft: viewModel.ruleDraft("sound")
                    )
                }
                .optionsIndented()
                .padding(.top, 4)
            }

            OptionsToggleRow(
                icon: "calendar",
                title: "Copy only today's sound folder",
                isOn: $viewModel.soundDayFolderAutoDetect,
                info: InfoPopoverContent(
                    title: "Copy only today's sound folder",
                    description: "Sound cards are often never wiped and keep each day in a dated folder. When a sound card or sound folder is detected, FilmCan looks up to 3 levels down for a dated folder (26Y11M09, 20261109, 2026-11-09, 261109) and adds the folder of the day instead of the whole card.",
                    pros: [
                        "Earlier days are not copied again",
                        "Works with PROJECT/DATE/... and PROJECT/.../DATE layouts"
                    ],
                    cons: [
                        "No folder dated today ⇒ the latest earlier day is used (night shoots); check it after midnight",
                        "No dated folder found ⇒ the whole card is added"
                    ]
                ),
                availableWidth: availableWidth
            )

            OptionsSectionTitle("Files to copy")

            let copyContentsInfo = InfoPopoverContent(
                title: "Copy folder contents only",
                description: "When on, FilmCan skips the top-level folder and copies only its contents into the destination.",
                pros: [
                    "Avoids an extra nested folder",
                    "Merges contents into an existing destination"
                ],
                cons: [
                    "Higher risk of name collisions",
                    "Less obvious where the files came from"
                ]
            )

            OptionsToggleRow(
                icon: "folder.badge.minus",
                title: "Copy folder contents only",
                isOn: $viewModel.copyFolderContents,
                info: copyContentsInfo,
                availableWidth: availableWidth
            )

            if let presetBinding = editingOrganizationPresetBinding {
                fileFilterPatternsSection(presetBinding: presetBinding)
                    .optionsIndented()
            }
        }
    }

    private var editingOrganizationPresetBinding: Binding<OrganizationPreset>? {
        if let binding = selectedPresetBinding {
            return binding
        }
        return Binding(
            get: { viewModel.localOrganizationPreset },
            set: { viewModel.localOrganizationPreset = $0 }
        )
    }

    private var selectedPresetBinding: Binding<OrganizationPreset>? {
        guard let id = viewModel.selectedOrganizationPresetId,
              let current = viewModel.organizationPresets.first(where: { $0.id == id }) else { return nil }
        // Looked up by id on every read and write: the list is shared by every movie,
        // so a position can move under an open editor.
        return Binding(
            get: { viewModel.organizationPresets.first(where: { $0.id == id }) ?? current },
            set: { newValue in
                var presets = viewModel.organizationPresets
                if let index = presets.firstIndex(where: { $0.id == id }) {
                    presets[index] = newValue
                    viewModel.organizationPresets = presets
                }
            }
        )
    }

    private var defaultExcludePatterns: [String] {
        DefaultExcludes.patterns
    }

    private func hasCustomFilterPatterns(_ preset: OrganizationPreset) -> Bool {
        SourceFilterMatching.hasCustomFilterPatterns(
            include: preset.includePatterns,
            exclude: preset.excludePatterns,
            copyOnly: preset.copyOnlyPatterns
        )
    }

    private func excludePatternsBinding(
        _ presetBinding: Binding<OrganizationPreset>
    ) -> Binding<[String]> {
        Binding(
            get: {
                let existing = presetBinding.excludePatterns.wrappedValue
                return existing.isEmpty ? defaultExcludePatterns : existing
            },
            set: { newValue in
                presetBinding.excludePatterns.wrappedValue = newValue
            }
        )
    }

    private func fileFilterPatternsSection(
        presetBinding: Binding<OrganizationPreset>
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            DisclosureGroup(isExpanded: $showCopyOnlyPatterns) {
                PatternEditor(
                    title: "",
                    placeholder: "*.mov\n*.mp4",
                    patterns: presetBinding.copyOnlyPatterns,
                    showsTitle: false
                )
            } label: {
                HStack {
                    Text("Copy-only patterns (optional)")
                        .font(FCType.itemTitle)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    InfoPopoverButton(
                        content: InfoPopoverContent(
                            title: "Copy-only patterns",
                            description: "Copies only files that match these patterns while keeping the full folder structure.",
                            notes: [
                                "ARRI example: `*.ari` or `*.mov` to keep only camera clips.",
                                "Match a specific filename like `A001C001_240101_0010.MOV`.",
                                "Combine with folders, from the top of the card: `CLIPS/*.ari`.",
                                "Has no effect when Include patterns are set: those decide alone."
                            ]
                        )
                    )
                    Spacer()
                }
                .contentShape(Rectangle())
                .onTapGesture { showCopyOnlyPatterns.toggle() }
            }

            DisclosureGroup(isExpanded: $showIncludePatterns) {
                PatternEditor(
                    title: "",
                    placeholder: "A*\nB*",
                    patterns: presetBinding.includePatterns,
                    showsTitle: false
                )
            } label: {
                HStack {
                    Text("Include patterns (optional)")
                        .font(FCType.itemTitle)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    InfoPopoverButton(
                        content: InfoPopoverContent(
                            title: "Include patterns",
                            description: "Only copy files whose own name matches one of these patterns. Everything else is ignored. The name of the card is not looked at.",
                            notes: [
                                "Start of the file name: `A*` includes `A001C001_240101_0010.MOV`.",
                                "ARRI clip files: `*.ari` or `*.mov`.",
                                "Specific filename: `A001C001_240101_0010.MOV`.",
                                "When these are set, Copy-only patterns have no effect."
                            ]
                        )
                    )
                    Spacer()
                }
                .contentShape(Rectangle())
                .onTapGesture { showIncludePatterns.toggle() }
            }

            DisclosureGroup(isExpanded: $showExcludePatterns) {
                PatternEditor(
                    title: "",
                    placeholder: "*.tmp\n.DS_Store",
                    patterns: excludePatternsBinding(presetBinding),
                    showsTitle: false
                )
            } label: {
                HStack {
                    Text("Exclude patterns (optional)")
                        .font(FCType.itemTitle)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    InfoPopoverButton(
                        content: InfoPopoverContent(
                            title: "Exclude patterns",
                            description: "Always exclude items that match these patterns. A pattern that ends with `/` excludes a whole folder.",
                            notes: [
                                "Exclude proxies: `*/PROXIES/` or `*_proxy.MOV`.",
                                "Exclude cache: `*/Cache/`.",
                                "Exclude hidden files: `.DS_Store`."
                            ]
                        )
                    )
                    Spacer()
                }
                .contentShape(Rectangle())
                .onTapGesture { showExcludePatterns.toggle() }
            }
        }
    }
}
