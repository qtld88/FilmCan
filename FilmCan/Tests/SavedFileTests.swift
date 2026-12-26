import XCTest
@testable import FilmCan

/// FilmCan's own files: a damaged one gives way to the save before, and the user is told.
@MainActor
final class SavedFileTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("saved-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func damage(_ name: String) throws {
        try Data("{ cut".utf8).write(to: dir.appendingPathComponent(name))
    }
    private var names: [String] { (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] }

    private func roll(_ name: String) -> CatalogRoll {
        CatalogRoll(configId: nil, projectName: "Film", shootDay: "1", rollName: name, mediaKind: .camera,
                    sourcePath: "/Volumes/\(name)", firstBackedUp: Date(timeIntervalSince1970: 1_000), files: [], copies: [])
    }

    func test_damagedCatalog_comesBackFromTheSaveBefore_andSaysSo() throws {
        let url = dir.appendingPathComponent("catalog.json")
        let store = MediaCatalogStore(fileURL: url)
        store.merge(roll("A001")); store.save()
        store.merge(roll("A002")); store.save()
        XCTAssertNil(store.notice)
        try damage("catalog.json")

        let reopened = MediaCatalogStore(fileURL: url)
        XCTAssertEqual(reopened.rolls.map(\.rollName), ["A001"])
        XCTAssertNotNil(reopened.notice)
        XCTAssertTrue(names.contains { $0.hasPrefix("catalog.json.corrupt-") }, "\(names)")
        reopened.save()
        XCTAssertEqual(MediaCatalogStore(fileURL: url).rolls.map(\.rollName), ["A001"])
        XCTAssertNil(MediaCatalogStore(fileURL: url).notice)
    }

    func test_damagedCatalogWithoutEarlierSave_saysItStartsEmpty() throws {
        try damage("catalog.json")
        let store = MediaCatalogStore(fileURL: dir.appendingPathComponent("catalog.json"))
        XCTAssertTrue(store.rolls.isEmpty)
        XCTAssertNotNil(store.notice)
    }

    func test_damagedRollNumbers_comeBackFromTheSaveBefore_andSaySo() throws {
        let url = dir.appendingPathComponent("roll-numbering.json"), movie = UUID()
        let store = RollNumberingStore(fileURL: url)
        var state = RollNumberingStore.ConfigState()
        state.assignments = ["card": "A007"]
        store.update(state, for: movie)
        state.assignments["other"] = "A008"
        store.update(state, for: movie)
        try damage("roll-numbering.json")

        let reopened = RollNumberingStore(fileURL: url)
        XCTAssertEqual(reopened.state(for: movie).assignments, ["card": "A007"])
        XCTAssertNotNil(reopened.notice)
    }

    func test_rollNumbersThatCannotBeSaved_sayso_untilASaveWorks() throws {
        let folder = dir.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = RollNumberingStore(fileURL: folder.appendingPathComponent("roll-numbering.json"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        store.update(.init(), for: UUID())
        XCTAssertNotNil(store.notice)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        store.update(.init(), for: UUID())
        XCTAssertNil(store.notice)
    }

    func test_damagedMovies_comeBackFromTheSaveBefore_andSaySo() throws {
        let storage = ConfigurationStorage(baseDirectory: dir)
        var movie = BackupConfiguration(); movie.name = "Movie A"
        storage.add(movie)
        storage.save()
        try damage("configs.json")

        let reopened = ConfigurationStorage(baseDirectory: dir)
        XCTAssertEqual(reopened.configurations.map(\.name), ["Movie A"])
        XCTAssertEqual(reopened.restoredNotices.count, 1)
        XCTAssertNil(reopened.lastLoadError)
        XCTAssertFalse(reopened.saveIsBlocked)
        XCTAssertTrue(reopened.save())
        let again = ConfigurationStorage(baseDirectory: dir)
        XCTAssertEqual(again.configurations.map(\.name), ["Movie A"])
        XCTAssertEqual(again.restoredNotices, [], "said once")
        XCTAssertNil(again.lastLoadError)
    }
}
