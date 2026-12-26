import XCTest
@testable import FilmCan

/// The window never waits for a disk: drives are read off the main thread, answers come from memory.
@MainActor
final class DrivesOffMainTests: XCTestCase {
    private let fm = FileManager.default
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = fm.temporaryDirectory.appendingPathComponent("drives-off-main-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: tmp) }

    private func folder(_ path: String) throws -> URL {
        let url = tmp.appendingPathComponent(path)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func editor(_ config: BackupConfiguration) throws -> BackupEditorViewModel {
        let storage = ConfigurationStorage(baseDirectory: try folder("store"))
        storage.add(config)
        return BackupEditorViewModel(config: config, storage: storage)
    }

    func test_scan_findsWhatTheRulesFind_andIsAppliedWithoutReadingTheDrives() throws {
        let sony = try folder("vol/A001"), zoom = try folder("vol/ZOOM"), shuttle = try folder("vol/SHUTTLE")
        _ = try folder("vol/SHUTTLE/Backup")
        try fm.createDirectory(at: zoom.appendingPathComponent("SOUND"), withIntermediateDirectories: true)
        var c = BackupConfiguration()
        c.sourceAutoDetectEnabled = true; c.sourceAutoDetectPatterns = ["A0*"]
        c.soundAutoDetectEnabled = true; c.soundAutoDetectPatterns = ["ZOOM/SOUND"]
        c.destinationAutoDetectEnabled = true; c.destinationAutoDetectPatterns = ["SHUTTLE/Backup"]
        c.cardAutoDetectEnabled = false

        let scan = DriveScan.read(film: c, volumes: [sony, zoom, shuttle])
        // Gone from the disk: only the scan can still name them.
        try fm.removeItem(at: tmp.appendingPathComponent("vol"))
        let vm = try editor(c)
        vm.apply(scan)
        XCTAssertEqual(vm.config.sourcePaths, [sony.path, zoom.appendingPathComponent("SOUND").path])
        XCTAssertEqual(vm.config.sourceMediaKinds[zoom.appendingPathComponent("SOUND").path], .sound)
        XCTAssertEqual(vm.config.destinationPaths, [shuttle.appendingPathComponent("Backup").path])
    }

    func test_aDriveThatDoesNotAnswer_isGivenUp() async {
        let started = Date()
        let answer = await DriveScan.firstAnswer(within: 0.2) { () -> Int in Thread.sleep(forTimeInterval: 3); return 1 }
        XCTAssertNil(answer)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        let quick = await DriveScan.firstAnswer(within: 5) { 7 }
        XCTAssertEqual(quick, 7)
    }

    func test_presence_asksTheDiskOnce_andNeverOnTheMainThread() async throws {
        let looks = Looks()
        let presence = PathPresence(center: NotificationCenter()) { path in
            looks.note(onMain: Thread.isMainThread)
            return path == "/there" ? .folder : .missing
        }
        for _ in 0..<200 { XCTAssertTrue(presence.exists("/gone"), "nothing is said to be missing before the disk answered") }
        _ = presence.kind("/there")
        for _ in 0..<100 where presence.known.count < 2 { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertFalse(presence.exists("/gone"))
        XCTAssertEqual(presence.kind("/there"), .folder)
        for _ in 0..<200 { _ = presence.exists("/gone") }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertLessThanOrEqual(looks.count, 4)
        XCTAssertFalse(looks.anyOnMain)
    }

    func test_presence_followsTheDriveTick() async throws {
        let center = NotificationCenter()
        let path = tmp.appendingPathComponent("new").path
        let presence = PathPresence(center: center)
        _ = presence.kind(path)
        for _ in 0..<100 where presence.known[path] == nil { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(presence.kind(path), .missing)
        try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        center.post(name: .filmCanDriveListChanged, object: nil)
        for _ in 0..<100 where presence.known[path] != .folder { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(presence.kind(path), .folder)
    }

    private final class Looks: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [Bool] = []
        func note(onMain: Bool) { lock.lock(); all.append(onMain); lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return all.count }
        var anyOnMain: Bool { lock.lock(); defer { lock.unlock() }; return all.contains(true) }
    }
}
