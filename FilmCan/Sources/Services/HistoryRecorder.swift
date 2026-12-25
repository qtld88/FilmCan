import Foundation

/// Persists a completed transfer run to history.
///
/// Injected with `ConfigurationStorage` so the VM doesn't need to reach
/// into `AppState.shared` from this code path; the VM holds the instance.
/// All VM `@Published` state is passed as parameters; `record(...)` returns
/// the `RunContext` it builds so the VM can store it.
@MainActor
final class HistoryRecorder {

    private let storage: ConfigurationStorage

    init(storage: ConfigurationStorage = ConfigurationStorage.shared) {
        self.storage = storage
    }

    // MARK: - Public API

    @discardableResult
    func record(
        config: BackupConfiguration,
        sources: [String],
        results: [TransferResult],
        preset: OrganizationPreset?,
        transferStartTime: Date?,
        retentionLimit: Int,
        shootMetadata: ShootMetadata? = nil,
        mediaKinds: [String: SourceMediaKind]? = nil,
        plan: RunPlan? = nil
    ) async -> RunContext {
        let start = results.map { $0.startTime }.min() ?? (transferStartTime ?? Date())
        let end = results.compactMap { $0.endTime }.max() ?? Date()
        let success = results.allSatisfy { $0.success }
        let presetName = preset?.name
        let backupHashPath: String? = nil
        let backupHashRoots: [String] = []
        var recordedResults = results
        for index in recordedResults.indices {
            if recordedResults[index].visibleFilesTransferred != nil
                && recordedResults[index].visibleFilesSkipped != nil {
                continue
            }
            // The engine knows what was already there; the rest of the card may have been
            // filtered out or unreadable.
            if !recordedResults[index].destinationResults.isEmpty {
                recordedResults[index].visibleFilesTransferred =
                    Self.visibleTransferredCount(from: recordedResults[index].transferredPaths)
                recordedResults[index].visibleFilesSkipped = recordedResults[index].filesSkipped
                continue
            }
            if let logFile = recordedResults[index].logFilePath {
                let rootsForLog = Self.hashRoots(
                    result: recordedResults[index],
                    sources: sources,
                    destination: recordedResults[index].destination
                )
                let parsed = LogItemizeParser.parseTransferredPaths(
                    logFile: logFile,
                    roots: rootsForLog,
                    fallbackRoot: recordedResults[index].destination
                )
                if parsed.sawItemize {
                    recordedResults[index].transferredPaths = parsed.paths
                    recordedResults[index].usedItemizedOutput = true
                }
            }
            if recordedResults[index].success, !recordedResults[index].transferredPaths.isEmpty {
                let visibleTransferred = Self.visibleTransferredCount(from: recordedResults[index].transferredPaths)
                let visibleTotal = await Self.countVisibleFiles(sources: sources)
                recordedResults[index].visibleFilesTransferred = visibleTransferred
                recordedResults[index].visibleFilesSkipped = max(0, visibleTotal - visibleTransferred)
            }
        }
        var records = recordedResults.map { TransferResultRecord(from: $0) }
        let lists = records.map(\.hashListPaths)
        let samples = await Task.detached(priority: .utility) {
            lists.map { HistoryDataCheck.samples(ofLists: $0) }
        }.value
        let leftOut = BackupReport.leftOutNames(plan, roots: sources)
        for index in records.indices {
            records[index].hashListSamples = samples[index]
            records[index].leftOut = Array(leftOut.prefix(TransferResultRecord.leftOutLimit))
            records[index].leftOutCount = leftOut.count
        }
        var entry = TransferHistoryEntry(
            configId: config.id,
            configName: config.name,
            startedAt: start,
            endedAt: end,
            success: success,
            sources: sources,
            destinations: config.destinationPaths,
            results: records,
            options: TransferOptionsSnapshot(config: config, presetName: presetName),
            hashListPath: backupHashPath,
            hashRoots: backupHashRoots
        )
        var ctx = RunContext(
            organizationPresetId: config.selectedOrganizationPresetId,
            cameraFolderTemplate: config.cameraFolderTemplate,
            soundFolderTemplate: config.soundFolderTemplate,
            copyFolderContents: config.copyFolderContents,
            sourceMediaKinds: mediaKinds ?? config.sourceMediaKinds,
            duplicatePolicy: config.duplicatePolicy,
            hashListStyle: config.hashListStyle,
            rollNames: config.runRollNames,
            shootMetadata: shootMetadata ?? ShootMetadata(config: config)
        )
        ctx.preset = preset
        ctx.settings = config
        entry.runContext = ctx
        storage.appendHistory(entry, retentionLimit: retentionLimit)
        return ctx
    }

    // MARK: - Static helpers (pure)

    static func hashRoots(result: TransferResult, sources: [String], destination: String) -> [String] {
        var roots: [String] = []
        for source in sources {
            if let root = result.organizationRoots[source], !roots.contains(root) {
                roots.append(root)
            }
        }
        if roots.isEmpty {
            roots = [destination]
        }
        return roots
    }

    /// User-facing warning for a destination that copied and verified cleanly but
    /// whose ASC MHL manifest could not be sealed. Reassures that the footage is
    /// safe and points at the fix (re-run regenerates the manifest only).
    /// With Verification Off nothing was read back: the text says copied, not verified.
    static func manifestUnsealedWarning(_ reason: String?, verified: Bool = true) -> String? {
        guard let reason, !reason.isEmpty else { return nil }
        guard verified else {
            return LF("Files copied, not verified, and the checksum list couldn't be written (%@). Re-run the backup with verification on to check the copy and write the list.", reason)
        }
        return LF("Files copied and verified, but the checksum list couldn't be written (%@). Your footage is safe and verified — only the checksum list is incomplete. Re-run the backup for this destination to regenerate it.", reason)
    }

    // MARK: - File-counting helpers (internal so VM can reuse for notification summaries)

    nonisolated static func visibleTransferredCount(from paths: [String]) -> Int {
        paths.reduce(0) { count, path in
            isHiddenPath(path) ? count : count + 1
        }
    }

    nonisolated static func countVisibleFiles(sources: [String]) async -> Int {
        await Task.detached(priority: .utility) {
            var total = 0
            let fm = FileManager.default
            for source in sources {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: source, isDirectory: &isDir) else { continue }
                if !isDir.boolValue {
                    if !Self.isHiddenPath(source) { total += 1 }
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
                    if Self.isHiddenPath(path) { continue }
                    if fileURL.lastPathComponent == ".DS_Store" { continue }
                    total += 1
                }
            }
            return total
        }.value
    }

    nonisolated static func isHiddenPath(_ path: String) -> Bool {
        if FilmCanPaths.isHidden(path) { return true }
        let components = path.split(separator: "/")
        return components.contains { $0.hasPrefix(".") }
    }
}
