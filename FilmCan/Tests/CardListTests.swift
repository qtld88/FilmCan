import XCTest
@testable import FilmCan

/// Which cards, sound folders and drives end up in the lists, and which stay out.
@MainActor
final class CardListTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        let base = fm.temporaryDirectory.appendingPathComponent("cardlist-" + UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        root = URL(fileURLWithPath: String(cString: realpath(base.path, nil)))
    }

    override func tearDown() { try? fm.removeItem(at: root) }

    private func url(_ rel: String) -> URL { root.appendingPathComponent(rel) }

    private func write(_ rel: String, bytes: Int = 2_000) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: url(rel))
    }

    private func editor(_ c: BackupConfiguration) throws -> BackupEditorViewModel {
        try fm.createDirectory(at: url("store"), withIntermediateDirectories: true)
        let storage = ConfigurationStorage(baseDirectory: url("store"))
        storage.add(c)
        return BackupEditorViewModel(config: c, storage: storage)
    }

    private func day(_ offset: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yy'Y'MM'M'dd"
        return f.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Date())!)
    }

    // MARK: Sound rules

    func test_twoSoundRulesOnOneRecorder_keepBothFolders() throws {
        try write("688/PROJ_A/\(day(0))/T1.WAV"); try write("688/PROJ_B/\(day(0))/T1.WAV")
        var c = BackupConfiguration(); c.soundAutoDetectEnabled = true
        c.soundAutoDetectPatterns = ["688*/PROJ_A/{jour}", "688*/PROJ_B/{jour}"]
        let vm = try editor(c)
        vm.refreshAutoDetectedSoundSources(volumes: [url("688")])
        XCTAssertEqual(Set(vm.sourcePaths), [url("688/PROJ_A/\(day(0))").path, url("688/PROJ_B/\(day(0))").path])
    }

    func test_twoSoundRules_withDifferentLastDays_keepBothFolders() throws {
        try write("688/PROJ_A/\(day(0))/T1.WAV"); try write("688/PROJ_B/\(day(-2))/T1.WAV")
        var c = BackupConfiguration(); c.soundAutoDetectEnabled = true
        c.soundAutoDetectPatterns = ["688*/PROJ_A/{jour}", "688*/PROJ_B/{jour}"]
        let vm = try editor(c)
        vm.refreshAutoDetectedSoundSources(volumes: [url("688")])
        vm.refreshAutoDetectedSoundSources(volumes: [url("688")])
        XCTAssertEqual(Set(vm.sourcePaths), [url("688/PROJ_A/\(day(0))").path, url("688/PROJ_B/\(day(-2))").path])
    }

    func test_aNewDay_replacesTheFolderOfTheDayBefore() throws {
        try write("688/PROJ/\(day(-1))/T1.WAV")
        var c = BackupConfiguration(); c.soundAutoDetectEnabled = true
        c.soundAutoDetectPatterns = ["688*/PROJ/{jour}"]
        let vm = try editor(c)
        vm.refreshAutoDetectedSoundSources(volumes: [url("688")])
        XCTAssertEqual(vm.sourcePaths, [url("688/PROJ/\(day(-1))").path])
        try write("688/PROJ/\(day(0))/T1.WAV")
        vm.refreshAutoDetectedSoundSources(volumes: [url("688")])
        XCTAssertEqual(vm.sourcePaths, [url("688/PROJ/\(day(0))").path])
    }

    func test_aRuleThatPickedTheDay_keepsTheWholeRecorderOut() throws {
        try write("688/PROJ/\(day(0))/T1.WAV"); try write("688/T0.WAV")
        var c = BackupConfiguration(); c.soundAutoDetectEnabled = true; c.cardAutoDetectEnabled = true
        c.soundAutoDetectPatterns = ["688*/PROJ/{jour}"]
        let vm = try editor(c)
        vm.refreshAutoDetectedSoundSources(volumes: [url("688")])
        vm.refreshAutoDetectedCards(volumes: [url("688")])
        XCTAssertEqual(vm.sourcePaths, [url("688/PROJ/\(day(0))").path])
        let quick = FilmDriveDetector.detect(film: vm.config, volumes: [url("688")], cardRole: { _ in .sound })
        XCTAssertEqual(quick.sources.map(\.path), [url("688/PROJ/\(day(0))").path])
    }

    // MARK: Recognition

    func test_soundFiledByProjectThenDate_isRecognised() throws {
        try write("REC/PROJECT/26Y12M09/T01.WAV")
        XCTAssertEqual(CameraCardDetector.detect(rootPath: url("REC").path)?.brand, .soundRecorder)
    }

    func test_soundDeepInAnUndatedFolder_isNotARecorder() throws {
        try write("SHUTTLE/PROJECT/AUDIO/T01.WAV")
        XCTAssertNil(CameraCardDetector.detect(rootPath: url("SHUTTLE").path))
    }

    func test_bothArriClipNameStyles_areRecognised() throws {
        try write("OLD/A001C001_240101_R1AB.mxf"); try write("NEW/A_0001C001_240101_120000_a1B2C.mxf")
        XCTAssertEqual(CameraCardDetector.detect(rootPath: url("OLD").path), CardSignature(brand: .arri, reelName: "A001"))
        XCTAssertEqual(CameraCardDetector.detect(rootPath: url("NEW").path), CardSignature(brand: .arri, reelName: "A_0001"))
    }

    // MARK: Unticked and refused drives

    func test_anotherCardAtTheSamePath_arrivesTicked() throws {
        try write("cards/A001/A.MOV")
        var c = BackupConfiguration(); c.sourcePaths = [url("cards/A001").path]
        let vm = try editor(c)
        vm.cardKey = { _ in "CARD-A|" }
        vm.setSourcesIncluded([url("cards/A001").path], false)
        vm.drivesDidChange()
        XCTAssertFalse(vm.isSourceIncluded(url("cards/A001").path), "the card that was unticked stays unticked")
        vm.cardKey = { _ in "CARD-B|" }
        vm.drivesDidChange()
        XCTAssertTrue(vm.isSourceIncluded(url("cards/A001").path))
    }

    func test_cardsWithoutAnIdentifier_areToldApartByTheirClips() throws {
        try write("cards/A001/C0001.MOV", bytes: 100_000)
        var c = BackupConfiguration(); c.sourcePaths = [url("cards/A001").path]
        let vm = try editor(c)
        vm.cardKey = { _ in "nouuid|" }
        vm.setSourcesIncluded([url("cards/A001").path], false)
        try write("cards/A001/C0002.MOV", bytes: 100_000)
        vm.drivesDidChange()
        XCTAssertFalse(vm.isSourceIncluded(url("cards/A001").path), "a new clip on the same card changes nothing")
        try fm.removeItem(at: url("cards/A001")); try write("cards/A001/C0001.MOV", bytes: 120_000)
        vm.drivesDidChange()
        XCTAssertTrue(vm.isSourceIncluded(url("cards/A001").path))
    }

    func test_quickCopy_offersAnotherCardAtAnUntickedPath() throws {
        try write("cards/A001/A.MOV")
        let path = url("cards/A001").path
        var c = BackupConfiguration(); c.sourcePaths = [path]
        c.excludedSourcePaths = [path]; c.excludedSourceCards = [path: "CARD-A|"]
        XCTAssertEqual(FilmDriveDetector.detect(film: c, volumes: [], cardKey: { _ in "CARD-A|" }).sources.map(\.path), [])
        XCTAssertEqual(FilmDriveDetector.detect(film: c, volumes: [], cardKey: { _ in "CARD-B|" }).sources.map(\.path), [path])
    }

    func test_notACard_beatsANameRule() throws {
        try write("ARCHIVE/x.mov"); try write("A001/x.mov")
        var c = BackupConfiguration(); c.sourceAutoDetectEnabled = true; c.sourceAutoDetectPatterns = ["A*"]
        c.soundAutoDetectEnabled = true; c.soundAutoDetectPatterns = ["ARCH*"]
        let vm = try editor(c)
        vm.isRefusedCard = { $0.lastPathComponent == "ARCHIVE" }
        vm.refreshAutoDetectedSources(volumes: [url("ARCHIVE"), url("A001")])
        vm.refreshAutoDetectedSoundSources(volumes: [url("ARCHIVE"), url("A001")])
        XCTAssertEqual(vm.sourcePaths, [url("A001").path])
        let quick = FilmDriveDetector.detect(film: c, volumes: [url("ARCHIVE"), url("A001")],
                                             isRefusedCard: { $0.lastPathComponent == "ARCHIVE" })
        XCTAssertEqual(quick.sources.map(\.path), [url("A001").path])
    }

    func test_quickCopy_respectsUntickedDrivesAndChosenFolders() throws {
        try write("BACKUP1/Film/x"); try write("BACKUP2/x")
        var c = BackupConfiguration(); c.destinationAutoDetectEnabled = true
        c.destinationAutoDetectPatterns = ["BACKUP*"]
        c.destinationPaths = [url("BACKUP1/Film").path, url("BACKUP2").path]
        c.excludedDestinationPaths = [url("BACKUP2").path]
        let found = FilmDriveDetector.detect(film: c, volumes: [url("BACKUP1"), url("BACKUP2")])
        XCTAssertEqual(found.destinations, [url("BACKUP1/Film").path])
    }

    // MARK: The Mac's own card slot

    func test_aCardInTheMacsOwnSlot_countsAsACard() {
        XCTAssertTrue(FilmDriveDetector.isCardOrDrive(isInternal: true, isRemovable: true, isEjectable: true))
        XCTAssertTrue(FilmDriveDetector.isCardOrDrive(isInternal: false, isRemovable: false, isEjectable: false))
        XCTAssertTrue(FilmDriveDetector.isCardOrDrive(isInternal: nil, isRemovable: nil, isEjectable: nil))
        XCTAssertFalse(FilmDriveDetector.isCardOrDrive(isInternal: true, isRemovable: false, isEjectable: false))
    }
}
