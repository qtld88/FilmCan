import XCTest
@testable import FilmCan

final class MediaCatalogTests: XCTestCase {

    private func copy(_ uuid: String?, name: String = "SSD", path: String? = nil,
                      verified: Bool = true, date: Date = Date()) -> CatalogCopy {
        CatalogCopy(destVolumeUUID: uuid, destVolumeName: name,
                    rollFolderPath: path ?? "/Volumes/\(uuid ?? name)/A001",
                    verified: verified, date: date)
    }

    private func roll(copies: [CatalogCopy], files: [CatalogFile] = [],
                      rollName: String = "A001", sourceUUID: String? = "SRC") -> CatalogRoll {
        CatalogRoll(configId: nil, projectName: "Proj", shootDay: "Day 1", rollName: rollName,
                    mediaKind: .camera, sourceVolumeUUID: sourceUUID, sourcePath: "/Volumes/CARD",
                    firstBackedUp: Date(timeIntervalSince1970: 1_000), files: files, copies: copies)
    }

    func test_coverage_twoDistinctUUIDs_isSafe() {
        let r = roll(copies: [copy("A"), copy("B")])
        XCTAssertEqual(r.coverage, .safe(drives: 2))
    }

    func test_coverage_sameUUIDTwice_isSingle() {
        let r = roll(copies: [copy("A", path: "/Volumes/X/A001"), copy("A", path: "/Volumes/X/B/A001")])
        XCTAssertEqual(r.coverage, .single)
    }

    func test_coverage_twoDrivesBothNamedUntitled_differentUUIDs_isSafe() {
        let r = roll(copies: [copy("A", name: "Untitled"), copy("B", name: "Untitled")])
        XCTAssertEqual(r.coverage, .safe(drives: 2))
    }

    func test_coverage_unverifiedCopyDoesNotCount() {
        let r = roll(copies: [copy("A"), copy("B", verified: false)])
        XCTAssertEqual(r.coverage, .single)
    }

    func test_merge_sameIdentity_upsertsCopyByDrive() {
        let first = roll(copies: [copy("A")])
        var merged = MediaCatalog.merge(first, into: [])
        merged = MediaCatalog.merge(roll(copies: [copy("B")]), into: merged)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].copies.count, 2)

        let later = Date(timeIntervalSince1970: 9_999)
        merged = MediaCatalog.merge(roll(copies: [copy("B", date: later)]), into: merged)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].copies.count, 2)
        XCTAssertEqual(merged[0].copies.first { $0.destVolumeUUID == "B" }?.date, later)
    }

    private func clip(_ name: String, _ megabytes: Int64 = 20) -> CatalogFile {
        CatalogFile(relPath: "Clips/\(name)", size: megabytes << 20)
    }

    /// HIS-01: new clips copied to A only. B keeps its copy but no longer covers the roll.
    func test_merge_newClipOnOneDrive_isNotSafe() {
        let c1 = clip("C0001.MOV"), c2 = clip("C0002.MOV", 30)
        var merged = MediaCatalog.merge(roll(copies: [copy("A"), copy("B")], files: [c1]), into: [])
        XCTAssertEqual(merged[0].coverage, .safe(drives: 2))
        merged = MediaCatalog.merge(roll(copies: [copy("A")], files: [c1, c2]), into: merged)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].coverage, .single)
        XCTAssertEqual(merged[0].copies.first { $0.destVolumeUUID == "B" }?.missingFiles, [c2.relPath])
        XCTAssertNil(merged[0].copies.first { $0.destVolumeUUID == "A" }?.missingFiles)
        // The search for the new clip names A alone, the old one still names both.
        XCTAssertEqual(MediaCatalog.search("C0002", in: merged)[0].copies.map(\.destVolumeUUID), ["A"])
        XCTAssertEqual(MediaCatalog.search("C0001", in: merged)[0].copies.count, 2)

        // B catches up: safe again.
        merged = MediaCatalog.merge(roll(copies: [copy("B")], files: [c1, c2]), into: merged)
        XCTAssertEqual(merged[0].coverage, .safe(drives: 2))
    }

    /// A card formatted and refilled under the same names: B holds the earlier clips only.
    func test_merge_sameNamesOtherSizes_isNotSafe() {
        var merged = MediaCatalog.merge(roll(copies: [copy("A"), copy("B")], files: [clip("C0001.MOV")]), into: [])
        merged = MediaCatalog.merge(roll(copies: [copy("A")], files: [clip("C0001.MOV", 25)]), into: merged)
        XCTAssertEqual(merged[0].coverage, .single)
    }

    /// The same card copied to two drives in two runs, under two names: safe.
    func test_merge_sameClipsOtherFileNames_staysSafe() {
        let keys = ["C0001.MOV|\(20 << 20)|1000", "C0002.MOV|\(30 << 20)|2000"]
        var first = roll(copies: [copy("A")], files: [clip("C0001.MOV"), clip("C0002.MOV", 30)])
        first.clipKeys = keys
        var second = roll(copies: [copy("B")],
                          files: [clip("A001_C0001.MOV"), clip("A001_C0002.MOV", 30)], rollName: "A001_x")
        second.clipKeys = keys
        let merged = MediaCatalog.merge(second, into: MediaCatalog.merge(first, into: []))
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].coverage, .safe(drives: 2))
    }

    /// The clip keys follow the card, so its newest clips are recognised later.
    func test_merge_clipKeysTakeTheNewClips() {
        var first = roll(copies: [copy("A")], files: [clip("C0001.MOV")])
        first.clipKeys = ["C0001.MOV|\(20 << 20)|1000"]
        var second = roll(copies: [copy("A")], files: [clip("C0001.MOV"), clip("C0002.MOV", 30)])
        second.clipKeys = ["C0001.MOV|\(20 << 20)|1000", "C0002.MOV|\(30 << 20)|2000"]
        let merged = MediaCatalog.merge(second, into: MediaCatalog.merge(first, into: []))
        XCTAssertEqual(merged[0].clipKeys, second.clipKeys)
    }

    /// HIS-01 scenario 2: two folders with one name on one shuttle drive are two rolls.
    func test_merge_twoFoldersOfOneDrive_sameName_keepsTwoRolls() {
        var monday = roll(copies: [copy("A"), copy("B")], files: [clip("S1.WAV")], rollName: "SOUND")
        monday.sourcePath = "/Volumes/SSD/D1/SOUND"
        var tuesday = roll(copies: [copy("A")], files: [clip("S2.WAV", 30)], rollName: "SOUND")
        tuesday.sourcePath = "/Volumes/SSD/D2/SOUND"
        let merged = MediaCatalog.merge(tuesday, into: MediaCatalog.merge(monday, into: []))
        XCTAssertEqual(merged.map(\.coverage), [.safe(drives: 2), .single])
    }

    /// The same card mounted under another name stays one roll.
    func test_merge_cardMountedUnderAnotherName_staysOneRoll() {
        let first = roll(copies: [copy("A")])
        var second = roll(copies: [copy("B")])
        second.sourcePath = "/Volumes/CARD 1"
        XCTAssertEqual(MediaCatalog.merge(second, into: MediaCatalog.merge(first, into: [])).count, 1)
    }

    /// HIS-02: like the seal, a source with unreadable items left out is never proven.
    func test_isProven_ignoredUnreadable_isFalse() {
        let file = PlannedSourceFile(sourcePath: "/Volumes/CARD/f1", rootPath: "/Volumes/CARD",
                                     relPath: "f1", size: 1, modified: 0, isDirectoryRoot: true)
        var dr = DestResult(destinationPath: "/Volumes/A", displayName: "A", success: true)
        dr.verifiedSourcePaths = [file.sourcePath]
        XCTAssertTrue(MediaCatalogStore.isProven(dr, sourcePath: "/Volumes/CARD", plan: RunPlan(files: [file])))
        XCTAssertFalse(MediaCatalogStore.isProven(
            dr, sourcePath: "/Volumes/CARD",
            plan: RunPlan(files: [file], ignoredUnreadable: ["/Volumes/CARD/BAD"])))
        // Another card's unreadable item says nothing about this one.
        XCTAssertTrue(MediaCatalogStore.isProven(
            dr, sourcePath: "/Volumes/CARD",
            plan: RunPlan(files: [file], ignoredUnreadable: ["/Volumes/CARD 2/BAD"])))
    }

    /// HIS-18: two unverified copies are not "one drive only".
    func test_notes_countUnverifiedApart() {
        let off = roll(copies: [copy("A", verified: false), copy("B", verified: false)])
        XCTAssertEqual(MediaCatalog.notes(for: [off]).count, 1)
        XCTAssertTrue(MediaCatalog.notes(for: [off])[0].hasPrefix("1 roll is not fully verified."))
        let both = MediaCatalog.notes(for: [off, roll(copies: [copy("A")])])
        XCTAssertEqual(both.count, 2)
        XCTAssertTrue(both[0].hasPrefix("1 roll is on one drive only."))
        XCTAssertEqual(MediaCatalog.notes(for: [roll(copies: [copy("A"), copy("B")])]), [])
    }

    func test_merge_differentSourceUUID_sameRollName_keepsTwoRolls() {
        var merged = MediaCatalog.merge(roll(copies: [copy("A")], sourceUUID: "S1"), into: [])
        merged = MediaCatalog.merge(roll(copies: [copy("A")], sourceUUID: "S2"), into: merged)
        XCTAssertEqual(merged.count, 2)
    }

    func test_search_matchesBasenameCaseInsensitive() {
        let r = roll(copies: [copy("A")], files: [
            CatalogFile(relPath: "Clip/C0042.MP4", size: 1),
            CatalogFile(relPath: "Clip/C0043.MP4", size: 1),
        ])
        let hits = MediaCatalog.search("c0042", in: [r])
        XCTAssertEqual(hits.map(\.file.relPath), ["Clip/C0042.MP4"])
    }

    func test_search_emptyQuery_returnsNothing() {
        let r = roll(copies: [copy("A")], files: [CatalogFile(relPath: "C0042.MP4", size: 1)])
        XCTAssertTrue(MediaCatalog.search("  ", in: [r]).isEmpty)
        XCTAssertTrue(MediaCatalog.search("", in: [r]).isEmpty)
    }

    // MARK: - Store

    @MainActor
    func test_store_roundTrip() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("catalog-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = MediaCatalogStore(fileURL: url)
        store.merge(roll(copies: [copy("A")], files: [CatalogFile(relPath: "C0001.MP4", size: 5)]))
        store.save()
        let reloaded = MediaCatalogStore(fileURL: url)
        XCTAssertEqual(reloaded.rolls.count, 1)
        XCTAssertEqual(reloaded.rolls[0].files, [CatalogFile(relPath: "C0001.MP4", size: 5)])
        XCTAssertEqual(reloaded.rolls[0].copies.count, 1)
    }

    @MainActor
    func test_store_corruptFile_startsEmptyAndQuarantines() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("catalog-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("catalog.json")
        try Data("{not json".utf8).write(to: url)
        let store = MediaCatalogStore(fileURL: url)
        XCTAssertTrue(store.rolls.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("catalog.json.corrupt-") })
    }

    @MainActor
    func test_record_fromRealFanOutRun() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("catalog-run-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        let card = tmp.appendingPathComponent("CARD")
        try fm.createDirectory(at: card, withIntermediateDirectories: true)
        for name in ["C0001.bin", "C0002.bin", "C0003.bin"] {
            try Data((0..<8 * 1024).map { _ in UInt8.random(in: 0...255) })
                .write(to: card.appendingPathComponent(name))
        }
        let d1 = tmp.appendingPathComponent("d1"), d2 = tmp.appendingPathComponent("d2")
        try fm.createDirectory(at: d1, withIntermediateDirectories: true)
        try fm.createDirectory(at: d2, withIntermediateDirectories: true)

        let cfg = FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [
                DestWriter.Config(destPath: d1.path, displayName: "D1",
                                  verifyMode: .paranoid, requiresFullFsync: false, chunkSize: 32768),
                DestWriter.Config(destPath: d2.path, displayName: "D2",
                                  verifyMode: .paranoid, requiresFullFsync: false, chunkSize: 32768)
            ],
            verifyMode: .paranoid, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        let copier = FanOutCopier(config: cfg)
        let destResults = try await copier.run()
        let plan = await copier.runPlan

        let now = Date()
        var fanOut = TransferResult(configurationName: "Proj", destination: d1.path,
                                    startTime: now, endTime: now, success: true)
        fanOut.destinationResults = destResults
        let vm = TransferViewModel()
        let exploded = vm.explodeFanOutResult(fanOut, configName: "Proj")

        let url = tmp.appendingPathComponent("catalog.json")
        let store = MediaCatalogStore(fileURL: url)
        var config = BackupConfiguration()
        config.name = "Proj"
        await store.record(config: config, sources: [card.path], results: exploded, runDate: now, plan: plan)

        XCTAssertEqual(store.rolls.count, 1)
        XCTAssertEqual(store.rolls[0].files.count, 3)
        XCTAssertEqual(store.rolls[0].copies.count, 2)
        XCTAssertEqual(store.rolls[0].rollName, "CARD")
        // Both temp dests live on one disk, so they count as a single drive: expected.
        XCTAssertEqual(store.rolls[0].coverage, .single)
        XCTAssertEqual(MediaCatalogStore(fileURL: url).rolls.count, 1)
    }

    /// A drive pulled out has no identifier when its failure is recorded: once back and
    /// repaired it is the same drive, listed once (HIS-09).
    func test_HIS09_driveRecordedWhileGone_isListedOnceWhenItIsBack() {
        let folder = "/Volumes/BK2/A001"
        let lost = CatalogCopy(destVolumeUUID: nil, destVolumeName: "BK2", rollFolderPath: folder, verified: false, date: Date())
        let back = CatalogCopy(destVolumeUUID: "U2", destVolumeName: "BK2", rollFolderPath: folder, verified: true, date: Date())
        var rolls = MediaCatalog.merge(roll(copies: [lost]), into: [])
        rolls = MediaCatalog.merge(roll(copies: [back]), into: rolls)
        XCTAssertEqual(rolls.first?.copies.map(\.destVolumeUUID), ["U2"])
        // A verified copy on a share without identifier is another place: it stays.
        var share = lost; share.verified = true
        rolls = MediaCatalog.merge(roll(copies: [back]), into: MediaCatalog.merge(roll(copies: [share]), into: []))
        XCTAssertEqual(rolls.first?.copies.count, 2)
    }
}
