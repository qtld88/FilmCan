import XCTest
@testable import FilmCan

/// A roll name typed and not confirmed with Return is the one the run uses.
@MainActor
final class RollNameDraftTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("rolldraft-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp.appendingPathComponent("Untitled"), withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? fm.removeItem(at: tmp) }

    private var card: String { tmp.appendingPathComponent("Untitled").path }

    private func editor() throws -> BackupEditorViewModel {
        let store = tmp.appendingPathComponent("store")
        try fm.createDirectory(at: store, withIntermediateDirectories: true)
        let storage = ConfigurationStorage(baseDirectory: store)
        var config = BackupConfiguration()
        config.sourcePaths = [card]
        storage.add(config)
        return BackupEditorViewModel(config: config, storage: storage)
    }
    private func runName(_ vm: BackupEditorViewModel) -> String? {
        vm.config.withGenericRollNames(keyFor: { RollNumberer.cardKey(forPath: $0) }).runRollNames[card]
    }

    func test_aDraftIsCommittedWhenItSaysSomethingNew() {
        XCTAssertTrue(RollNameDrafts.shouldCommit("Interview", value: ""))
        XCTAssertTrue(RollNameDrafts.shouldCommit("Interview 2", value: "Interview"))
        XCTAssertFalse(RollNameDrafts.shouldCommit("Interview ", value: "Interview"))
        XCTAssertFalse(RollNameDrafts.shouldCommit("", value: "Interview"), "empty waits for Return")
        XCTAssertFalse(RollNameDrafts.shouldCommit("   ", value: "Interview"))
    }

    func test_aNameErasedAfterAPause_isNotLeftCutShort() {
        XCTAssertTrue(RollNameDrafts.shouldClear("", committedWhileTyping: true))
        XCTAssertFalse(RollNameDrafts.shouldClear("", committedWhileTyping: false), "the name it had stays")
        XCTAssertFalse(RollNameDrafts.shouldClear("Un", committedWhileTyping: true))
    }

    func test_runTakesTheNameStillBeingTyped() throws {
        let vm = try editor()
        let path = card
        RollNameDrafts.schedule(UUID()) { vm.setRollNameOverride("Interview", for: path) }
        RollNameDrafts.flush()
        XCTAssertEqual(runName(vm), "Interview")
    }

    func test_aPauseInTypingCommitsTheName_andOnlyTheLastOne() async throws {
        let vm = try editor()
        let path = card
        let field = UUID()
        var committed: [String] = []
        for name in ["Inter", "Interview"] {
            RollNameDrafts.schedule(field) {
                committed.append(name)
                vm.setRollNameOverride(name, for: path)
            }
        }
        XCTAssertEqual(committed, [])
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertEqual(committed, ["Interview"])
        XCTAssertEqual(runName(vm), "Interview")
    }
}
