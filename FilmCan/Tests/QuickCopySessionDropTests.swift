import XCTest
@testable import FilmCan

@MainActor
final class QuickCopySessionDropTests: XCTestCase {
    var tmp: URL!
    let fm = FileManager.default

    override func setUpWithError() throws {
        tmp = fm.temporaryDirectory.appendingPathComponent("qc-drop-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: tmp)
    }

    private func dir(_ name: String) throws -> String {
        let url = tmp.appendingPathComponent(name)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path
    }

    private func file(_ name: String) throws -> String {
        let url = tmp.appendingPathComponent(name)
        try Data(repeating: 1, count: 16).write(to: url)
        return url.path
    }

    private func makeSession(_ paths: [String]) -> QuickCopySession {
        let storage = ConfigurationStorage(baseDirectory: tmp.appendingPathComponent("store"))
        let defaults = UserDefaults(suiteName: "qc-drop-\(UUID().uuidString)")!
        return QuickCopySession(paths: paths, storage: storage, defaults: defaults)
    }

    func test_anotherCardAtTheSamePlace_getsItsOwnNameAndKind() async throws {
        let card = try dir("Untitled")
        let clip = URL(fileURLWithPath: card).appendingPathComponent("C0001.MP4")
        try Data(repeating: 1, count: 2_000_000).write(to: clip)
        let session = makeSession([card])
        await session.checkCards()
        session.form.setRollNameOverride("Drone", for: card)
        session.form.setKind(.sound, for: card)
        await session.checkCards()
        XCTAssertEqual(session.form.rollNameOverrides[card], "Drone", "same card: what was typed stays")
        XCTAssertEqual(session.form.items.first?.kind, .sound)

        try fm.removeItem(at: clip)
        try Data(repeating: 2, count: 3_000_000).write(to: clip.deletingLastPathComponent().appendingPathComponent("C0099.MP4"))
        await session.checkCards()
        XCTAssertNotEqual(session.form.rollNameOverrides[card], "Drone")
        XCTAssertEqual(session.form.items.first?.kind, .camera)
    }

    func test_addSources_appendsNewSkipsKnownDuplicatesAndMissing() throws {
        let a = try dir("A001")
        let b = try dir("A002")
        let wav = try file("take.wav")
        let session = makeSession([a])

        session.addSources([a, b, b, wav, tmp.appendingPathComponent("gone").path])

        XCTAssertEqual(session.form.items.map(\.path), [a, b, wav])
    }

    func test_addDestinations_acceptsFoldersOnly_noDuplicates() throws {
        let src = try dir("A001")
        let d1 = try dir("SSD1")
        let loose = try file("notes.txt")
        let session = makeSession([src])

        session.addDestinations([d1, loose, d1])
        session.addDestinations([d1])

        XCTAssertEqual(session.form.destinations, [d1])
    }

    func test_refreshFilmDrives_followsCardInAndOut_offTheSavedMovie() async throws {
        let card = tmp.appendingPathComponent("A001")
        var film = BackupConfiguration()
        film.name = "Movie"
        film.sourcePaths = [card.path]
        let session = makeSession([])
        session.form.savedFilms = [film]
        session.selectFilm(film.id)
        XCTAssertTrue(session.form.items.isEmpty)

        _ = try dir("A001")
        await session.refreshFilmDrives()
        XCTAssertEqual(session.form.items.map(\.path), [card.path])

        try fm.removeItem(at: card)
        await session.refreshFilmDrives()
        XCTAssertTrue(session.form.items.isEmpty)
    }

    func test_refreshFilmDrives_signalDuringACheck_runsAgain() async throws {
        var film = BackupConfiguration()
        film.sourcePaths = [tmp.appendingPathComponent("A001").path]
        let session = makeSession([])
        session.form.savedFilms = [film]
        session.selectFilm(film.id)
        let first = Task { await session.refreshFilmDrives() }
        await Task.yield()
        let card = try dir("A001")
        await session.refreshFilmDrives()
        await first.value
        XCTAssertEqual(session.form.items.map(\.path), [card])
    }

    func test_runConfiguration_skipsUnpluggedDestination_keepsItListed() throws {
        let card = try dir("A001")
        let here = try dir("SSD")
        let away = try dir("RAID")
        let session = makeSession([card])
        session.addDestinations([here, away])
        try fm.removeItem(atPath: away)

        XCTAssertTrue(session.form.canRun)
        XCTAssertEqual(session.prepareRunConfiguration()?.destinationPaths, [here])
        XCTAssertEqual(session.runDestinations, [here])
        XCTAssertEqual(session.form.destinations, [here, away])

        _ = try dir("RAID")
        XCTAssertEqual(session.runDestinations, [here])
        XCTAssertEqual(session.prepareRunConfiguration()?.destinationPaths, [here, away])

        try fm.removeItem(atPath: here)
        try fm.removeItem(atPath: away)
        XCTAssertNil(session.prepareRunConfiguration())
    }

    func test_followingDrives_startsAndStopsOnce() {
        let session = makeSession([])
        let before = DriveListTicker.shared.attachedCount
        session.startFollowingDrives()
        session.startFollowingDrives()
        XCTAssertEqual(DriveListTicker.shared.attachedCount, before + 1)
        session.stopFollowingDrives()
        session.stopFollowingDrives()
        XCTAssertEqual(DriveListTicker.shared.attachedCount, before)
    }
}
