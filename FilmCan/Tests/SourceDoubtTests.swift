import XCTest
@testable import FilmCan

private final class Once: @unchecked Sendable {
    private let lock = NSLock(); private var seen: [String: Int] = [:]
    func count(_ key: String) -> Int { lock.withLock { seen[key, default: 0] += 1; return seen[key]! } }
}
private final class Flag: @unchecked Sendable {
    private let lock = NSLock(); private var on = false
    func set() { lock.withLock { on = true } }
    var isSet: Bool { lock.withLock { on } }
}

/// A file rewritten while it is copied, a card swapped during the run, and a card that
/// reads differently: no copy is announced good when it is not, and none is erased.
@MainActor
final class SourceDoubtTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default
    private let aside = ".filmcan-doubtful"

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("sourcedoubt-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? fm.removeItem(at: tmp)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func exists(_ rel: String) -> Bool { fm.fileExists(atPath: url(rel).path) }
    private func data(_ rel: String) -> Data? { try? Data(contentsOf: url(rel)) }

    @discardableResult
    private func write(_ rel: String, _ n: Int = 40_000, date: Date? = nil) throws -> Data {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(count: n)
        d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try d.write(to: url(rel))
        if let date { try fm.setAttributes([.modificationDate: date], ofItemAtPath: url(rel).path) }
        return d
    }

    private func config(_ card: String, _ dests: [String], _ mode: VerifyMode = .fast) throws -> FanOutCopier.Configuration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        return FanOutCopier.Configuration(
            sources: [url(card).path],
            destinations: dests.map {
                DestWriter.Config(destPath: url($0).path, displayName: $0, verifyMode: mode,
                                  requiresFullFsync: false, chunkSize: nil)
            },
            verifyMode: mode, mhlBasePath: nil, dryRun: false)
    }

    // MARK: - Rewritten while copied

    private func rewrittenDuringTheCopy(_ mode: VerifyMode) async throws {
        let size = 64 << 20, path = url("SRC/a.mov").path
        try write("SRC/a.mov", size, date: Date(timeIntervalSinceNow: -3600))
        let windows = SpotCheck.plan(size: Int64(size), seed: SpotCheck.seed(name: "a.mov", size: Int64(size)))
        let free = (1..<60).map { Int64($0) << 20 }.filter { !windows.contains($0) }
        let before = free.first { $0 < 24 << 20 }!, after = free.last!
        var cfg = try config("SRC", ["d"], mode)
        let once = Once()
        cfg._testSourceReadAttempt = { p, offset, _ in
            guard p == path, offset >= 32 << 20, once.count("x") == 1 else { return }
            let h = try FileHandle(forWritingTo: URL(fileURLWithPath: p))
            for o in [before, after] {
                try h.seek(toOffset: UInt64(o))
                try h.write(contentsOf: Data(repeating: 0x5A, count: 1 << 20))
            }
            try h.close()
        }
        let copier = FanOutCopier(config: cfg)
        let first = try await copier.run()
        XCTAssertNotEqual(first.first?.success, true, "a mix of two versions is not a copy")
        XCTAssertFalse(exists("d/SRC/a.mov"), "nothing under the name")
        XCTAssertEqual(first.first?.verifiedSourcePaths.count, 0)
        XCTAssertEqual(copier.sourceHealth.values.first?.verdict, .good, "not the card's fault")
        let said = first.first?.failureReason?.displayMessage ?? ""
        XCTAssertTrue(said.contains("changed on the source"), said)
        XCTAssertFalse(said.contains("Source read failed"), said)

        let second = try await FanOutCopier(config: try config("SRC", ["d"], mode)).run()
        XCTAssertEqual(second.first?.success, true)
        XCTAssertEqual(data("d/SRC/a.mov"), data("SRC/a.mov"))
    }

    func test_fileRewrittenDuringTheCopy_fast_isNotCopied() async throws { try await rewrittenDuringTheCopy(.fast) }
    func test_fileRewrittenDuringTheCopy_paranoid_isNotCopied() async throws { try await rewrittenDuringTheCopy(.paranoid) }
    func test_fileRewrittenDuringTheCopy_off_isNotCopied() async throws { try await rewrittenDuringTheCopy(.off) }

    func test_fileRewrittenRightAfterItsCopy_isNotCountedAsThereByTheNextRun() async throws {
        try write("SRC/a.mov", 1 << 20, date: Date(timeIntervalSinceNow: -7200))
        var cfg = try config("SRC", ["d"], .off)
        let once = Once(), rewritten = Flag()
        let landed = url("d/SRC/a.mov").path, source = url("SRC/a.mov")
        cfg.progressHandler = { _ in
            guard access(landed, F_OK) == 0, once.count("x") == 1 else { return }
            try? Data(repeating: 7, count: 1 << 20).write(to: source)
            try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60)],
                                                   ofItemAtPath: source.path)
            rewritten.set()
        }
        _ = try await FanOutCopier(config: cfg).run()
        XCTAssertTrue(rewritten.isSet, "scene")

        let second = try await FanOutCopier(config: try config("SRC", ["d"], .off)).run()
        XCTAssertEqual(second.first?.filesAlreadyThere, 0, "the drive holds the older version")
    }

    // MARK: - Another card at the same path

    private func otherCardDuringVerification(_ mode: VerifyMode) async throws -> (FanOutCopier, [DestResult], String) {
        // Three clips: the copy runs that far ahead of the verification.
        let names = (1...3).map { String(format: "C%04d.MP4", $0) }
        for n in names { try write("Untitled/\(n)", 3 << 20, date: Date(timeIntervalSinceNow: -7200)) }
        for n in names { try write("other/\(n)", 4 << 20, date: Date(timeIntervalSinceNow: -60)) }
        var cfg = try config("Untitled", ["d1", "d2"], mode)
        let once = Once(), swapped = Flag()
        let landed = ["d1", "d2"].flatMap { d in names.map { url("\(d)/Untitled/\($0)").path } }
        let card = url("Untitled").path, gone = url("removed").path, other = url("other").path
        cfg._testSourceReadAttempt = { p, offset, _ in
            // Second read of a clip: wait until everything is copied, then swap once.
            guard offset == 0, once.count(p) == 2 else { return }
            for _ in 0..<500 where !landed.allSatisfy({ access($0, F_OK) == 0 }) { usleep(10_000) }
            if once.count("swap") == 1 {
                if landed.allSatisfy({ access($0, F_OK) == 0 }) { swapped.set() }
                rename(card, gone); rename(other, card)
            }
        }
        let copier = FanOutCopier(config: cfg)
        var results: [DestResult] = [], said = ""
        do { results = try await copier.run() } catch { said = error.localizedDescription }
        XCTAssertTrue(swapped.isSet, "scene: swapped after every copy landed")
        for d in ["d1", "d2"] {
            for n in names {
                XCTAssertEqual(data("\(d)/Untitled/\(n)"), data("removed/\(n)"), "\(d)/\(n) \(said)")
            }
        }
        return (copier, results, said)
    }

    func test_anotherCardAtTheSamePath_fast_keepsTheGoodCopies() async throws {
        let (copier, _, said) = try await otherCardDuringVerification(.fast)
        XCTAssertEqual(said, "")
        XCTAssertEqual(copier.sourceHealth.values.first?.disconnected, true)
        XCTAssertEqual(copier.sourceHealth.values.first?.verdict, .good)
    }

    func test_anotherCardAtTheSamePath_paranoid_keepsTheCopiesUnverified() async throws {
        let (copier, results, said) = try await otherCardDuringVerification(.paranoid)
        XCTAssertEqual(said, "", "not source corruption")
        XCTAssertEqual(results.count, 2)
        for r in results {
            XCTAssertFalse(r.success)
            XCTAssertEqual(r.failureReason, .sourceUnavailable)
            XCTAssertFalse(r.keptUnverifiedFiles.isEmpty)
        }
        XCTAssertEqual(copier.sourceHealth.values.first?.disconnected, true)
    }

    func test_cardSwappedBetweenTwoCopies_nothingOfTheOtherCardEntersTheRoll() async throws {
        let names = ["C0001.MP4", "C0002.MP4", "C0003.MP4"]
        for n in names { try write("Untitled/\(n)", 3 << 20, date: Date(timeIntervalSinceNow: -7200)) }
        for n in names { try write("other/\(n)", 3 << 20, date: Date(timeIntervalSinceNow: -60)) }
        var cfg = try config("Untitled", ["d"])
        let once = Once()
        let card = url("Untitled").path, gone = url("removed").path, other = url("other").path
        cfg._testSourceReadAttempt = { _, _, _ in
            if once.count("swap") == 1 { rename(card, gone); rename(other, card) }
        }
        let results = try await FanOutCopier(config: cfg).run()
        XCTAssertEqual(results.first?.success, false)
        for n in names where exists("d/Untitled/\(n)") {
            XCTAssertEqual(data("d/Untitled/\(n)"), data("removed/\(n)"), "\(n) comes from the other card")
        }
        let said = results.first?.failureReason?.displayMessage ?? ""
        XCTAssertTrue(said.contains("no longer the same card"), said)
    }

    func test_rootIdentity_replacedOnlyWhenItProvesAnotherCard() {
        func id(_ device: Int64, _ inode: UInt64, _ uuid: String?) -> SourceRootIdentity {
            SourceRootIdentity(device: device, inode: inode, volumeUUID: uuid)
        }
        XCTAssertTrue(id(1, 2, "A").isReplaced(by: id(1, 2, "B")))
        XCTAssertTrue(id(1, 2, "A").isReplaced(by: id(1, 3, "A")))
        XCTAssertTrue(id(1, 2, nil).isReplaced(by: id(5, 2, "A")))
        XCTAssertTrue(id(1, 2, "A").isReplaced(by: id(5, 2, nil)))
        XCTAssertFalse(id(1, 2, "A").isReplaced(by: id(5, 2, "A")), "the same card mounted again")
        XCTAssertFalse(id(1, 2, nil).isReplaced(by: id(1, 2, nil)))
    }

    // MARK: - A card that reads differently

    /// The source returns other data from the second read of `a.mov` on.
    private func readsDifferently(_ mode: VerifyMode) throws -> FanOutCopier.Configuration {
        var cfg = try config("CARD", ["d"], mode)
        if mode == .paranoid {
            cfg._testCorruptSourceRereadFileNames = ["a.mov"]
        } else {
            let once = Once()
            cfg._testSourceReadMutate = { path, offset, bytes in
                guard path.hasSuffix("a.mov"), offset == 0, once.count(path) > 1 else { return }
                bytes[10] ^= 0xFF
            }
        }
        return cfg
    }

    private func expectCorruption(_ cfg: FanOutCopier.Configuration) async {
        do {
            let results = try await FanOutCopier(config: cfg).run()
            XCTAssertTrue(results.allSatisfy { !$0.success && $0.filesTransferred == 0 })
            guard case .clipFailed = results.first?.failureReason else {
                return XCTFail("\(String(describing: results.first?.failureReason))")
            }
        } catch {
            XCTFail("\(error)")
        }
    }

    private func firstReadingIsKept(_ mode: VerifyMode) async throws {
        let first = try write("CARD/a.mov", 1 << 20, date: Date(timeIntervalSinceNow: -7200))
        await expectCorruption(try readsDifferently(mode))
        XCTAssertFalse(exists("d/CARD/a.mov"))
        XCTAssertEqual(data("d/CARD/a.mov" + aside), first, "what was read first is kept")

        let second = try write("CARD/a.mov", 1 << 20, date: Date(timeIntervalSinceNow: -3600))
        for _ in 0..<2 { await expectCorruption(try readsDifferently(mode)) }
        XCTAssertEqual(data("d/CARD/a.mov.2" + aside), second, "each other reading is kept")
        XCTAssertFalse(exists("d/CARD/a.mov.3" + aside), "the same reading is kept once")
        XCTAssertFalse(exists("d/CARD/a.mov"))
        XCTAssertEqual(data("d/CARD/a.mov" + aside), first, "the earlier one stays")

        XCTAssertEqual(CardFingerprint.keys(forSource: url("d/CARD").path), [], "not a clip")
        for case let rel as String in fm.enumerator(atPath: url("d").path) ?? .init() where rel.hasSuffix(".mhl") {
            let text = String(decoding: data("d/" + rel) ?? Data(), as: UTF8.self)
            XCTAssertFalse(text.contains("doubtful"), rel)
        }

        let healthy = try await FanOutCopier(config: try config("CARD", ["d"], mode)).run()
        XCTAssertEqual(healthy.first?.success, true)
        XCTAssertEqual(data("d/CARD/a.mov"), data("CARD/a.mov"))
        XCTAssertEqual(data("d/CARD/a.mov" + aside), first, "other content than the proven copy: kept")
        XCTAssertFalse(exists("d/CARD/a.mov.2" + aside), "same content as the proven copy")
    }

    func test_cardReadsDifferently_fast_firstReadingKeptAside() async throws { try await firstReadingIsKept(.fast) }
    func test_cardReadsDifferently_paranoid_firstReadingKeptAside() async throws { try await firstReadingIsKept(.paranoid) }

    func test_cardNotReadASecondTime_keepsTheDoubtfulCopy() async throws {
        try write("CARD/a.mov", 1 << 20)
        let earlier = try write("d/CARD/a.mov" + aside, 1 << 20)
        var cfg = try config("CARD", ["d"])
        let once = Once()
        cfg._testSourceReadAttempt = { path, offset, _ in
            guard path.hasSuffix("a.mov"), offset == 0, once.count(path) > 1 else { return }
            throw POSIXError(.EIO)
        }
        let results = try await FanOutCopier(config: cfg).run()
        XCTAssertFalse(results.first?.sourceNotRereadFiles.isEmpty ?? true, "scene")
        XCTAssertEqual(data("d/CARD/a.mov" + aside), earlier, "a copy checked against one reading proves nothing")
    }

    /// "Copy folder contents only": two cards share the folder and a clip name.
    func test_sharedFolder_aClipOfAnotherCard_neverErasesTheDoubtfulCopy() async throws {
        let first = try write("CARD/a.mov", 1 << 20, date: Date(timeIntervalSinceNow: -7200))
        var cfg = try readsDifferently(.fast); cfg.copyFolderContents = true
        await expectCorruption(cfg)
        XCTAssertEqual(data("d/a.mov" + aside), first, "scene")

        let other = try write("CARD2/a.mov", 1 << 20)
        var next = try config("CARD2", ["d"]); next.copyFolderContents = true
        let results = try await FanOutCopier(config: next).run()
        XCTAssertEqual(results.first?.success, true)
        XCTAssertEqual(data("d/a.mov"), other)
        XCTAssertEqual(data("d/a.mov" + aside), first)
    }
}
