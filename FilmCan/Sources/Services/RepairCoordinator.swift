import Foundation

/// Outcome of a sibling-repair run: per-file results + count for the patch call.
struct SiblingRepairOutcome {
    let perFile: [(fileName: String, success: Bool)]
    /// Every file landed, but a roll's checksum list could not be written, and why.
    var listProblem: String? = nil
    /// Why nothing was tried.
    var refusal: String? = nil
    var allOK: Bool { !perFile.isEmpty && perFile.allSatisfy { $0.success } }
    var fileCount: Int { perFile.count }
}

/// Outcome of a source-repair run.
struct SourceRepairOutcome {
    let recovered: TransferResult?
    /// How the source read during the repair, also when it failed.
    var sourceHealth: [String: SourceHealth] = [:]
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
        sibling: DestResult,
        control: RepairControl? = nil,
        availableBytes: (String) -> Int64? = { DriveUtilities.liveAvailableBytes(for: $0) }
    ) async -> SiblingRepairOutcome {
        var manifests = sibling.mhlPaths
        if manifests.isEmpty, let single = sibling.mhlPath { manifests = [single] }
        guard !manifests.isEmpty else { return SiblingRepairOutcome(perFile: []) }

        let missing = missingBytes(manifests: manifests, failed: failed, sibling: sibling)
        control?.start(totalBytes: missing)
        if let free = availableBytes(failed.destinationPath), free < missing {
            return SiblingRepairOutcome(perFile: [], refusal: LF(
                "Not enough space: this repair needs %@ and %@ has %@ free.",
                FilmCanFormatters.bytes(missing, style: .file), failed.displayName,
                FilmCanFormatters.bytes(free, style: .file)))
        }

        // exFAT/USB destinations (often the very drive that failed) need F_FULLFSYNC.
        let requiresFullFsync = DriveSpeedClassifier.requiresFullFsync(
            DriveSpeedClassifier.info(for: failed.destinationPath))
        let source = SiblingDestSource()
        var perFile: [(fileName: String, success: Bool)] = []
        var listProblem: String?
        for manifest in manifests {
            let roll = await repairRoll(manifestPath: manifest, failed: failed, sibling: sibling,
                                        source: source, requiresFullFsync: requiresFullFsync, control: control)
            perFile += roll.perFile
            listProblem = listProblem ?? roll.listProblem
        }
        let handled = Set(perFile.map(\.fileName))
        perFile += plannedFiles(of: sibling).filter { !handled.contains($0) }.map { ($0, false) }
        return SiblingRepairOutcome(perFile: perFile, listProblem: listProblem)
    }

    /// Every file of the run as the sibling holds it, labelled as `repairRoll` does. One that
    /// no list names (damaged newest list…) cannot be repaired: a failed line, never left
    /// out in silence.
    private static func plannedFiles(of sibling: DestResult) -> [String] {
        sibling.plannedRollFiles.sorted { $0.key < $1.key }.flatMap { root, names -> [String] in
            guard let folder = sibling.rollFolders[root] ?? sibling.plannedRollFolders[root] else { return names }
            let relRoll = relativeRoll(folder, in: sibling.destinationPath)
            return names.map { relRoll.isEmpty ? $0 : "\(relRoll)/\($0)" }
        }
    }

    private static func siblingRollFolder(manifestPath: String, sibling: DestResult) -> String {
        HashListVerifier.rollFolder(
            forManifestPath: manifestPath,
            rootsFallback: Array(Set(sibling.plannedRollFolders.values).union(sibling.rollFolders.values)).sorted())
    }

    /// The folder the run planned on `failed` for the card whose roll is `siblingRoll`: a
    /// folder template or a taken name can differ from one drive to the next.
    private static func plannedFolder(on failed: DestResult, matching siblingRoll: String,
                                      of sibling: DestResult) -> String? {
        let roots = Set(sibling.rollFolders.keys).union(sibling.plannedRollFolders.keys).sorted()
        guard let root = roots.first(where: {
                  (sibling.rollFolders[$0] ?? sibling.plannedRollFolders[$0]) == siblingRoll
              }),
              let folder = failed.rollFolders[root] ?? failed.plannedRollFolders[root],
              folder == failed.destinationPath || folder.hasPrefix(failed.destinationPath + "/")
        else { return nil }
        return folder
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

    private static func rollFolders(manifestPath: String, failed: DestResult, sibling: DestResult) -> (sibling: String, failed: String) {
        let siblingRoll = siblingRollFolder(manifestPath: manifestPath, sibling: sibling)
        let relRoll = relativeRoll(siblingRoll, in: sibling.destinationPath)
        let root = failed.destinationPath
        return (siblingRoll, plannedFolder(on: failed, matching: siblingRoll, of: sibling)
            ?? (relRoll.isEmpty ? root : (root as NSString).appendingPathComponent(relRoll)))
    }

    private static func flatRoots(of sibling: DestResult, in siblingRoll: String) -> [String] {
        sibling.flatRollFiles.keys.filter { sibling.rollFolders[$0] == siblingRoll }
    }

    private static func entriesToRepair(_ entries: [ASCMHLReader.Entry], sibling: DestResult,
                                        siblingRoll: String) -> [ASCMHLReader.Entry] {
        let flat = flatRoots(of: sibling, in: siblingRoll)
        guard !flat.isEmpty else { return entries }
        let allowed = Set(flat.flatMap { sibling.flatRollFiles[$0] ?? [] })
        return entries.filter { allowed.contains($0.relPath) }
    }

    /// Bytes this repair will write.
    private static func missingBytes(manifests: [String], failed: DestResult, sibling: DestResult) -> Int64 {
        var total: Int64 = 0
        for manifest in manifests {
            let (siblingRoll, failedRoll) = rollFolders(manifestPath: manifest, failed: failed, sibling: sibling)
            for entry in entriesToRepair(rollEntries(manifestPath: manifest) ?? [], sibling: sibling, siblingRoll: siblingRoll)
            where !FileManager.default.fileExists(atPath: (failedRoll as NSString).appendingPathComponent(entry.relPath)) {
                total += entry.size
                    ?? FanOutCopier.fileByteCount(atPath: (siblingRoll as NSString).appendingPathComponent(entry.relPath)) ?? 0
            }
        }
        return total
    }

    private static func repairRoll(
        manifestPath: String, failed: DestResult, sibling: DestResult,
        source: SiblingDestSource, requiresFullFsync: Bool, control: RepairControl?
    ) async -> (perFile: [(fileName: String, success: Bool)], listProblem: String?) {
        let mhlURL = URL(fileURLWithPath: manifestPath)
        // The manifest lives at <rollFolder>/ascmhl/<name>.mhl and each entry's
        // relPath is relative to <rollFolder>, NOT the dest root. Derive both roll
        // folders so organized (Netflix) layouts repair into the correct nested
        // path rather than joining relPath onto the bare dest root.
        let failedRoot = failed.destinationPath
        let isSimple = isSimpleList(mhlURL)
        let (siblingRoll, failedRoll) = rollFolders(manifestPath: manifestPath, failed: failed, sibling: sibling)
        let relRoll = relativeRoll(siblingRoll, in: sibling.destinationPath)
        let failedRelRoll = relativeRoll(failedRoll, in: failedRoot)

        // A roll whose list cannot be read cannot be repaired: one failed line.
        guard let entries = rollEntries(manifestPath: manifestPath) else {
            return ([((relRoll.isEmpty ? mhlURL.lastPathComponent : relRoll), false)], nil)
        }

        // The interrupted run left its temp files here; a run from source sweeps them
        // in its pre-flight, a sibling repair did not (QA 2026-12-11 #9: 323 MB left).
        await OrphanCleaner.shared.cleanOrphans(
            rollFolders: [URL(fileURLWithPath: failedRoll)], destRoots: [])

        // A flat roll ("Copy folder contents only") shares its folder and manifest with
        // every card dumped there: repair only the files this run's cards hold.
        let flatRoots = flatRoots(of: sibling, in: siblingRoll)
        let isFlatFolder = !flatRoots.isEmpty
        let rollEntries = entriesToRepair(entries, sibling: sibling, siblingRoll: siblingRoll)

        var perFile: [(fileName: String, success: Bool)] = []
        var copied: [MHLEntry] = []
        for entry in rollEntries {
            let label = relRoll.isEmpty ? entry.relPath : "\(relRoll)/\(entry.relPath)"
            if control?.isStopped == true {
                perFile.append((label, false))
                continue
            }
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
                    url: URL(fileURLWithPath: failedFilePath), chunkSz: 8 * 1024 * 1024, dropCache: true,
                    perfKey: "repair check")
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
                    requiresFullFsync: requiresFullFsync,
                    control: control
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
        var listProblem: String?
        // What the sibling holds on a single card read is no better proven here. Listed
        // before any manifest says otherwise.
        do {
            try carryNotReread(copied.map(\.relPath), from: siblingRoll, to: failedRoll)
            carrySampled(copied.map(\.relPath), from: siblingRoll, to: failedRoll)
        } catch {
            listProblem = error.localizedDescription
            DebugLog.error("Repair: unproven files not listed for \(failedRoll): \(error)")
        }
        if !copied.isEmpty, listProblem == nil, perFile.allSatisfy({ $0.success }) {
            // Same style as the sibling. What the drive already lists there stays listed.
            let listName = mhlURL.deletingPathExtension().lastPathComponent
            let rollName = isSimple
                ? (listName == (siblingRoll as NSString).lastPathComponent
                    ? (failedRoll as NSString).lastPathComponent : listName)
                : isFlatFolder
                    ? (flatRoots.sorted().first.map { ($0 as NSString).lastPathComponent } ?? "roll")
                    : (failedRoll as NSString).lastPathComponent
            let earlier = FanOutCopier.loadManifestEntries(
                destPath: failedRoot, rootName: rollName, rollFolder: failedRoll)
                .filter { FileManager.default.fileExists(
                    atPath: (failedRoll as NSString).appendingPathComponent($0.relPath)) }
            do {
                let writer: any MHLWriting = isSimple
                    ? try SimpleMHLWriter(destRoot: failedRoot, rollFolder: failedRoll, rollName: rollName)
                    : try ASCMHLWriter(ascmhlDir: URL(fileURLWithPath: failedRoll).appendingPathComponent("ascmhl"),
                                       rollName: rollName)
                await writer.seed(earlier)
                // Each file was hash-checked by this repair: fresh entries, not carried.
                for e in copied {
                    try await writer.append(relPath: e.relPath, size: e.size, hash: e.hash, mtime: e.mtime)
                }
                try await writer.seal()
            } catch {
                listProblem = error.localizedDescription
                DebugLog.error("Repair: checksum list not written for \(failedRoll): \(error)")
            }
        }
        // Folder dates follow the sibling's, set after the manifest so it does not
        // bump them. The roll folder counts only when it is not the destination root.
        source.dates.clearFolders()
        for e in copied {
            source.dates.record(FileDates.folderPairs(
                sourceTop: siblingRoll, destTop: failedRoll,
                relDir: (e.relPath as NSString).deletingLastPathComponent, includeTop: !failedRelRoll.isEmpty && !isFlatFolder))
        }
        source.dates.applyFolderDates()
        return (perFile, listProblem)
    }

    private static func carrySampled(_ copied: [String], from siblingRoll: String, to failedRoll: String) {
        let sampled = SampledLedger.load(rollFolder: siblingRoll).map { $0.intersection(copied) } ?? Set(copied)
        // An unreadable list already counts every file.
        guard !sampled.isEmpty, let own = SampledLedger.load(rollFolder: failedRoll),
              !own.isSuperset(of: sampled) else { return }
        SampledLedger.save(own.union(sampled), rollFolder: failedRoll)
    }

    private static func carryNotReread(_ copied: [String], from siblingRoll: String,
                                       to failedRoll: String) throws {
        let sibling = NotRereadLedger.load(rollFolder: siblingRoll)
        let unproven = Set(copied.filter(sibling.contains))
        guard !unproven.isEmpty else { return }
        var ledger = NotRereadLedger.load(rollFolder: failedRoll)
        // An unreadable ledger already lists everything.
        guard !ledger.all, !ledger.names.isSuperset(of: unproven) else { return }
        ledger.names.formUnion(unproven)
        try NotRereadLedger.save(ledger, rollFolder: failedRoll)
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
        runDate: Date? = nil,
        control: RepairControl? = nil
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
        control?.onStop { Task { @MainActor in service.cancel() } }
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
                progressHandler: { rows in
                    guard let row = rows.first else { return }
                    control?.report(done: row.bytesCompleted, total: row.bytesTotal, file: row.currentFile)
                }
            )
            return SourceRepairOutcome(recovered: recovered, sourceHealth: service.lastSourceHealth)
        } catch {
            return SourceRepairOutcome(recovered: nil, sourceHealth: service.lastSourceHealth)
        }
    }
}
