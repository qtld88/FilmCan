import XCTest
@testable import FilmCan

/// "Stop the demo" removes the demo's own files and nothing else found on its drives.
@MainActor
final class DemoKeepsRealCopiesTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default
    private var suite = ""
    private var defaults: UserDefaults!
    private var storage: ConfigurationStorage!
    private var catalog: MediaCatalogStore!
    private var rollStore: RollNumberingStore!
    private var root: URL { tmp.appendingPathComponent("Demo") }
    private var layout: DemoSession.Layout { DemoSession.Layout(root: root) }

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("demokeep-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp.appendingPathComponent("data"), withIntermediateDirectories: true)
        suite = "filmcan.tests.demoKeep.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        storage = ConfigurationStorage(baseDirectory: tmp.appendingPathComponent("data"), userDefaults: defaults)
        catalog = MediaCatalogStore(fileURL: tmp.appendingPathComponent("catalog.json"))
        rollStore = RollNumberingStore(fileURL: tmp.appendingPathComponent("rolls.json"))
    }
    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
        try? fm.removeItem(at: tmp)
    }

    private func start() throws -> BackupConfiguration {
        try DemoSession.start(storage: storage, catalog: catalog, rollStore: rollStore,
                              root: root, clipBytes: 100_000, defaults: defaults)
    }
    private func end() -> DemoSession.StopOutcome {
        DemoSession.end(storage: storage, catalog: catalog, rollStore: rollStore, root: root, defaults: defaults)
    }
    @discardableResult
    private func write(_ url: URL, _ text: String = "real") throws -> Data {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = Data(text.utf8)
        try data.write(to: url)
        return data
    }
    private func kept(_ outcome: DemoSession.StopOutcome) -> [String] {
        guard case .keptFiles(let urls) = outcome else { return [] }
        return urls.map { $0.path.replacingOccurrences(of: root.path + "/", with: "") }.sorted()
    }

    func test_aRealCopyOnADemoDriveIsKeptWholeAndInPlace() throws {
        var demo = try start()
        let drive = layout.drives[0]
        let clip = try write(drive.appendingPathComponent("MY_CARD/REEL.mov"))
        let list = try write(drive.appendingPathComponent("MY_CARD/ascmhl/0001_MY_CARD.mhl"), "list")
        try write(drive.appendingPathComponent("Demo card A001/A001C001_DEMO.mov"), "demo")
        demo.name = "My real movie"
        storage.update(demo)

        XCTAssertEqual(kept(end()), ["Demo drive 1/MY_CARD"])
        XCTAssertEqual(try? Data(contentsOf: drive.appendingPathComponent("MY_CARD/REEL.mov")), clip)
        XCTAssertEqual(try? Data(contentsOf: drive.appendingPathComponent("MY_CARD/ascmhl/0001_MY_CARD.mhl")), list)
        XCTAssertFalse(fm.fileExists(atPath: drive.appendingPathComponent("Demo card A001").path))
        XCTAssertFalse(fm.fileExists(atPath: layout.drives[1].path))
        XCTAssertFalse(fm.fileExists(atPath: layout.cameraCard.path))
    }

    func test_aRealFileBesideTheDemoRollsKeepsItsChecksumList() throws {
        _ = try start()
        let drive = layout.drives[0]
        try write(drive.appendingPathComponent("REEL.mov"))
        try write(drive.appendingPathComponent("ascmhl/0001_REEL.mhl"), "list")
        XCTAssertEqual(kept(end()), ["Demo drive 1/REEL.mov"])
        XCTAssertTrue(fm.fileExists(atPath: drive.appendingPathComponent("ascmhl/0001_REEL.mhl").path))
    }

    func test_aFolderHoldingOneRealFileAmongDemoClipsIsKeptWhole() throws {
        _ = try start()
        let folder = layout.drives[0].appendingPathComponent("Demo card A001")
        try write(folder.appendingPathComponent("A001C001_DEMO.mov"), "demo")
        try write(folder.appendingPathComponent("notes.txt"))
        XCTAssertEqual(kept(end()), ["Demo drive 1/Demo card A001"])
        XCTAssertTrue(fm.fileExists(atPath: folder.appendingPathComponent("A001C001_DEMO.mov").path))
    }

    func test_aLinkIsNeverFollowed() throws {
        _ = try start()
        let outside = tmp.appendingPathComponent("outside")
        try write(outside.appendingPathComponent("REEL.mov"))
        try fm.createSymbolicLink(at: layout.drives[0].appendingPathComponent("link"), withDestinationURL: outside)
        XCTAssertEqual(kept(end()), ["Demo drive 1/link"])
        XCTAssertTrue(fm.fileExists(atPath: outside.appendingPathComponent("REEL.mov").path))
    }

    func test_anUnreadableFolderIsKept() throws {
        _ = try start()
        let folder = layout.drives[0].appendingPathComponent("locked")
        try write(folder.appendingPathComponent("REEL.mov"))
        chmod(folder.path, 0)
        defer { chmod(folder.path, 0o755) }
        XCTAssertEqual(kept(end()), ["Demo drive 1/locked"])
    }

    func test_aNewDemoStartsOverKeptFiles() throws {
        _ = try start()
        let real = layout.drives[0].appendingPathComponent("MY_CARD/REEL.mov")
        let clip = try write(real)
        _ = end()
        _ = try start()
        XCTAssertEqual(try? Data(contentsOf: real), clip)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: layout.cameraCard.path).count, DemoSession.cameraClipCount)
    }

    func test_aDemoCopyWithLogAndReportLeavesNothingBehind() async throws {
        let shared = AppState.shared.storage
        var demo = try DemoSession.start(storage: shared, catalog: .shared, rollStore: .shared,
                                         root: root, clipBytes: 100_000, defaults: defaults)
        demo.logEnabled = true
        demo.reportEnabled = true
        // A log name of the user's own: it is found through the run's history.
        demo.logFileNameTemplate = "my log {datetime}"
        shared.update(demo)
        let vm = TransferViewModel(isBackgroundWorker: true)
        await vm.startTransfer(config: demo)
        XCTAssertEqual(vm.results.map(\.success), [true, true], "setup")
        for _ in 0..<600 where ReportJobs.shared.running > 0 {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let written = fm.enumerator(atPath: root.path)?.allObjects as? [String] ?? []
        XCTAssertEqual(written.filter { $0.hasSuffix(".pdf") }.count, 2, "setup: \(written)")

        let outcome = DemoSession.end(storage: shared, catalog: .shared, rollStore: .shared,
                                      root: root, defaults: defaults)

        XCTAssertEqual(outcome, .stopped)
        XCTAssertFalse(fm.fileExists(atPath: root.path),
                       "\(fm.enumerator(atPath: root.path)?.allObjects as? [String] ?? [])")
    }
}
