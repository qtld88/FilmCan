import XCTest
@testable import FilmCan

/// A source added by hand in the main window gets Camera or Sound from its content,
/// the same guess Quick Copy makes.
@MainActor
final class ManualSourceMediaKindTests: XCTestCase {
    private func folder(_ files: [String]) throws -> String {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        for name in files {
            try Data([1, 2, 3]).write(to: dir.appendingPathComponent(name))
        }
        return dir.path
    }

    private func makeVM() throws -> BackupEditorViewModel {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let storage = ConfigurationStorage(baseDirectory: dir)
        let config = BackupConfiguration()
        storage.add(config)
        return BackupEditorViewModel(config: config, storage: storage)
    }

    func test_soundFolderAddedThroughBinding_isTaggedSound() throws {
        let vm = try makeVM()
        let sound = try folder(["T001.wav", "T002.wav"])
        vm.sourcePaths = vm.sourcePaths + [sound]
        XCTAssertEqual(vm.mediaKind(for: sound), .sound)
    }

    func test_soundFolderAddedThroughAddSource_isTaggedSound() throws {
        let vm = try makeVM()
        let sound = try folder(["T001.wav"])
        vm.addSource(sound)
        XCTAssertEqual(vm.mediaKind(for: sound), .sound)
    }

    func test_cameraFolder_staysCamera() throws {
        let vm = try makeVM()
        let camera = try folder(["A001C001.mov", "A001C002.mov"])
        vm.sourcePaths = [camera]
        XCTAssertEqual(vm.mediaKind(for: camera), .camera)
    }

    func test_existingChoiceIsKept_whenSourcesAreReordered() throws {
        let vm = try makeVM()
        let sound = try folder(["T001.wav"])
        let camera = try folder(["A001C001.mov"])
        vm.sourcePaths = [sound, camera]
        vm.setMediaKind(.camera, for: sound)
        vm.sourcePaths = [camera, sound]
        XCTAssertEqual(vm.mediaKind(for: sound), .camera)
    }
}
