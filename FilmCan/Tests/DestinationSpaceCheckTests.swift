import XCTest
@testable import FilmCan

final class DestinationSpaceCheckTests: XCTestCase {

    private let gb: Int64 = 1_000_000_000

    private func probe(_ table: [String: DestinationSpaceCheck.Probe]) -> (String) -> DestinationSpaceCheck.Probe? {
        { table[$0] }
    }

    /// Field report: "Insufficient Space … NAV_B, TLF" with NAV_B unplugged and TLF
    /// roomy. An unplugged drive is not a shortfall; a roomy one is not either.
    func test_unpluggedDrive_andRoomyDrive_noWarning() {
        let result = DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/NAV_B", "/Volumes/TLF"],
            requiredBytes: 72 * gb,
            probe: probe(["/Volumes/TLF": .init(volumeKey: "/Volumes/TLF",
                                                available: 1_290 * gb, writableNow: 1_290 * gb)]))
        XCTAssertEqual(result, [])
    }

    func test_fullDrive_isReported() {
        let result = DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/SMALL"],
            requiredBytes: 72 * gb,
            probe: probe(["/Volumes/SMALL": .init(volumeKey: "/Volumes/SMALL",
                                                  available: 50 * gb, writableNow: 40 * gb)]))
        XCTAssertEqual(result.map(\.destination), ["/Volumes/SMALL"])
        XCTAssertEqual(result.first?.writableNow, 40 * gb)
    }

    /// Two destinations on one drive each get the full backup: their needs add up.
    func test_twoPlacesOnOneDrive_needsAddUp() {
        let drive = DestinationSpaceCheck.Probe(volumeKey: "/Volumes/NAV_B",
                                                available: 100 * gb, writableNow: 100 * gb)
        let result = DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/NAV_B", "/Volumes/NAV_B/TLF"],
            requiredBytes: 72 * gb,
            probe: probe(["/Volumes/NAV_B": drive, "/Volumes/NAV_B/TLF": drive]))
        XCTAssertEqual(result.map(\.destination), ["/Volumes/NAV_B", "/Volumes/NAV_B/TLF"])
        XCTAssertEqual(result.first?.needed, 144 * gb)

        let roomy = DestinationSpaceCheck.Probe(volumeKey: "/Volumes/NAV_B",
                                                available: 1_290 * gb, writableNow: 1_290 * gb)
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/NAV_B", "/Volumes/NAV_B/TLF"],
            requiredBytes: 72 * gb,
            probe: probe(["/Volumes/NAV_B": roomy, "/Volumes/NAV_B/TLF": roomy])), [])
    }

    func test_unknownFreeSpace_orNothingToCopy_noWarning() {
        let unknown = DestinationSpaceCheck.Probe(volumeKey: "/Volumes/X", available: nil, writableNow: nil)
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/X"], requiredBytes: 72 * gb,
            probe: probe(["/Volumes/X": unknown])), [])
        let full = DestinationSpaceCheck.Probe(volumeKey: "/Volumes/X", available: 1, writableNow: 1)
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/X"], requiredBytes: 0,
            probe: probe(["/Volumes/X": full])), [])
    }

    func test_existingFolder_climbsWithinDrive_neverToStartupDisk() {
        let existing: Set<String> = ["/", "/Volumes", "/Volumes/NAV_B", "/Users/me"]
        let exists: (String) -> Bool = { existing.contains($0) }
        XCTAssertEqual(DestinationSpaceCheck.existingFolder(for: "/Volumes/NAV_B/TLF", fileExists: exists),
                       "/Volumes/NAV_B")
        XCTAssertEqual(DestinationSpaceCheck.existingFolder(for: "/Volumes/NAV_B", fileExists: exists),
                       "/Volumes/NAV_B")
        XCTAssertNil(DestinationSpaceCheck.existingFolder(for: "/Volumes/GONE/TLF", fileExists: exists))
        XCTAssertNil(DestinationSpaceCheck.existingFolder(for: "/Volumes/GONE", fileExists: exists))
        XCTAssertEqual(DestinationSpaceCheck.existingFolder(for: "/Users/me/Backups/New", fileExists: exists),
                       "/Users/me")
    }

    func test_liveProbe_realTempFolder_andMissingVolume() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("spacecheck-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let here = try XCTUnwrap(DestinationSpaceCheck.liveProbe(dir.path))
        let notYetCreated = try XCTUnwrap(DestinationSpaceCheck.liveProbe(dir.appendingPathComponent("TLF").path))
        XCTAssertEqual(here.volumeKey, notYetCreated.volumeKey)
        XCTAssertNotNil(here.available ?? here.writableNow)

        XCTAssertNil(DestinationSpaceCheck.liveProbe("/Volumes/FilmCanNoSuchDrive-\(UUID().uuidString)/TLF"))
    }

    func test_placesOnDriveText() {
        XCTAssertEqual(DestinationListView.placesOnDriveText(included: 2, total: 2),
                       "Copies to 2 folders on this drive — each gets the full backup")
        XCTAssertEqual(DestinationListView.placesOnDriveText(included: 1, total: 2),
                       "Copies to 1 of 2 folders on this drive")
        XCTAssertEqual(DestinationListView.placesOnDriveText(included: 0, total: 2),
                       "2 folders on this drive, none checked")
    }

    /// QA 2026-12-10 #17/#18: a rerun on a drive that already holds the backup
    /// warned "Insufficient Space" for the whole job.
    func test_destinationHoldingTheBackup_isNotAShortfall() {
        let table: [String: DestinationSpaceCheck.Probe] = [
            "/Volumes/TINY_SSD/m16": .init(volumeKey: "tiny", available: 1 * gb, writableNow: 1 * gb)]
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/TINY_SSD/m16"], requiredBytes: 3 * gb,
            probe: probe(table), held: ["/Volumes/TINY_SSD/m16": 3 * gb]), [])
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/TINY_SSD/m16"], requiredBytes: 3 * gb,
            probe: probe(table)).count, 1)
    }

    /// The card gained 2 GB since the verified run: only those 2 GB are needed, and
    /// a drive with 1 GB free must still warn.
    func test_destinationHoldingAnOlderBackup_warnsForTheNewBytesOnly() {
        let table: [String: DestinationSpaceCheck.Probe] = [
            "/Volumes/TINY_SSD/m16": .init(volumeKey: "tiny", available: 1 * gb, writableNow: 1 * gb)]
        let short = DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/TINY_SSD/m16"], requiredBytes: 5 * gb,
            probe: probe(table), held: ["/Volumes/TINY_SSD/m16": 3 * gb])
        XCTAssertEqual(short.map(\.needed), [2 * gb])
    }

    /// A verified path stays verified while its drive is unplugged or plugged back,
    /// and drops when another drive is mounted under the same name.
    func test_verifiedPath_dropsOnlyWhenAnotherDriveIsMountedThere() {
        let id = UUID()
        let byConfig = [id: Set(["/Volumes/SSD/m", "/Volumes/GONE/m", "/Volumes/SWAP/m"])]
        let recorded = ["/Volumes/SSD/m": "U1", "/Volumes/GONE/m": "U2", "/Volumes/SWAP/m": "U3"]
        let now: [String: String] = ["/Volumes/SSD/m": "U1", "/Volumes/SWAP/m": "OTHER"]
        let pruned = TransferViewModel.prunedVerified(byConfig, recorded: recorded, current: { now[$0] })
        XCTAssertEqual(pruned[id], ["/Volumes/SSD/m", "/Volumes/GONE/m"])
    }

    /// QA 2026-12-11: the space warning named folders ("r8, r8"), not drives.
    func test_driveNames_areDrives_eachOnce() {
        XCTAssertEqual(DestinationSpaceCheck.driveNames(
            ["/Volumes/SHUTTLE_A/r8", "/Volumes/SHUTTLE_B/r8", "/Volumes/SHUTTLE_B/other"],
            liveVolumeName: { _ in nil }), ["SHUTTLE_A", "SHUTTLE_B"])
        XCTAssertEqual(DestinationSpaceCheck.driveName(
            for: "/Users/me/Backups/r20", liveVolumeName: { _ in "Macintosh HD" }), "Macintosh HD")
    }

    // MARK: - Partial credit after a Stop (smoke QA 2026-12-11 #6b)

    private func plannedFile(_ name: String, _ size: Int64) -> PlannedSourceFile {
        PlannedSourceFile(sourcePath: "/Volumes/CARD/CLIPS/\(name)", rootPath: "/Volumes/CARD",
                          relPath: "CLIPS/\(name)", size: size, modified: 0, isDirectoryRoot: true)
    }

    /// A stopped run verified two of three clips on SHUTTLE: those bytes are already
    /// there. A destination that finished holds the whole job through `heldBytes`, and
    /// one that verified nothing gets no credit.
    func test_partialHeld_countsOnlyVerifiedFilesOfUnfinishedDestinations() {
        let plan = RunPlan(files: [plannedFile("A.MP4", 2 * gb), plannedFile("B.MP4", 2 * gb),
                                   plannedFile("C.MP4", 1 * gb)])
        var stopped = DestResult(destinationPath: "/Volumes/SHUTTLE/t6b", displayName: "SHUTTLE")
        stopped.verifiedSourcePaths = ["/Volumes/CARD/CLIPS/A.MP4", "/Volumes/CARD/CLIPS/B.MP4"]
        var done = DestResult(destinationPath: "/Volumes/OTHER/t6b", displayName: "OTHER")
        done.success = true
        done.verifiedSourcePaths = Set(plan.files.map(\.sourcePath))
        let empty = DestResult(destinationPath: "/Volumes/EMPTY/t6b", displayName: "EMPTY")

        let held = DestinationSpaceCheck.partialHeld([stopped, done, empty], plan: plan)

        XCTAssertEqual(held, ["/Volumes/SHUTTLE/t6b": 4 * gb])
    }

    /// Field report: 4.92 GB card, Stop after 3.15 GB, 3.2 GB free: the next Run
    /// warned "Insufficient Space, needed 4.92 GB". Only the missing part is needed.
    func test_stoppedRun_partialCredit_noShortfall() {
        let result = DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/SHUTTLE_B/t6b"],
            requiredBytes: 4_920_000_000,
            probe: probe(["/Volumes/SHUTTLE_B/t6b": .init(volumeKey: "/Volumes/SHUTTLE_B",
                                                          available: 3_200_000_000,
                                                          writableNow: 3_200_000_000)]),
            held: ["/Volumes/SHUTTLE_B/t6b": 3_154_000_000])
        XCTAssertEqual(result, [])
    }

    // MARK: - Catalog credit (survives a relaunch)

    private let shuttleUUID = "UUID-SHUTTLE-C"
    private let cardKeys = ["C0003.MP4|1577058304|100", "C0004.MP4|1577058304|200"]

    private func roll(keys: [String], folder: String, uuid: String? = "UUID-SHUTTLE-C",
                      verified: Bool = true, kind: SourceMediaKind = .camera) -> CatalogRoll {
        CatalogRoll(configId: UUID(), projectName: "QA T6B", shootDay: "2026-12-11",
                    rollName: "QA_CARD8", mediaKind: kind, sourceVolumeUUID: nil,
                    sourcePath: "/Volumes/QA_CARD8", firstBackedUp: Date(), files: [],
                    copies: [CatalogCopy(destVolumeUUID: uuid, destVolumeName: "SHUTTLE_C",
                                         rollFolderPath: folder, verified: verified, date: Date())],
                    clipKeys: keys)
    }

    private func credit(_ rolls: [CatalogRoll], keys: [String]? = nil, kind: SourceMediaKind = .camera,
                        existing: Set<String> = ["/Volumes/SHUTTLE_C/t6b/QA_CARD8"]) -> [String: Int64] {
        DestinationSpaceCheck.catalogHeld(
            cards: [.init(path: "/Volumes/QA_CARD8", bytes: 4_920_000_000,
                          clipKeys: keys ?? cardKeys, mediaKind: kind)],
            destinations: ["/Volumes/SHUTTLE_C/t6b", "/Volumes/SHUTTLE_C/t22"],
            rolls: rolls,
            volumeUUID: { $0.hasPrefix("/Volumes/SHUTTLE_C") ? self.shuttleUUID : nil },
            folderExists: { existing.contains($0) })
    }

    /// Field report 2026-12-11: after a relaunch, the bar asked for the whole 4.92 GB
    /// card on SHUTTLE_C although it was already there, verified. The catalog knows it.
    func test_catalogHeld_sameCardVerifiedInThisFolder_creditsTheCard() {
        XCTAssertEqual(credit([roll(keys: cardKeys, folder: "/Volumes/SHUTTLE_C/t6b/QA_CARD8")]),
                       ["/Volumes/SHUTTLE_C/t6b": 4_920_000_000])
    }

    /// The next day's card on the same movie and drive must still be warned about.
    func test_catalogHeld_otherCardOrGrownCard_noCredit() {
        let r = roll(keys: cardKeys, folder: "/Volumes/SHUTTLE_C/t6b/QA_CARD8")
        XCTAssertEqual(credit([r], keys: ["C0001.MP4|1577058304|900"]), [:])
        XCTAssertEqual(credit([r], keys: cardKeys + ["C0005.MP4|1350041600|300"]), [:])
        XCTAssertEqual(credit([r], keys: []), [:])
    }

    func test_catalogHeld_otherFolderOrDriveOrUnverifiedOrDeleted_noCredit() {
        // Same drive, another destination folder (t22 holds its own copy).
        XCTAssertEqual(credit([roll(keys: cardKeys, folder: "/Volumes/SHUTTLE_C/t22/QA_CARD8")],
                              existing: ["/Volumes/SHUTTLE_C/t22/QA_CARD8"]),
                       ["/Volumes/SHUTTLE_C/t22": 4_920_000_000])
        XCTAssertEqual(credit([roll(keys: cardKeys, folder: "/Volumes/SHUTTLE_C/t6bis/QA_CARD8")],
                              existing: ["/Volumes/SHUTTLE_C/t6bis/QA_CARD8"]), [:])
        // Another drive mounted under the same name.
        XCTAssertEqual(credit([roll(keys: cardKeys, folder: "/Volumes/SHUTTLE_C/t6b/QA_CARD8",
                                    uuid: "UUID-OTHER")]), [:])
        XCTAssertEqual(credit([roll(keys: cardKeys, folder: "/Volumes/SHUTTLE_C/t6b/QA_CARD8",
                                    verified: false)]), [:])
        // Roll folder deleted since.
        XCTAssertEqual(credit([roll(keys: cardKeys, folder: "/Volumes/SHUTTLE_C/t6b/QA_CARD8")],
                              existing: []), [:])
        // Sound roll of the same clips is not this camera card.
        XCTAssertEqual(credit([roll(keys: cardKeys, folder: "/Volumes/SHUTTLE_C/t6b/QA_CARD8",
                                    kind: .sound)]), [:])
    }

    func test_mergingHeld_keepsTheLargerCreditPerDestination() {
        XCTAssertEqual(DestinationSpaceCheck.mergingHeld(["/a": 3, "/b": 9], ["/a": 5, "/c": 1]),
                       ["/a": 5, "/b": 9, "/c": 1])
    }

    /// QA 2026-12-11: during a resume the bar must split the drive into used by
    /// others · this job already there (solid) · still to copy (striped) · left.
    func test_capacityInfo_splitsAlreadyThereFromToCopy() {
        let gb: Int64 = 1_000_000_000
        let info = DriveCapacityInfo(requiredBytes: 419_000_000, available: 1_830_000_000,
                                     total: 8_250_000_000, heldBytes: 4_510_000_000)
        XCTAssertEqual(info.heldBytes, 4_510_000_000)
        XCTAssertEqual(info.toCopyBytes, 419_000_000)
        XCTAssertEqual(info.usedOtherBytes, 8_250_000_000 - 1_830_000_000 - 4_510_000_000)
        XCTAssertEqual(info.freeAfterBytes, 1_830_000_000 - 419_000_000)
        XCTAssertFalse(info.notEnoughSpace)

        let stored = DriveCapacityInfo(requiredBytes: 4 * gb, available: 2 * gb, total: 8 * gb,
                                       treatBackupAsUsed: true)
        XCTAssertEqual(stored.heldBytes, 4 * gb)
        XCTAssertEqual(stored.toCopyBytes, 0)
        XCTAssertEqual(stored.freeAfterBytes, 2 * gb)
        XCTAssertFalse(stored.notEnoughSpace)

        let tooBig = DriveCapacityInfo(requiredBytes: 3 * gb, available: 2 * gb, total: 8 * gb,
                                       heldBytes: 1 * gb)
        XCTAssertTrue(tooBig.notEnoughSpace)
    }

    // MARK: - Credit from the checksum list on the drive (QA 2026-12-14)

    private func tempDir(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("space-manifest-\(UUID().uuidString)").appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return url
    }

    private func writeClip(_ dir: URL, _ name: String, bytes: Int) throws {
        var data = [UInt8](repeating: 0, count: bytes)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        try Data(data).write(to: dir.appendingPathComponent(name))
    }

    private func countedSize(_ url: URL) throws -> Int64 {
        let v = try url.resourceValues(forKeys: [.fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
        return max(Int64(v.fileSize ?? 0), Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0))
    }

    /// A finished backup (sealed ASC MHL on the drive), FilmCan relaunched, one new
    /// clip on the card: only the new clip is needed, so a drive with room for it
    /// but not for the whole card is not short of space.
    private func backedUpCardPlusNewClip() async throws -> (card: URL, dest: URL, old: Int64, new: Int64) {
        let card = try tempDir("CLIPS")
        let dest = try tempDir("SHUTTLE_A")
        for name in ["C001.mov", "C002.mov", "C003.mov"] { try writeClip(card, name, bytes: 300_000) }
        let cfg = FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "SHUTTLE_A",
                                             verifyMode: .fast, requiresFullFsync: false, chunkSize: nil)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        let first = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(first.first?.success, true)
        let old = try ["C001.mov", "C002.mov", "C003.mov"]
            .reduce(Int64(0)) { $0 + (try countedSize(card.appendingPathComponent($1))) }
        try writeClip(card, "C004.mov", bytes: 120_000)
        let new = try countedSize(card.appendingPathComponent("C004.mov"))
        return (card, dest, old, new)
    }

    func test_manifestHeld_finishedBackupPlusNewClip_needsOnlyTheNewClip() async throws {
        let (card, dest, old, new) = try await backedUpCardPlusNewClip()

        let held = DestinationSpaceCheck.manifestHeld(
            sources: [card.path], destinations: [dest.path], placement: .init())
        XCTAssertEqual(held[dest.path], old, "the three backed-up clips are already on the drive")

        let (required, _, _, _, _) = PreviewCalculator.calculateTotalsAndSizes(for: [card.path], bypassCache: true)
        XCTAssertEqual(required, old + new)
        // Room for the new clip, not for the whole card.
        let small = DestinationSpaceCheck.Probe(volumeKey: dest.path, available: new + 10_000,
                                                writableNow: new + 10_000)
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: [dest.path], requiredBytes: required, probe: { _ in small }, held: held), [])
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: [dest.path], requiredBytes: required, probe: { _ in small }).count, 1,
            "without the credit the same drive is reported short (the bug)")
        // A drive too small even for the new clip: needed is the new clip alone.
        let tiny = DestinationSpaceCheck.Probe(volumeKey: dest.path, available: 1, writableNow: 1)
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: [dest.path], requiredBytes: required, probe: { _ in tiny }, held: held)
            .first?.needed, new)

        // The engine agrees: it copies only the new clip.
        let cfg = FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "SHUTTLE_A",
                                             verifyMode: .fast, requiresFullFsync: false, chunkSize: nil)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        let second = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(second.first?.filesTransferred, 1)
        XCTAssertEqual(second.first?.filesSkipped, 3)
    }

    func test_manifestHeld_noCreditWithoutProof() async throws {
        let (card, dest, old, _) = try await backedUpCardPlusNewClip()
        let fm = FileManager.default
        let roll = dest.appendingPathComponent("CLIPS")
        func credit() -> Int64 {
            DestinationSpaceCheck.manifestHeld(
                sources: [card.path], destinations: [dest.path], placement: .init())[dest.path] ?? 0
        }
        XCTAssertEqual(credit(), old)

        // A clip missing at the destination is not credited.
        try fm.removeItem(at: roll.appendingPathComponent("C001.mov"))
        XCTAssertLessThan(credit(), old)

        // A truncated copy is not credited either.
        try Data(count: 10).write(to: roll.appendingPathComponent("C002.mov"))
        let c002 = try countedSize(card.appendingPathComponent("C002.mov"))
        XCTAssertEqual(credit(), old - c002 - (try countedSize(card.appendingPathComponent("C001.mov"))))

        // Another roll folder (a dated template this run resolves elsewhere): nothing.
        var preset = OrganizationPreset()
        preset.useFolderTemplate = true
        preset.folderTemplate = "{date}"
        XCTAssertNil(DestinationSpaceCheck.manifestHeld(
            sources: [card.path], destinations: [dest.path],
            placement: .init(preset: preset))[dest.path])

        // An unreadable checksum list proves nothing.
        let ascmhl = roll.appendingPathComponent("ascmhl")
        for name in try fm.contentsOfDirectory(atPath: ascmhl.path) where name.hasSuffix(".mhl") {
            try Data("not xml".utf8).write(to: ascmhl.appendingPathComponent(name))
        }
        XCTAssertEqual(credit(), 0)
    }
}
