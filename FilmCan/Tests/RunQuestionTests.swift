import XCTest
@testable import FilmCan

/// What a click on Run asks or announces before the copy, and what it leaves out.
@MainActor
final class RunQuestionTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        let base = fm.temporaryDirectory.appendingPathComponent("runquestion-" + UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        root = URL(fileURLWithPath: String(cString: realpath(base.path, nil)))
    }

    override func tearDown() { try? fm.removeItem(at: root) }

    private func url(_ rel: String) -> URL { root.appendingPathComponent(rel) }

    private func write(_ rel: String, bytes: Int = 80_000) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: url(rel))
    }

    private func day(_ offset: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yy'Y'MM'M'dd"
        return f.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Date())!)
    }

    // MARK: Sound recorded before midnight

    private func offered(listed: [String] = [], rolls: [CatalogRoll] = []) -> [String] {
        let recorder = url("688").path
        return PreviousDaySound.folders(sources: [url("688/P/\(day(0))").path], listed: listed, rolls: rolls,
                                        root: { $0.hasPrefix(recorder) ? recorder : nil })
    }

    private func roll(of folder: String, finished: Bool, missing: [String]? = nil) -> CatalogRoll {
        CatalogRoll(projectName: "M", shootDay: "1", rollName: "S", mediaKind: .sound, sourcePath: folder,
                    firstBackedUp: Date(), files: [],
                    copies: [CatalogCopy(destVolumeUUID: "D", destVolumeName: "D", rollFolderPath: "/Volumes/D/S",
                                         verified: true, date: Date(), missingFiles: missing, finished: finished)],
                    clipKeys: CardFingerprint.keys(forSource: folder))
    }

    func test_yesterdaysFolder_isOfferedUntilAFinishedCopyHoldsIt() throws {
        try write("688/P/\(day(0))/T2.WAV"); try write("688/P/\(day(-1))/T1.WAV")
        let before = url("688/P/\(day(-1))").path
        XCTAssertEqual(offered(), [before])
        XCTAssertEqual(offered(rolls: [roll(of: before, finished: false)]), [before])
        XCTAssertEqual(offered(rolls: [roll(of: before, finished: true, missing: ["T1.WAV"])]), [before])
        XCTAssertEqual(offered(rolls: [roll(of: before, finished: true)]), [])
        XCTAssertEqual(offered(listed: [before]), [])
    }

    func test_yesterdaysFolder_withATakeAddedSinceItsCopy_isOffered() throws {
        try write("688/P/\(day(0))/T3.WAV"); try write("688/P/\(day(-1))/T1.WAV")
        let before = url("688/P/\(day(-1))").path
        let copied = roll(of: before, finished: true)
        try write("688/P/\(day(-1))/T2.WAV", bytes: 90_000)
        XCTAssertEqual(offered(rolls: [copied]), [before])
    }

    func test_anOlderFolder_isNotOffered() throws {
        try write("688/P/\(day(0))/T2.WAV"); try write("688/P/\(day(-2))/T1.WAV")
        XCTAssertEqual(offered(), [])
    }

    // MARK: Cards that are not there

    private func movie(_ cards: [String]) throws -> BackupConfiguration {
        try fm.createDirectory(at: url("d"), withIntermediateDirectories: true)
        var c = BackupConfiguration()
        c.sourcePaths = cards.map { url($0).path }
        c.destinationPaths = [url("d").path]
        c.logEnabled = false
        c.reportEnabled = false
        return c
    }

    private func editor(_ c: BackupConfiguration) throws -> BackupEditorViewModel {
        try fm.createDirectory(at: url("store"), withIntermediateDirectories: true)
        let storage = ConfigurationStorage(baseDirectory: url("store"))
        storage.add(c)
        return BackupEditorViewModel(config: c, storage: storage)
    }

    func test_aCardThatWasEjected_doesNotKeepTheOthersFromBeingCopied() async throws {
        try write("A001/a.mov")
        let c = try movie(["A001", "GONE"])
        XCTAssertTrue(try editor(c).validate())
        let vm = TransferViewModel(isBackgroundWorker: true)
        await vm.startTransfer(config: c)
        XCTAssertTrue(fm.fileExists(atPath: url("d/A001/a.mov").path))
        XCTAssertEqual(vm.results.first?.success, true)
        XCTAssertTrue(vm.results.first?.warningMessage?.contains("GONE") == true)
    }

    func test_withNoCardThere_runIsRefused() throws {
        let c = try movie(["GONE"])
        XCTAssertFalse(try editor(c).validate())
        XCTAssertTrue(RunSubtitle.notConnected(["A", "B", "C", "D"], others: 1).contains("1"))
    }

    func test_addedSoundFolders_areTaggedSound() throws {
        try write("688/P/\(day(-1))/T1.WAV")
        let folder = url("688/P/\(day(-1))").path
        let vm = try editor(try movie([]))
        vm.addSoundFolders([folder])
        XCTAssertEqual(vm.sourcePaths, [folder])
        XCTAssertEqual(vm.mediaKind(for: folder), .sound)
    }

    // MARK: A question outlives the movie's editor

    func test_aQuestion_staysUntilItIsAnswered_onceOnly() {
        let run = RunPreparation(), a = UUID(), b = UUID()
        run.begin(a)
        XCTAssertTrue(run.isPreparing(a))
        run.ask(.init(configId: a, movie: "A", step: .space, message: "m"))
        XCTAssertEqual(run.question(selected: b)?.configId, a, "shown while another movie is on screen")
        XCTAssertTrue(run.isPreparing(a)); XCTAssertFalse(run.isPreparing(b))
        let asked = run.question(selected: a)!
        XCTAssertTrue(run.goOn(asked)); XCTAssertFalse(run.goOn(asked))
        XCTAssertTrue(run.isAnswered(.space, for: a))
        XCTAssertFalse(run.isPreparing(a))
        run.startOver(a)
        XCTAssertFalse(run.isAnswered(.space, for: a))
    }

    func test_aCancelledQuestion_leavesTheRunFree() {
        let run = RunPreparation(), a = UUID()
        run.ask(.init(configId: a, movie: "A", step: .earlierCopy, message: "m"))
        run.cancel(run.question(selected: a)!)
        XCTAssertFalse(run.isPreparing(a))
        XCTAssertNil(run.question(selected: a))
    }

    func test_anAnswerForAnotherMovie_resumesThereOnce() {
        let run = RunPreparation(), a = UUID()
        run.resumeLater(a)
        XCTAssertTrue(run.takeResume(a)); XCTAssertFalse(run.takeResume(a))
    }
}
