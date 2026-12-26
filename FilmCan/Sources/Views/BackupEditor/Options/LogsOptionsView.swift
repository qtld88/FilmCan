import SwiftUI

/// Logs & Reports: what FilmCan writes next to a backup, and where.
struct LogsOptionsView: View {
    @ObservedObject var viewModel: BackupEditorViewModel
    let availableWidth: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionsToggleRow(icon: "doc.text", title: "Create log file", isOn: $viewModel.logEnabled,
                             isSwitch: true, info: logInfo, availableWidth: availableWidth)
            if viewModel.logEnabled { logDetails }
            OptionsToggleRow(
                icon: "doc.richtext", title: "PDF report with thumbnails",
                isOn: Binding(
                    get: { viewModel.config.reportEnabled },
                    set: { viewModel.config.reportEnabled = $0; viewModel.save() }),
                info: reportInfo, availableWidth: availableWidth)
            hashListStyleRow
        }
    }

    // MARK: Log

    @ViewBuilder
    private var logDetails: some View {
        OptionsControlRow(icon: "folder", title: "Log location", availableWidth: availableWidth) {
            Menu {
                Button("With backup") { viewModel.logLocation = .sameAsDestination }
                Button("Custom folder") { viewModel.logLocation = .custom }
            } label: {
                OptionsMenuLabel(
                    text: viewModel.logLocation == .sameAsDestination ? "With backup" : "Custom folder",
                    availableWidth: availableWidth)
            }
            .buttonStyle(.plain)
        }
        if viewModel.logLocation == .custom {
            VStack(alignment: .leading, spacing: 6) {
                TokenFields(fields: [.init(title: "Custom log folder", placeholder: "Select log folder\u{2026}",
                                           text: $viewModel.customLogPath, known: OrganizationTemplate.logTokens)], tokens: Self.tokens)
                Button("Browse\u{2026}") { selectLogFolder() }
            }
            .optionsIndented()
        }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Log file name")
                    .font(FCType.itemTitle)
                    .foregroundColor(FilmCanTheme.textPrimary)
                InfoPopoverButton(content: nameInfo)
            }
            TokenFields(fields: [.init(title: nil, placeholder: "logs/transfer_{datetime}",
                                       text: $viewModel.logFileNameTemplate, preview: viewModel.logPreview(),
                                       known: OrganizationTemplate.logTokens.union(["{name}"]))],
                        tokens: Self.tokens)
        }
        .optionsIndented()
    }

    private var logInfo: InfoPopoverContent {
        InfoPopoverContent(
            title: "Create log file",
            description: "Writes a log file for each backup with copy and verification details.",
            pros: ["Useful for audit trails and handoff notes", "Helps troubleshoot copy issues"],
            cons: ["Creates extra files"],
            notes: [
                "The list of files comes from the checksum list, so it needs Fast check or Paranoid.",
                "With Verification off, the log records the status and counts only."
            ]
        )
    }

    private var nameInfo: InfoPopoverContent {
        InfoPopoverContent(
            title: "Log file name",
            description: "How the log is named, inside its folder.",
            notes: [
                "Use \"/\" to create subfolders.",
                "Example: `logs/transfer_{datetime}`.",
                "Netflix Ingest movies put logs in the Reports folder of the shoot day."
            ]
        )
    }

    private func selectLogFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url { viewModel.customLogPath = url.path }
    }

    private static let tokens: [(token: String, description: String)] = [
            ("{source}", "Original source name (file or folder)."),
            ("{sourceParent}", "Parent folder name of the source."),
            ("{sourceDriveName}", "Name of the drive containing the source."),
            ("{destinationDriveName}", "Name of the drive containing the destination."),
            ("{destination}", "Destination folder name."),
            ("{date}", "Today’s date (YYYYMMDD)."),
            ("{time}", "Current time (HHmmss)."),
            ("{datetime}", "Date and time (YYYYMMDD-HHmmss)."),
            ("{counter}", "Incrementing counter (001, 002, 003…)."),
            ("{filename}", "Source filename without extension."),
            ("{ext}", "File extension (includes the dot)."),
            ("{filecreationdate}", "File creation date (YYYYMMDD)."),
            ("{filemodifieddate}", "File modified date (YYYYMMDD).")
        ]

    // MARK: Report

    private var reportInfo: InfoPopoverContent {
        InfoPopoverContent(
            title: "PDF report",
            description: "Writes a PDF per destination, next to its log (or where the log would go), with thumbnails, sizes, durations, and each file's checksum and status.",
            cons: ["Takes extra time after the copy (runs in the background)"],
            notes: [
                "MXF clips need Apple's free Pro Video Formats package, otherwise they show an icon.",
                "ARRI, RED and BRAW clips show an icon unless the camera maker's free tool is installed."
            ]
        )
    }

    // MARK: Checksum list

    private var selectedOrganizationPresetName: String {
        let presets = viewModel.organizationPresets
        if let id = viewModel.selectedOrganizationPresetId,
           let preset = presets.first(where: { $0.id == id }) {
            return preset.name
        }
        return L("Off")
    }

    private var hashListStyleLocked: Bool {
        selectedOrganizationPresetName == OrganizationPreset.netflixIngestName
    }

    @ViewBuilder
    private var hashListStyleRow: some View {
        let info = InfoPopoverContent(
            title: SettingsWording.checksumListFormat,
            description: "Which checksum list FilmCan writes next to each backed-up roll.",
            options: [
                .init("ASC MHL (Netflix-ready)",
                      good: ["Visible ascmhl/ folder + chain of custody",
                             "Validated by the reference ascmhl tool; accepted for delivery"],
                      bad: ["More files on the destination (a list and a chain file per backup)"]),
                .init("Simple (hidden)",
                      good: ["One light checksum list per roll, in a hidden .filmcan folder",
                             "Cleaner destination for users who don't deliver an ASC MHL"],
                      bad: ["No chain of custody / generations",
                            "Not a Netflix-conformant deliverable"])
            ],
            notes: ["Resuming and verification work the same either way.",
                    "Netflix Ingest always uses ASC MHL (this picker is locked)."]
        )
        HStack(spacing: OptionsLayout.spacing) {
            Image(systemName: "list.bullet.rectangle")
                .font(.title3)
                .foregroundColor(FilmCanTheme.textSecondary)
                .frame(width: OptionsLayout.iconWidth)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(SettingsWording.checksumListFormat)
                        .font(FCType.itemTitle)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    InfoPopoverButton(content: info)
                }
            }
            .frame(width: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth), alignment: .leading)
            Menu {
                ForEach(HashListStyle.allCases) { style in
                    Button(action: { viewModel.hashListStyle = style }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(style.displayName)
                            Text(style.description)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(hashListStyleLocked ? HashListStyle.ascMHL.shortName : viewModel.hashListStyle.shortName)
                    Image(systemName: "chevron.down").font(.caption)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(FilmCanTheme.card)
                .cornerRadius(6)
                .frame(width: optionsResolvedMenuWidth(OptionsLayout.menuWidth + 60, textWidth: optionsResolvedTextWidth(OptionsLayout.basicTextWidth, availableWidth: availableWidth), availableWidth: availableWidth), alignment: .leading)
            }
            .buttonStyle(.plain)
            .disabled(hashListStyleLocked)
            .opacity(hashListStyleLocked ? 0.5 : 1)
        }
    }
}
