import XCTest
@testable import FilmCan

// MARK: - Harness

struct DataIntegrityHarness {
    struct Result {
        let success: Bool
        let filesTransferred: Int
    }

    static func run(
        sources: [String],
        dest: String,
        reVerify: Bool = false,
        policy: OrganizationPreset.DuplicatePolicy = .overwrite,
        forceVerifyHashNil: Bool = false
    ) async throws -> Result {
        var config = FanOutCopier.Configuration(
            sources: sources,
            destinations: [
                DestWriter.Config(
                    destPath: dest,
                    displayName: "Test",
                    verifyMode: .paranoid,
                    requiresFullFsync: false,
                    chunkSize: nil
                )
            ],
            verifyMode: .paranoid,
            mhlBasePath: nil,
            dryRun: false,
            progressHandler: nil
        )
        config.reVerifyExistingOnResume = reVerify
        config.duplicatePolicy = policy
        config._testForceDestReadHashNil = forceVerifyHashNil

        let copier = FanOutCopier(config: config)
        let results = try await copier.run()
        let success = results.allSatisfy { $0.success }
        let transferred = results.reduce(0) { $0 + $1.filesTransferred }
        return Result(success: success, filesTransferred: transferred)
    }
}

/// A file whose destination verification fails is renamed `<name>.filmcan-unverified`
/// (kept for the user, never inscribed); the next good run recopies and cleans it.
enum QuarantineHarness {
    static let suffix = ".filmcan-unverified"

    static func config(card: URL, dest: URL, mode: VerifyMode) -> FanOutCopier.Configuration {
        FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: "D",
                                             verifyMode: mode, requiresFullFsync: false, chunkSize: nil)],
            verifyMode: mode, mhlBasePath: nil, dryRun: false, progressHandler: nil)
    }

    static func manifestNames(dest: URL) -> [String] {
        FanOutCopier.loadExistingMHLEntries(
            destPath: dest.path, rootName: "A001",
            rollFolder: dest.appendingPathComponent("A001").path).map(\.fileName)
    }

    static func assertFailedVerifyQuarantinesThenResumeCleans(
        mode: VerifyMode, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("quarantine-\(UUID().uuidString)")
        let card = tmp.appendingPathComponent("A001")
        let dest = tmp.appendingPathComponent("dest")
        try fm.createDirectory(at: card, withIntermediateDirectories: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let bytes = Data((0..<8192).map { UInt8($0 % 251) })
        try bytes.write(to: card.appendingPathComponent("clip.mov"))
        let final = dest.appendingPathComponent("A001/clip.mov").path

        var failing = config(card: card, dest: dest, mode: mode)
        failing._testForceDestReadHashNil = true
        let failedResults = try await FanOutCopier(config: failing).run()
        let failed = try XCTUnwrap(failedResults.first, file: file, line: line)
        XCTAssertFalse(failed.success, file: file, line: line)
        XCTAssertEqual(failed.failureReason, .verify, file: file, line: line)
        XCTAssertFalse(fm.fileExists(atPath: final), "the unverified file never keeps its real name", file: file, line: line)
        XCTAssertEqual(fm.contents(atPath: final + suffix), bytes, "kept aside for the user", file: file, line: line)
        XCTAssertTrue(manifestNames(dest: dest).isEmpty, "never inscribed", file: file, line: line)

        let rerunResults = try await FanOutCopier(config: config(card: card, dest: dest, mode: mode)).run()
        let rerun = try XCTUnwrap(rerunResults.first, file: file, line: line)
        XCTAssertTrue(rerun.success, file: file, line: line)
        XCTAssertEqual(rerun.filesTransferred, 1, "the quarantined copy is not trusted: recopied", file: file, line: line)
        XCTAssertEqual(manifestNames(dest: dest), ["clip.mov"], file: file, line: line)
        XCTAssertTrue(fm.fileExists(atPath: final), file: file, line: line)
        XCTAssertFalse(fm.fileExists(atPath: final + suffix), "a verified copy removes the stale quarantine",
                       file: file, line: line)
    }
}

// MARK: - Tests

final class DataIntegrityTests: XCTestCase {

    private func tempDir() -> URL {
        let u = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    // MARK: Task 1: mtime round-trip

    func test_ascMHL_roundTripsMtime() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ascDir = dir.appendingPathComponent("ascmhl")
        let writer = try ASCMHLWriter(ascmhlDir: ascDir, rollName: "A001")
        try await writer.append(relPath: "A001/clip.mov", size: 1234, hash: "deadbeef", mtime: 1_700_000_000)
        try await writer.seal()

        guard let latest = ASCMHLChain.latestManifestFileName(ascmhlDir: ascDir) else {
            return XCTFail("no manifest written")
        }
        let entries = try ASCMHLReader.read(url: ascDir.appendingPathComponent(latest))
        XCTAssertEqual(entries.first?.mtime, 1_700_000_000)
    }

    // MARK: Task 2: resume gate validates size+mtime

    func test_resume_recopiesWhenSourceModifiedSameName() async throws {
        let src = tempDir(); let dst = tempDir()
        defer {
            try? FileManager.default.removeItem(at: src)
            try? FileManager.default.removeItem(at: dst)
        }
        let card = src.appendingPathComponent("A001")
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        let clip = card.appendingPathComponent("clip.mov")
        try Data(repeating: 0xAB, count: 4096).write(to: clip)

        _ = try await DataIntegrityHarness.run(sources: [card.path], dest: dst.path)

        // Modify source: different size + mtime
        try Data(repeating: 0xCD, count: 8192).write(to: clip)

        let result = try await DataIntegrityHarness.run(sources: [card.path], dest: dst.path)
        XCTAssertGreaterThanOrEqual(result.filesTransferred, 1,
            "modified source must be recopied, not skipped")

        let copied = try Data(contentsOf: dst.appendingPathComponent("A001/clip.mov"))
        XCTAssertEqual(copied.count, 8192, "destination must hold the updated content")
    }

    func test_resume_reVerify_recopiesWhenContentDiffersButSizeMtimeSame() async throws {
        let src = tempDir(); let dst = tempDir()
        defer {
            try? FileManager.default.removeItem(at: src)
            try? FileManager.default.removeItem(at: dst)
        }
        let card = src.appendingPathComponent("A001")
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        let clip = card.appendingPathComponent("clip.mov")
        try Data(repeating: 0xAB, count: 4096).write(to: clip)
        let attrs = try FileManager.default.attributesOfItem(atPath: clip.path)
        let savedDate = attrs[.modificationDate] as! Date

        _ = try await DataIntegrityHarness.run(sources: [card.path], dest: dst.path, reVerify: true)

        // Same size, restore mtime, but different bytes
        try Data(repeating: 0xCD, count: 4096).write(to: clip)
        try FileManager.default.setAttributes([.modificationDate: savedDate], ofItemAtPath: clip.path)

        let result = try await DataIntegrityHarness.run(sources: [card.path], dest: dst.path, reVerify: true)
        XCTAssertGreaterThanOrEqual(result.filesTransferred, 1,
            "re-verify must catch same-size same-mtime content change")
    }

    // MARK: Task 4: ConflictScanner

    func test_conflictScanner_flagsUnmanifestedExistingFile() throws {
        let dst = tempDir()
        defer { try? FileManager.default.removeItem(at: dst) }
        let existing = dst.appendingPathComponent("A001/clip.mov")
        try FileManager.default.createDirectory(at: existing.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(repeating: 0x01, count: 16).write(to: existing)

        let conflicts = ConflictScanner.scan(
            plannedTargets: [ConflictScanner.Target(
                destPath: dst.path, rootName: "A001",
                fileName: "A001/clip.mov", resolvedPath: existing.path)],
            manifestedRelPathsByDestRoot: ["\(dst.path)\0A001": Set<String>()]
        )
        XCTAssertEqual(conflicts.count, 1)
        XCTAssertEqual(conflicts.first?.resolvedPath, existing.path)
    }

    func test_conflictScanner_ignoresManifestedFile() throws {
        let dst = tempDir()
        defer { try? FileManager.default.removeItem(at: dst) }
        let existing = dst.appendingPathComponent("A001/clip.mov")
        try FileManager.default.createDirectory(at: existing.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(repeating: 0x01, count: 16).write(to: existing)

        let conflicts = ConflictScanner.scan(
            plannedTargets: [ConflictScanner.Target(
                destPath: dst.path, rootName: "A001",
                fileName: "A001/clip.mov", resolvedPath: existing.path)],
            manifestedRelPathsByDestRoot: ["\(dst.path)\0A001": Set(["A001/clip.mov"])]
        )
        XCTAssertTrue(conflicts.isEmpty)
    }

    // MARK: Task 5: finalize honors conflict directive

    func test_skipPolicy_doesNotOverwriteUnmanifestedFile() async throws {
        let src = tempDir(); let dst = tempDir()
        defer {
            try? FileManager.default.removeItem(at: src)
            try? FileManager.default.removeItem(at: dst)
        }
        let card = src.appendingPathComponent("A001")
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        try Data(repeating: 0x22, count: 32).write(to: card.appendingPathComponent("clip.mov"))

        // Pre-place a DIFFERENT, unmanifested file at the target
        let target = dst.appendingPathComponent("A001/clip.mov")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let original = Data(repeating: 0x77, count: 99)
        try original.write(to: target)

        _ = try await DataIntegrityHarness.run(sources: [card.path], dest: dst.path, policy: .skip)

        let after = try Data(contentsOf: target)
        XCTAssertEqual(after, original,
            "skip policy must leave the existing unmanifested file untouched")
    }

    func test_overwritePolicy_replacesUnmanifestedFile() async throws {
        let src = tempDir(); let dst = tempDir()
        defer {
            try? FileManager.default.removeItem(at: src)
            try? FileManager.default.removeItem(at: dst)
        }
        let card = src.appendingPathComponent("A001")
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        try Data(repeating: 0x22, count: 32).write(to: card.appendingPathComponent("clip.mov"))

        let target = dst.appendingPathComponent("A001/clip.mov")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(repeating: 0x77, count: 99).write(to: target)

        _ = try await DataIntegrityHarness.run(sources: [card.path], dest: dst.path, policy: .overwrite)

        let after = try Data(contentsOf: target)
        XCTAssertEqual(after.count, 32,
            "overwrite policy must replace the file with the new content")
    }

    // MARK: Task 6: MHL only after verify; a failed destination verify quarantines

    func test_paranoidVerify_nilHash_quarantinesFileAndWritesNoEntry() async throws {
        try await QuarantineHarness.assertFailedVerifyQuarantinesThenResumeCleans(mode: .paranoid)
    }

    /// Source corruption (Paranoid source re-read differs) is not a destination
    /// fault: the file this run wrote is deleted, never quarantined.
    func test_paranoid_sourceCorruption_leavesNeitherFinalNorQuarantine() async throws {
        let src = tempDir(); let dst = tempDir()
        defer {
            try? FileManager.default.removeItem(at: src)
            try? FileManager.default.removeItem(at: dst)
        }
        let card = src.appendingPathComponent("A001")
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        try Data(repeating: 0x5A, count: 4096).write(to: card.appendingPathComponent("clip.mov"))

        var cfg = QuarantineHarness.config(card: card, dest: dst, mode: .paranoid)
        cfg._testCorruptSourceRereadFileNames = ["clip.mov"]
        do {
            _ = try await FanOutCopier(config: cfg).run()
            XCTFail("source corruption must throw")
        } catch FanOutCopier.Error.sourceCorruption {}

        let final = dst.appendingPathComponent("A001/clip.mov").path
        XCTAssertFalse(FileManager.default.fileExists(atPath: final))
        XCTAssertFalse(FileManager.default.fileExists(atPath: final + QuarantineHarness.suffix))
    }

    func test_orphanCleaner_keepsQuarantinedFiles() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let kept = dir.appendingPathComponent("clip.mov" + QuarantineHarness.suffix)
        let temp = dir.appendingPathComponent(".filmcan-\(UUID().uuidString)-clip.mov")
        try Data([1]).write(to: kept)
        try Data([1]).write(to: temp)
        await OrphanCleaner.shared.cleanOrphans(rollFolders: [dir], destRoots: [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path), "the user keeps a quarantined file")
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
    }

    func test_manifestNotTrustedWhenWrittenBeforeVerify() async throws {
        let src = tempDir(); let dst = tempDir()
        defer {
            try? FileManager.default.removeItem(at: src)
            try? FileManager.default.removeItem(at: dst)
        }
        let card = src.appendingPathComponent("A001")
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        try Data(repeating: 0x5A, count: 4096).write(to: card.appendingPathComponent("clip.mov"))

        _ = try? await DataIntegrityHarness.run(
            sources: [card.path], dest: dst.path, forceVerifyHashNil: true)
        let result = try await DataIntegrityHarness.run(sources: [card.path], dest: dst.path)
        XCTAssertGreaterThanOrEqual(result.filesTransferred, 1,
            "unverified file must not be trusted on resume")
    }

    // MARK: Task 7: duplicate source basenames auto-disambiguate (no merge)

    func test_twoSourcesSameBasename_autoDisambiguates() async throws {
        let srcA = tempDir(); let srcB = tempDir(); let dst = tempDir()
        defer { [srcA, srcB, dst].forEach { try? FileManager.default.removeItem(at: $0) } }
        for base in [srcA, srcB] {
            let card = base.appendingPathComponent("A001")
            try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
            try Data(repeating: 0x01, count: 16).write(to: card.appendingPathComponent("clip.mov"))
        }
        let result = try await DataIntegrityHarness.run(
            sources: [srcA.appendingPathComponent("A001").path,
                      srcB.appendingPathComponent("A001").path],
            dest: dst.path)
        XCTAssertTrue(result.success, "two same-named cards copy successfully")

        let fm = FileManager.default
        // Both cards land in DISTINCT roll folders (A001 + A001-2), each with its files
        // and its own ascmhl/ — never merged. (Which card gets which suffix depends on
        // sorted source path, so assert on the set, not a fixed mapping.)
        XCTAssertTrue(fm.fileExists(atPath: dst.appendingPathComponent("A001/clip.mov").path))
        XCTAssertTrue(fm.fileExists(atPath: dst.appendingPathComponent("A001-2/clip.mov").path))
        XCTAssertTrue(fm.fileExists(atPath: dst.appendingPathComponent("A001/ascmhl").path))
        XCTAssertTrue(fm.fileExists(atPath: dst.appendingPathComponent("A001-2/ascmhl").path))
    }

    // MARK: P0 Bug 3.2 — increment policy must not clobber original via paranoid verify

    func test_incrementPolicy_paranoidVerify_doesNotDeleteOriginalFile() async throws {
        let src = tempDir(); let dst = tempDir()
        defer {
            try? FileManager.default.removeItem(at: src)
            try? FileManager.default.removeItem(at: dst)
        }

        // Source card
        let card = src.appendingPathComponent("A001")
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        try Data("source content".utf8).write(to: card.appendingPathComponent("clip.mov"))

        // Pre-existing unmanifested file at destination — same relative path, different content
        let target = dst.appendingPathComponent("A001/clip.mov")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let originalData = Data("old content".utf8)
        try originalData.write(to: target)

        // DataIntegrityHarness.run(sources:dest:policy:) sets config.duplicatePolicy = policy
        _ = try await DataIntegrityHarness.run(sources: [card.path], dest: dst.path, policy: .increment)

        // Original must be untouched
        let afterOriginal = try Data(contentsOf: target)
        XCTAssertEqual(afterOriginal, originalData,
                       "increment mode must not delete or modify the pre-existing file")

        // Suffix template "_001" inserts before extension: clip.mov → clip_001.mov
        let suffixed = dst.appendingPathComponent("A001/clip_001.mov")
        XCTAssertTrue(FileManager.default.fileExists(atPath: suffixed.path),
                      "new suffixed file must exist at A001/clip_001.mov")
        XCTAssertEqual(try String(data: Data(contentsOf: suffixed), encoding: .utf8), "source content")
    }

    // MARK: Task 8: distinct roots do not share manifest entries

    func test_distinctRoots_doNotShareManifestEntries() async throws {
        let src = tempDir(); let dst = tempDir()
        defer {
            try? FileManager.default.removeItem(at: src)
            try? FileManager.default.removeItem(at: dst)
        }
        for name in ["A001", "B001"] {
            let card = src.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
            try Data(repeating: 0x01, count: 16).write(to: card.appendingPathComponent("\(name).mov"))
        }
        _ = try await DataIntegrityHarness.run(
            sources: [src.appendingPathComponent("A001").path,
                      src.appendingPathComponent("B001").path],
            dest: dst.path)
        for name in ["A001", "B001"] {
            let ascDir = dst.appendingPathComponent("\(name)/ascmhl")
            guard let latest = ASCMHLChain.latestManifestFileName(ascmhlDir: ascDir) else {
                XCTFail("\(name): no manifest"); continue
            }
            let entries = try ASCMHLReader.read(url: ascDir.appendingPathComponent(latest))
            XCTAssertTrue(entries.allSatisfy { $0.relPath.contains(name) },
                "\(name) manifest leaked foreign entries")
        }
    }
}
