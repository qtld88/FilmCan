import XCTest
@testable import FilmCan

/// Repair of a failed drive when the good drive keeps a clip under a counter name
/// ("Add a counter": C1.MOV was taken by another file, so the clip is C1_001.MOV).
/// A repair that leaves a clip out must not be announced complete, nor seal the card.
/// Whole path of the app: copy to two drives, one fails, then the Repair button's call.
@MainActor
final class RepairCounterNameTests: XCTestCase {

    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("repair-counter-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? fm.removeItem(at: tmp) }

    private func write(_ rel: String, _ size: Int = 40_000) throws {
        let url = tmp.appendingPathComponent(rel)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((0..<size).map { _ in UInt8.random(in: 0...255) }).write(to: url)
    }

    private func files(_ rel: String) -> [String: Data] {
        let root = tmp.appendingPathComponent(rel)
        var found: [String: Data] = [:]
        for case let path as String in fm.enumerator(atPath: root.path) ?? .init() where path.hasSuffix(".MOV") {
            found[path] = try? Data(contentsOf: root.appendingPathComponent(path))
        }
        return found
    }

    private func check(contentsOnly: Bool, choice: RetryRepairSheet.RepairChoice, line: UInt = #line) async throws {
        let roll = contentsOnly ? "" : "A001/"
        for clip in ["C1.MOV", "C2.MOV", "C3.MOV"] { try write("cards/A001/CLIP/\(clip)") }
        // Another file already holds the name of clip C1 on the good drive.
        try write("good/\(roll)CLIP/C1.MOV")
        // From the card, the counter name is given on the repaired drive itself.
        if choice == .fromSource { try write("bad/\(roll)CLIP/C1.MOV") }
        // The second drive refuses every write below CLIP during the copy.
        let locked = tmp.appendingPathComponent("bad/\(roll)CLIP")
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

        let card = tmp.appendingPathComponent("cards/A001")
        let good = tmp.appendingPathComponent("good"), bad = tmp.appendingPathComponent("bad")
        var config = BackupConfiguration()
        config.sourcePaths = [card.path]
        config.destinationPaths = [good.path, bad.path]
        config.copyFolderContents = contentsOnly
        config.duplicatePolicy = .increment
        config.logEnabled = false
        config.reportEnabled = false
        let vm = TransferViewModel(isBackgroundWorker: true)
        await vm.startTransfer(config: config)

        let drives = vm.results.flatMap(\.destinationResults)
        let sibling = try XCTUnwrap(drives.first { $0.destinationPath == good.path }, line: line)
        let failed = try XCTUnwrap(drives.first { $0.destinationPath == bad.path }, line: line)
        // The scene is the one wanted, before any repair.
        XCTAssertTrue(sibling.success, "scene: the good drive must succeed", line: line)
        XCTAssertFalse(failed.success, "scene: the other drive must fail", line: line)
        XCTAssertTrue(files("good").keys.contains { $0.hasSuffix("CLIP/C1_001.MOV") },
                      "scene: no counter name on the good drive: \(files("good").keys.sorted())", line: line)
        let sealBefore = await CardSealService.evaluate(source: card)
        XCTAssertNotEqual(sealBefore, .sealed, "scene: sealed before the repair", line: line)

        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        let complete = await vm.repairFailedDest(failed: failed, sibling: sibling, choice: choice)

        if contentsOnly {
            let clips = ["CLIP/C1_001.MOV", "CLIP/C2.MOV", "CLIP/C3.MOV"]
            XCTAssertEqual(sibling.flatRollFiles[card.path]?.sorted(), clips, "names as on the good drive", line: line)
            let repaired = vm.results.flatMap(\.destinationResults).first { $0.destinationPath == bad.path }
            XCTAssertEqual(repaired?.flatRollFiles[card.path]?.sorted(), clips, "names as on the repaired drive", line: line)
        }

        let onDrive = files("bad")
        let missing = files("cards/A001").filter { !onDrive.values.contains($0.value) }.keys.sorted()
        let shownGreen = vm.results.flatMap(\.destinationResults).first { $0.destinationPath == bad.path }?.success ?? false
        let seal = await CardSealService.evaluate(source: card)

        // 1. every clip of the card is on the repaired drive, or 2. the repair says it is not complete.
        XCTAssertEqual(missing, [], "1. clips of the card missing on the repaired drive", line: line)
        if !missing.isEmpty {
            XCTAssertFalse(complete, "2. repair announced complete although a clip is missing", line: line)
            XCTAssertFalse(shownGreen, "2. drive shown as good although a clip is missing", line: line)
            XCTAssertNotEqual(seal, .sealed, "3. card sealed although a clip is missing", line: line)
        }
    }

    func test_contentsOnly_fromOtherDrive() async throws { try await check(contentsOnly: true, choice: .fromSibling) }
    func test_rollFolder_fromOtherDrive() async throws { try await check(contentsOnly: false, choice: .fromSibling) }
    func test_contentsOnly_fromCard() async throws { try await check(contentsOnly: true, choice: .fromSource) }
    func test_rollFolder_fromCard() async throws { try await check(contentsOnly: false, choice: .fromSource) }

    // MARK: The engine alone

    /// Copies the card to `dests` and returns the first drive's result.
    private func flatCopy(to dests: String...) async throws -> DestResult {
        let folders = dests.map { tmp.appendingPathComponent($0) }
        for d in folders { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        var cfg = FanOutCopier.Configuration(
            sources: [tmp.appendingPathComponent("cards/A001").path],
            destinations: folders.map {
                DestWriter.Config(destPath: $0.path, displayName: $0.lastPathComponent, verifyMode: .fast,
                                  requiresFullFsync: false, chunkSize: 32 * 1024)
            },
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg.copyFolderContents = true
        cfg.duplicatePolicy = .increment
        let results = try await FanOutCopier(config: cfg).run()
        return try XCTUnwrap(results.first)
    }

    private func repair(_ dest: String, from sibling: DestResult) async throws -> SiblingRepairOutcome {
        let d = tmp.appendingPathComponent(dest)
        try fm.createDirectory(at: d, withIntermediateDirectories: true)
        let failed = DestResult(destinationPath: d.path, displayName: dest, success: false,
                                failureReason: .ioError("simulated"), verifyMode: .fast)
        return await RepairCoordinator.repairFromSibling(failed: failed, sibling: sibling)
    }

    /// The good drive already holds everything, only the other one is copied to: the run
    /// still knows the clip under its counter name on the good drive.
    func test_secondRun_skippedClip_isStillRepaired() async throws {
        for clip in ["C1.MOV", "C2.MOV"] { try write("cards/A001/\(clip)") }
        try write("good/C1.MOV")
        let first = try await flatCopy(to: "good")
        XCTAssertTrue(first.success)
        let again = try await flatCopy(to: "good", "other")
        XCTAssertEqual(again.filesSkipped, 2)
        let outcome = try await repair("bad", from: again)
        XCTAssertTrue(outcome.allOK, "\(outcome.perFile)")
        XCTAssertEqual(files("bad").keys.sorted(), ["C1_001.MOV", "C2.MOV"])
    }

    /// The newest list is damaged: the older one does not name the new clip.
    func test_clipMissingFromTheReadableList_isAFailedLine() async throws {
        try write("cards/A001/C1.MOV")
        _ = try await flatCopy(to: "good")
        try write("cards/A001/C2.MOV")
        let second = try await flatCopy(to: "good")
        let list = try XCTUnwrap(second.mhlPaths.first)
        try Data("<hashlist".utf8).write(to: URL(fileURLWithPath: list))
        let outcome = try await repair("bad", from: second)
        XCTAssertFalse(outcome.allOK)
        XCTAssertEqual(outcome.perFile.filter { !$0.success }.map(\.fileName), ["C2.MOV"])
    }
}
