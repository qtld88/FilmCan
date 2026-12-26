import XCTest
@testable import FilmCan

/// A recorder's day folder the user added stays in the list; one auto-detection added is
/// still replaced by today's.
@MainActor
final class HandPickedDayFolderTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default
    private var today = ""
    private var yesterday = ""

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("handday-\(UUID().uuidString)")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yy'Y'MM'M'dd"
        today = formatter.string(from: Date())
        yesterday = formatter.string(from: Date(timeIntervalSinceNow: -86_400))
        try recordDay(yesterday)
    }
    override func tearDown() async throws { try? fm.removeItem(at: tmp) }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func recordDay(_ day: String) throws {
        try fm.createDirectory(at: url("ZOOM/\(day)"), withIntermediateDirectories: true)
        for i in 1...4 { try Data([1, 2, 3]).write(to: url("ZOOM/\(day)/T\(i).WAV")) }
    }
    private func editor() throws -> (BackupEditorViewModel, ConfigurationStorage) {
        try fm.createDirectory(at: url("store"), withIntermediateDirectories: true)
        let storage = ConfigurationStorage(baseDirectory: url("store"))
        var config = BackupConfiguration()
        config.cardAutoDetectEnabled = true
        config.soundDayFolderAutoDetect = true
        storage.add(config)
        return (BackupEditorViewModel(config: config, storage: storage), storage)
    }
    private func refresh(_ vm: BackupEditorViewModel) {
        vm.refreshAutoDetectedCards(volumes: [url("ZOOM")])
    }
    private func days(_ vm: BackupEditorViewModel) -> [String] {
        vm.sourcePaths.map { ($0 as NSString).lastPathComponent }.sorted()
    }

    func test_aDayAddedByHand_staysInTheList() throws {
        try recordDay(today)
        let (vm, _) = try editor()
        refresh(vm)
        XCTAssertEqual(days(vm), [today], "setup")
        vm.addSource(url("ZOOM/\(yesterday)").path)
        refresh(vm)
        XCTAssertEqual(days(vm), [yesterday, today].sorted())
    }

    func test_aDayDroppedOrPickedInTheList_staysInTheList() throws {
        try recordDay(today)
        let (vm, _) = try editor()
        refresh(vm)
        vm.sourcePaths = vm.sourcePaths + [url("ZOOM/\(yesterday)").path]
        refresh(vm)
        XCTAssertEqual(days(vm), [yesterday, today].sorted())
    }

    func test_aDayAddedByAutoDetection_isStillReplacedByTodays() throws {
        let (vm, _) = try editor()
        refresh(vm)
        XCTAssertEqual(days(vm), [yesterday], "setup")
        try recordDay(today)
        refresh(vm)
        XCTAssertEqual(days(vm), [today])
    }

    func test_theChoiceIsSaved_andForgottenWithTheSource() throws {
        let (vm, _) = try editor()
        let path = url("ZOOM/\(yesterday)").path
        vm.addSource(path)
        let saved = ConfigurationStorage(baseDirectory: url("store")).configurations.first
        XCTAssertEqual(saved?.handPickedDayFolders, [path])
        vm.removeSource(at: 0)
        XCTAssertEqual(vm.config.handPickedDayFolders, [])
        vm.sourcePaths = [path]
        vm.sourcePaths = []
        XCTAssertEqual(vm.config.handPickedDayFolders, [])
    }
}
