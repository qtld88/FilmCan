import XCTest
import Combine
@testable import FilmCan

@MainActor
final class OrganizationEditorModelTests: XCTestCase {
    private func makeVM() -> BackupEditorViewModel {
        BackupEditorViewModel(config: BackupConfiguration())
    }

    func test_readsThroughToViewModel() {
        let vm = makeVM(); vm.episode = "EP101"
        let model = OrganizationEditorModel(viewModel: vm)
        XCTAssertEqual(model.episode, "EP101")
    }

    func test_writeThroughPersists() {
        let vm = makeVM()
        let model = OrganizationEditorModel(viewModel: vm)
        model.episode = "EP202"
        XCTAssertEqual(vm.episode, "EP202")
        XCTAssertEqual(vm.config.episode, "EP202")
    }

    func test_publishesOnOrgEdit() {
        let vm = makeVM()
        let model = OrganizationEditorModel(viewModel: vm)
        var fired = false
        let c = model.objectWillChange.sink { _ in fired = true }
        model.cardsFolderText = "ARRI/{date}"
        XCTAssertTrue(fired); c.cancel()
    }

    func test_doesNotPublishOnUnrelatedViewModelChange() {
        let vm = makeVM()
        let model = OrganizationEditorModel(viewModel: vm)
        var fired = false
        let c = model.objectWillChange.sink { _ in fired = true }
        vm.sourceAutoDetectEnabled.toggle()
        XCTAssertFalse(fired); c.cancel()
    }

    // MARK: Start from

    private func ownedMovie(_ started: (config: BackupConfiguration, preset: OrganizationPreset?)) throws
        -> (BackupEditorViewModel, OrganizationEditorModel) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let storage = ConfigurationStorage(baseDirectory: dir)
        if let preset = started.preset { storage.organizationPresets.append(preset) }
        storage.add(started.config)
        let vm = BackupEditorViewModel(config: started.config, storage: storage)
        return (vm, OrganizationEditorModel(viewModel: vm))
    }

    private func point(_ id: String) throws -> FolderStructure.StartingPoint {
        try XCTUnwrap(FolderStructure.startingPoints.first { $0.id == id })
    }

    func test_startFrom_showsTheModelInUse_thenCustom() throws {
        let started = FilmStarter.blank(name: "Start")
        let (_, model) = try ownedMovie((started.config, started.preset))
        model.start(from: try point("oneDay"))
        XCTAssertEqual(model.startFromTitle, "One day")
        model.cardsFolderText = "Somewhere/{date}"
        XCTAssertEqual(model.startFromTitle, "Custom")
    }

    func test_startFromNetflix_appliesTheWholeModel_andLeavingItRemovesTheChecks() throws {
        let started = FilmStarter.blank(name: "Start")
        let (vm, model) = try ownedMovie((started.config, started.preset))
        model.start(from: try point(FolderStructure.netflixStartingPointId))
        XCTAssertTrue(model.isNetflixPresetSelected)
        XCTAssertEqual(model.startFromTitle, "Netflix Ingest")
        XCTAssertEqual(vm.config.customLogPath, OrganizationPreset.netflixReportsFolder)

        model.cardsFolderText = "{date}/Camera_Media"
        XCTAssertEqual(model.startFromTitle, "Netflix Ingest (edited)")
        XCTAssertEqual(model.cardsFolderText, "{date}/Camera_Media")

        model.start(from: try point("oneDay"))
        XCTAssertFalse(model.isNetflixPresetSelected)
        XCTAssertEqual(model.startFromTitle, "One day")
        XCTAssertEqual(vm.config.customLogPath, "")
        XCTAssertEqual(vm.config.logLocation, .sameAsDestination)
        XCTAssertEqual(vm.runPreset?.folderTemplate, try point("oneDay").structure.cameraTemplate)
    }

    func test_leavingNetflix_keepsALogFolderTheUserChose() throws {
        let started = FilmStarter.netflixIngest(name: "Start")
        let (vm, model) = try ownedMovie((started.config, started.preset))
        vm.config.logLocation = .custom
        vm.config.customLogPath = "/Volumes/Logs"
        model.start(from: try point("oneDay"))
        XCTAssertEqual(vm.config.customLogPath, "/Volumes/Logs")
        XCTAssertEqual(vm.config.logLocation, .custom)
    }

    func test_verifyChoiceIsNoLongerOfferedButStillReadable() {
        XCTAssertFalse(OrganizationPreset.DuplicatePolicy.choices.contains(.verify))
        XCTAssertEqual(OrganizationPreset.DuplicatePolicy.verify.displayName, "Ask each time")
    }
}
