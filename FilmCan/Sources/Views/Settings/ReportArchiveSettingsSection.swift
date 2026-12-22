import SwiftUI
import AppKit

/// Settings › General: where the Mac keeps a copy of every backup report.
struct ReportArchiveSettingsSection: View {
    @AppStorage(ReportArchive.DefaultsKey.enabled) private var enabled: Bool = true
    @AppStorage(ReportArchive.DefaultsKey.folder) private var folder: String = ""
    @AppStorage(ReportArchive.DefaultsKey.lastProblem) private var lastProblem: String = ""
    @State private var folderProblem: String?

    private var baseURL: URL { ReportArchive.baseURL() }

    var body: some View {
        Section("PDF reports") {
            Toggle("Keep a copy of every report on this Mac", isOn: $enabled)
                .tint(FilmCanTheme.toggleTint)
            HStack {
                Text(baseURL.path)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(baseURL.path)
                Spacer()
                Button("Choose…") { chooseFolder() }
                if !folder.isEmpty {
                    Button("Reset") { folder = "" }
                }
                Button("Show in Finder") { showInFinder() }
            }
            .disabled(!enabled)
            if enabled, let folderProblem { warning(folderProblem) }
            if !lastProblem.isEmpty { warning(lastProblem) }
            Text("After a backup that writes a PDF report, the PDF and the checksum lists are also copied here, sorted by movie, then day, then drive. You can read them with the drives unplugged. Nothing is sent anywhere.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        // Read off the main thread: the folder may be on a drive that is slow to answer.
        .task(id: folder) { await checkFolder() }
        .onReceive(NotificationCenter.default.publisher(for: .filmCanDriveListChanged)) { _ in
            Task { await checkFolder() }
        }
    }

    private func checkFolder() async {
        folderProblem = await Task.detached { ReportArchive.folderProblem() }.value
    }

    private func warning(_ text: String) -> some View {
        Label(text.loc, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundColor(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = baseURL.deletingLastPathComponent()
        panel.prompt = L("Choose")
        if panel.runModal() == .OK, let url = panel.url {
            folder = url.path
        }
    }

    private func showInFinder() {
        // The nearest folder that is there.
        var url = baseURL
        while !FileManager.default.fileExists(atPath: url.path), url.path != "/" { url.deleteLastPathComponent() }
        NSWorkspace.shared.open(url)
    }
}
