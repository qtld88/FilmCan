import XCTest
@testable import FilmCan

/// Fast reads samples of the card a second time, Paranoid all of it. A Paranoid run that
/// skips what Fast left there says so: it did not check those clips the Paranoid way.
@MainActor
final class SampledSkipTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default
    private let big = 5 << 20

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("sampled-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? fm.removeItem(at: tmp) }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func write(_ rel: String, _ n: Int) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(count: n); d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try d.write(to: url(rel))
    }
    private func run(_ mode: VerifyMode, change: (inout BackupConfiguration) -> Void = { _ in },
                     adjust: ((inout FanOutCopier.Configuration) -> Void)? = nil) async throws -> TransferViewModel {
        try fm.createDirectory(at: url("d"), withIntermediateDirectories: true)
        var c = BackupConfiguration()
        c.sourcePaths = [url("A001").path]; c.destinationPaths = [url("d").path]
        c.logEnabled = false; c.reportEnabled = false; c.engineOptions.verificationMode = mode
        change(&c)
        let vm = TransferViewModel(isBackgroundWorker: true)
        vm._testAdjustConfig = adjust
        await vm.startTransfer(config: c)
        return vm
    }
    private func said(_ vm: TransferViewModel) -> String {
        ((vm.results.first?.warningMessage).map { [$0] } ?? vm.alreadyBackedUp?.warnings ?? []).joined(separator: " ")
    }
    private let phrase = "checked in Fast"

    func test_paranoidAfterFast_saysHowManyClipsItDidNotReadAgain() async throws {
        try write("A001/a.mov", big); try write("A001/b.mov", big); try write("A001/small.xml", 900)
        _ = try await run(.fast)
        try write("A001/c.mov", big)
        let vm = try await run(.paranoid)
        let result = try XCTUnwrap(vm.results.first)
        XCTAssertTrue(result.success)
        XCTAssertTrue(said(vm).contains("2 files already on this drive were " + phrase), said(vm))
        let report = BackupReport.build(result: result, config: BackupConfiguration(), appVersion: "1")
        XCTAssertTrue(report.warning?.contains(phrase) == true, report.warning ?? "nothing in the report")
    }

    func test_paranoidAfterFast_withNothingToCopy_saysItToo() async throws {
        try write("A001/a.mov", big)
        _ = try await run(.fast)
        let vm = try await run(.paranoid)
        XCTAssertNotNil(vm.alreadyBackedUp, "scene")
        XCTAssertTrue(said(vm).contains("1 file already on this drive was " + phrase), said(vm))
    }

    func test_whatWasReadInFullTwice_isNotNamed() async throws {
        try write("A001/small.mov", 2 << 20)   // Fast reads every piece of it again
        _ = try await run(.fast)
        try write("A001/a.mov", big)
        _ = try await run(.paranoid)
        let vm = try await run(.paranoid)
        XCTAssertNotNil(vm.alreadyBackedUp, "scene")
        XCTAssertFalse(said(vm).contains(phrase), said(vm))
    }

    func test_fastAfterFast_saysNothing() async throws {
        try write("A001/a.mov", big)
        _ = try await run(.fast)
        let vm = try await run(.fast)
        XCTAssertFalse(said(vm).contains(phrase), said(vm))
    }

    func test_reVerify_readsTheCard_andSettlesIt() async throws {
        try write("A001/a.mov", big)
        _ = try await run(.fast)
        let checked = try await run(.paranoid) { $0.reVerifyExistingOnResume = true }
        XCTAssertFalse(said(checked).contains(phrase), said(checked))
        let vm = try await run(.paranoid)
        XCTAssertFalse(said(vm).contains(phrase), said(vm))
    }

    func test_paranoidRecopy_settlesIt() async throws {
        try write("A001/a.mov", big)
        _ = try await run(.fast)
        _ = try await run(.paranoid) { $0.forceRecopy = true; $0.duplicatePolicy = .overwrite }
        let vm = try await run(.paranoid)
        XCTAssertFalse(said(vm).contains(phrase), said(vm))
    }

    /// A crash after the copy must not lose the fact: it is on the drive before the first byte.
    func test_theFactIsOnTheDriveBeforeTheCopy() async throws {
        try write("A001/a.mov", big)
        let ledger = url("d/A001/.filmcan/sampled.json")
        nonisolated(unsafe) var atFirstRead: Data?
        nonisolated(unsafe) var seen = false
        _ = try await run(.fast, adjust: { cfg in
            cfg._testSourceReadAttempt = { _, _, _ in
                if !seen { seen = true; atFirstRead = try? Data(contentsOf: ledger) }
            }
        })
        XCTAssertTrue(atFirstRead.map { String(decoding: $0, as: UTF8.self).contains("a.mov") } ?? false)
    }

    func test_anUnreadableLedger_countsEveryClip() async throws {
        try write("A001/a.mov", big)
        _ = try await run(.paranoid)
        try write("d/A001/.filmcan/sampled.json", 20)
        let vm = try await run(.paranoid)
        XCTAssertTrue(said(vm).contains(phrase), said(vm))
    }
}
