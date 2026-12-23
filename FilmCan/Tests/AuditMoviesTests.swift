import XCTest
@testable import FilmCan

/// Audit 2026-12-22, lot 4: movies, folders and storage. One test per finding, named by its ID.
@MainActor
final class AuditMoviesTests: XCTestCase {
    private var dir: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        dir = fm.temporaryDirectory.appendingPathComponent("audit-movies-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: dir) }

    // MARK: Helpers

    private func card(_ name: String, _ files: [String]) throws -> String {
        let url = dir.appendingPathComponent("cards/\(name)")
        try? fm.removeItem(at: url)
        for file in files {
            let target = url.appendingPathComponent(file)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1, 2, 3]).write(to: target)
        }
        return url.path
    }

    private func store() throws -> URL {
        let url = dir.appendingPathComponent("store")
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func editor(_ config: BackupConfiguration = BackupConfiguration()) throws -> BackupEditorViewModel {
        let storage = ConfigurationStorage(baseDirectory: try store())
        storage.add(config)
        return BackupEditorViewModel(config: config, storage: storage)
    }

    private func historyEntry(_ configId: UUID) -> TransferHistoryEntry {
        TransferHistoryEntry(
            configId: configId, configName: "Film A", startedAt: Date(), endedAt: Date(), success: true,
            sources: [], destinations: [], results: [],
            options: TransferOptionsSnapshot(config: BackupConfiguration(), presetName: nil),
            hashListPath: nil)
    }

    private func movieWithFolders(_ name: String) -> (BackupConfiguration, OrganizationPreset) {
        var movie = BackupConfiguration(); movie.name = name
        var record = OrganizationPreset(); record.ownerFilmId = movie.id
        record.useFolderTemplate = true
        record.folderTemplate = "{movie}/{day}/Camera"
        record.excludePatterns = ["*.tmp"]
        movie.selectedOrganizationPresetId = record.id
        movie.mirrorOrganization(from: record)
        return (movie, record)
    }

    // MARK: WIN-06

    func test_WIN06_historyAndRecordsSurviveALostMoviesFile() throws {
        let base = try store()
        let first = ConfigurationStorage(baseDirectory: base)
        let (movie, record) = movieWithFolders("Film A")
        first.organizationPresets = [record]
        first.add(movie)
        first.appendHistory(historyEntry(movie.id), retentionLimit: 0)
        for name in ["configs.json", "configs.json.bak"] {
            try Data("{ nope".utf8).write(to: base.appendingPathComponent(name))
        }

        XCTAssertNotNil(ConfigurationStorage(baseDirectory: base).lastLoadError)
        let second = ConfigurationStorage(baseDirectory: base)
        XCTAssertEqual(second.transferHistory.count, 1, "the healthy history must be read without configs.json")
        XCTAssertEqual(second.organizationPresets.count, 1)
        XCTAssertNotNil(second.lastLoadError, "the lost movies must still be announced")

        second.add(BackupConfiguration())
        second.add(BackupConfiguration())
        let third = ConfigurationStorage(baseDirectory: base)
        XCTAssertEqual(third.transferHistory.count, 1)
        XCTAssertEqual(third.organizationPresets.map(\.id), [record.id],
                       "a lost movie's settings wait for it to be put back")
    }

    // MARK: MOV-10

    func test_MOV10_lostRecordsAreRebuiltAndStillAnnounced() throws {
        let base = try store()
        let first = ConfigurationStorage(baseDirectory: base)
        let (movie, record) = movieWithFolders("Film A")
        first.organizationPresets = [record]
        first.add(movie)
        for name in ["presets.json", "presets.json.bak"] {
            try Data("{ nope".utf8).write(to: base.appendingPathComponent(name))
        }

        for launch in 1...3 {
            let storage = ConfigurationStorage(baseDirectory: base)
            XCTAssertNotNil(storage.lastLoadError, "launch \(launch): the alert must stay")
            let id = try XCTUnwrap(storage.configurations.first?.selectedOrganizationPresetId)
            let back = try XCTUnwrap(storage.organizationPresets.first { $0.id == id }, "launch \(launch)")
            XCTAssertEqual(back.folderTemplate, "{movie}/{day}/Camera")
            XCTAssertTrue(back.useFolderTemplate)
            XCTAssertEqual(back.excludePatterns, ["*.tmp"])
            XCTAssertEqual(back.ownerFilmId, movie.id)
        }
    }

    // MARK: WIN-08

    func test_WIN08_soundChoiceIsForgottenWithTheCard() throws {
        let vm = try editor()
        let path = try card("NO NAME", ["T01.WAV", "T02.WAV"])
        vm.addSource(path)
        XCTAssertEqual(vm.mediaKind(for: path), .sound)
        vm.removeSource(at: 0)
        _ = try card("NO NAME", ["A001C001.MOV", "A001C002.MOV"])
        vm.addSource(path)
        XCTAssertEqual(vm.mediaKind(for: path), .camera)
    }

    func test_WIN08_soundChoiceIsForgotten_throughTheListBinding() throws {
        let vm = try editor()
        let path = try card("NO NAME", ["T01.WAV"])
        vm.sourcePaths = [path]
        vm.setMediaKind(.sound, for: path)
        vm.sourcePaths = []
        _ = try card("NO NAME", ["A001C001.MOV"])
        vm.sourcePaths = [path]
        XCTAssertEqual(vm.mediaKind(for: path), .camera)
    }

    func test_WIN08_anotherCardAtTheSamePathDoesNotInheritTheTag() throws {
        let vm = try editor()
        vm.cardKey = { _ in "SOUND-CARD|" }
        let path = try card("NO NAME", ["T01.WAV"])
        vm.addSource(path)
        vm.drivesDidChange()
        XCTAssertEqual(vm.mediaKind(for: path), .sound)
        _ = try card("NO NAME", ["A001C001.MOV"])
        vm.cardKey = { _ in "CAMERA-CARD|" }
        vm.drivesDidChange()
        XCTAssertEqual(vm.mediaKind(for: path), .camera)
    }

    // MARK: MOV-03

    func test_MOV03_cameraPickedByHandIsKept() throws {
        let vm = try editor()
        let path = try card("SOUNDSTAGE_A", ["A001C001.MOV"])
        vm.addSource(path)
        vm.setMediaKind(.camera, for: path)
        XCTAssertEqual(vm.config.sourceMediaKinds[path], .camera, "saved as a choice, not as no choice")
    }

    func test_MOV03_theRunFollowsTheScreen() throws {
        let stage = try card("SOUNDSTAGE_A", ["A001C001.MOV"])
        let sound = try card("SOUND", ["DAY1/T01.WAV"])
        var film = BackupConfiguration()
        film.soundAutoDetectEnabled = true
        film.soundAutoDetectPatterns = ["SOUND"]
        func kinds(_ film: BackupConfiguration, _ path: String) -> SourceMediaKind? {
            FilmDriveDetector.runMediaKinds(film: film, sources: [path],
                                            volumeOf: { _ in URL(fileURLWithPath: path) })[path]
        }
        XCTAssertNil(kinds(film, stage), "the rule names the drive SOUND, not every name that contains it")
        XCTAssertEqual(kinds(film, sound), .sound)
        film.sourceMediaKinds = [sound: .camera]
        XCTAssertEqual(kinds(film, sound), .camera, "a choice made by hand wins")
    }

    // MARK: MOV-12

    func test_MOV12_switchAgreesWithTheRecorderLabel() throws {
        let files = (1...6).map { "T\($0).WAV" } + (1...8).map { "T\($0).hprj" }
        let path = try card("ZOOM", files)
        XCTAssertEqual(CameraCardDetector.detect(rootPath: path)?.brand, .soundRecorder)
        XCTAssertEqual(MediaKindGuesser.guess(path: path), .sound)
    }

    func test_MOV12_cardAlreadyListedGetsItsKind_andAChoiceStays() throws {
        let files = (1...6).map { "T\($0).WAV" } + (1...8).map { "T\($0).hprj" }
        let path = try card("ZOOM", files)
        var config = BackupConfiguration()
        config.sourcePaths = [path]
        let vm = try editor(config)
        vm.drivesDidChange()
        XCTAssertEqual(vm.mediaKind(for: path), .sound)
        vm.setMediaKind(.camera, for: path)
        vm.drivesDidChange()
        XCTAssertEqual(vm.mediaKind(for: path), .camera)
    }

    // MARK: MOV-09

    func test_MOV09_newMovieLikeAnotherHasNoCustomDate() throws {
        var (movie, record) = movieWithFolders("Film A")
        record.useCustomDate = true
        record.customDate = Date(timeIntervalSince1970: 0)
        movie.mirrorOrganization(from: record)
        movie.offOrganizationUseCustomDate = true

        let like = FilmStarter.like(movie, name: "Film B", presets: [record])
        XCTAssertEqual(like.preset?.useCustomDate, false)
        XCTAssertFalse(like.config.organizationUseCustomDate)
        XCTAssertFalse(like.config.offOrganizationUseCustomDate)

        let file = try MovieSettingsFile.export(movie: movie, presets: [record])
        let made = try MovieSettingsFile.makeMovie(from: file, name: "Film C", existingNames: [])
        XCTAssertEqual(made.preset?.useCustomDate, false)
        XCTAssertFalse(made.config.organizationUseCustomDate)
    }

    // MARK: MOV-11

    func test_MOV11_duplicateMovieGetsItsOwnRecord() throws {
        let storage = ConfigurationStorage(baseDirectory: try store())
        let (movie, record) = movieWithFolders("Film A")
        storage.organizationPresets = [record]
        storage.add(movie)

        let made = FilmStarter.duplicate(of: movie, presets: storage.organizationPresets)
        let own = try XCTUnwrap(made.preset)
        XCTAssertNotEqual(own.id, record.id)
        XCTAssertEqual(own.ownerFilmId, made.config.id)
        XCTAssertEqual(made.config.selectedOrganizationPresetId, own.id)
        XCTAssertEqual(made.config.name, "Film A Copy")

        storage.organizationPresets.append(own)
        storage.add(made.config)
        storage.delete(movie)
        XCTAssertEqual(storage.organizationPresets.first { $0.id == own.id }?.folderTemplate, "{movie}/{day}/Camera")
    }

    // MARK: MOV-07

    private func folder(_ template: String, movie: String, root: URL) -> String {
        var preset = OrganizationPreset()
        preset.useFolderTemplate = true
        preset.folderTemplate = template
        return OrganizationTemplate.resolve(
            preset: preset, sourcePath: "/Volumes/A001", destinationRoot: root.path, counter: 0,
            date: Date(), metadata: ShootMetadata(day: "Day01", movie: movie)).folderPath
    }

    func test_MOV07_folderNamesKeepTheirLetters() throws {
        for movie in ["Amélie", "Été", "東京", "Straße 2"] {
            XCTAssertEqual(folder("{movie}/{day}", movie: movie, root: dir), "\(movie)/Day01")
        }
        XCTAssertEqual(folder("{movie}", movie: "Ame\u{301}lie", root: dir).unicodeScalars.count, 6,
                       "one spelling on every drive, whatever the keyboard typed")
        XCTAssertEqual(folder("{movie}", movie: "A&B*C", root: dir), "A_B_C")
        XCTAssertEqual(OrganizationTemplate.rollNameAsWritten("Caméra 1"), "Caméra 1")
        XCTAssertEqual(FolderStructure.cleanName("Café"), "Café")
    }

    func test_MOV07_aFolderWrittenUnderTheOldNameGoesOnBeingUsed() throws {
        let old = dir.appendingPathComponent("Rushes/Am_lie/Day01")
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        XCTAssertEqual(folder("Rushes/{movie}/{day}", movie: "Amélie", root: dir), "Rushes/Am_lie/Day01")
        XCTAssertEqual(folder("{movie}/{day}", movie: "Amélie", root: dir), "Amélie/Day01", "not the same folder")
        try fm.createDirectory(at: dir.appendingPathComponent("Rushes/Amélie"), withIntermediateDirectories: true)
        XCTAssertEqual(folder("Rushes/{movie}/{day}", movie: "Amélie", root: dir), "Rushes/Amélie/Day01")
    }

    func test_MOV07_aRollWrittenUnderTheOldNameIsFoundAgain() throws {
        try fm.createDirectory(at: dir.appendingPathComponent("Cam_ra_01"), withIntermediateDirectories: true)
        for preset in [nil, OrganizationPreset()] {
            let path = FanOutCopier.resolveDestFilePath(
                destRoot: dir.path, rootName: "Caméra_01", rootPath: "/Volumes/Untitled", relPath: "a.mov",
                preset: preset, copyFolderContents: false, date: Date(), rollNameIsAssigned: true)
            XCTAssertEqual(path, dir.path + "/Cam_ra_01/a.mov")
        }
        let plain = FanOutCopier.resolveDestFilePath(
            destRoot: dir.path, rootName: "Caméra_01", rootPath: "/Volumes/Caméra_01", relPath: "a.mov",
            preset: nil, copyFolderContents: false, date: Date())
        XCTAssertEqual(plain, dir.path + "/Caméra_01/a.mov", "a card's own name was never altered")
    }

    // MARK: MOV-04

    func test_MOV04_counterIsNotOfferedForFolders() throws {
        let model = OrganizationEditorModel(viewModel: try editor())
        XCTAssertFalse(model.tokenList.contains { $0.token == "{counter}" })
    }

    // MARK: SET-01

    func test_SET01_moviesAlreadyHereAreNamedBeforeAnImport() throws {
        let storage = ConfigurationStorage(baseDirectory: try store())
        var a = BackupConfiguration(); a.name = "A"; a.destinationPaths = ["/Volumes/OLD"]
        var b = BackupConfiguration(); b.name = "B"
        storage.add(a); storage.add(b)
        let file = try storage.exportMoviesHistoryData()
        a.destinationPaths = ["/Volumes/NEW"]
        storage.update(a); storage.delete(b)

        let offered = try storage.decodeMoviesHistoryConfigurations(from: file)
        XCTAssertEqual(storage.moviesAlreadyHere(among: offered), [a.id])
        let ticked = Set(offered.map(\.id)).subtracting(storage.moviesAlreadyHere(among: offered))
        try storage.importMoviesHistory(from: file, retentionLimit: 0, selectedConfigIds: ticked)
        XCTAssertEqual(storage.configurations.map(\.name).sorted(), ["A", "B"])
        XCTAssertEqual(storage.configurations.first { $0.id == a.id }?.destinationPaths, ["/Volumes/NEW"])
    }

    // MARK: SET-05, QCK-18

    func test_SET05_theHistoryLimitIsPerMovie() throws {
        let storage = ConfigurationStorage(baseDirectory: try store())
        let a = BackupConfiguration(), b = BackupConfiguration()
        storage.add(a); storage.add(b)
        storage.appendHistory(historyEntry(a.id), retentionLimit: 5)
        for _ in 0..<6 { storage.appendHistory(historyEntry(b.id), retentionLimit: 5) }
        XCTAssertEqual(storage.transferHistory.filter { $0.configId == a.id }.count, 1)
        XCTAssertEqual(storage.transferHistory.filter { $0.configId == b.id }.count, 5)
        XCTAssertEqual(storage.historyEntriesOver(limit: 2), 3, "said before they go")
        XCTAssertEqual(storage.historyEntriesOver(limit: 5), 0)
    }

    func test_QCK18_quickCopiesWithoutAMoviePushNoMovieOut() throws {
        let storage = ConfigurationStorage(baseDirectory: try store())
        let movie = BackupConfiguration()
        storage.add(movie)
        for _ in 0..<5 { storage.appendHistory(historyEntry(movie.id), retentionLimit: 5) }
        for _ in 0..<7 { storage.appendHistory(historyEntry(UUID()), retentionLimit: 5) }
        XCTAssertEqual(storage.transferHistory.filter { $0.configId == movie.id }.count, 5)
        XCTAssertEqual(storage.transferHistory.count, 10, "they share a limit of their own")
    }

    // MARK: SET-06

    func test_SET06_rollNumbersTravelWithTheMovies() throws {
        let storage = ConfigurationStorage(baseDirectory: try store())
        var movie = BackupConfiguration(); movie.rollNumbering.enabled = true
        storage.add(movie)
        let day = Date(timeIntervalSince1970: 1_780_000_000)
        storage.rollStore.update(.init(assignments: ["U1|": "A001", "U2|": "A002", "U3|": "A003"],
                                       currentDay: "Day03", lastRunDate: day), for: movie.id)
        let file = try storage.exportMoviesHistoryData()

        let newMac = dir.appendingPathComponent("mac2")
        try fm.createDirectory(at: newMac, withIntermediateDirectories: true)
        let other = ConfigurationStorage(baseDirectory: newMac)
        try other.importMoviesHistory(from: file, retentionLimit: 0)
        let state = other.rollStore.state(for: movie.id)
        XCTAssertEqual(RollNumberer.nextName(kind: .camera, settings: movie.rollNumbering,
                                             assigned: Array(state.assignments.values)), "A004")
        XCTAssertEqual(state.currentDay, "Day03")

        // Importing an old file never takes a number back.
        storage.rollStore.update(.init(assignments: ["U1|": "A001", "U4|": "A004"],
                                       currentDay: "Day04", lastRunDate: day.addingTimeInterval(86_400)), for: movie.id)
        try storage.importMoviesHistory(from: file, retentionLimit: 0)
        let kept = storage.rollStore.state(for: movie.id)
        XCTAssertEqual(kept.assignments.values.sorted(), ["A001", "A002", "A003", "A004"])
        XCTAssertEqual(kept.currentDay, "Day04")
    }
}
