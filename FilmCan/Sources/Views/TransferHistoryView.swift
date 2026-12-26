import SwiftUI

struct TransferHistoryView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var transferViewModel: TransferViewModel
    @AppStorage("historyListView") private var historyListView: Bool = true
    @State private var verificationSheet: VerificationAlert? = nil
    @State private var checking: Set<String> = []
    @State private var recallNotes: String? = nil
    @State private var verificationStatusByDestination: [String: VerificationStatus] = [:]
    @State private var resumeError: String? = nil
    @State private var showClearConfirmation: Bool = false
    @State private var searchText: String = ""
    @State private var statusFilter: HistoryStatusFilter = .all
    @State private var deleteCandidate: TransferHistoryEntry? = nil
    @State private var sortOption: HistorySortOption = .mostRecent
    /// The copies filed under no movie, instead of the selected movie's.
    @State private var showsWithoutMovie = false
    @State private var historyCounts: [UUID: HistoryCounts] = [:]

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack {
                    Text("History")
                        .font(FCType.cardTitle)
                        .foregroundColor(FilmCanTheme.textPrimary)
                    Spacer()
                    Toggle(isOn: $historyListView) {
                        Text("List view")
                            .font(FCType.meta)
                            .foregroundColor(FilmCanTheme.textSecondary)
                    }
                    .toggleStyle(.checkbox)
                    .controlSize(.mini)
                }

                if showsWithoutMovie || hasEntriesWithoutMovie {
                    Picker("", selection: $showsWithoutMovie) {
                        Text("This movie").tag(false)
                        Text("No movie").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .help("No movie: Quick Copies made without a movie, and backups of deleted movies")
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(FilmCanTheme.textSecondary)
                    TextField("Search history", text: $searchText)
                        .textFieldStyle(.plain)
                        .foregroundColor(FilmCanTheme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(FilmCanTheme.textSecondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Clear search")
                        .accessibilityLabel("Clear search")
                    }
                    Menu {
                        ForEach(HistoryStatusFilter.allCases) { option in
                            Button(action: { statusFilter = option }) {
                                HStack(spacing: 6) {
                                    if statusFilter == option {
                                        Image(systemName: "checkmark")
                                    } else {
                                        Color.clear.frame(width: 12, height: 12)
                                    }
                                    Text(option.label.loc)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .font(.system(size: 12, weight: .semibold))
                            Text(statusFilter.label.loc)
                                .font(FCType.metaStrong)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundColor(FilmCanTheme.textSecondary)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()

                    Menu {
                        ForEach(HistorySortOption.allCases) { option in
                            Button(action: { sortOption = option }) {
                                HStack(spacing: 6) {
                                    if sortOption == option {
                                        Image(systemName: "checkmark")
                                    } else {
                                        Color.clear.frame(width: 12, height: 12)
                                    }
                                    Text(option.label.loc)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 12, weight: .semibold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundColor(FilmCanTheme.textSecondary)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Sort history")
                }
                .padding(8)
                .background(FilmCanTheme.card)
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(FilmCanTheme.cardStroke, lineWidth: 1)
                )
            }
            .padding()
            
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if historyListView {
                        ForEach(sortedHistoryEntries) { entry in
                            historyListRow(entry)
                        }
                    } else {
                        ForEach(sortedSourceItems) { item in
                            sourceHistoryCard(item)
                        }
                    }

                    if visibleHistoryIsEmpty {
                        Text(emptyHistoryMessage.loc)
                            .font(FCType.meta)
                            .foregroundColor(FilmCanTheme.textSecondary)
                            .padding(.top, 24)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(16)
            }

            Divider()
                .opacity(0.4)

            HStack {
                Spacer()
                Button(action: { showClearConfirmation = true }) {
                    Text(clearHistoryLabel.loc)
                        .font(FCType.metaStrong)
                        .foregroundColor(canClearHistory ? FilmCanTheme.textSecondary : FilmCanTheme.textTertiary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .background(FilmCanTheme.card)
                .cornerRadius(8)
                .disabled(!canClearHistory)
                .help(clearHistoryHelp.loc)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(minWidth: 180, idealWidth: 210, maxWidth: 255)
        .background(FilmCanTheme.sidebar)
        .sheet(item: $verificationSheet) { alert in
            VerificationAlertSheet(alert: alert)
        }
        .alert("Cannot Resume", isPresented: Binding(
            get: { resumeError != nil },
            set: { _ in resumeError = nil }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resumeError ?? "")
        }
        .alert("Check the new movie's settings", isPresented: Binding(
            get: { recallNotes != nil },
            set: { if !$0 { recallNotes = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(recallNotes ?? "")
        }
        .confirmationDialog("Clear history?", isPresented: $showClearConfirmation, titleVisibility: .visible) {
            Button(clearHistoryConfirmLabel.loc, role: .destructive) { performClearHistory() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(clearHistoryWarning.loc)
        }
        .confirmationDialog(
            "Delete history entry?",
            isPresented: Binding(
                get: { deleteCandidate != nil },
                set: { if !$0 { deleteCandidate = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let entry = deleteCandidate {
                    deleteHistoryEntry(entry)
                }
                deleteCandidate = nil
            }
            Button("Cancel", role: .cancel) { deleteCandidate = nil }
        } message: {
            Text(deleteHistoryMessage.loc)
        }
    }
    
    private func sourceHistoryCard(_ item: SourceItem) -> some View {
        let entry = item.entry
        let sourceName = sourceDisplayName(item)
        let lightInset: CGFloat = 8
        let innerInset: CGFloat = 13
        let stickerHeight: CGFloat = 31
        let bottomPadding = stickerHeight + 20
        let reserve = entry.reserve
        let outerStrokeColor = entry.success ? color(for: reserve) : FilmCanTheme.brandRed
        return ZStack {
            RoundedRectangle(cornerRadius: FCHistoryCard.Source.outerRadius)
                .fill(FCHistoryCard.outer)
            RoundedRectangle(cornerRadius: FCHistoryCard.Source.outerRadius)
                .stroke(outerStrokeColor, lineWidth: 1)
            RoundedRectangle(cornerRadius: FCHistoryCard.Source.innerRadius)
                .fill(FCHistoryCard.middle)
                .padding(lightInset)
            RoundedRectangle(cornerRadius: FCHistoryCard.Source.innerRadius)
                .fill(FCHistoryCard.inner)
                .padding(innerInset)
            RoundedRectangle(cornerRadius: FCHistoryCard.Source.innerRadius)
                .stroke(FCHistoryCard.strokeStrong, lineWidth: 1)
                .padding(lightInset)

            VStack(spacing: 8) {
                Text(displayConfigName(for: entry))
                    .font(FCType.bodyStrong)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .lineLimit(1)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, -4)

                Text(sourceName)
                    .font(FCType.display)
                    .foregroundColor(FilmCanTheme.textPrimary)
                    .lineLimit(1)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .help(sourceHoverText(for: entry))

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(entry.results) { result in
                        HStack(spacing: 6) {
                            destinationStatusIcon(for: result, entryId: entry.id)
                            Text(truncatedDestinationName(result.destination))
                                .font(FCType.metaStrong)
                                .foregroundColor(FilmCanTheme.textSecondary)
                                .help(destinationHoverText(for: result))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 5)

            Spacer(minLength: 0)
            if let presetLabel = presetLabel(for: entry) {
                Text(presetLabel)
                    .font(FCType.metaStrong)
                    .foregroundColor(FilmCanTheme.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 1)
                    .background(FilmCanTheme.brandYellow)
            }

            }
            .padding(.top, innerInset + 2)
            .padding(.horizontal, innerInset)
            .padding(.bottom, bottomPadding)
            .frame(maxHeight: .infinity)

            if entry.success {
                historySticker(text: historyDateLabel(entry.endedAt), color: color(for: reserve))
                    .help(reserve?.text ?? "")
                    .accessibilityHint(reserve?.text ?? "")
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 0)
            } else {
                Text("FAILED")
                    .font(FilmCanFont.title(18))
                    .foregroundColor(FilmCanTheme.brandRed)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 10)
                    .help(entryErrorMessage(entry) ?? "")
            }
        }
        .frame(width: 200, height: 200)
        .contextMenu { entryMenu(entry) }
        .task(id: entry.id) {
            await loadHistoryCounts(entry: entry)
        }
    }

    /// The same menu in the list and on the cards.
    @ViewBuilder
    private func entryMenu(_ entry: TransferHistoryEntry) -> some View {
        Button("New Movie from These Settings") { recallSettings(from: entry) }
        reportButtons(for: entry.results)
        if !entry.results.isEmpty { Divider() }
        ForEach(entry.results) { result in
            let isChecking = checking.contains(verificationKey(entryId: entry.id, destination: result.destination))
            let reason = checkDisabledReason(entry: entry, result: result, isChecking: isChecking)
            Button(LF("Check data for %@", String(describing: (result.destination as NSString).lastPathComponent))) {
                checkData(entry: entry, result: result)
            }
            .disabled(reason != nil)
            if let reason { Text(reason) }
        }
        Divider()
        Button("Delete Entry\u{2026}", role: .destructive) { deleteCandidate = entry }
    }

    private struct SourceItem: Identifiable {
        let id: String
        let entry: TransferHistoryEntry
        let source: String
    }

    private struct VerificationAlert: Identifiable {
        let id = UUID()
        let lines: [String]
        let checked: String
        let notChecked: [String]
        let runDate: Date
    }

    private var filteredHistoryEntries: [TransferHistoryEntry] {
        baseHistoryEntries.filter { entry in
            matchesStatus(success: entry.success) && matchesSearch(entry: entry)
        }
    }

    private var sourceItems: [SourceItem] {
        baseHistoryEntries.flatMap { entry in
            let sources = entry.sources.isEmpty ? [""] : entry.sources
            return sources.map { source in
                SourceItem(id: "\(entry.id.uuidString)|\(source)", entry: entry, source: source)
            }
        }
    }

    private var filteredSourceItems: [SourceItem] {
        sourceItems.filter { item in
            matchesStatus(success: item.entry.success) && matchesSearch(item: item)
        }
    }

    private var sortedHistoryEntries: [TransferHistoryEntry] {
        sortEntries(filteredHistoryEntries)
    }

    private var sortedSourceItems: [SourceItem] {
        sortSourceItems(filteredSourceItems)
    }

    private var hasEntriesWithoutMovie: Bool { !appState.storage.historyWithoutMovie.isEmpty }

    private var baseHistoryEntries: [TransferHistoryEntry] {
        if showsWithoutMovie { return appState.storage.historyWithoutMovie }
        guard let selectedId = appState.selectedConfigId else { return [] }
        return appState.storage.transferHistory.filter { $0.configId == selectedId }
    }

    private var visibleHistoryIsEmpty: Bool {
        if appState.storage.transferHistory.isEmpty {
            return true
        }
        if historyListView {
            return sortedHistoryEntries.isEmpty
        }
        return sortedSourceItems.isEmpty
    }

    private var emptyHistoryMessage: String {
        if appState.storage.transferHistory.isEmpty {
            return "No backups yet"
        }
        if showsWithoutMovie {
            return baseHistoryEntries.isEmpty ? "No copy without a movie." : "Nothing matches the search or filters."
        }
        if appState.selectedConfigId == nil {
            return "Select a movie to see its history."
        }
        return baseHistoryEntries.isEmpty
            ? "No backup of this movie yet. Press Run Now to make the first one."
            : "Nothing matches the search or filters."
    }

    private var canClearHistory: Bool {
        return (showsWithoutMovie || appState.selectedConfigId != nil) && !baseHistoryEntries.isEmpty
    }

    private var clearHistoryLabel: String {
        showsWithoutMovie ? "Clear History Without a Movie" : "Clear This Movie\u{2019}s History"
    }

    private var clearHistoryConfirmLabel: String {
        showsWithoutMovie ? "Clear History Without a Movie" : "Clear This Movie\u{2019}s History"
    }

    private var clearHistoryHelp: String {
        return showsWithoutMovie ? "Remove the history entries that belong to no movie."
            : "Remove history entries for the selected movie."
    }

    private var clearHistoryWarning: String {
        if showsWithoutMovie { return L("This will delete the history of Quick Copies made without a movie and of deleted movies. No file is deleted.") }
        return L("This will delete all history entries for the selected backup. The last run status will be cleared.")
    }

    private func performClearHistory() {
        if showsWithoutMovie {
            appState.storage.clearHistoryWithoutMovie()
        } else if let selectedId = appState.selectedConfigId {
            appState.storage.clearHistory(for: selectedId)
            transferViewModel.clearVerifiedDestinations(for: selectedId)
            transferViewModel.clearLastRun(for: selectedId)
        }
    }

    /// Green only without a reserve.
    private func color(for reserve: TransferHistoryEntry.Reserve?) -> Color {
        switch reserve {
        case .alert: return FilmCanTheme.brandRed
        case .warning: return FilmCanTheme.brandOrange
        case nil: return FilmCanTheme.brandGreen
        }
    }

    private func symbol(success: Bool, reserve: TransferHistoryEntry.Reserve?) -> (name: String, label: String) {
        guard success else { return ("xmark.circle.fill", L("Failed")) }
        switch reserve {
        case .alert: return ("exclamationmark.octagon.fill", L("Backed up, with an alert"))
        case .warning: return ("exclamationmark.triangle.fill", L("Backed up, with a warning"))
        case nil: return ("checkmark.circle.fill", L("Backed up"))
        }
    }

    private func historyListRow(_ entry: TransferHistoryEntry) -> some View {
        let isSuccess = entry.success
        let reserve = entry.reserve
        let color = isSuccess ? color(for: reserve) : FilmCanTheme.brandRed
        let icon = symbol(success: isSuccess, reserve: reserve)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: icon.name)
                    .foregroundColor(color)
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityLabel(icon.label)
                Text(sourceLabelText(for: entry.sources))
                    .font(FCType.body)
                    .foregroundColor(color)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(historyDateLabel(entry.endedAt))
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            if let repaired = entry.results.compactMap(\.repairedAt).max() {
                Text(LF("Repaired %@", String(describing: historyDateLabel(repaired))))
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
            }
            if let reserve {
                Text(reserve.text)
                    .font(FCType.meta)
                    .foregroundColor(color)
                    .lineLimit(2)
                    .help(reserve.text)
            }
            if !isSuccess, let error = entryErrorMessage(entry), !error.isEmpty {
                Text(error.loc)
                    .font(FCType.meta)
                    .foregroundColor(FilmCanTheme.textSecondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .help(sourceHoverText(for: entry))
        .contextMenu { entryMenu(entry) }
    }

    private func entryErrorMessage(_ entry: TransferHistoryEntry) -> String? {
        let message = entry.results.compactMap { $0.errorMessage }.first
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty ?? true) ? nil : trimmed
    }

    private func checkData(entry: TransferHistoryEntry, result: TransferResultRecord) {
        let key = verificationKey(entryId: entry.id, destination: result.destination)
        guard checking.insert(key).inserted else { return }
        verificationStatusByDestination[key] = .verifying
        Task {
            let check = await DriveWork.shared.hold([result.destination]) {
                await Task.detached(priority: .utility) {
                    HistoryDataCheck.run(entry: entry, result: result)
                }.value
            }
            checking.remove(key)
            verificationStatusByDestination[key] = check.isConfirmed ? .success : .failure
            transferViewModel.noteDataCheck(of: entry, destination: check.destination, confirmed: check.isConfirmed)
            verificationSheet = VerificationAlert(
                lines: check.lines, checked: check.destination,
                notChecked: entry.results.map(\.destination).filter { $0 != check.destination },
                runDate: entry.endedAt)
        }
    }

    private var deleteHistoryMessage: String {
        guard let entry = deleteCandidate else { return "" }
        let date = entry.startedAt.formatted(date: .abbreviated, time: .shortened)
        return LF("Delete history entry for %@ from %@?", String(describing: displayConfigName(for: entry)), String(describing: date))
    }

    private func deleteHistoryEntry(_ entry: TransferHistoryEntry) {
        appState.storage.deleteHistoryEntry(entry)
    }

    private func matchesStatus(success: Bool) -> Bool {
        switch statusFilter {
        case .all:
            return true
        case .success:
            return success
        case .failed:
            return !success
        }
    }

    private func matchesSearch(entry: TransferHistoryEntry) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let queryLower = query.lowercased()
        let candidates = [displayConfigName(for: entry)]
            + entry.sources.flatMap { pathCandidates(for: $0) }
            + entry.destinations.flatMap { pathCandidates(for: $0) }
        return candidates.contains { $0.lowercased().contains(queryLower) }
    }

    private func matchesSearch(item: SourceItem) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let queryLower = query.lowercased()
        let candidates = [displayConfigName(for: item.entry)]
            + pathCandidates(for: item.source)
            + item.entry.destinations.flatMap { pathCandidates(for: $0) }
        return candidates.contains { $0.lowercased().contains(queryLower) }
    }

    private func pathCandidates(for path: String) -> [String] {
        let name = (path as NSString).lastPathComponent
        if name == path {
            return [name]
        }
        return [name, path]
    }

    private func sortEntries(_ entries: [TransferHistoryEntry]) -> [TransferHistoryEntry] {
        switch sortOption {
        case .mostRecent:
            return entries.sorted { $0.startedAt > $1.startedAt }
        case .leastRecent:
            return entries.sorted { $0.startedAt < $1.startedAt }
        case .alphabetical:
            return entries.sorted {
                displayConfigName(for: $0)
                    .localizedCaseInsensitiveCompare(displayConfigName(for: $1)) == .orderedAscending
            }
        }
    }

    private func sortSourceItems(_ items: [SourceItem]) -> [SourceItem] {
        switch sortOption {
        case .mostRecent:
            return items.sorted { $0.entry.startedAt > $1.entry.startedAt }
        case .leastRecent:
            return items.sorted { $0.entry.startedAt < $1.entry.startedAt }
        case .alphabetical:
            return items.sorted {
                sourceDisplayName($0)
                    .localizedCaseInsensitiveCompare(sourceDisplayName($1)) == .orderedAscending
            }
        }
    }

    private func sourceLabelText(for sources: [String]) -> String {
        guard let first = sources.first else { return L("No source") }
        let name = (first as NSString).lastPathComponent
        if sources.count > 1 {
            return "\(name) +\(sources.count - 1)"
        }
        return name
    }

    private func sourceDisplayName(_ item: SourceItem) -> String {
        let name = (item.source as NSString).lastPathComponent
        return name.isEmpty ? L("Unknown source") : name
    }

    private func displayConfigName(for entry: TransferHistoryEntry) -> String {
        if let configId = entry.configId,
           let config = appState.storage.configurations.first(where: { $0.id == configId }) {
            return config.name
        }
        return entry.configName
    }

    private func presetLabel(for entry: TransferHistoryEntry) -> String? {
        let name = entry.options.organizationPresetName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Names every movie gets on its own say nothing about the run.
        if let name, !name.isEmpty, name != "Custom", name != entry.configName, !name.hasPrefix("Preset ") {
            return name
        }
        return nil
    }

    private func historySummaryText(for result: TransferResultRecord) -> String {
        let cached = historyCounts[result.id]
        let summary = TransferResultSummary(
            record: result,
            counts: cached.map { (transferred: $0.transferred, skipped: $0.skipped) }
        )
        return summary.historySummaryLine
    }

    private enum VerificationStatus {
        case success
        case failure
        case verifying
    }

    private func destinationStatusIcon(for result: TransferResultRecord, entryId: UUID) -> some View {
        let key = verificationKey(entryId: entryId, destination: result.destination)
        let status = verificationStatusByDestination[key]
            ?? (result.success ? .success : .failure)
        let isVerifying = status == .verifying
        let isSuccess = status == .success
        // A confirmed "Check data" does not lift what the run held back.
        let reserve = result.reserve
        let icon = symbol(success: isSuccess, reserve: reserve)
        return Image(systemName: icon.name)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(isSuccess ? color(for: reserve) : FilmCanTheme.brandRed)
            .accessibilityLabel(icon.label)
            .help(reserve?.text ?? "")
            .rotationEffect(.degrees(isVerifying ? 360 : 0))
            .animation(
                isVerifying ? .linear(duration: 1).repeatForever(autoreverses: false) : .default,
                value: isVerifying
            )
    }

    private func checkDisabledReason(entry: TransferHistoryEntry, result: TransferResultRecord,
                                     isChecking: Bool) -> String? {
        if isChecking { return L("Verification already running") }
        let lists = HistoryDataCheck.lists(for: result, entry: entry)
        if lists.isEmpty { return L("No checksum list for this backup") }
        if !lists.contains(where: { FileManager.default.fileExists(atPath: $0) }) {
            return L("The checksum list is no longer on the drive")
        }
        return nil
    }

    private func verificationKey(entryId: UUID, destination: String) -> String {
        "\(entryId.uuidString)|\(destination)"
    }

    private func truncatedDestinationName(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        guard name.count > 12 else { return name }
        let suffix = String(name.suffix(5))
        let prefixLength = min(9, max(1, name.count - 5))
        let prefix = String(name.prefix(prefixLength))
        return "\(prefix) [...] \(suffix)"
    }

    private func destinationHoverText(for result: TransferResultRecord) -> String {
        historySummaryText(for: result)
    }

    private func sourceHoverText(for entry: TransferHistoryEntry) -> String {
        let fileCounts = entry.results.map {
            let files = $0.visibleFilesTransferred ?? $0.filesTransferred
            let skipped = $0.visibleFilesSkipped ?? $0.filesSkipped
            return max(files + skipped, 0)
        }
        let totalFiles = fileCounts.max() ?? 0
        let totalBytes = entry.results.map { $0.bytesTransferred }.max() ?? 0
        let fileLabel = LFPlural(totalFiles, "%lld file", "%lld files")
        let bytesLabel = FilmCanFormatters.bytes(totalBytes, style: .decimal)
        return "\(fileLabel) · \(bytesLabel)"
    }

    @ViewBuilder
    private func reportButtons(for results: [TransferResultRecord]) -> some View {
        let reports: [(name: String, path: String)] = results.compactMap { r in
            guard let path = r.reportPath ?? r.logFilePath.map(BackupReportWriter.reportPath(forLog:)) else { return nil }
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return ((r.destination as NSString).lastPathComponent, path)
        }
        ForEach(Array(reports.enumerated()), id: \.offset) { _, report in
            Button(reports.count == 1 ? L("Open report") : LF("Open report — %@", String(describing: report.name))) {
                NSWorkspace.shared.open(URL(fileURLWithPath: report.path))
            }
        }
        // A menu shows a plain text as a greyed line.
        ForEach(results.filter { $0.reportProblem != nil }) { r in Text(r.reportProblem ?? "") }
    }

    private func historyDateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = localizedDateFormat(english: "dd/MM/yy HH:mm", chinese: "yyyy/MM/dd HH:mm")
        return formatter.string(from: date)
    }

    private func historySticker(text: String, color: Color) -> some View {
        Text(text.loc)
            .font(FCType.metaStrong)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundColor(FCHistoryCard.stickerText)
            .padding(.horizontal, 6)
            .frame(width: 100, height: 31)
            .background(color)
            .clipShape(TopRoundedRectangle(radius: FCRadius.card))
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private struct HistoryCounts {
        let transferred: Int
        let skipped: Int
    }

    private func loadHistoryCounts(entry: TransferHistoryEntry) async {
        for result in entry.results {
            if historyCounts[result.id] != nil { continue }
            guard let logFile = result.logFilePath else { continue }
            if let counts = await computeHistoryCounts(logFile: logFile, sources: entry.sources) {
                await MainActor.run {
                    historyCounts[result.id] = counts
                }
            }
        }
    }

    private func computeHistoryCounts(logFile: String, sources: [String]) async -> HistoryCounts? {
        await Task.detached(priority: .utility) {
            guard let content = try? String(contentsOfFile: logFile, encoding: .utf8) else { return nil }
            var visibleTransferred = 0
            var sawItemize = false

            for line in content.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let (code, path) = Self.extractItemizedPath(from: trimmed) else { continue }
                sawItemize = true
                guard Self.shouldRecordItemizedFile(code) else { continue }
                let cleaned = Self.cleanItemizedPath(path)
                guard !cleaned.isEmpty else { continue }
                if Self.isHiddenPath(cleaned) { continue }
                visibleTransferred += 1
            }

            guard sawItemize else { return nil }
            let visibleTotal = Self.countVisibleFilesSync(sources: sources)
            let skipped = max(0, visibleTotal - visibleTransferred)
            return HistoryCounts(transferred: visibleTransferred, skipped: skipped)
        }.value
    }

    private nonisolated static func extractItemizedPath(from line: String) -> (code: String, path: String)? {
        let tokens = line.split(separator: " ", omittingEmptySubsequences: true)
        var cursor = line.startIndex
        for token in tokens {
            guard let range = line.range(of: token, range: cursor..<line.endIndex) else { continue }
            if isItemizeCode(String(token)) {
                let code = String(token)
                let pathStart = line.index(range.upperBound, offsetBy: 1, limitedBy: line.endIndex) ?? line.endIndex
                let path = String(line[pathStart...]).trimmingCharacters(in: .whitespaces)
                return (code, path)
            }
            cursor = range.upperBound
        }
        return nil
    }

    private nonisolated static func isItemizeCode(_ code: String) -> Bool {
        let chars = Array(code)
        guard chars.count >= 2 else { return false }
        let prefixes: Set<Character> = [">", "<", "c", "h", ".", "*"]
        let types: Set<Character> = ["f", "d", "L", "D", "S", "."]
        return prefixes.contains(chars[0]) && types.contains(chars[1])
    }

    private nonisolated static func shouldRecordItemizedFile(_ code: String) -> Bool {
        let chars = Array(code)
        guard chars.count >= 2 else { return false }
        guard chars[1] == "f" else { return false }
        return chars[0] == ">" || chars[0] == "c"
    }

    private nonisolated static func cleanItemizedPath(_ raw: String) -> String {
        var path = raw
        if let arrowRange = path.range(of: " -> ") {
            path = String(path[..<arrowRange.lowerBound])
        }
        if path.hasPrefix("./") {
            path = String(path.dropFirst(2))
        }
        return path.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func countVisibleFilesSync(sources: [String]) -> Int {
        var total = 0
        let fm = FileManager.default
        for source in sources {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: source, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                if !isHiddenPath(source) { total += 1 }
                continue
            }
            let rootURL = URL(fileURLWithPath: source)
            let enumerator = fm.enumerator(
                at: rootURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsPackageDescendants]
            )
            while let fileURL = enumerator?.nextObject() as? URL {
                if let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey]),
                   values.isDirectory == true {
                    continue
                }
                let path = fileURL.standardizedFileURL.path
                if isHiddenPath(path) { continue }
                if fileURL.lastPathComponent == ".DS_Store" { continue }
                total += 1
            }
        }
        return total
    }

    private nonisolated static func isHiddenPath(_ path: String) -> Bool {
        if FilmCanPaths.isHidden(path) { return true }
        let components = path.split(separator: "/")
        return components.contains { $0.hasPrefix(".") }
    }

    private enum HistoryStatusFilter: String, CaseIterable, Identifiable {
        case all
        case success
        case failed

        var id: String { rawValue }

        var label: String {
            switch self {
            case .all:
                return L("All")
            case .success:
                return L("Success")
            case .failed:
                return L("Failed")
            }
        }
    }

    private enum HistorySortOption: String, CaseIterable, Identifiable {
        case mostRecent
        case leastRecent
        case alphabetical

        var id: String { rawValue }

        var label: String {
            switch self {
            case .mostRecent:
                return L("Most recent")
            case .leastRecent:
                return L("Least recent")
            case .alphabetical:
                return L("Alphabetical")
            }
        }
    }

    private struct VerificationAlertSheet: View {
        let alert: VerificationAlert
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text("Verification")
                    .font(FCType.cardTitle)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(alert.lines, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                    Text(LF("Checked: %@", String(describing: (alert.checked as NSString).lastPathComponent)))
                    if !alert.notChecked.isEmpty {
                        Text(LF("Not checked: %@", String(describing: alert.notChecked.map { ($0 as NSString).lastPathComponent }.joined(separator: listSeparator))))
                            .foregroundColor(.secondary)
                    }
                    Text(LF("Based on last run: %@", String(describing: formatDate(alert.runDate))))
                        .foregroundColor(.secondary)
                }
                HStack {
                    Spacer()
                    Button("OK") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
            .frame(width: 420)
        }

        private func formatDate(_ date: Date) -> String {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            return formatter.string(from: date)
        }
    }

    private func resumeBackup(for entry: TransferHistoryEntry) {
        guard let configId = entry.configId,
              let config = appState.storage.configurations.first(where: { $0.id == configId }) else {
            resumeError = L("This backup no longer exists.")
            return
        }
        appState.selectConfig(config)
        Task {
            await transferViewModel.startTransfer(config: config)
        }
    }
    
    private func recallSettings(from entry: TransferHistoryEntry) {
        let recalled = FilmStarter.recalling(entry, name: uniqueConfigName("\(entry.configName) (from history)"),
                                             presets: appState.storage.organizationPresets)
        appState.add(recalled.started)
        appState.selectConfig(recalled.started.config)
        if !recalled.notes.isEmpty { recallNotes = recalled.notes.joined(separator: "\n\n") }
    }

    private func uniqueConfigName(_ base: String) -> String {
        let existing = Set(appState.storage.configurations.map { $0.name })
        guard existing.contains(base) else { return base }
        var index = 2
        while existing.contains("\(base) \(index)") {
            index += 1
        }
        return "\(base) \(index)"
    }
}

private struct TopRoundedRectangle: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let tl = radius
        let tr = radius
        let bl: CGFloat = 0
        let br: CGFloat = 0

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        if tr > 0 {
            path.addArc(
                center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr),
                radius: tr,
                startAngle: .degrees(-90),
                endAngle: .degrees(0),
                clockwise: false
            )
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        if tl > 0 {
            path.addArc(
                center: CGPoint(x: rect.minX + tl, y: rect.minY + tl),
                radius: tl,
                startAngle: .degrees(180),
                endAngle: .degrees(270),
                clockwise: false
            )
        }
        path.closeSubpath()
        return path
    }
}
