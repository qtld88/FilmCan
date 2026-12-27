import XCTest
@testable import FilmCan

/// Audit 2026-12-22, lot 2: what History keeps of a run, "Check data", "Verify data",
/// Retry, "New Movie from These Settings" and the text logs.
@MainActor
final class AuditHistoryTests: XCTestCase {

    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        tmp = fm.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? fm.removeItem(at: tmp) }

    // MARK: Helpers

    private func makeDir(_ name: String) throws -> URL {
        let url = tmp.appendingPathComponent(name)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeCard(_ name: String, files: [String] = ["C0001.MOV", "C0002.MOV"]) throws -> URL {
        let card = try makeDir(name)
        for file in files {
            try Data((0..<16 * 1024).map { _ in UInt8.random(in: 0...255) }).write(to: card.appendingPathComponent(file))
        }
        return card
    }

    private func run(_ cards: [URL], to dest: URL, lists: HashListStyle = .ascMHL) async throws -> (TransferResult, RunPlan?) {
        var cfg = FanOutCopier.Configuration(
            sources: cards.map(\.path),
            destinations: [DestWriter.Config(destPath: dest.path, displayName: dest.lastPathComponent,
                                             verifyMode: .paranoid, requiresFullFsync: false, chunkSize: 32 * 1024)],
            verifyMode: .paranoid, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg.hashListStyle = lists
        let copier = FanOutCopier(config: cfg)
        let results = try await copier.run()
        var fan = TransferResult(configurationName: "Movie", destination: dest.path,
                                 startTime: Date(), endTime: Date(), success: results[0].success)
        fan.destinationResults = results
        let exploded = TransferViewModel(isBackgroundWorker: true).explodeFanOutResult(fan, configName: "Movie")
        return (exploded[0], await copier.runPlan)
    }

    private func entry(_ record: TransferResultRecord, sources: [String],
                       context: RunContext? = nil) -> TransferHistoryEntry {
        TransferHistoryEntry(
            configId: UUID(), configName: "Movie", startedAt: record.startTime, endedAt: Date(),
            success: record.success, sources: sources, destinations: [record.destination], results: [record],
            options: TransferOptionsSnapshot(config: BackupConfiguration(), presetName: nil),
            hashListPath: record.hashListPath, hashRoots: record.hashRoots, runContext: context)
    }

    // MARK: HIS-06, "Check data" reads every card

    func test_checkData_readsTheListOfEveryCard() async throws {
        let a = try makeCard("A001"), b = try makeCard("B001"), dest = try makeDir("SSD")
        let (result, _) = try await run([a, b], to: dest)
        let record = TransferResultRecord(from: result)
        XCTAssertEqual(record.hashListPaths.count, 2)

        let clean = HistoryDataCheck.run(entry: entry(record, sources: [a.path, b.path]), result: record)
        XCTAssertEqual(clean.total, 4)
        XCTAssertTrue(clean.isConfirmed)

        try fm.removeItem(at: dest.appendingPathComponent("B001/C0002.MOV"))
        let damaged = HistoryDataCheck.run(entry: entry(record, sources: [a.path, b.path]), result: record)
        XCTAssertEqual(damaged.missing, 1)
        XCTAssertFalse(damaged.isConfirmed)
    }

    func test_checkData_simpleHiddenLists_findTheirOwnFolder() async throws {
        let a = try makeCard("A001"), b = try makeCard("B001"), dest = try makeDir("SSD")
        let (result, _) = try await run([a, b], to: dest, lists: .simpleHidden)
        let record = TransferResultRecord(from: result)
        XCTAssertEqual(record.hashListPaths.count, 2)
        let check = HistoryDataCheck.run(entry: entry(record, sources: [a.path, b.path]), result: record)
        XCTAssertEqual(check.total, 4)
        XCTAssertEqual(check.missing, 0)
        XCTAssertTrue(check.isConfirmed)
    }

    func test_checkData_ofAFailedBackup_isNeverConfirmed() async throws {
        let a = try makeCard("A001"), dest = try makeDir("SSD")
        let (result, _) = try await run([a], to: dest)
        var record = TransferResultRecord(from: result)
        record.success = false
        let check = HistoryDataCheck.run(entry: entry(record, sources: [a.path]), result: record)
        XCTAssertTrue(check.filesMatch)
        XCTAssertFalse(check.isConfirmed)
        XCTAssertTrue(check.lines.contains { $0.contains("did not finish on SSD") }, "\(check.lines)")
    }

    func test_checkData_unreadableList_isSaidAndNotConfirmed() async throws {
        let a = try makeCard("A001"), b = try makeCard("B001"), dest = try makeDir("SSD")
        let (result, _) = try await run([a, b], to: dest)
        let record = TransferResultRecord(from: result)
        try fm.removeItem(at: dest.appendingPathComponent("B001/ascmhl"))
        let check = HistoryDataCheck.run(entry: entry(record, sources: [a.path, b.path]), result: record)
        XCTAssertEqual(check.total, 2)
        XCTAssertEqual(check.unreadable, ["B001"])
        XCTAssertFalse(check.isConfirmed)
    }

    func test_checkData_olderEntryOfSeveralCards_saysOnlyOneWasChecked() async throws {
        let a = try makeCard("A001"), b = try makeCard("B001"), dest = try makeDir("SSD")
        let (result, _) = try await run([a, b], to: dest)
        var record = TransferResultRecord(from: result)
        record.hashListPaths = []
        let check = HistoryDataCheck.run(entry: entry(record, sources: [a.path, b.path]), result: record)
        XCTAssertEqual(check.total, 2)
        XCTAssertNotNil(check.onlyCard)
        XCTAssertTrue(check.lines.contains { $0.contains("Only \(check.onlyCard ?? "?") was checked") })
    }

    // MARK: History file

    func test_historyRecord_newFieldsRoundTrip_andOldEntriesStillOpen() throws {
        var record = TransferResultRecord(from: TransferResult(
            configurationName: "Movie", destination: "/Volumes/SSD", startTime: Date(), success: true))
        record.hashListPaths = ["/a.mhl", "/b.mhl"]
        record.repairedAt = Date(timeIntervalSince1970: 1_000)
        let data = try JSONEncoder().encode(record)
        let back = try JSONDecoder().decode(TransferResultRecord.self, from: data)
        XCTAssertEqual(back.hashListPaths, record.hashListPaths)
        XCTAssertEqual(back.repairedAt, record.repairedAt)

        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["hashListPaths"] = nil
        old["repairedAt"] = nil
        let opened = try JSONDecoder().decode(
            TransferResultRecord.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(opened.hashListPaths, [])
        XCTAssertNil(opened.repairedAt)
    }

    /// Retry completed the drive: the line and the entry stop saying "failed".
    func test_recordRepair_turnsTheEntryGreen_andSaysWhen() throws {
        let storage = ConfigurationStorage(baseDirectory: tmp)
        let start = Date()
        var failed = TransferResultRecord(from: TransferResult(
            configurationName: "Movie", destination: "/Volumes/B", startTime: start, success: false))
        failed.errorMessage = "Drive disconnected"
        failed.filesSkipped = 1
        var saved = entry(failed, sources: ["/Volumes/A001"])
        saved.results.insert(TransferResultRecord(from: TransferResult(
            configurationName: "Movie", destination: "/Volumes/A", startTime: start, success: true)), at: 0)
        storage.appendHistory(saved, retentionLimit: 10)

        storage.recordRepair(destination: "/Volumes/B", startTime: start, filesHeld: 5, hashListPaths: ["/x.mhl"], verified: true)

        let line = try XCTUnwrap(ConfigurationStorage(baseDirectory: tmp).transferHistory.first?.results.last)
        XCTAssertTrue(line.success)
        XCTAssertNil(line.errorMessage)
        XCTAssertNotNil(line.repairedAt)
        XCTAssertTrue(line.wasVerified)
        XCTAssertEqual(line.filesTransferred, 4)
        XCTAssertEqual(line.hashListPaths, ["/x.mhl"])
        XCTAssertEqual(storage.transferHistory.first?.success, true)
    }

    func test_recordRepair_dropsTheWarningTheRepairAnswered() throws {
        let storage = ConfigurationStorage(baseDirectory: tmp)
        let start = Date()
        let kept = try XCTUnwrap(TransferViewModel.keptUnverifiedWarning(["a.mov"]))
        var failed = TransferResultRecord(from: TransferResult(
            configurationName: "Movie", destination: "/Volumes/B", startTime: start, success: false))
        failed.warningMessage = kept + " Another note."
        storage.appendHistory(entry(failed, sources: ["/Volumes/A001"]), retentionLimit: 10)
        storage.recordRepair(destination: "/Volumes/B", startTime: start, filesHeld: 5, hashListPaths: [],
                             verified: true, answeredWarnings: [kept])
        XCTAssertEqual(storage.transferHistory.first?.results.first?.warningMessage, "Another note.")
    }

    func test_recordRepair_anotherDriveStillFailed_keepsTheEntryFailed() {
        let storage = ConfigurationStorage(baseDirectory: tmp)
        let start = Date()
        func line(_ d: String) -> TransferResultRecord {
            TransferResultRecord(from: TransferResult(
                configurationName: "Movie", destination: d, startTime: start, success: false))
        }
        var saved = entry(line("/Volumes/A"), sources: ["/Volumes/A001"])
        saved.results.append(line("/Volumes/B"))
        storage.appendHistory(saved, retentionLimit: 10)
        storage.recordRepair(destination: "/Volumes/B", startTime: start, filesHeld: 2, hashListPaths: [])
        XCTAssertEqual(storage.transferHistory.first?.success, false)
        XCTAssertEqual(storage.transferHistory.first?.results.map(\.success), [false, true])
    }

    // MARK: "New Movie from These Settings"

    func test_recalling_usesTheSettingsOfTheRun_notTodaysMovie() throws {
        var ranWith = OrganizationPreset()
        ranWith.useFolderTemplate = true
        ranWith.folderTemplate = "THEN/{day}"
        var today = ranWith
        today.folderTemplate = "NOW"
        var settings = BackupConfiguration()
        settings.sourcePaths = ["/Volumes/A001"]
        settings.destinationPaths = ["/Volumes/SSD"]
        settings.selectedOrganizationPresetId = ranWith.id
        settings.runRollNames = ["/Volumes/A001": "A007"]
        var context = RunContext(
            organizationPresetId: ranWith.id, cameraFolderTemplate: nil, soundFolderTemplate: nil,
            copyFolderContents: false, sourceMediaKinds: [:], duplicatePolicy: .ask, hashListStyle: .ascMHL)
        context.preset = ranWith
        context.settings = settings
        let record = TransferResultRecord(from: TransferResult(
            configurationName: "Movie", destination: "/Volumes/SSD", startTime: Date(), success: true))
        let saved = try JSONDecoder().decode(
            TransferHistoryEntry.self,
            from: JSONEncoder().encode(entry(record, sources: ["/Volumes/A001"], context: context)))

        let (started, notes) = FilmStarter.recalling(saved, name: "Movie 2", presets: [today])
        XCTAssertEqual(notes, [])
        XCTAssertEqual(started.preset?.folderTemplate, "THEN/{day}")
        XCTAssertEqual(started.preset?.ownerFilmId, started.config.id)
        XCTAssertEqual(started.config.selectedOrganizationPresetId, started.preset?.id)
        XCTAssertNotEqual(started.preset?.id, ranWith.id)
        XCTAssertNotEqual(started.config.id, settings.id)
        XCTAssertEqual(started.config.sourcePaths, ["/Volumes/A001"])
        XCTAssertTrue(started.config.runRollNames.isEmpty)
    }

    func test_recalling_anOlderEntry_saysWhatIsMissing() {
        let record = TransferResultRecord(from: TransferResult(
            configurationName: "Movie", destination: "/Volumes/SSD", startTime: Date(), success: true))
        let (started, notes) = FilmStarter.recalling(
            entry(record, sources: ["/Volumes/A001"]), name: "Movie 2", presets: [])
        XCTAssertNil(started.preset)
        XCTAssertEqual(started.config.destinationPaths, ["/Volumes/SSD"])
        XCTAssertEqual(notes.count, 2)
    }

    // MARK: "Verify data"

    /// A001 belongs to another card, so this one sits in "A001-2".
    func test_verifyData_looksInTheFolderTheEngineUsed() async throws {
        let card = try makeCard("one/A001"), other = try makeCard("two/A001"), dest = try makeDir("SSD")
        _ = try await run([other], to: dest)
        let (result, _) = try await run([card], to: dest)
        let folder = try XCTUnwrap(result.destinationResults.first?.plannedRollFolders[card.path])
        XCTAssertNotEqual((folder as NSString).lastPathComponent, "A001")
        try fm.removeItem(atPath: (folder as NSString).appendingPathComponent("C0001.MOV"))

        let check = TransferViewModel.verifyBackedUp(AlreadyBackedUpInfo(
            sources: [card.path], destinations: [dest.path], fileCount: 2, date: Date(),
            rollFolders: [dest.path: [card.path: folder]]))
        XCTAssertEqual(check.missing, 1)
        XCTAssertFalse(check.allMatch)
    }

    /// The movie went from ASC MHL to Simple: the newer list is the one that knows every clip (ENG-14).
    func test_ENG14_verifyData_afterAChangeOfListStyle_readsEveryClip() async throws {
        let card = try makeCard("A001"), dest = try makeDir("SSD")
        _ = try await run([card], to: dest)
        try await Task.sleep(nanoseconds: 20_000_000)
        try Data("added".utf8).write(to: card.appendingPathComponent("C0003.MOV"))
        _ = try await run([card], to: dest, lists: .simpleHidden)
        let info = AlreadyBackedUpInfo(sources: [card.path], destinations: [dest.path], fileCount: 3, date: Date())
        XCTAssertEqual(TransferViewModel.verifyBackedUp(info).total, 3)
        try Data("adde!".utf8).write(to: dest.appendingPathComponent("A001/C0003.MOV"))
        XCTAssertEqual(TransferViewModel.verifyBackedUp(info).mismatched, 1)
    }

    /// Files another tool listed with md5 are counted apart, never as checked (VER-12).
    func test_VER12_verifyData_saysWhatItCannotCompare() async throws {
        let card = try makeCard("A001"), dest = try makeDir("SSD")
        let (result, _) = try await run([card], to: dest)
        let list = URL(fileURLWithPath: try XCTUnwrap(result.hashListPath))
        let text = try String(contentsOf: list)
        let first = try XCTUnwrap(text.range(of: "<xxh128"))
        let end = try XCTUnwrap(text.range(of: "</xxh128>"))
        try text.replacingCharacters(in: end, with: "</md5>").replacingCharacters(in: first, with: "<md5")
            .write(to: list, atomically: true, encoding: .utf8)
        let check = TransferViewModel.verifyBackedUp(AlreadyBackedUpInfo(
            sources: [card.path], destinations: [dest.path], fileCount: 2, date: Date()))
        XCTAssertEqual(check.total, 1)
        XCTAssertEqual(check.mismatched, 0)
        XCTAssertEqual(check.otherAlgorithm, 1)
    }

    func test_verifyData_rollWithoutAList_isSaid() async throws {
        let card = try makeCard("A001"), dest = try makeDir("SSD")
        _ = try await run([card], to: dest)
        try fm.removeItem(at: dest.appendingPathComponent("A001/ascmhl"))
        let check = TransferViewModel.verifyBackedUp(AlreadyBackedUpInfo(
            sources: [card.path], destinations: [dest.path], fileCount: 2, date: Date()))
        XCTAssertEqual(check.unchecked, ["A001 on SSD"])
        XCTAssertFalse(check.allMatch)
    }

    // MARK: Catalog

    /// Files that are not the card's, in its folder on one drive, are not files of the roll:
    /// they made a card proven on two drives read "1 drive only".
    func test_catalog_filesOfAnotherOriginInTheFolder_areNotCounted() async throws {
        let card = try makeCard("A001"), dest = try makeDir("SSD")
        _ = try await run([card], to: dest)
        let roll = dest.appendingPathComponent("A001")
        try Data(repeating: 7, count: 777).write(to: roll.appendingPathComponent("foreign.mov"))
        let (again, plan) = try await run([card], to: dest)
        let store = MediaCatalogStore(fileURL: tmp.appendingPathComponent("catalog.json"))
        await store.record(config: BackupConfiguration(), sources: [card.path], results: [again],
                           runDate: Date(), plan: plan)
        XCTAssertEqual(store.rolls.first?.files.map(\.relPath).sorted(),
                       plan?.files.map(\.relPath).sorted())
    }

    /// "Add counter" put the card's clip under another name, next to the file that had it.
    func test_catalog_clipUnderACounterName_isTheCards() {
        func planned(_ rel: String, _ size: Int64) -> PlannedSourceFile {
            .init(sourcePath: "/C/" + rel, rootPath: "/C", relPath: rel, size: size, modified: 0, isDirectoryRoot: true)
        }
        let found = [CatalogFile(relPath: "D/C1.MOV", size: 5), CatalogFile(relPath: "D/C1_001.MOV", size: 9),
                     CatalogFile(relPath: "D/C2.MOV", size: 7), CatalogFile(relPath: "E/X.MOV", size: 9)]
        let plan = [planned("D/C1.MOV", 9), planned("D/C2.MOV", 7)]
        XCTAssertEqual(MediaCatalogStore.cardFiles(among: found, planned: plan).map(\.relPath),
                       ["D/C1_001.MOV", "D/C2.MOV"])
        XCTAssertEqual(MediaCatalogStore.cardFiles(among: found, planned: []), found)
    }

    /// Nothing left to copy: the run still proves the card is there.
    func test_catalog_recordsACardThatWasAlreadyThere() async throws {
        let card = try makeCard("A001"), dest = try makeDir("SSD")
        _ = try await run([card], to: dest)
        let (again, plan) = try await run([card], to: dest)
        XCTAssertEqual(again.destinationResults.first?.filesTransferred, 0)
        let store = MediaCatalogStore(fileURL: tmp.appendingPathComponent("catalog.json"))
        await store.record(config: BackupConfiguration(), sources: [card.path], results: [again],
                           runDate: Date(), plan: plan)
        XCTAssertEqual(store.rolls.count, 1)
        XCTAssertEqual(store.rolls.first?.copies.first?.verified, true)
        XCTAssertEqual(store.rolls.first?.files.count, 2)
    }

    // MARK: Long work on a drive

    func test_driveWork_holdsTheDriveUntilItEnds() async {
        let path = "/Volumes/history-test-\(UUID().uuidString)/A001"
        let before = DriveWork.shared.running
        let during = await DriveWork.shared.hold([path]) {
            (DriveWork.shared.running, VolumesInUse.shared.isBusy(path: path))
        }
        XCTAssertEqual(during.0, before + 1)
        XCTAssertTrue(during.1)
        XCTAssertEqual(DriveWork.shared.running, before)
        XCTAssertFalse(VolumesInUse.shared.isBusy(path: path))
    }

    // MARK: Destination marks

    func test_checkOfOneDrive_changesOnlyThatDrive() {
        let vm = TransferViewModel(isBackgroundWorker: true), movie = UUID()
        vm.verifiedDestinationsByConfig[movie] = ["/a", "/b"]
        vm.noteDataCheck(of: "/b", confirmed: false, for: movie)
        XCTAssertEqual(vm.verifiedDestinationsByConfig[movie], ["/a"])
        vm.noteDataCheck(of: "/b", confirmed: true, for: movie)
        XCTAssertEqual(vm.verifiedDestinationsByConfig[movie], ["/a", "/b"])
    }

    // MARK: Text logs

    func test_unsealedWarning_withVerificationOff_neverSaysVerified() throws {
        let text = try XCTUnwrap(HistoryRecorder.manifestUnsealedWarning("disk full", verified: false))
        XCTAssertTrue(text.hasPrefix("Files copied, not verified"), text)
        XCTAssertFalse(text.contains("safe and verified"))
        XCTAssertTrue(HistoryRecorder.manifestUnsealedWarning("disk full")?.contains("copied and verified") == true)
    }

    func test_freeLogPath_counterCountsUp_elseANumberIsAdded() {
        let taken: Set<String> = ["/l/run_001.log", "/l/run_002.log", "/l/day.log"]
        XCTAssertEqual(BackupLogWriter.freeLogPath({ String(format: "/l/run_%03d.log", $0) },
                                                   taken: taken.contains), "/l/run_003.log")
        XCTAssertEqual(BackupLogWriter.freeLogPath({ _ in "/l/day.log" }, taken: taken.contains), "/l/day 2.log")
        XCTAssertEqual(BackupLogWriter.freeLogPath({ _ in "/l/new.log" }, taken: taken.contains), "/l/new.log")
    }

    func test_log_timesAreTheMacsOwn() throws {
        let start = Date(timeIntervalSince1970: 1_797_000_000)
        let result = TransferResult(configurationName: "Movie", destination: "/Volumes/D",
                                    startTime: start, endTime: start, success: true)
        let log = tmp.appendingPathComponent("copy.log").path
        XCTAssertNil(BackupLogWriter.writeCustomLog(result: result, logFile: log,
                                                    sources: ["/Volumes/A001"], destination: "/Volumes/D"))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let text = try String(contentsOfFile: log, encoding: .utf8)
        XCTAssertTrue(text.contains("Start: \(formatter.string(from: start))\n"), text)
    }

    /// Seen in the app: the drive is pulled out, the write fails, and `/Volumes/<name>` is
    /// still there as a plain folder. That is a lost drive, not "The file couldn't be saved".
    func test_VER03_folderLeftBehindByALostDrive_isNotAMountedDrive() throws {
        let volumes = FileManager.default.temporaryDirectory.appendingPathComponent("ver03-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: volumes) }
        let left = volumes.appendingPathComponent("SSD_A")
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: volumes.appendingPathComponent("Startup").path,
                                                   withDestinationPath: "/")
        XCTAssertFalse(DriveUtilities.volumeIsMounted(left.path, volumesFolder: volumes.path))
        XCTAssertFalse(DriveUtilities.volumeIsMounted(volumes.path + "/Gone", volumesFolder: volumes.path))
        XCTAssertTrue(DriveUtilities.volumeIsMounted(volumes.path + "/Startup", volumesFolder: volumes.path))
        XCTAssertTrue(DriveUtilities.volumeIsMounted("/dev", volumesFolder: volumes.path), "another device is a mounted drive")
    }
}
