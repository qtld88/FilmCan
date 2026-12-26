import XCTest
@testable import FilmCan

/// Four defects found by the test audit, each with the same scene without the incident.
@MainActor
final class AuditLeadsTests: XCTestCase {

    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("audit-leads-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDown() async throws {
        for case let p as String in fm.enumerator(atPath: tmp.path) ?? .init() where !p.hasSuffix(".MOV") {
            chmod(tmp.appendingPathComponent(p).path, 0o755)
        }
        try? fm.removeItem(at: tmp)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func write(_ rel: String) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((0..<40_000).map { _ in UInt8.random(in: 0...255) }).write(to: url(rel))
    }
    private func exists(_ rel: String) -> Bool { fm.fileExists(atPath: url(rel).path) }
    private func dir(_ rel: String, _ mode: mode_t) throws {
        try fm.createDirectory(at: url(rel), withIntermediateDirectories: true)
        chmod(url(rel).path, mode)
    }

    private func run(_ dests: [String]) async throws -> (TransferViewModel, [String: DestResult]) {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var config = BackupConfiguration()
        config.sourcePaths = [url("cards/A001").path]
        config.destinationPaths = dests.map { url($0).path }
        config.duplicatePolicy = .skip
        config.logEnabled = false
        config.reportEnabled = false
        let vm = TransferViewModel(isBackgroundWorker: true)
        await vm.startTransfer(config: config)
        let all = vm.results.flatMap(\.destinationResults)
        return (vm, Dictionary(all.map { (($0.destinationPath as NSString).lastPathComponent, $0) }) { $1 })
    }

    private func listed(_ dest: String) -> [String] {
        FanOutCopier.loadManifestEntries(destPath: url(dest).path, rootName: "A001",
                                         rollFolder: url("\(dest)/A001").path).map(\.relPath).sorted()
    }

    // MARK: 1. Newest list of the good drive unreadable

    private func damagedList(_ damage: Bool) async throws {
        try write("cards/A001/CLIP/C1.MOV")
        _ = try await run(["good"])
        try write("cards/A001/CLIP/C2.MOV")
        try dir("bad/A001/CLIP", 0o555)
        let (vm, r) = try await run(["good", "bad"])
        let good = try XCTUnwrap(r["good"]), bad = try XCTUnwrap(r["bad"])
        XCTAssertTrue(good.success, "scene"); XCTAssertFalse(bad.success, "scene")
        XCTAssertTrue(exists("good/A001/CLIP/C2.MOV"), "scene")
        chmod(url("bad/A001/CLIP").path, 0o755)
        if damage {
            let list = try XCTUnwrap(good.mhlPaths.first)
            try Data("<hashlist".utf8).write(to: URL(fileURLWithPath: list))
        }
        let complete = await vm.repairFailedDest(failed: bad, sibling: good, choice: .fromSibling)
        let seal = await CardSealService.evaluate(source: url("cards/A001"))
        XCTAssertEqual(complete, exists("bad/A001/CLIP/C2.MOV"), "complete only when every clip is there")
        if !exists("bad/A001/CLIP/C2.MOV") { XCTAssertNotEqual(seal, .sealed, "sealed although a clip is missing") }
    }
    func test_repair_brings_everyClip() async throws { try await damagedList(false) }
    func test_repair_newestListDamaged_isNotComplete() async throws { try await damagedList(true) }

    // MARK: 2. Files the repaired drive already listed

    private func earlierFiles(repair: Bool) async throws {
        for c in ["C0", "C1"] { try write("cards/A001/CLIP/\(c).MOV") }
        _ = try await run(["bad"])
        XCTAssertEqual(listed("bad"), ["CLIP/C0.MOV", "CLIP/C1.MOV"], "scene")
        try fm.removeItem(at: url("cards/A001/CLIP/C1.MOV"))
        try write("cards/A001/CLIP/C2.MOV")
        if repair { chmod(url("bad/A001/CLIP").path, 0o555) }
        let (vm, r) = try await run(["good", "bad"])
        if repair {
            let good = try XCTUnwrap(r["good"]), bad = try XCTUnwrap(r["bad"])
            XCTAssertTrue(good.success, "scene"); XCTAssertFalse(bad.success, "scene")
            chmod(url("bad/A001/CLIP").path, 0o755)
            let complete = await vm.repairFailedDest(failed: bad, sibling: good, choice: .fromSibling)
            XCTAssertTrue(complete, "scene")
        }
        XCTAssertTrue(exists("bad/A001/CLIP/C1.MOV"), "scene")
        XCTAssertEqual(listed("bad"), ["CLIP/C0.MOV", "CLIP/C1.MOV", "CLIP/C2.MOV"])
    }
    func test_nextRun_keepsEarlierClipsListed() async throws { try await earlierFiles(repair: false) }
    func test_repair_keepsEarlierClipsListed() async throws { try await earlierFiles(repair: true) }

    // MARK: 3. The list cannot be written after the repair

    private func unwritableList(_ locked: Bool) async throws {
        try write("cards/A001/CLIP/C1.MOV")
        try dir("bad/A001/CLIP", 0o555)
        let (vm, r) = try await run(["good", "bad"])
        let good = try XCTUnwrap(r["good"]), bad = try XCTUnwrap(r["bad"])
        XCTAssertTrue(good.success, "scene"); XCTAssertFalse(bad.success, "scene")
        chmod(url("bad/A001/CLIP").path, 0o755)
        if locked { try dir("bad/A001/ascmhl", 0o555) }
        let complete = await vm.repairFailedDest(failed: bad, sibling: good, choice: .fromSibling)
        let after = try XCTUnwrap(vm.results.flatMap(\.destinationResults).last { $0.destinationPath == bad.destinationPath })
        XCTAssertTrue(!listed("bad").isEmpty || !complete || after.manifestUnsealedReason != nil,
                      "no checksum list on the repaired drive and nothing says so")
        XCTAssertEqual(vm.results.first { $0.destination == bad.destinationPath }?.warningMessage != nil, locked)
    }
    func test_repair_writesTheList() async throws { try await unwritableList(false) }
    func test_repair_unwritableList_isReported() async throws { try await unwritableList(true) }

    // MARK: 4. A file lands at the destination after the duplicate check

    private let mine = Data("a file of the user".utf8)

    /// `late`: what lands at the clip's place while the clip is read.
    private func copy(_ policy: OrganizationPreset.DuplicatePolicy, late: Data? = nil) async throws -> DestResult {
        let target = url("d/A001/C1.MOV")
        try fm.createDirectory(at: url("d/A001"), withIntermediateDirectories: true)
        var cfg = FanOutCopier.Configuration(
            sources: [url("cards/A001").path],
            destinations: [DestWriter.Config(destPath: url("d").path, displayName: "d", verifyMode: .fast,
                                             requiresFullFsync: false, chunkSize: nil)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg.duplicatePolicy = policy
        if let late {
            cfg._testSourceReadAttempt = { path, _, _ in
                if path.hasSuffix("C1.MOV"), !FileManager.default.fileExists(atPath: target.path) {
                    try? late.write(to: target)
                }
            }
        }
        let results = try await FanOutCopier(config: cfg).run()
        return try XCTUnwrap(results.first)
    }
    private func content(_ rel: String) -> Data? { try? Data(contentsOf: url(rel)) }

    func test_lateFile_skipOrAsk_isKept_andTheClipFails() async throws {
        for policy in [OrganizationPreset.DuplicatePolicy.skip, .ask] {
            try? fm.removeItem(at: url("d"))
            for c in ["C1", "C2"] { try write("cards/A001/\(c).MOV") }
            let r = try await copy(policy, late: mine)
            XCTAssertEqual(content("d/A001/C1.MOV"), mine, "the file of the user was replaced")
            XCTAssertFalse(r.success)
            XCTAssertEqual(r.failureReason, .conflict)
            XCTAssertEqual(content("d/A001/C2.MOV"), content("cards/A001/C2.MOV"), "the other clip is copied")
        }
    }

    func test_lateFile_counter_isKept_andTheClipGetsACounterName() async throws {
        try write("cards/A001/C1.MOV")
        // The first counter name belongs to another clip of the card.
        try write("cards/A001/C1_001.MOV")
        let r = try await copy(.increment, late: mine)
        XCTAssertTrue(r.success)
        XCTAssertEqual(content("d/A001/C1.MOV"), mine, "the file of the user was replaced")
        XCTAssertEqual(content("d/A001/C1_001.MOV"), content("cards/A001/C1_001.MOV"))
        XCTAssertEqual(content("d/A001/C1_002.MOV"), content("cards/A001/C1.MOV"))
    }

    func test_lateFile_sameContent_countsAsTheCopy() async throws {
        try write("cards/A001/C1.MOV")
        let r = try await copy(.skip, late: content("cards/A001/C1.MOV"))
        XCTAssertTrue(r.success)
        XCTAssertEqual(r.adoptedFileNames, ["C1.MOV"])
    }

    func test_lateFile_overwritePolicy_isReplaced() async throws {
        try write("cards/A001/C1.MOV")
        let r = try await copy(.overwrite, late: mine)
        XCTAssertTrue(r.success)
        XCTAssertEqual(content("d/A001/C1.MOV"), content("cards/A001/C1.MOV"))
    }

    /// A damaged copy that FilmCan wrote itself is still copied again, whatever the policy.
    func test_damagedListedCopy_isCopiedAgain_underEveryPolicy() async throws {
        for policy in [OrganizationPreset.DuplicatePolicy.skip, .ask, .increment, .overwrite] {
            try? fm.removeItem(at: url("d"))
            try write("cards/A001/C1.MOV")
            _ = try await copy(policy)
            let whole = try XCTUnwrap(content("d/A001/C1.MOV"))
            try Data(whole.prefix(whole.count / 2)).write(to: url("d/A001/C1.MOV"))
            let r = try await copy(policy)
            XCTAssertTrue(r.success, "\(policy)")
            XCTAssertEqual(content("d/A001/C1.MOV"), content("cards/A001/C1.MOV"), "\(policy)")
            XCTAssertFalse(exists("d/A001/C1_001.MOV"), "\(policy)")
        }
    }
}
