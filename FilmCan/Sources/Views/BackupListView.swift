import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct BackupListView: View {
    @ObservedObject var viewModel: BackupListViewModel
    @ObservedObject var transferViewModel: TransferViewModel
    @ObservedObject var appState: AppState
    var trailingInset: CGFloat = 0
    @ObservedObject private var storage = ConfigurationStorage.shared
    @State private var draggingConfigId: UUID? = nil
    @State private var showNewMovieChoice = false
    @State private var deleteCandidate: BackupConfiguration? = nil
    @State private var tabsWidth: CGFloat = .infinity
    
    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(viewModel.filteredConfigurations) { config in
                        let lastEntry = storage.transferHistory.first { $0.configId == config.id }
                        let isActive = transferViewModel.isTransferActive(for: config.id)
                        MovieTabButton(
                            config: config,
                            lastEntry: lastEntry,
                            isActiveTransfer: isActive,
                            progressValue: transferViewModel.tabProgress(for: config.id),
                            isSelected: appState.selectedConfigId == config.id,
                            onSelect: {
                                NSApp.keyWindow?.makeFirstResponder(nil)
                                appState.selectConfig(config)
                            },
                            onRun: {
                                // Same checks as the Run Now button (shoot day, Netflix
                                // names, earlier copies): select the movie, then run it there.
                                NSApp.keyWindow?.makeFirstResponder(nil)
                                appState.selectConfig(config)
                                appState.runRequest = config.id
                            },
                            onDuplicate: {
                                appState.duplicateConfig(config)
                            },
                            onDelete: {
                                deleteCandidate = config
                            },
                            onShowLogs: {
                                openLogs(for: config)
                            },
                            onShowSource: {
                                showInFinder(paths: config.sourcePaths)
                            },
                            onShowDestination: {
                                showInFinder(paths: config.destinationPaths)
                            },
                            onExportSettings: {
                                exportSettings(of: config)
                            }
                        )
                        .onDrag {
                            draggingConfigId = config.id
                            return NSItemProvider(object: config.id.uuidString as NSString)
                        }
                        .onDrop(
                            of: [UTType.text],
                            delegate: MovieTabDropDelegate(
                                target: config,
                                storage: storage,
                                draggingConfigId: $draggingConfigId
                            )
                        )
                        .id(config.id)
                    }
                }
                .padding(.vertical, 6)
                .padding(.leading, 10)
                .padding(.trailing, 6)
                .background(GeometryReader { geo in
                    Color.clear
                        .onAppear { tabsWidth = geo.size.width }
                        .onChange(of: geo.size.width) { tabsWidth = $0 }
                })
            }
            // Only as wide as the tabs, so "+" sits right after the last one, and
            // stays in view when the tabs scroll.
            .frame(maxWidth: tabsWidth)
            .onAppear { if let id = appState.selectedConfigId { proxy.scrollTo(id) } }
            .onChange(of: appState.selectedConfigId) { id in
                guard let id else { return }
                // Next runloop: a movie created just now has no tab to scroll to yet.
                DispatchQueue.main.async {
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(id) }
                }
            }
            }

            newMovieButton
                .padding(.leading, 4)
                .padding(.trailing, 10 + trailingInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(FilmCanTheme.sidebar)
        .confirmationDialog(
            deleteTitle,
            isPresented: Binding(
                get: { deleteCandidate != nil },
                set: { if !$0 { deleteCandidate = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Movie", role: .destructive) {
                if let config = deleteCandidate {
                    appState.storage.delete(config)
                    if appState.selectedConfigId == config.id {
                        appState.selectedConfigId = nil
                    }
                }
                deleteCandidate = nil
            }
            Button("Cancel", role: .cancel) { deleteCandidate = nil }
        } message: {
            Text("Its settings, folder layout and drive rules are removed. This cannot be undone. Files already copied stay on the drives. Its history moves to History › No movie.")
        }
    }

    private var newMovieButton: some View {
        Button(action: {
            showNewMovieChoice = true
        }) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .bold))
        }
        .buttonStyle(.borderless)
        .foregroundColor(FilmCanTheme.onAccent)
        .padding(4)
        .background(FilmCanTheme.brandYellow)
        .clipShape(Circle())
        .help("New movie")
        .accessibilityLabel("New movie")
        .tourAnchor("addBackup")
        .popover(isPresented: $showNewMovieChoice, arrowEdge: .bottom) {
            NewMovieChoice(appState: appState) { showNewMovieChoice = false }
        }
    }

    private var deleteTitle: String {
        let name = deleteCandidate?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return LF("Delete \u{201C}%@\u{201D}?", name.isEmpty ? L("Untitled Movie") : name)
    }
}

/// The sign on a movie's tab: how its last backup ended.
enum MovieTabStatus {
    static func of(_ entry: TransferHistoryEntry) -> (icon: String, color: Color, label: String) {
        guard entry.success else {
            return entry.wasStopped
                ? ("stop.circle.fill", entry.undoneColor, L("Last backup was stopped"))
                : ("exclamationmark.triangle.fill", entry.undoneColor, L("Last backup did not finish"))
        }
        switch entry.reserve {
        case .alert:
            return ("exclamationmark.octagon.fill", FilmCanTheme.brandRed, L("Last backup finished with an alert"))
        case .warning:
            return ("exclamationmark.triangle.fill", FilmCanTheme.brandOrange, L("Last backup finished with a warning"))
        case nil:
            return ("checkmark", FilmCanTheme.brandGreen.opacity(0.8), L("Last backup succeeded"))
        }
    }
}

extension TransferHistoryEntry {
    /// Orange for a stop the user asked for, red for a failure.
    var undoneColor: Color { wasStopped ? FilmCanTheme.brandOrange : FilmCanTheme.brandRed }
}

private struct MovieTabButton: View {
    let config: BackupConfiguration
    let lastEntry: TransferHistoryEntry?
    let isActiveTransfer: Bool
    let progressValue: Double
    let isSelected: Bool
    let onSelect: () -> Void
    let onRun: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void
    let onShowLogs: () -> Void
    let onShowSource: () -> Void
    let onShowDestination: () -> Void
    let onExportSettings: () -> Void

    @State private var isHovered = false
    @State private var isEditingTitle = false
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "film")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(iconColor)

            if isEditingTitle {
                TextField("Movie name", text: bindingForName)
                    .textFieldStyle(.plain)
                    .font(FCType.bodyStrong)
                    .foregroundColor(textColor)
                    .focused($isTitleFocused)
                    .lineLimit(1)
                    .onSubmit { finishEditingTitle() }
                    .onChange(of: isTitleFocused) { focused in
                        if !focused { finishEditingTitle() }
                    }
                    .frame(maxWidth: 160, alignment: .leading)
            } else {
                Text(displayName)
                    .font(FCType.bodyStrong)
                    .foregroundColor(textColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .textSelection(.disabled)
                    .frame(maxWidth: 160, alignment: .leading)
            }

            if let status {
                Image(systemName: status.icon)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(status.color)
                    .help(status.label)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(tabBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(borderColor, lineWidth: isSelected ? 1.5 : 1)
        )
        .overlay(progressOverlay)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onTapGesture {
            onSelect()
        }
        .accessibilityElement(children: isEditingTitle ? .contain : .ignore)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(displayName)
        .accessibilityValue(status?.label ?? "")
        .accessibilityAction { onSelect() }
        .contextMenu {
            Button("Rename") { beginEditingTitle() }
            Button("Run Now") { onRun() }
            Button("Duplicate") { onDuplicate() }
            Button("Export Settings\u{2026}") { onExportSettings() }
            Button("Show Sources in Finder") { onShowSource() }
            Button("Show Destinations in Finder") { onShowDestination() }
            Button("Show Logs in Finder") { onShowLogs() }
                .disabled(!config.logEnabled)
            Divider()
            Button("Delete\u{2026}", role: .destructive) { onDelete() }
                .disabled(isActiveTransfer)
        }
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var displayName: String {
        let trimmed = config.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L("Untitled Movie") : trimmed
    }

    private var bindingForName: Binding<String> {
        Binding(
            get: { config.name },
            set: { newValue in
                var updated = config
                updated.name = newValue
                AppState.shared.storage.update(updated)
            }
        )
    }

    private func beginEditingTitle() {
        isEditingTitle = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            isTitleFocused = true
        }
    }

    private func finishEditingTitle() {
        isEditingTitle = false
        isTitleFocused = false
    }

    private var tabBackground: Color {
        if isSelected {
            return FilmCanTheme.panel
        }
        if isHovered {
            return FilmCanTheme.panel.opacity(0.6)
        }
        return FilmCanTheme.panel.opacity(0.35)
    }

    private var borderColor: Color {
        isSelected ? FilmCanTheme.brandYellow : FilmCanTheme.cardStroke
    }

    private var iconColor: Color {
        isSelected ? FilmCanTheme.accentText : FilmCanTheme.textSecondary
    }

    private var textColor: Color {
        isSelected ? FilmCanTheme.textPrimary : FilmCanTheme.textSecondary
    }

    /// Last run, told by a shape and a tooltip as well as a color.
    private var status: (icon: String, color: Color, label: String)? {
        if isActiveTransfer {
            return ("arrow.down.circle.fill", FilmCanTheme.brandGreen, L("Copying"))
        }
        return lastEntry.map(MovieTabStatus.of)
    }

    private var activeTransferProgress: Double {
        isActiveTransfer ? progressValue : 0
    }

    /// Thin bar along the tab's bottom edge, drawn inside the rounded clip so it
    /// follows the corners, with a faint track so 0% still reads as "running".
    @ViewBuilder
    private var progressOverlay: some View {
        if isActiveTransfer {
            GeometryReader { geo in
                let clamped = max(0, min(activeTransferProgress, 1))
                ZStack(alignment: .bottomLeading) {
                    Rectangle()
                        .fill(FilmCanTheme.brandGreen.opacity(0.2))
                        .frame(width: geo.size.width, height: 3)
                    Rectangle()
                        .fill(FilmCanTheme.brandGreen)
                        .frame(width: geo.size.width * clamped, height: 3)
                        .animation(.linear(duration: 0.4), value: clamped)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
            }
            .allowsHitTesting(false)
        }
    }
}

private struct MovieTabDropDelegate: DropDelegate {
    let target: BackupConfiguration
    let storage: ConfigurationStorage
    @Binding var draggingConfigId: UUID?

    func dropEntered(info: DropInfo) {
        guard let draggingConfigId, draggingConfigId != target.id else { return }
        withAnimation(.easeInOut(duration: 0.12)) {
            storage.moveConfig(from: draggingConfigId, to: target.id)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingConfigId = nil
        return true
    }
}

@MainActor
private func openLogs(for config: BackupConfiguration) {
    let entry = AppState.shared.storage.transferHistory.first {
        $0.configId == config.id && $0.results.contains { $0.logFilePath != nil }
    }
    guard let folder = logsFolder(for: config, lastLogs: entry?.results.compactMap(\.logFilePath) ?? []) else {
        NSSound.beep()
        return
    }
    NSWorkspace.shared.open(URL(fileURLWithPath: folder))
}

/// The folder that holds the movie's logs: where the last run wrote one, else where the
/// next run will. A Netflix movie writes to "Reports" inside each day's folder, so
/// before its first run the destination is the closest one.
func logsFolder(for config: BackupConfiguration, lastLogs: [String],
                exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String? {
    let written = lastLogs.filter(exists).map { ($0 as NSString).deletingLastPathComponent }
    let custom = config.logLocation == .custom && config.customLogPath.hasPrefix("/") ? [config.customLogPath] : []
    return (written + custom + config.destinationPaths).first(where: exists)
}

private func showInFinder(paths: [String]) {
    let urls = paths.compactMap { path -> URL? in
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }
    guard !urls.isEmpty else { return }
    NSWorkspace.shared.activateFileViewerSelecting(urls)
}

/// Saves one movie's settings as `<Movie name>.filmcan-movie`.
@MainActor
private func exportSettings(of config: BackupConfiguration) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [MovieSettingsFile.contentType]
    panel.nameFieldStringValue = "\(config.name).\(MovieSettingsFile.fileExtension)"
    panel.message = L("Save this movie's settings")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
        try AppState.shared.settingsFileData(for: config).write(to: url, options: .atomic)
    } catch {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Couldn't export the settings")
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
