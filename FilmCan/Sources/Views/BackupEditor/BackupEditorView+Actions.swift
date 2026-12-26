import SwiftUI
import Foundation
import AppKit

extension BackupEditorView {
    private var isNetflixPresetSelected: Bool {
        viewModel.organizationPresets.first(where: { $0.id == viewModel.config.selectedOrganizationPresetId })?.name
            == OrganizationPreset.netflixIngestName
    }

    /// Netflix naming fix: the corrected roll names apply at the destination only.
    /// The card is never renamed.
    func autoFixNetflixNames() {
        viewModel.netflixRollNameFixes = NetflixNameValidator.fixedRollNames(
            sources: viewModel.includedSourcePaths)
        continueRun(after: .netflixNames)
    }

    func continueRun(after step: RunPreparation.Step) {
        preparation.note(step, answeredFor: viewModel.config.id)
        prepareRun()
    }

    func startTransfer() {
        guard !isPreparingRun else { return }
        preparation.startOver(viewModel.config.id)
        prepareRun()
    }

    /// Goes on with a question's answer, in the movie's own editor: the one that asked may
    /// have closed, and its settings may have changed since.
    func answer(_ question: RunPreparation.Question, addingFolders: Bool = false) {
        guard preparation.goOn(question) else { return }
        guard question.configId == viewModel.config.id else {
            if addingFolders { BackupEditorViewModel.addFolders(question.folders, to: question.configId) }
            preparation.resumeLater(question.configId)
            appState.selectedConfigId = question.configId
            appState.runRequest = question.configId
            return
        }
        if addingFolders { viewModel.addSoundFolders(question.folders) }
        prepareRun()
    }

    private func isAnswered(_ step: RunPreparation.Step) -> Bool {
        preparation.isAnswered(step, for: viewModel.config.id)
    }

    private func ask(_ step: RunPreparation.Step, _ message: String, folders: [String] = []) {
        preparation.ask(.init(configId: viewModel.config.id, movie: viewModel.config.name, step: step,
                              message: message, folders: folders))
    }

    func prepareRun() {
        // A pre-run check is still reading the cards: a second click must not start twice.
        guard !isPreparingRun else { return }
        RollNameDrafts.flush()
        // A repair writes to the drives too, and a run cleans up the files it leaves behind.
        guard transferViewModel.repairsRunning == 0 else {
            viewModel.validationMessage = L("A repair is still running. Run the backup once it is done.")
            viewModel.showValidationError = true
            return
        }
        let movie = viewModel.config.id
        preparation.begin(movie)
        Task { @MainActor in
            await viewModel.refreshDrives()
            preparation.end(movie)
            guard appState.storage.configurations.contains(where: { $0.id == movie }) else { return }
            checkSettingsThenPrepare()
        }
    }

    /// These questions show in the movie's own editor, which another movie may have closed
    /// while the drives were read.
    private func isOnScreen() -> Bool {
        let movie = viewModel.config.id
        guard appState.selectedConfigId != movie else { return true }
        preparation.resumeLater(movie)
        appState.selectedConfigId = movie
        appState.runRequest = movie
        return false
    }

    private func checkSettingsThenPrepare() {
        guard viewModel.validate(drivesAreFresh: true) else {
            if !isOnScreen() { viewModel.showValidationError = false }
            return
        }
        if isShootDayMissing {
            guard isOnScreen() else { return }
            viewModel.validationMessage = RunSubtitle.dayMissingMessage
            viewModel.showValidationError = true
            return
        }

        if !isAnswered(.netflixNames) && isNetflixPresetSelected {
            // Names as they will be written: an auto-fix already chosen counts.
            let fixes = viewModel.netflixRollNameFixes
            let rolls = viewModel.includedSourcePaths.map { fixes[$0] ?? ($0 as NSString).lastPathComponent }
            let issues = NetflixNameValidator.validate(rollNames: rolls)
            if !issues.isEmpty {
                guard isOnScreen() else { return }
                netflixValidation = NetflixValidationInfo(issues: issues)
                return
            }
        }

        // Same-named cards (e.g. two "DJI") are auto-saved to distinct roll folders
        // (DJI, DJI-2) so they never merge. Netflix has its own stricter validator, so
        // only warn here for the other presets. Informational — the engine handles it
        // regardless; this just lets the user rename instead if they prefer.
        if !isAnswered(.sameNames) && !isNetflixPresetSelected {
            if let message = duplicateSourceNameWarning() {
                guard isOnScreen() else { return }
                duplicateNameWarningMessage = message
                showDuplicateNameWarning = true
                return
            }
        }

        // A card already copied under another roll name (typo, Untitled vs Untitled_01):
        // found by its clips in the Catalog, whatever drive or folder name it got.
        // The clips are read off the main thread; the next steps wait for the answer.
        preparation.begin(viewModel.config.id)
        Task { @MainActor in
            if !isAnswered(.previousDay) {
                let folders = await previousDayFolders()
                if !folders.isEmpty {
                    ask(.previousDay, Self.previousDayMessage(folders), folders: folders)
                    return
                }
            }
            if !isAnswered(.earlierCopy), needsEarlierCopyCheck, let message = await earlierCopyWarning() {
                ask(.earlierCopy, message)
                return
            }
            checkSpaceThenBegin()
        }
    }

    private func previousDayFolders() async -> [String] {
        let sources = viewModel.includedSourcePaths.filter { viewModel.mediaKind(for: $0) == .sound }
        let listed = viewModel.sourcePaths
        let rolls = MediaCatalogStore.shared.rolls
        return await Task.detached(priority: .userInitiated) {
            PreviousDaySound.folders(sources: sources, listed: listed, rolls: rolls)
        }.value
    }

    static func previousDayMessage(_ folders: [String]) -> String {
        LF("The sound recorder also holds yesterday's folder, with takes that no finished backup holds:\n\n%@\n\nAdd it to this backup?",
           folders.map { "• " + $0 }.joined(separator: "\n"))
    }

    private func checkSpaceThenBegin() {
        // Files the drives' checksum lists already prove are read now, off the main
        // thread, with this run's placement: a credit computed before a template or
        // roll-name change could point at another folder.
        let sources = viewModel.includedSourcePaths
        let destinations = viewModel.includedDestinationPaths
        let asOfNow = runPlacement
        Task { @MainActor in
            // The space check needs what the cards hold now, grown files included.
            let bytesToCopy = await refreshPreview(bypassCache: true).value
            // A copy continued after midnight finds its files in the folder it started in.
            var placement = asOfNow
            if case .continueAt(let date, _) = await TransferViewModel.earlierFolder(
                sources: sources, destinations: destinations, rolls: MediaCatalogStore.shared.rolls,
                placement: asOfNow, now: asOfNow.date) { placement.date = date }
            // “Force re-copy” writes over these files: they need no more room either.
            let manifest = await Task.detached(priority: .userInitiated) {
                DestinationSpaceCheck.manifestHeld(
                    sources: sources, destinations: destinations, placement: placement)
            }.value
            // The credit counts only for cards that are still in.
            await transferViewModel.refreshCardWitnesses(
                for: viewModel.config.id, selection: viewModel.includedSourcePaths)
            if !isAnswered(.space) {
                let short = checkSpaceBeforeTransfer(requiredBytes: bytesToCopy, manifestHeld: manifest)
                if !short.isEmpty {
                    ask(.space, buildSpaceWarningMessage(short))
                    return
                }
            }
            preparation.end(viewModel.config.id)
            beginTransfer()
        }
    }

    /// Content copies (no roll folder) are not checked: their folder is the destination's.
    @MainActor
    private var needsEarlierCopyCheck: Bool {
        !viewModel.config.copyFolderContents && !MediaCatalogStore.shared.rolls.isEmpty
    }

    /// Message for cards whose clips the Catalog already holds under another roll name.
    @MainActor
    func earlierCopyWarning() async -> String? {
        guard needsEarlierCopyCheck else { return nil }
        let catalog = MediaCatalogStore.shared
        let paths = viewModel.includedSourcePaths
        let planned = paths.map { (path: $0, name: viewModel.plannedRollName(for: $0),
                                   kind: viewModel.mediaKind(for: $0)) }
        let keys = await CardFingerprint.keys(forSources: paths)
        let destinations = viewModel.includedDestinationPaths
        let placement = runPlacement
        let checkingClips = viewModel.config.duplicatePolicy == .overwrite
        let own = await Task.detached(priority: .userInitiated) {
            FanOutCopier.recognizedRollNames(sources: paths, destinations: destinations, placement: placement,
                                             checkingClips: checkingClips)
        }.value
        let cards = planned.map { card in
            EarlierCopyWarning.Card(
                plannedName: own[card.path] ?? card.name,
                earlier: catalog.earlierCopies(ofClipKeys: keys[card.path] ?? [], mediaKind: card.kind))
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return EarlierCopyWarning.message(for: cards, formatDate: { formatter.string(from: $0) })
    }

    /// If two or more DIRECTORY sources share a basename, returns a message describing
    /// how the engine will disambiguate them (e.g. "DJI → DJI, DJI-2"). Nil if no clash.
    func duplicateSourceNameWarning() -> String? {
        let fm = FileManager.default
        let dirSources = viewModel.includedSourcePaths.filter {
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: $0, isDirectory: &isDir) && isDir.boolValue
        }
        let names = dirSources.map { ($0 as NSString).lastPathComponent }
        let duplicates = Set(names.filter { name in names.filter { $0 == name }.count > 1 })
        guard !duplicates.isEmpty else { return nil }

        let map = FanOutCopier.disambiguatedRootNames(sourceRoots: dirSources)
        let lines = duplicates.sorted().map { base -> String in
            let assigned = dirSources
                .filter { ($0 as NSString).lastPathComponent == base }
                .sorted()
                .compactMap { map[$0] }
            return "• \(base) → " + assigned.joined(separator: listSeparator)
        }
        return LF("Several sources share the same name. To keep each card separate — its own folder and checksum manifest — they'll be saved as:\n\n%@\n\nContinue, or cancel to rename them yourself.", lines.joined(separator: "\n"))
    }

    func presentAddSourcePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowsOtherFileTypes = true
        if panel.runModal() == .OK {
            for url in panel.urls {
                viewModel.addSource(url.path)
            }
        }
    }

    func presentAddDestinationPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            viewModel.addDestination(url.path)
        }
    }

    func refreshAllDriveData(force: Bool = false, includePreview: Bool = true) {
        PerfSignpost.region("refreshAllDriveData") {
            let now = Date()
            if !force, now.timeIntervalSince(lastDriveRefresh) < 3 {
                return
            }
            lastDriveRefresh = now
            // Re-fetch drive metadata off-main so capacity/connection stay fresh
            // (info(for:) only auto-fetches on a miss, never on a hit).
            DriveInfoCache.shared.prime(viewModel.sourcePaths + viewModel.destinations)
            if includePreview {
                refreshPreview(bypassCache: force)
            }
            if !isScanningDrives,
               driveScanGate.shouldScan(signature: DriveScanGate.mountSignature(), now: now, force: force) {
                scanDrives()
            }
            driveRefreshCounter &+= 1
            if force { forcedRefreshCounter &+= 1 }
            if includePreview {
                transferViewModel.clearLastRun(for: viewModel.config.id)
            }
        }
    }

    /// One scan at a time: behind a silent drive, more would only pile up.
    func scanDrives() {
        guard !isScanningDrives else { return }
        isScanningDrives = true
        Task { @MainActor in
            await viewModel.refreshDrives()
            isScanningDrives = false
        }
    }

    func beginTransfer() {
        let fixes = viewModel.netflixRollNameFixes
        viewModel.netflixRollNameFixes = [:]
        // Deleted while its cards were being checked.
        guard appState.storage.configurations.contains(where: { $0.id == viewModel.config.id }) else { return }
        Task {
            await transferViewModel.startTransfer(config: viewModel.config, rollNameFallbacks: fixes)
        }
    }

    func checkSpaceBeforeTransfer(requiredBytes: Int64, manifestHeld: [String: Int64] = [:]) -> [DestinationSpaceCheck.Shortfall] {
        // Checked, mounted destinations only; several on one drive add up. Warns when
        // the job won't fit in what's writable RIGHT NOW (statfs, excludes purgeable) —
        // the real ENOSPC risk, whether the drive is full or only looks free because
        // of local snapshots.
        DestinationSpaceCheck.shortfalls(
            destinations: viewModel.includedDestinationPaths,
            requiredBytes: requiredBytes,
            probe: DestinationSpaceCheck.liveProbe,
            held: viewModel.config.forceRecopy ? manifestHeld : DestinationSpaceCheck.mergingHeld(
                DestinationSpaceCheck.mergingHeld(
                    transferViewModel.heldBytes(for: viewModel.config.id), catalogHeldBytes),
                manifestHeld),
            promised: DestinationSpaceCheck.livePromised)
    }

    func buildSpaceWarningMessage(_ destinations: [DestinationSpaceCheck.Shortfall]) -> String {
        let driveNames = DestinationSpaceCheck.driveNames(destinations.map(\.destination))
        if let shared = destinations.first(where: { $0.promised > 0 }) {
            func size(_ bytes: Int64) -> String { FilmCanFormatters.bytes(bytes, style: .file) }
            return LF("Another backup is still copying to %@ and needs %@ there.\n\nThis backup needs: %@\nUsable now: %@\nMissing once both are done: %@\n\nThe backups may fail or be incomplete.",
                      DestinationSpaceCheck.driveName(for: shared.destination), size(shared.promised),
                      size(shared.needed), size(shared.writableNow),
                      size(shared.needed + shared.promised - shared.writableNow))
        }
        if destinations.count == 1 {
            let dest = destinations[0]
            let name = driveNames.first ?? (dest.destination as NSString).lastPathComponent
            let neededStr = FilmCanFormatters.bytes(dest.needed, style: .file)
            let writableStr = FilmCanFormatters.bytes(dest.writableNow, style: .file)
            // Purgeable trap: Finder shows enough, but most of it is snapshots/
            // caches not usable right now. A real backup needs real bytes.
            if dest.available >= dest.needed && dest.available > dest.writableNow {
                let finderStr = FilmCanFormatters.bytes(dest.available, style: .file)
                return LF("%@ shows %@ free, but only %@ is usable right now.\n\nThe rest is held by local snapshots, caches, or files macOS hasn't released. Finder can \"copy\" same-disk files instantly by sharing data (a clone), but a backup must write real, independent bytes — so it needs real free space.\n\nThe backup may fail partway. To free space: empty the Trash, run Disk Utility → First Aid, or `tmutil thinlocalsnapshots / 0 4` — or back up to another drive.", String(describing: name), String(describing: finderStr), String(describing: writableStr))
            }
            return LF("Not enough space on %@.\n\nNeeded: %@\nUsable now: %@\n\nThe backup may fail or be incomplete.", String(describing: name), String(describing: neededStr), String(describing: writableStr))
        } else {
            let names = driveNames.joined(separator: listSeparator)
            return LF("Some destinations may not have enough usable space right now: %@.\n\nFinder may show more free space than is immediately usable (local snapshots/caches). The backup may fail or be incomplete on these drives.", String(describing: names))
        }
    }
}
