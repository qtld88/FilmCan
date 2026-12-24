import Foundation

/// Outcome of a sibling-repair run: per-file results + count for the patch call.
struct SiblingRepairOutcome {
    let perFile: [(fileName: String, success: Bool)]
    var allOK: Bool { !perFile.isEmpty && perFile.allSatisfy { $0.success } }
    var fileCount: Int { perFile.count }
}

/// Outcome of a source-repair run.
struct SourceRepairOutcome {
    let recovered: TransferResult?
    var allOK: Bool { recovered?.destinationResults.allSatisfy { $0.success } ?? false }
    var filesTransferred: Int { recovered?.filesTransferred ?? 0 }
}

/// Performs the copy/verify work for failed-destination repair without touching
/// any @Published VM state. The VM calls these methods, receives the outcome,
/// then applies it to `results` / `patchDestResultToSuccess` itself.
enum RepairCoordinator {

    /// Sibling branch: for EVERY roll of the sibling (one manifest per roll), copy each
    /// listed file from the sibling into the failed dest, hash-checked while writing and
    /// read back from disk. A different file already there is kept, and that line fails. Seals a fresh ASC MHL generation for each roll that fully
    /// lands. The outcome is a success only when every roll was read and every file of
    /// every roll repaired.
    static func repairFromSibling(
        failed: DestResult,
        sibling: DestResult
    ) async -> SiblingRepairOutcome {
        var manifests = sibling.mhlPaths
        if manifests.isEmpty, let single = sibling.mhlPath { manifests = [single] }
        guard !manifests.isEmpty else { return SiblingRepairOutcome(perFile: []) }

        // exFAT/USB destinations (often the very drive that failed) need F_FULLFSYNC.
        let requiresFullFsync = DriveSpeedClassifier.requiresFullFsync(
            DriveSpeedClassifier.info(for: failed.destinationPath))
        let source = SiblingDestSource()
        var perFile: [(fileName: String, success: Bool)] = []
        for manifest in manifests {
            perFile += await repairRoll(manifestPath: manifest, failed: failed, sibling: sibling,
                                        source: source, requiresFullFsync: requiresFullFsync)
        }
        let handled = Set(perFile.map(\.fileName))
        perFile += flatFilesOfRolls(manifests, sibling: sibling)
            .filter { !handled.contains($0) }.map { ($0, false) }
        return SiblingRepairOutcome(perFile: perFile)
    }

    /// Every file this run's flat cards hold on the sibling, labelled as `repairRoll` does.
    /// One the list does not name (damaged newest list…) cannot be repaired: a failed line,
    /// never left out in silence.
    private static func flatFilesOfRolls(_ manifests: [String], sibling: DestResult) -> [String] {
        let folders = Set(manifests.map { siblingRollFolder(manifestPath: $0, sibling: sibling) })
        return sibling.flatRollFiles.sorted { $0.key < $1.key }.flatMap { root, names -> [String] in
            guard let folder = sibling.rollFolders[root], folders.contains(folder) else { return [] }
            let relRoll = relativeRoll(folder, in: sibling.destinationPath)
            return names.map { relRoll.isEmpty ? $0 : "\(relRoll)/\($0)" }
        }
    }

    private static func siblingRollFolder(manifestPath: String, sibling: DestResult) -> String {
        HashListVerifier.rollFolder(
            forManifestPath: manifestPath,
            rootsFallback: Array(Set(sibling.plannedRollFolders.values).union(sibling.rollFolders.values)).sorted())
    }

    private static func relativeRoll(_ folder: String, in root: String) -> String {
        folder.hasPrefix(root)
            ? String(folder.dropFirst(root.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            : ""
    }

    /// The roll's entries: the given manifest when it is on disk and readable, else the
    /// newest readable generation of the same `ascmhl/` folder (a run that copied nothing
    /// new to a roll writes no generation). A simple hidden list is read as it is. Nil when
    /// nothing readable lists the roll.
    static func rollEntries(manifestPath: String) -> [ASCMHLReader.Entry]? {
        let url = URL(fileURLWithPath: manifestPath)
        if isSimpleList(url) {
            let entries = (try? SimpleMHLReader.read(url: url)) ?? []
            return entries.isEmpty ? nil : entries.map {
                ASCMHLReader.Entry(relPath: $0.relPath, size: nil, hash: $0.hash, mtime: $0.mtime,
                                   algorithm: $0.algorithm)
            }
        }
        if let entries = try? ASCMHLReader.read(url: url), !entries.isEmpty { return entries }
        for candidate in ASCMHLChain.manifestFilesNewestFirst(ascmhlDir: url.deletingLastPathComponent()) {
            if let entries = try? ASCMHLReader.read(url: candidate), !entries.isEmpty { return entries }
        }
        return nil
    }

    private static func isSimpleList(_ url: URL) -> Bool {
        url.deletingLastPathComponent().lastPathComponent == "hashlists"
    }

    private static func repairRoll(
        manifestPath: String, failed: DestResult, sibling: DestResult,
        source: SiblingDestSource, requiresFullFsync: Bool
    ) async -> [(fileName: String, success: Bool)] {
        let mhlURL = URL(fileURLWithPath: manifestPath)
        // The manifest lives at <rollFolder>/ascmhl/<name>.mhl and each entry's
        // relPath is relative to <rollFolder>, NOT the dest root. Derive both roll
        // folders so organized (Netflix) layouts repair into the correct nested
        // path rather than joining relPath onto the bare dest root.
        let failedRoot = failed.destinationPath
        let isSimple = isSimpleList(mhlURL)
        let siblingRoll = siblingRollFolder(manifestPath: manifestPath, sibling: sibling)
        let relRoll = relativeRoll(siblingRoll, in: sibling.destinationPath)
        let failedRoll = relRoll.isEmpty
            ? failedRoot
            : (failedRoot as NSString).appendingPathComponent(relRoll)

        // A roll whose list cannot be read cannot be repaired: one failed line.
        guard let entries = rollEntries(manifestPath: manifestPath) else {
            return [((relRoll.isEmpty ? mhlURL.lastPathComponent : relRoll), false)]
        }

        // The interrupted run left its temp files here; a run from source sweeps them
        // in its pre-flight, a sibling repair did not (QA 2026-12-11 #9: 323 MB left).
        await OrphanCleaner.shared.cleanOrphans(
            rollFolders: [URL(fileURLWithPath: failedRoll)], destRoots: [])

        // A flat roll ("Copy folder contents only") shares its folder and manifest with
        // every card dumped there: repair only the files this run's cards hold.
        let flatRoots = sibling.flatRollFiles.keys.filter { sibling.rollFolders[$0] == siblingRoll }
        let isFlatFolder = !flatRoots.isEmpty
        let flatAllowed = Set(flatRoots.flatMap { sibling.flatRollFiles[$0] ?? [] })
        let rollEntries = isFlatFolder ? entries.filter { flatAllowed.contains($0.relPath) } : entries

        var perFile: [(fileName: String, success: Bool)] = []
        var copied: [MHLEntry] = []
        for entry in rollEntries {
            let label = relRoll.isEmpty ? entry.relPath : "\(relRoll)/\(entry.relPath)"
            // Only an xxh128 checksum with a size proves the bytes we copy.
            guard entry.algorithm == nil || entry.algorithm == "xxh128" else {
                perFile.append((label, false))
                continue
            }
            let siblingFilePath = (siblingRoll as NSString).appendingPathComponent(entry.relPath)
            let failedFilePath = (failedRoll as NSString).appendingPathComponent(entry.relPath)
            // Never replace a different file already at the failed destination: the user may
            // have chosen to keep it. An identical one is kept, read back from the disk.
            if FileManager.default.fileExists(atPath: failedFilePath) {
                let present = try? await FanOutCopier.rereadHashDetached(
                    url: URL(fileURLWithPath: failedFilePath), chunkSz: 8 * 1024 * 1024, perfKey: "repair check")
                let same = present?.lowercased() == entry.hash.lowercased()
                perFile.append((label, same))
                if same {
                    copied.append(MHLEntry(relPath: entry.relPath, size: entry.size ?? 0,
                                           hash: entry.hash, mtime: entry.mtime))
                }
                continue
            }
            do {
                try await source.copyFromSibling(
                    fileName: entry.relPath,
                    from: siblingFilePath,
                    to: failedFilePath,
                    expectedHash: entry.hash,
                    requiresFullFsync: requiresFullFsync
                )
                perFile.append((label, true))
                copied.append(MHLEntry(relPath: entry.relPath, size: entry.size ?? 0,
                                       hash: entry.hash, mtime: entry.mtime))
            } catch {
                perFile.append((label, false))
            }
        }

        // Chain of custody: seal a fresh ASC MHL generation for the repaired roll so
        // it isn't left certified-but-manifestless. Only when EVERY file of the roll
        // landed and hash-verified — a partial repair must never seal a manifest.
        if isSimple, !copied.isEmpty, perFile.allSatisfy({ $0.success }) {
            // Same style as the sibling. The list is one file: keep what it already names.
            let rollName = mhlURL.deletingPathExtension().lastPathComponent
            let earlier = FanOutCopier.loadManifestEntries(
                destPath: failedRoot, rootName: rollName, rollFolder: failedRoll)
                .filter { FileManager.default.fileExists(
                    atPath: (failedRoll as NSString).appendingPathComponent($0.relPath)) }
            if let writer = try? SimpleMHLWriter(destRoot: failedRoot, rollFolder: failedRoll, rollName: rollName) {
                await writer.seed(earlier)
                for e in copied {
                    try? await writer.append(relPath: e.relPath, size: e.size, hash: e.hash, mtime: e.mtime)
                }
                try? await writer.seal()
            }
        } else if !copied.isEmpty, perFile.allSatisfy({ $0.success }) {
            let ascDir = URL(fileURLWithPath: failedRoll).appendingPathComponent("ascmhl")
            let rollName = isFlatFolder
                ? (flatRoots.sorted().first.map { ($0 as NSString).lastPathComponent } ?? "roll")
                : (failedRoll as NSString).lastPathComponent
            if let writer = try? ASCMHLWriter(ascmhlDir: ascDir, rollName: rollName) {
                if isFlatFolder {
                    // The folder's other cards stay listed in the new generation.
                    let earlier = FanOutCopier.loadManifestEntries(
                        destPath: failedRoot, rootName: rollName, rollFolder: failedRoll)
                        .filter { FileManager.default.fileExists(
                            atPath: (failedRoll as NSString).appendingPathComponent($0.relPath)) }
                    await writer.seed(earlier)
                }
                // Each file was hash-checked by this repair: fresh entries, not carried.
                for e in copied {
                    try? await writer.append(relPath: e.relPath, size: e.size, hash: e.hash, mtime: e.mtime)
                }
                try? await writer.seal()
            }
        }
        // Folder dates follow the sibling's, set after the manifest so it does not
        // bump them. The roll folder counts only when it is not the destination root.
        source.dates.clearFolders()
        for e in copied {
            source.dates.record(FileDates.folderPairs(
                sourceTop: siblingRoll, destTop: failedRoll,
                relDir: (e.relPath as NSString).deletingLastPathComponent, includeTop: !relRoll.isEmpty && !isFlatFolder))
        }
        source.dates.applyFolderDates()
        return perFile
    }

    /// Source branch: re-copy the original sources into the failed dest using the
    /// fan-out engine. Returns the recovered TransferResult on success, nil on error.
    @MainActor
    static func repairFromSource(
        failed: DestResult,
        sources: [String],
        organizationPreset: OrganizationPreset?,
        copyFolderContents: Bool,
        duplicatePolicy: OrganizationPreset.DuplicatePolicy,
        duplicateCounterTemplate: String = "_001",
        sourceMediaKinds: [String: SourceMediaKind],
        hashListStyle: HashListStyle,
        rollNames: [String: String] = [:],
        shootMetadata: ShootMetadata = .empty,
        runDate: Date? = nil
    ) async -> SourceRepairOutcome {
        // Sanity check: every source path must still exist on disk before we attempt re-copy.
        let fm = FileManager.default
        for path in sources {
            if !fm.fileExists(atPath: path) { return SourceRepairOutcome(recovered: nil) }
        }
        let info = DriveSpeedClassifier.info(for: failed.destinationPath)
        let destCfg = DestWriter.Config(
            destPath: failed.destinationPath,
            displayName: failed.displayName,
            verifyMode: failed.verifyMode,
            requiresFullFsync: DriveSpeedClassifier.requiresFullFsync(info),
            chunkSize: nil
        )
        let service = CustomCopierService()
        do {
            let recovered = try await service.runCopyFanOut(
                sources: sources,
                fanOutDestinations: [destCfg],
                configName: "repair",
                organizationPreset: organizationPreset,
                copyFolderContents: copyFolderContents,
                duplicatePolicy: duplicatePolicy,
                duplicateCounterTemplate: duplicateCounterTemplate,
                duplicateResolver: nil,
                verifyMode: failed.verifyMode,
                dryRun: false,
                shootMetadata: shootMetadata,
                sourceMediaKinds: sourceMediaKinds,
                rollNames: rollNames,
                hashListStyle: hashListStyle,
                runDate: runDate,
                // The run already asked about the links of this source. An unreadable item
                // still stops the repair.
                unreadableHandler: { $0.allSatisfy(LeftOutItem.isLink) },
                progressHandler: nil
            )
            return SourceRepairOutcome(recovered: recovered)
        } catch {
            return SourceRepairOutcome(recovered: nil)
        }
    }
}
