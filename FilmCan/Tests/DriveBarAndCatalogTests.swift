import XCTest
@testable import FilmCan

/// The space bars say what the next run will write; the Catalog says what is still there.
@MainActor
final class DriveBarAndCatalogTests: XCTestCase {
    private var tmp: URL!
    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("bars-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    // MARK: Bars

    func test_driveTooSmall_saysWhatIsNeeded_notWhatFits() {
        let info = DriveCapacityInfo(requiredBytes: 5_000, available: 400, total: 10_000)
        XCTAssertEqual(info.neededBytes, 5_000)
        XCTAssertEqual(info.toCopyBytes, 400)
        XCTAssertTrue(info.notEnoughSpace)
    }

    func test_twoFoldersOnOneDrive_countTwoCopies() {
        let need = DestinationSpaceCheck.DriveNeed(requiredBytes: 100, held: [0, 30])
        XCTAssertEqual(need.toCopy, 170)
        XCTAssertEqual(need.held, 30)
        XCTAssertEqual(DestinationSpaceCheck.DriveNeed(requiredBytes: 100, held: [500]).toCopy, 0)
    }

    func test_fullDrive_isFull_notUnknown() {
        XCTAssertTrue(DriveUtilities.isFull(size: 1_000, free: 0))
        XCTAssertFalse(DriveUtilities.isFull(size: 0, free: 0))
        XCTAssertFalse(DriveUtilities.isFull(size: nil, free: 0))
        XCTAssertTrue(DriveCapacityInfo(requiredBytes: 10, available: 0, total: 1_000).notEnoughSpace)
    }

    func test_checksumListReadNow_winsOverWhatWasRemembered() {
        XCTAssertEqual(DestinationSpaceCheck.credit(manifest: [:], partial: ["/d": 5], catalog: ["/d": 9]), [:])
        XCTAssertEqual(DestinationSpaceCheck.credit(manifest: nil, partial: ["/d": 5], catalog: ["/d": 9]), ["/d": 9])
    }

    private func copy(_ folder: String, uuid: String? = "U", missing: [String]? = nil) -> CatalogCopy {
        var c = CatalogCopy(destVolumeUUID: uuid, destVolumeName: "BK", rollFolderPath: folder, verified: true, date: Date(timeIntervalSince1970: 1))
        c.missingFiles = missing
        return c
    }
    private func roll(_ copies: [CatalogCopy], files: [String] = ["C1.mov"], project: String = "Film", id: UUID? = nil) -> CatalogRoll {
        CatalogRoll(configId: id, projectName: project, shootDay: "1", rollName: "A001", mediaKind: .camera,
                    sourceVolumeUUID: "CARD", sourcePath: "/Volumes/A001", firstBackedUp: Date(timeIntervalSince1970: 1),
                    files: files.map { CatalogFile(relPath: $0, size: 10) }, copies: copies, clipKeys: ["C1.mov|10|1"])
    }
    private func held(_ copy: CatalogCopy, planned: String? = nil) -> [String: Int64] {
        DestinationSpaceCheck.catalogHeld(
            cards: [.init(path: "/Volumes/A001", bytes: 10, clipKeys: ["C1.mov|10|1"], mediaKind: .camera)],
            destinations: ["/Volumes/BK"], rolls: [roll([copy])], volumeUUID: { _ in "U" }, folderExists: { _ in true },
            plannedFolder: planned.map { p in { _, _ in p } })
    }

    func test_catalogCredit_onlyForAWholeCopy_inTheFolderOfTheNextRun() {
        let folder = "/Volumes/BK/Day01/A001"
        XCTAssertEqual(held(copy(folder), planned: folder), ["/Volumes/BK": 10])
        XCTAssertEqual(held(copy(folder), planned: "/Volumes/BK/Day02/A001"), [:])
        XCTAssertEqual(held(copy(folder, missing: ["C1.mov"]), planned: folder), [:])
    }

    // MARK: Copies gone from a drive

    func test_erasedCopy_isSeen_noLongerCounts_andComesBack() async throws {
        let uuid = try XCTUnwrap(MediaCatalogStore.volumeInfo(for: tmp.path).uuid)
        let folder = tmp.appendingPathComponent("A001")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let clip = folder.appendingPathComponent("C1.mov")
        try Data(count: 10).write(to: clip)
        let store = MediaCatalogStore(fileURL: tmp.appendingPathComponent("catalog.json"))
        store.merge(roll([copy(folder.path, uuid: uuid), copy("/Volumes/AWAY/A001", uuid: "AWAY")]))

        await store.checkCopies()
        XCTAssertEqual(store.rolls[0].verifiedDriveCount, 2)
        try FileManager.default.removeItem(at: clip)
        await store.checkCopies()
        XCTAssertEqual(store.rolls[0].copies.map(\.erased), [true, nil], "nothing is said of a drive that is away")
        XCTAssertEqual(store.rolls[0].coverage, .single)
        XCTAssertEqual(store.earlierCopies(ofClipKeys: ["C1.mov|10|1"], mediaKind: .camera).first?.roll.copies.count, 1)
        XCTAssertEqual(MediaCatalogStore(fileURL: tmp.appendingPathComponent("catalog.json")).rolls[0].copies[0].erased, true)
        try Data(count: 10).write(to: clip)
        await store.checkCopies()
        XCTAssertNil(store.rolls[0].copies[0].erased)
    }

    func test_warning_saysThatADriveLacksFiles() throws {
        let hit = CatalogEarlierCopy(roll: roll([copy("/Volumes/BK/A001", missing: ["C1.mov"])]), matchingClips: 1, cardClips: 1)
        let text = try XCTUnwrap(EarlierCopyWarning.message(for: [.init(plannedName: "B001", earlier: [hit])], formatDate: { _ in "today" }))
        XCTAssertTrue(text.contains(LF("%@, some files missing", "BK")), text)
    }

    // MARK: Quick Copy without a movie

    func test_sameCardByTwoQuickCopies_isOneRoll() {
        let old = [roll([copy("/Volumes/BK/A001")], project: "Quick Copy", id: UUID()),
                   roll([copy("/Volumes/B2/A001", uuid: "V")], project: "Quick Copy", id: UUID())]
        let merged = MediaCatalog.mergingSameCards(MediaCatalogStore.groupingLegacyQuickCopy(old))
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].copies.count, 2)
    }

    func test_onlyAQuickCopyWithoutAMovie_isFiledUnderNone() {
        let quick = QuickCopyFormModel(items: []).makeConfiguration()
        XCTAssertTrue(TransferViewModel.isWithoutMovie(quick, recordAs: nil))
        XCTAssertFalse(TransferViewModel.isWithoutMovie(quick, recordAs: (UUID(), "Film")))
        XCTAssertFalse(TransferViewModel.isWithoutMovie(BackupConfiguration(), recordAs: nil))
    }

    func test_historyWithoutAMovie_isListed_andClearedAlone() {
        let storage = ConfigurationStorage(baseDirectory: tmp)
        var movie = BackupConfiguration(); movie.name = "Film"
        storage.add(movie)
        func entry(_ id: UUID?) -> TransferHistoryEntry {
            InterruptedRunJournal.entry(for: .init(configId: id, configName: "x", startedAt: Date(), sources: [], destinations: ["/d"],
                                                   options: TransferOptionsSnapshot(config: movie, presetName: nil)))
        }
        storage.appendHistory(entry(movie.id), retentionLimit: 10)
        storage.appendHistory(entry(UUID()), retentionLimit: 10)
        XCTAssertEqual(storage.historyWithoutMovie.count, 1)
        storage.clearHistoryWithoutMovie()
        XCTAssertEqual(storage.transferHistory.map(\.configId), [movie.id])
    }

    // MARK: Windows and lists

    func test_filmCanStaysOpen_whileAnotherWindowIsOpen() {
        func quits(_ open: Bool) -> Bool {
            QuickCopyCoordinator.shouldQuit(launchedForQuickCopy: true, hasSessions: false, transfersActive: false,
                                            reportsRunning: 0, otherWindowOpen: open)
        }
        XCTAssertTrue(quits(false))
        XCTAssertFalse(quits(true))
    }

    func test_unpluggedDrive_isRemembered_aDeletedFolderIsNot() {
        XCTAssertTrue(QuickCopySession.isWorthKeeping("/Volumes/NOT_THERE_\(UUID().uuidString)/x"))
        XCTAssertTrue(QuickCopySession.isWorthKeeping(tmp.path))
        XCTAssertFalse(QuickCopySession.isWorthKeeping(tmp.appendingPathComponent("deleted").path))
    }

    func test_driveAddedDuringACopy_isMarkedForTheNextOne() {
        XCTAssertTrue(RunSubtitle.joinsNextCopy(["/a", "/b"], running: ["/a"]))
        XCTAssertFalse(RunSubtitle.joinsNextCopy(["/a"], running: ["/a"]))
        XCTAssertFalse(RunSubtitle.joinsNextCopy(["/b"], running: []))
    }
}
