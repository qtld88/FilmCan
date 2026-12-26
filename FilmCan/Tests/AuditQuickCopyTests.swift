import XCTest
@testable import FilmCan

/// Quick Copy findings of the 2026-12-22 audit.
@MainActor
final class AuditQuickCopyTests: XCTestCase {
    private var tmp: URL!
    private var defaults: UserDefaults!
    private var suite = ""
    private let fm = FileManager.default

    override func setUpWithError() throws {
        tmp = fm.temporaryDirectory.appendingPathComponent("audit-qc-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        suite = "audit-qc-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try? fm.removeItem(at: tmp)
    }

    private func dir(_ name: String) throws -> String {
        let url = tmp.appendingPathComponent(name)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path
    }

    private func write(_ path: String, bytes: Int = 4096) throws {
        try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(repeating: UInt8(path.utf8.reduce(0) { $0 &+ Int($1) } % 251), count: bytes)
            .write(to: URL(fileURLWithPath: path))
    }

    private func session(_ paths: [String], films: [BackupConfiguration] = [], store: String = "store") -> QuickCopySession {
        let storage = ConfigurationStorage(baseDirectory: tmp.appendingPathComponent(store))
        storage.configurations = films
        return QuickCopySession(paths: paths, storage: storage, defaults: defaults)
    }

    private func waitForHeld(_ session: QuickCopySession) async throws {
        for _ in 0..<300 where session.heldOnDrive == nil || session.totalBytes == 0 {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func run(_ session: QuickCopySession) async throws {
        session.run()
        XCTAssertEqual(session.phase, .running)
        for _ in 0..<1000 where session.phase != .finished { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(session.phase, .finished)
    }

    private func item(_ name: String, _ kind: SourceMediaKind = .camera) -> QuickCopyFormModel.Item {
        .init(path: "/Volumes/CARD/\(name)", isDirectory: true, kind: kind)
    }

    // MARK: QCK-01

    func test_QCK01_sameGenericCard_goesOnInItsOwnRoll() async throws {
        let card = try dir("Untitled")
        try write(card + "/C1.MOV")
        let dest = try dir("BACKUP")
        let first = session([card])
        first.addDestinations([dest])
        XCTAssertEqual(first.form.rollNameOverrides[card], "Untitled_01")
        try await run(first)
        XCTAssertTrue(fm.fileExists(atPath: dest + "/Untitled_01/C1.MOV"))

        try write(card + "/C2.MOV")
        let second = session([card])
        second.addDestinations([dest])
        XCTAssertEqual(second.form.rollNameOverrides[card], "Untitled_01")
        try await run(second)
        XCTAssertTrue(fm.fileExists(atPath: dest + "/Untitled_01/C2.MOV"))
        XCTAssertFalse(fm.fileExists(atPath: dest + "/Untitled_02"))
    }

    func test_QCK01_anotherCard_getsTheNextNumber() {
        let mine = RollIdentity(volumeUUID: "A", volumeName: "Untitled", sourcePath: "/Volumes/Untitled", lastSeen: Date())
        func own(_ uuid: String) -> String? {
            GenericRollNameScanner.ownName(source: "/Volumes/Untitled", volumeUUID: uuid,
                                           names: ["Untitled_01", "Other"], destinations: ["/d"], preset: nil,
                                           date: Date(), metadata: .empty, mediaKind: .camera,
                                           identity: { $0 == "/d/Untitled_01" ? mine : nil })
        }
        XCTAssertEqual(own("A"), "Untitled_01")
        XCTAssertNil(own("B"))
    }

    // MARK: QCK-02

    func test_QCK02_movieWithoutARecord_usesItsOwnSettings() {
        var film = BackupConfiguration()
        film.engineOptions.verificationMode = .paranoid
        film.offOrganizationExcludePatterns = ["*.THM"]
        film.duplicatePolicy = .increment
        film.copyFolderContents = true
        film.logEnabled = false
        var form = QuickCopyFormModel(items: [item("A001")])
        form.savedFilms = [film]
        form.selectFilm(film.id)
        let config = form.makeConfiguration()
        XCTAssertEqual(config.engineOptions.verificationMode, .paranoid)
        XCTAssertEqual(config.duplicatePolicy, .increment)
        XCTAssertTrue(config.copyFolderContents)
        XCTAssertFalse(config.logEnabled)
        XCTAssertNil(config.selectedOrganizationPresetId)
        XCTAssertEqual(form.runPreset()?.excludePatterns, ["*.THM"])
        XCTAssertEqual(form.presetChips?.first, VerifyMode.paranoid.displayName)
    }

    /// Quick Copy asked for a Camera folder and kept Run grey for a movie without folders.
    func test_QCK02_movieWithoutFolders_asksForNoCameraFolder() {
        let film = BackupConfiguration()
        var form = QuickCopyFormModel(items: [item("A001")])
        form.savedFilms = [film]
        form.selectFilm(film.id)
        XCTAssertFalse(form.organizationActive)
        XCTAssertNil(form.missingMediaFolderKind)
        XCTAssertFalse(form.lacksMediaFolder)
    }

    /// A movie with a Camera folder and no Sound folder kept Run grey, asking for a name
    /// the preview already showed. Sound cards go to a Sound folder next to it.
    func test_movieWithACameraFolderOnly_runsAsItIs() {
        for (template, camera, sound) in [
            ("{movie}/Camera", "Docu/Camera/A001", "Docu/Sound/ZOOM"),
            ("{movie}/01_CAMERA/{cameraFormat}", "Docu/01_CAMERA/ARRI/A001", "Docu/01_Sound/ARRI/ZOOM"),
        ] {
            for soundTemplate in ["", template] {
                var film = BackupConfiguration()
                film.name = "Docu"
                film.cameraFormat = "ARRI"
                var preset = OrganizationPreset()
                preset.ownerFilmId = film.id
                preset.useFolderTemplate = true
                preset.folderTemplate = template
                preset.soundFolderTemplate = soundTemplate
                film.selectedOrganizationPresetId = preset.id
                var form = QuickCopyFormModel(items: [item("A001")])
                form.savedFilms = [film]
                form.savedPresets = [preset]
                form.selectFilm(film.id)
                form.destinations = ["/Volumes/SSD"]
                form.pathExists = { $0 == "/Volumes/SSD" }
                XCTAssertNil(form.blocker)
                XCTAssertEqual(form.relativePaths(for: "/Volumes/SSD"), [camera])
                form.items[0] = item("ZOOM", .sound)
                XCTAssertNil(form.blocker)
                XCTAssertEqual(form.relativePaths(for: "/Volumes/SSD"), [sound])
            }
        }
    }

    func test_soundTemplate_besideTheCameraFolder() {
        for (camera, sound) in [
            ("{date}/Camera_Media/{cameraFormat}", "{date}/Sound_Media/{cameraFormat}"),
            ("Cameras/Camera_Media", "Cameras/Sound_Media"),
            ("Camera", "Sound"), ("{day}/Caméra/{date}", "{day}/Sound/{date}"),
            ("{day}/{cameraFormat}", nil), ("{date}", nil), ("", nil),
        ] as [(String, String?)] {
            XCTAssertEqual(QuickCopyFormModel.soundTemplate(besideCameraIn: camera), sound, camera)
        }
    }

    // MARK: QCK-03, QCK-10

    func test_QCK03_shootDay_isTheRunningOne() {
        var film = BackupConfiguration()
        film.day = "Day01"
        film.dayAutoAdvance = true
        let yesterday = Date().addingTimeInterval(-86_400)
        let state = RollNumberingStore.ConfigState(assignments: [:], currentDay: "Day02", lastRunDate: yesterday)
        var form = QuickCopyFormModel(items: [item("A001")])
        form.savedFilms = [film]
        form.shootDay = { ShootDayCounter.day(of: $0, state: state) }
        form.selectFilm(film.id)
        XCTAssertEqual(form.day, "Day03")
        form.selectFilm(nil)
        XCTAssertEqual(form.day, "", "the day of the movie leaves with it")
    }

    func test_QCK10_changeMadeInTheMainWindow_reachesTheOpenWindow() async throws {
        var film = BackupConfiguration()
        film.name = "B"
        film.episode = "Ep1"
        film.day = "Day01"
        let storage = ConfigurationStorage(baseDirectory: tmp.appendingPathComponent("store"))
        storage.configurations = [film]
        let window = QuickCopySession(paths: [try dir("A001")], storage: storage, defaults: defaults)
        window.selectFilm(film.id)
        window.form.day = "Typed"

        film.engineOptions.verificationMode = .paranoid
        film.episode = "Ep2"
        film.day = "Day02"
        storage.configurations = [film]
        for _ in 0..<100 where window.form.effectiveVerification != .paranoid {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(window.form.effectiveVerification, .paranoid)
        XCTAssertEqual(window.form.project, "Ep2")
        XCTAssertEqual(window.form.day, "Typed", "what the user typed stays")
    }

    // MARK: QCK-05, QCK-07

    func test_QCK05_movieDestinationMissingAtOpening_isListedNotConnected() throws {
        let here = try dir("RAID_A")
        let away = tmp.appendingPathComponent("RAID_B").path
        var film = BackupConfiguration()
        film.destinationPaths = [here, away]
        let window = session([try dir("A001")], films: [film])
        window.selectFilm(film.id)
        XCTAssertEqual(window.form.destinations, [here, away])
        XCTAssertEqual(window.form.missingDestinations, [away])
        XCTAssertNotNil(window.form.missingDestinationWarning)
        XCTAssertEqual(window.prepareRunConfiguration()?.destinationPaths, [here])
    }

    func test_QCK07_drivesOfAMovie_leaveWithIt_evenWhenRememberedFromBefore() throws {
        let (bk1, bk2, own) = (try dir("BK1"), try dir("BK2"), try dir("OWN"))
        var a = BackupConfiguration(), b = BackupConfiguration()
        a.destinationPaths = [bk1]
        b.destinationPaths = [bk2]
        // Written by an older version: the movie's drive among the user's own.
        defaults.set([bk1, own], forKey: QuickCopySession.lastDestinationsKey)
        defaults.set(a.id.uuidString, forKey: QuickCopySession.lastFilmKey)
        let window = session([try dir("A001")], films: [a, b])
        XCTAssertEqual(window.form.destinationsToRemember, [own])
        window.selectFilm(b.id)
        XCTAssertEqual(window.form.destinations, [own, bk2])
    }

    // MARK: QCK-04, QCK-06, QCK-15

    func test_QCK04_onlyWhatIsMissing_countsAgainstTheFreeSpace() {
        let caps: [String: (total: Int64?, available: Int64?)] = ["/d": (1_000, 200)]
        func short(held: Int64) -> [String] {
            QuickCopyFormModel.destinationsShortOfSpace(["/d"], totalBytes: 500, capacities: caps,
                                                        held: ["/d": held], holdsBackup: { _ in false })
        }
        XCTAssertEqual(short(held: 400), [])
        XCTAssertEqual(short(held: 100), ["/d"])
    }

    func test_QCK15_twoFoldersOfOneDrive_addUp() {
        let caps: [String: (total: Int64?, available: Int64?)] = ["/v/a": (1_000, 600), "/v/b": (1_000, 600)]
        func short(_ key: @escaping (String) -> String) -> [String] {
            QuickCopyFormModel.destinationsShortOfSpace(["/v/a", "/v/b"], totalBytes: 500, capacities: caps,
                                                        volumeKey: key, holdsBackup: { _ in false })
        }
        XCTAssertEqual(short { _ in "/v" }, ["/v/a", "/v/b"])
        XCTAssertEqual(short { $0 }, [])
    }

    func test_QCK06_newWindow_seesTheBackupThatIsAlreadyThere() async throws {
        for contents in [false, true] {
            let card = try dir("card\(contents)")
            try write(card + "/CLIP/C1.MOV")
            let dest = try dir("dest\(contents)")
            let first = session([card])
            first.form.copyFolderContents = contents
            first.addDestinations([dest])
            try await waitForHeld(first)
            try await run(first)
            first.backToSetup()
            XCTAssertTrue(first.holdsBackup(at: dest), "same window, contents only: \(contents)")

            let second = session([card])
            second.form.copyFolderContents = contents
            second.addDestinations([dest])
            try await waitForHeld(second)
            XCTAssertTrue(second.holdsBackup(at: dest), "new window, contents only: \(contents)")

            try write(card + "/CLIP/C2.MOV")
            let third = session([card])
            third.form.copyFolderContents = contents
            third.addDestinations([dest])
            PreviewCalculator.forget(volume: card)
            try await waitForHeld(third)
            XCTAssertGreaterThan(third.heldOnDrive?[dest] ?? 0, 0)
        }
    }

    // MARK: QCK-12

    func test_QCK12_showInFinder_opensTheFolderReallyWritten() {
        let form = QuickCopyFormModel(items: [item("A001")])
        let written = ["/Volumes/CARD/A001": "/Volumes/BK/A001-2"]
        XCTAssertEqual(form.writtenFolders(written), ["/Volumes/BK/A001-2"])
        XCTAssertEqual(form.revealPath(for: "/Volumes/BK", rollFolders: written), "/Volumes/BK/A001-2")
        XCTAssertEqual(form.revealPath(for: "/Volumes/BK", rollFolders: ["/Volumes/CARD/A001": "/Volumes/BK"]),
                       "/Volumes/BK", "contents only: the drive itself")
        XCTAssertEqual(form.revealPath(for: "/Volumes/BK"), "/Volumes/BK/A001")
    }

    // MARK: QCK-16

    func test_QCK16_itemsLeftOut_areCounted() async throws {
        let model = TransferViewModel(isBackgroundWorker: true)
        XCTAssertNil(model.unreadableNote)
        let answer = Task { await model.resolveUnreadable(paths: ["/c/1", "/c/2", "/c/3"]) }
        for _ in 0..<100 where model.pendingUnreadableFiles.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        model.resolveUnreadable(proceed: true)
        let goesOn = await answer.value
        XCTAssertTrue(goesOn)
        XCTAssertEqual(model.unreadableNote, "3 items could not be read and were not copied.")
    }

    // MARK: EJC-01

    func test_EJC01_banner_staysUntilTheRunEnds() {
        func row(_ status: DestStatus, flush: Bool = true) -> DestProgress {
            var row = DestProgress(id: "/d", displayName: "d", status: status)
            row.requiresFullFsync = flush
            return row
        }
        XCTAssertEqual(DriveFlushBanner.affected([row(.active)]).count, 1)
        XCTAssertEqual(DriveFlushBanner.affected([row(.complete)]).count, 1, "the list and the log are still to be written")
        XCTAssertEqual(DriveFlushBanner.affected([row(.active, flush: false)]).count, 0)
    }

    /// Two destination folders of one name on two drives read "full, full".
    func test_banner_namesTheDrives_notTheFolders() {
        func row(_ path: String) -> DestProgress {
            var row = DestProgress(id: path, displayName: (path as NSString).lastPathComponent, status: .active)
            row.requiresFullFsync = true
            return row
        }
        XCTAssertEqual(DriveFlushBanner.names([row("/Volumes/2FAST/T/full"), row("/Volumes/TLF 4/T/full")]), ["2FAST", "TLF 4"])
        XCTAssertEqual(DriveFlushBanner.names([row("/Volumes/2FAST/a"), row("/Volumes/2FAST/b")]), ["2FAST"], "one drive, named once")
        XCTAssertEqual(DriveFlushBanner.names([row("/Volumes/2FAST")]), ["2FAST"])
    }

    // MARK: NOT-12

    func test_NOT12_quitWaitsForTheMessages_butNotForever() {
        PendingMessages.begin(.webhook)
        let sent = expectation(description: "sent")
        var messageLeft = false
        PendingMessages.whenSent(timeout: 5) { XCTAssertTrue(messageLeft); sent.fulfill() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { messageLeft = true; PendingMessages.end(.webhook) }
        wait(for: [sent], timeout: 4)

        PendingMessages.begin(.webhook)
        let gaveUp = expectation(description: "gave up")
        PendingMessages.whenSent(timeout: 0.2) { gaveUp.fulfill() }
        wait(for: [gaveUp], timeout: 3)
        PendingMessages.end(.webhook)
    }

    // MARK: QCK-08

    func test_QCK08_everySettingOfTheMovie_reachesTheCopy() {
        var film = BackupConfiguration()
        film.hashListStyle = .simpleHidden
        film.reVerifyExistingOnResume = true
        film.forceRecopy = true
        film.destinationCopyMode = .sequential
        film.rollNumbering.enabled = true
        film.dayAutoAdvance = true
        film.day = "Day01"
        film.offOrganizationUseCustomDate = true
        film.offOrganizationCustomDate = Date(timeIntervalSince1970: 1_780_000_000)
        var form = QuickCopyFormModel(items: [item("A001")])
        form.savedFilms = [film]
        form.numberedRollNames = { _, items in Dictionary(uniqueKeysWithValues: items.map { ($0.path, "A007") }) }
        form.selectFilm(film.id)
        form.refreshGenericRollNames()
        let config = form.makeConfiguration()
        XCTAssertEqual(config.hashListStyle, .simpleHidden)
        XCTAssertTrue(config.reVerifyExistingOnResume)
        XCTAssertTrue(config.forceRecopy)
        XCTAssertEqual(config.destinationCopyMode, .sequential)
        XCTAssertEqual(config.rollNumbering, film.rollNumbering)
        XCTAssertTrue(config.dayAutoAdvance)
        XCTAssertEqual(config.runRollNames, ["/Volumes/CARD/A001": "A007"])
        XCTAssertEqual(form.runPreset()?.customDate, film.offOrganizationCustomDate)
        XCTAssertEqual(form.runPreset()?.useCustomDate, true)
        let chips = form.presetChips ?? []
        for chip in [HashListStyle.simpleHidden.shortName, "Numbered rolls", "Re-verify on resume", "Force re-copy",
                     DestinationCopyMode.sequential.displayName] {
            XCTAssertTrue(chips.contains(chip), "\(chip) in \(chips)")
        }

        form.day = "Day09"
        XCTAssertFalse(form.makeConfiguration().dayAutoAdvance, "a day typed here leaves the movie's counter alone")
        form.selectFilm(nil)
        form.refreshGenericRollNames()
        XCTAssertNil(form.pickedDate, "the date of the movie leaves with it")
        XCTAssertEqual(form.rollNameOverrides, [:])
    }

    func test_QCK08_numberedRolls_followTheMovieFromEitherWindow() async throws {
        var film = BackupConfiguration()
        film.rollNumbering.enabled = true
        defer { RollNumberingStore.shared.remove(configId: film.id) }
        var known = RollNumberingStore.ConfigState()
        known.assignments = ["other|": "A001"]
        RollNumberingStore.shared.update(known, for: film.id)
        let (card, dest) = (try dir("CARD_X"), try dir("BK"))
        try write(card + "/C1.MOV")
        let first = session([card], films: [film])
        first.selectFilm(film.id)
        first.addDestinations([dest])
        XCTAssertEqual(first.form.rollNameOverrides[card], "A002")
        XCTAssertEqual(first.form.relativePaths(for: dest), ["A002"], "the preview shows the number")
        XCTAssertEqual(RollNumberingStore.shared.state(for: film.id), known, "nothing taken before Run")
        try await run(first)
        XCTAssertTrue(fm.fileExists(atPath: dest + "/A002/C1.MOV"))
        XCTAssertEqual(RollNumberingStore.shared.state(for: film.id)
            .assignments[RollNumberer.cardKey(forPath: card)], "A002")

        let second = session([card], films: [film])
        second.selectFilm(film.id)
        XCTAssertEqual(second.form.rollNameOverrides[card], "A002", "the same card keeps its roll")
    }

    func test_QCK08_aNameTypedForANumberedCard_neverFreesItsNumber() {
        var state = RollNumberingStore.ConfigState()
        state.assignments = ["card|": "A002"]
        state.give("B-roll", to: "card|")
        XCTAssertEqual(state.assignments["card|"], "B-roll")
        XCTAssertEqual(RollNumberer.nextName(kind: .camera, settings: RollNumbering(),
                                             assigned: Array(state.assignments.values)), "A003")
    }

    func test_QCK08_forceRecopy_countsNothingAsAlreadyThere() async throws {
        var film = BackupConfiguration()
        let (card, dest) = (try dir("A001"), try dir("BK"))
        try write(card + "/C1.MOV")
        let first = session([card], films: [film])
        first.selectFilm(film.id)
        first.addDestinations([dest])
        try await run(first)
        film.forceRecopy = true
        let again = session([card], films: [film])
        again.selectFilm(film.id)
        again.addDestinations([dest])
        try await waitForHeld(again)
        XCTAssertFalse(again.holdsBackup(at: dest))
        try await run(again)
        XCTAssertEqual(again.worker.results.first?.filesTransferred, 1)
    }

    // MARK: QCK-09

    private func projectFolder(_ episode: String, root: String) -> String {
        var preset = OrganizationPreset()
        preset.useFolderTemplate = true
        preset.folderTemplate = "{episode}_{day}/Camera_Media"
        return OrganizationTemplate.resolve(
            preset: preset, sourcePath: "/Volumes/A001", destinationRoot: root, counter: 0, date: Date(),
            metadata: ShootMetadata(episode: episode, day: "Day01")).folderPath
    }

    func test_QCK09_aMoviesProject_givesTheSameFolderFromBothWindows() throws {
        var film = BackupConfiguration()
        film.episode = "Docu Truc"
        film.day = "Day01"
        film.offOrganizationFolderTemplate = "{episode}_{day}/Camera_Media"
        film.offOrganizationUseFolderTemplate = true
        var form = QuickCopyFormModel(items: [item("A001")])
        form.savedFilms = [film]
        form.selectFilm(film.id)
        XCTAssertEqual(form.makeConfiguration().episode, "Docu Truc")
        form.selectFilm(nil)
        form.project = "Docu Truc"
        XCTAssertEqual(form.makeConfiguration().episode, "Docu_Truc", "without a movie nothing changes")

        let root = try dir("BK")
        XCTAssertEqual(projectFolder("Docu Truc", root: root), "Docu Truc_Day01/Camera_Media")
        _ = try dir("BK/Docu_Truc_Day01")
        XCTAssertEqual(projectFolder("Docu Truc", root: root), "Docu_Truc_Day01/Camera_Media",
                       "the folder an older Quick Copy made goes on being used")
        _ = try dir("BK/Docu Truc_Day01")
        XCTAssertEqual(projectFolder("Docu Truc", root: root), "Docu Truc_Day01/Camera_Media")
    }

    // MARK: QCK-11

    func test_QCK11_emptyShootDay_runsAndLeavesTheDayOut() throws {
        var form = QuickCopyFormModel(items: [item("A001")])
        form.pathExists = { _ in true }
        form.destinations = ["/Volumes/SSD"]
        form.organization = .projectAndDay
        form.project = "Docu"
        XCTAssertTrue(form.showsDayField)
        XCTAssertNil(form.blocker)
        let path = try XCTUnwrap(form.relativePaths(for: "/Volumes/SSD").first)
        XCTAssertTrue(path.hasSuffix("_Docu/Camera_Media/A001"), path)
    }
}
