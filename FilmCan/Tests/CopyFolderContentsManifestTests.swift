import XCTest
@testable import FilmCan

/// "Copy folder contents only" (`copyFolderContents == true`): the roll's ASC MHL must
/// describe the files where they really are. ASC MHL entry paths are relative to the
/// folder that holds `ascmhl/`, and repair from a sibling relies on that.
/// Real disk I/O in a temp folder, no mocks.
@MainActor
final class CopyFolderContentsManifestTests: XCTestCase {

    var tmpDir: URL!
    let fm = FileManager.default

    override func setUp() async throws {
        let real = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmpDir = URL(fileURLWithPath: real ?? fm.temporaryDirectory.path)
            .appendingPathComponent("cfc-mhl-\(UUID().uuidString)")
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tmpDir { try? fm.removeItem(at: tmpDir) }
    }

    private func randomData(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        return Data(bytes)
    }

    private func makeDir(_ rel: String) throws -> URL {
        let url = tmpDir.appendingPathComponent(rel)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A card laid out like a stills/video camera: files below DCIM/.
    private func makeCard() throws -> (card: URL, relPaths: [String]) {
        let card = try makeDir("A001_C001")
        let rels = ["DCIM/100CANON/A001C001.MOV", "DCIM/100CANON/A001C002.MOV", "MISC/info.xml"]
        for rel in rels {
            let url = card.appendingPathComponent(rel)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try randomData(48 * 1024).write(to: url)
        }
        return (card, rels)
    }

    private func run(source: URL, dest: URL, preset: OrganizationPreset? = nil) async throws -> DestResult {
        var cfg = FanOutCopier.Configuration(
            sources: [source.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: dest.lastPathComponent,
                                             verifyMode: .fast, requiresFullFsync: false, chunkSize: 32 * 1024)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg.copyFolderContents = true
        cfg.organizationPreset = preset
        let results = try await FanOutCopier(config: cfg).run()
        return try XCTUnwrap(results.first)
    }

    /// Every manifest the run wrote, as (folder holding ascmhl/, entries).
    private func manifests(of result: DestResult) throws -> [(base: URL, entries: [ASCMHLReader.Entry])] {
        var paths = result.mhlPaths
        if paths.isEmpty, let single = result.mhlPath { paths = [single] }
        XCTAssertFalse(paths.isEmpty, "the run wrote no manifest")
        return try paths.map { p in
            let url = URL(fileURLWithPath: p)
            return (url.deletingLastPathComponent().deletingLastPathComponent(), try ASCMHLReader.read(url: url))
        }
    }

    /// The manifest validates: every entry path, joined onto the folder that holds
    /// `ascmhl/`, is a file on disk with the recorded size.
    func test_copyFolderContents_manifestPathsResolveFromAscmhlParent() async throws {
        let (card, rels) = try makeCard()
        let dest = try makeDir("dest")
        let result = try await run(source: card, dest: dest)
        XCTAssertTrue(result.success)

        let listed = try manifests(of: result)
        var resolved = 0
        for (base, entries) in listed {
            for e in entries {
                let file = base.appendingPathComponent(e.relPath)
                XCTAssertTrue(fm.fileExists(atPath: file.path),
                              "manifest entry \(e.relPath) does not resolve from \(base.path)")
                if let size = e.size {
                    let onDisk = (try? fm.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value
                    XCTAssertEqual(onDisk, size, e.relPath)
                }
                resolved += 1
            }
        }
        XCTAssertEqual(resolved, rels.count)
        // Contents only: no folder named after the card above the copied files.
        for rel in rels {
            XCTAssertTrue(fm.fileExists(atPath: dest.appendingPathComponent(rel).path), rel)
        }
    }

    /// Same check under an organization preset folder (files land in the preset folder).
    func test_copyFolderContents_withPreset_manifestPathsResolve() async throws {
        let (card, rels) = try makeCard()
        let dest = try makeDir("dest-preset")
        var preset = OrganizationPreset()
        preset.name = "Rushes"
        preset.folderTemplate = "RUSHES"
        let result = try await run(source: card, dest: dest, preset: preset)
        XCTAssertTrue(result.success)

        var resolved = 0
        for (base, entries) in try manifests(of: result) {
            for e in entries {
                XCTAssertTrue(fm.fileExists(atPath: base.appendingPathComponent(e.relPath).path),
                              "manifest entry \(e.relPath) does not resolve from \(base.path)")
                resolved += 1
            }
        }
        XCTAssertEqual(resolved, rels.count)
    }

    /// The 2026-12-18 field case: one destination lost, Retry → Sibling must restore
    /// every file at the same place as on the sibling.
    func test_copyFolderContents_repairFromSibling_restoresEveryFile() async throws {
        let (card, rels) = try makeCard()
        let sibling = try makeDir("sibling")
        let failedRoot = try makeDir("failed")
        let siblingResult = try await run(source: card, dest: sibling)
        XCTAssertTrue(siblingResult.success)

        let failed = DestResult(destinationPath: failedRoot.path, displayName: "failed",
                                success: false, failureReason: .ioError("simulated"),
                                verifyMode: .fast)
        let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: siblingResult)

        XCTAssertTrue(outcome.allOK, "repair results: \(outcome.perFile)")
        XCTAssertEqual(outcome.fileCount, rels.count)
        for rel in rels {
            let repaired = failedRoot.appendingPathComponent(rel)
            XCTAssertTrue(fm.fileExists(atPath: repaired.path), "\(rel) not repaired")
            XCTAssertEqual(try? Data(contentsOf: repaired),
                           try? Data(contentsOf: sibling.appendingPathComponent(rel)), rel)
        }
    }

    // MARK: - Several flat cards in one folder

    private func makeCard(_ name: String, files: [String: Data], modified: Date? = nil) throws -> URL {
        let card = try makeDir(name)
        for (rel, data) in files {
            let url = card.appendingPathComponent(rel)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            if let modified { try fm.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
        }
        return card
    }

    private func runMany(sources: [URL], dest: URL,
                         policy: OrganizationPreset.DuplicatePolicy = .overwrite) async throws -> DestResult {
        var cfg = FanOutCopier.Configuration(
            sources: sources.map(\.path),
            destinations: [DestWriter.Config(destPath: dest.path, displayName: dest.lastPathComponent,
                                             verifyMode: .fast, requiresFullFsync: false, chunkSize: 32 * 1024)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg.copyFolderContents = true
        cfg.duplicatePolicy = policy
        let results = try await FanOutCopier(config: cfg).run()
        return try XCTUnwrap(results.first)
    }

    /// Two different cards in one run land in the same folder: one ascmhl/, one
    /// generation that lists both cards' files, and both cards stay flat.
    func test_twoCardsOneRun_shareOneGeneration() async throws {
        let a = try makeCard("CARD_A", files: ["DCIM/A1.MOV": randomData(40_000)])
        let b = try makeCard("CARD_B", files: ["DCIM/B1.MOV": randomData(40_000)])
        let dest = try makeDir("dest-two")
        let result = try await runMany(sources: [a, b], dest: dest)
        XCTAssertTrue(result.success)

        let asc = dest.appendingPathComponent("ascmhl")
        XCTAssertEqual(ASCMHLChain.manifestFilesOnDisk(ascmhlDir: asc).count, 1)
        XCTAssertEqual(ASCMHLChain.read(ascmhlDir: asc).count, 1)
        let listed = try manifests(of: result)
        XCTAssertEqual(listed.count, 1, "both cards report the same manifest once")
        XCTAssertEqual(listed[0].entries.map(\.relPath).sorted(), ["DCIM/A1.MOV", "DCIM/B1.MOV"])
        XCTAssertFalse(fm.fileExists(atPath: dest.appendingPathComponent("CARD_A").path))
        XCTAssertFalse(fm.fileExists(atPath: dest.appendingPathComponent("CARD_B").path))
    }

    /// Two different cards, two runs, into the same folder: the second card also lands
    /// flat (no "-2" roll folder), and the new generation keeps the first card's entries.
    func test_twoCardsTwoRuns_bothFlat_manifestKeepsBoth() async throws {
        let a = try makeCard("CARD_A", files: ["DCIM/A1.MOV": randomData(40_000)])
        let b = try makeCard("CARD_B", files: ["DCIM/B1.MOV": randomData(40_000)])
        let dest = try makeDir("dest-runs")
        let first_ = try await runMany(sources: [a], dest: dest); XCTAssertTrue(first_.success)
        let second = try await runMany(sources: [b], dest: dest)
        XCTAssertTrue(second.success)

        XCTAssertTrue(fm.fileExists(atPath: dest.appendingPathComponent("DCIM/A1.MOV").path))
        XCTAssertTrue(fm.fileExists(atPath: dest.appendingPathComponent("DCIM/B1.MOV").path))
        XCTAssertFalse(fm.fileExists(atPath: dest.appendingPathComponent("CARD_B-2").path))
        let newest = try XCTUnwrap(ASCMHLChain.manifestFilesNewestFirst(
            ascmhlDir: dest.appendingPathComponent("ascmhl")).first)
        XCTAssertEqual(try ASCMHLReader.read(url: newest).map(\.relPath).sorted(), ["DCIM/A1.MOV", "DCIM/B1.MOV"])
    }

    /// A different card whose file has the same path and size as one already in the
    /// folder is NOT "already backed up": it must never be skipped and proved on the
    /// first card's entry.
    func test_otherCardSamePathSameSize_isNotSkipped() async throws {
        let bytesA = randomData(40_000), bytesB = randomData(40_000)
        let a = try makeCard("CARD_A", files: ["DCIM/C0001.MOV": bytesA],
                             modified: Date(timeIntervalSince1970: 1_700_000_000))
        let b = try makeCard("CARD_B", files: ["DCIM/C0001.MOV": bytesB],
                             modified: Date(timeIntervalSince1970: 1_750_000_000))
        let dest = try makeDir("dest-homonym")
        let first_ = try await runMany(sources: [a], dest: dest); XCTAssertTrue(first_.success)
        let second = try await runMany(sources: [b], dest: dest, policy: .skip)

        let bFile = PlannedSourceFile.proofKey(b.appendingPathComponent("DCIM/C0001.MOV").path)
        XCTAssertEqual(second.filesSkipped, 0, "card B's clip skipped on card A's entry")
        // It is a conflict, resolved by the duplicate policy: with "skip", card A's clip
        // stays and card B is neither copied over it nor proved by it.
        let onDisk = try Data(contentsOf: dest.appendingPathComponent("DCIM/C0001.MOV"))
        XCTAssertEqual(onDisk, bytesA, "card A's backed-up clip was replaced without consent")
        XCTAssertFalse(second.verifiedSourcePaths.contains(bFile), "card B proved by card A's bytes")
    }

    /// Re-running the same card resumes: nothing is copied again.
    func test_sameCardRerun_resumes() async throws {
        let (card, rels) = try makeCard()
        let dest = try makeDir("dest-rerun")
        let first_ = try await run(source: card, dest: dest); XCTAssertTrue(first_.success)
        let second = try await run(source: card, dest: dest)
        XCTAssertTrue(second.success)
        XCTAssertEqual(second.filesSkipped, rels.count)
        XCTAssertEqual(second.filesTransferred, 0)
    }

    /// A roll written before the fix keeps its ascmhl/ one folder too deep
    /// (`<dest>/<card>/ascmhl/`). It is read for resume, never moved or rewritten.
    func test_legacyFlatRoll_resumesFromOldAscmhl() async throws {
        let (card, rels) = try makeCard()
        let dest = try makeDir("dest-legacy")
        let first_ = try await run(source: card, dest: dest); XCTAssertTrue(first_.success)
        // Recreate the pre-fix layout: move ascmhl/ into <dest>/<card>/.
        let legacyRoll = dest.appendingPathComponent(card.lastPathComponent)
        try fm.createDirectory(at: legacyRoll, withIntermediateDirectories: true)
        try fm.moveItem(at: dest.appendingPathComponent("ascmhl"),
                        to: legacyRoll.appendingPathComponent("ascmhl"))
        let legacyFiles = try fm.contentsOfDirectory(atPath: legacyRoll.appendingPathComponent("ascmhl").path)

        let second = try await run(source: card, dest: dest)
        XCTAssertTrue(second.success)
        XCTAssertEqual(second.filesSkipped, rels.count, "old manifest not used for resume")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: legacyRoll.appendingPathComponent("ascmhl").path).sorted(),
                       legacyFiles.sorted(), "the old ascmhl/ must stay untouched")
    }

    /// The report and the catalog list the card's own files, never everything else that
    /// sits in the shared folder (often the whole drive).
    func test_reportAndCatalog_listOnlyTheCardsFiles() async throws {
        let (card, rels) = try makeCard()
        let dest = try makeDir("dest-shared")
        let other = dest.appendingPathComponent("OTHER/old.mov")
        try fm.createDirectory(at: other.deletingLastPathComponent(), withIntermediateDirectories: true)
        try randomData(1000).write(to: other)

        let result = try await run(source: card, dest: dest)
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.flatRollFiles[card.path].map(Set.init), Set(rels))
        let folder = try XCTUnwrap(result.rollFolders[card.path])
        XCTAssertEqual(folder, dest.path)

        let listed = MediaCatalogStore.listFiles(inRollFolder: folder, only: result.flatRollFiles[card.path])
        XCTAssertEqual(listed.map(\.relPath), rels.sorted())

        var transfer = TransferResult(configurationName: "t", destination: dest.path,
                                      startTime: Date(), endTime: Date(), success: true)
        transfer.destinationResults = [result]
        let report = BackupReport.build(result: transfer, config: BackupConfiguration(), appVersion: "test")
        let clips = report.rolls.flatMap(\.clips).map(\.relPath)
        XCTAssertEqual(clips, rels.sorted())
        XCTAssertTrue(report.rolls.flatMap(\.clips).allSatisfy { $0.checksum != nil })
    }

    /// Verify data reads the flat folder's manifest once, and a pre-fix roll's old
    /// per-card ascmhl/, with paths resolved from the files' folder.
    func test_verifyData_flatRolls_countsEachFileOnce_andReadsLegacy() async throws {
        let a = try makeCard("CARD_A", files: ["DCIM/A1.MOV": randomData(40_000)])
        let b = try makeCard("CARD_B", files: ["DCIM/B1.MOV": randomData(40_000)])
        let dest = try makeDir("dest-verify")
        let r = try await runMany(sources: [a, b], dest: dest)
        XCTAssertTrue(r.success)
        let info = AlreadyBackedUpInfo(sources: [a.path, b.path], destinations: [dest.path],
                                       fileCount: 2, date: Date(), copyFolderContents: true)
        let both = TransferViewModel.verifyBackedUp(info)
        XCTAssertEqual(both.total, 2)
        XCTAssertEqual(both.missing, 0)
        XCTAssertEqual(both.mismatched, 0)

        // Pre-fix layout for card A alone: its ascmhl/ one folder too deep.
        let legacyDest = try makeDir("dest-verify-legacy")
        let first_ = try await runMany(sources: [a], dest: legacyDest); XCTAssertTrue(first_.success)
        let legacyRoll = legacyDest.appendingPathComponent("CARD_A")
        try fm.createDirectory(at: legacyRoll, withIntermediateDirectories: true)
        try fm.moveItem(at: legacyDest.appendingPathComponent("ascmhl"), to: legacyRoll.appendingPathComponent("ascmhl"))
        let legacy = TransferViewModel.verifyBackedUp(AlreadyBackedUpInfo(
            sources: [a.path], destinations: [legacyDest.path], fileCount: 1, date: Date(),
            copyFolderContents: true))
        XCTAssertEqual(legacy.total, 1)
        XCTAssertEqual(legacy.missing, 0)
    }

    /// With the simple list, a shared folder of its own (by day) keeps the list in that folder (MHL-07).
    func test_verifyData_flatRollInADayFolder_readsTheSimpleList() async throws {
        let a = try makeCard("CARD_A", files: ["DCIM/A1.MOV": randomData(40_000)])
        let dest = try makeDir("dest-verify-simple")
        var preset = OrganizationPreset()
        preset.useFolderTemplate = true
        preset.folderTemplate = "Day 2"
        var cfg = FanOutCopier.Configuration(
            sources: [a.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "d", verifyMode: .fast,
                                             requiresFullFsync: false, chunkSize: 32 * 1024)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg.copyFolderContents = true
        cfg.organizationPreset = preset
        cfg.hashListStyle = .simpleHidden
        let ran = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(ran.first?.success, true)
        let check = TransferViewModel.verifyBackedUp(AlreadyBackedUpInfo(
            sources: [a.path], destinations: [dest.path], fileCount: 1, date: Date(),
            preset: preset, copyFolderContents: true))
        XCTAssertEqual(check.unchecked, [])
        XCTAssertEqual(check.total, 1)
        XCTAssertTrue(check.allMatch)
    }

    /// Same card, but every clip's date moved (time-zone shift on FAT/exFAT): the hash
    /// still matches the manifest, so the re-run resumes instead of asking.
    func test_sameCardShiftedDates_stillResumes() async throws {
        let (card, rels) = try makeCard()
        let dest = try makeDir("dest-shift")
        let first_ = try await run(source: card, dest: dest); XCTAssertTrue(first_.success)
        for rel in rels {
            let path = card.appendingPathComponent(rel).path
            let old = try XCTUnwrap(try fm.attributesOfItem(atPath: path)[.modificationDate] as? Date)
            try fm.setAttributes([.modificationDate: old.addingTimeInterval(3600)], ofItemAtPath: path)
        }
        let second = try await run(source: card, dest: dest)
        XCTAssertTrue(second.success)
        XCTAssertEqual(second.filesSkipped, rels.count)
        XCTAssertEqual(second.filesTransferred, 0)
    }

    /// Two flat cards copied together, then again: everything resumes and the manifest
    /// lists each file once.
    func test_twoCardsOneRun_rerun_resumes_noDuplicateEntries() async throws {
        let a = try makeCard("CARD_A", files: ["DCIM/A1.MOV": randomData(40_000)])
        let b = try makeCard("CARD_B", files: ["DCIM/B1.MOV": randomData(40_000)])
        let dest = try makeDir("dest-two-rerun")
        let first_ = try await runMany(sources: [a, b], dest: dest); XCTAssertTrue(first_.success)
        let second = try await runMany(sources: [a, b], dest: dest)
        XCTAssertTrue(second.success)
        XCTAssertEqual(second.filesSkipped, 2)
        XCTAssertEqual(second.filesTransferred, 0)
        for url in ASCMHLChain.manifestFilesNewestFirst(ascmhlDir: dest.appendingPathComponent("ascmhl")) {
            XCTAssertEqual(try ASCMHLReader.read(url: url).map(\.relPath).sorted(), ["DCIM/A1.MOV", "DCIM/B1.MOV"])
        }
    }

    /// Card A copied before the fix (old per-card ascmhl/), card B after it (new ascmhl/
    /// in the shared folder): re-running A still resumes from its old list.
    func test_legacyCardA_thenNewCardB_rerunA_resumes() async throws {
        let a = try makeCard("CARD_A", files: ["DCIM/A1.MOV": randomData(40_000)])
        let b = try makeCard("CARD_B", files: ["DCIM/B1.MOV": randomData(40_000)])
        let dest = try makeDir("dest-mixed")
        let first_ = try await runMany(sources: [a], dest: dest); XCTAssertTrue(first_.success)
        let legacyRoll = dest.appendingPathComponent("CARD_A")
        try fm.createDirectory(at: legacyRoll, withIntermediateDirectories: true)
        try fm.moveItem(at: dest.appendingPathComponent("ascmhl"), to: legacyRoll.appendingPathComponent("ascmhl"))
        let second_ = try await runMany(sources: [b], dest: dest); XCTAssertTrue(second_.success)

        let rerun = try await runMany(sources: [a], dest: dest)
        XCTAssertTrue(rerun.success)
        XCTAssertEqual(rerun.filesSkipped, 1)
        XCTAssertEqual(rerun.filesTransferred, 0)
    }

    /// Retry → Sibling on a shared flat folder restores this run's card only, and keeps
    /// a different file already sitting at another card's path on the failed drive.
    func test_repairFromSibling_sharedFolder_onlyThisRunsCard_neverReplaces() async throws {
        let a = try makeCard("CARD_A", files: ["DCIM/A1.MOV": randomData(40_000)])
        let b = try makeCard("CARD_B", files: ["DCIM/B1.MOV": randomData(40_000)])
        let sibling = try makeDir("sib-shared")
        let failedRoot = try makeDir("failed-shared")
        let first_ = try await runMany(sources: [a], dest: sibling); XCTAssertTrue(first_.success)
        let siblingB = try await runMany(sources: [b], dest: sibling)
        XCTAssertTrue(siblingB.success)

        let foreign = randomData(40_000)
        let foreignURL = failedRoot.appendingPathComponent("DCIM/A1.MOV")
        try fm.createDirectory(at: foreignURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try foreign.write(to: foreignURL)

        let failed = DestResult(destinationPath: failedRoot.path, displayName: "failed",
                                success: false, failureReason: .ioError("simulated"), verifyMode: .fast)
        let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: siblingB)

        XCTAssertTrue(outcome.allOK, "\(outcome.perFile)")
        XCTAssertEqual(outcome.fileCount, 1)
        XCTAssertEqual(try Data(contentsOf: failedRoot.appendingPathComponent("DCIM/B1.MOV")),
                       try Data(contentsOf: sibling.appendingPathComponent("DCIM/B1.MOV")))
        XCTAssertEqual(try Data(contentsOf: foreignURL), foreign, "a different file was replaced")
    }
}
