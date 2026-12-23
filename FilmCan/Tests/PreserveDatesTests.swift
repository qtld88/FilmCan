import XCTest
@testable import FilmCan

/// Destination files and folders carry the source's modification and creation
/// dates, not the copy time (post-production relink and size+date comparisons).
final class PreserveDatesTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    private let fileCreated = Date(timeIntervalSince1970: 1_735_725_600)   // 2025-01-01 10:00 UTC
    private let fileModified = Date(timeIntervalSince1970: 1_735_732_800)  // 2025-01-01 12:00 UTC

    override func setUpWithError() throws {
        guard XXH128StreamingHasher() != nil else { throw XCTSkip("no libxxhash") }
        // realpath: the enumerator reports /private/var paths, not the /var symlink.
        let raw = fm.temporaryDirectory.appendingPathComponent("filmcan-dates-\(UUID().uuidString)")
        try fm.createDirectory(at: raw, withIntermediateDirectories: true)
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        tmp = realpath(raw.path, &buffer) != nil ? URL(fileURLWithPath: String(cString: buffer)) : raw
    }

    override func tearDownWithError() throws {
        if let tmp { try? fm.removeItem(at: tmp) }
    }

    private func setDates(_ url: URL, created: Date, modified: Date) throws {
        try fm.setAttributes([.creationDate: created], ofItemAtPath: url.path)
        try fm.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    private func dates(_ url: URL) throws -> (created: Date, modified: Date) {
        let attrs = try fm.attributesOfItem(atPath: url.path)
        return (attrs[.creationDate] as! Date, attrs[.modificationDate] as! Date)
    }

    private func assertDates(_ url: URL, created: Date, modified: Date,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        let d = try dates(url)
        XCTAssertEqual(d.modified.timeIntervalSince1970, modified.timeIntervalSince1970, accuracy: 1,
                       "modification date of \(url.path)", file: file, line: line)
        XCTAssertEqual(d.created.timeIntervalSince1970, created.timeIntervalSince1970, accuracy: 1,
                       "creation date of \(url.path)", file: file, line: line)
    }

    private func config(source: URL, dests: [URL]) -> FanOutCopier.Configuration {
        FanOutCopier.Configuration(
            sources: [source.path],
            destinations: dests.map {
                DestWriter.Config(destPath: $0.path, displayName: $0.lastPathComponent,
                                  verifyMode: .fast, requiresFullFsync: false, chunkSize: nil)
            },
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
    }

    /// CARD/CLIPS/SUB/A001.mov with old dates on the file and on every folder,
    /// folders dated last (writing the file would bump them).
    private func makeCard() throws -> (card: URL, folderDates: [String: (Date, Date)]) {
        let card = tmp.appendingPathComponent("src/CARD")
        let sub = card.appendingPathComponent("CLIPS/SUB")
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        let clip = sub.appendingPathComponent("A001.mov")
        try Data(repeating: 7, count: 300_000).write(to: clip)
        try setDates(clip, created: fileCreated, modified: fileModified)
        let folderDates: [String: (Date, Date)] = [
            "CLIPS/SUB": (Date(timeIntervalSince1970: 1_600_000_000), Date(timeIntervalSince1970: 1_600_100_000)),
            "CLIPS": (Date(timeIntervalSince1970: 1_500_000_000), Date(timeIntervalSince1970: 1_500_100_000)),
            "": (Date(timeIntervalSince1970: 1_400_000_000), Date(timeIntervalSince1970: 1_400_100_000)),
        ]
        for rel in ["CLIPS/SUB", "CLIPS", ""] {
            let url = rel.isEmpty ? card : card.appendingPathComponent(rel)
            try setDates(url, created: folderDates[rel]!.0, modified: folderDates[rel]!.1)
        }
        return (card, folderDates)
    }

    func testCopiedFileKeepsSourceDatesAtEveryDestination() async throws {
        let (card, _) = try makeCard()
        let dests = [tmp.appendingPathComponent("dstA"), tmp.appendingPathComponent("dstB")]
        for d in dests { try fm.createDirectory(at: d, withIntermediateDirectories: true) }

        let results = try await FanOutCopier(config: config(source: card, dests: dests)).run()
        XCTAssertTrue(results.allSatisfy(\.success))
        for d in dests {
            try assertDates(d.appendingPathComponent("CARD/CLIPS/SUB/A001.mov"),
                            created: fileCreated, modified: fileModified)
        }
    }

    /// A file copied onto the card later than it was last modified (created after
    /// modified) keeps both dates as they are.
    func testCreationLaterThanModificationIsKept() async throws {
        let (card, _) = try makeCard()
        let clip = card.appendingPathComponent("CLIPS/SUB/A001.mov")
        try fm.setAttributes([.modificationDate: fileCreated], ofItemAtPath: clip.path)
        try fm.setAttributes([.creationDate: fileModified], ofItemAtPath: clip.path)
        try assertDates(clip, created: fileModified, modified: fileCreated)
        let dst = tmp.appendingPathComponent("dst")
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)

        _ = try await FanOutCopier(config: config(source: card, dests: [dst])).run()
        try assertDates(dst.appendingPathComponent("CARD/CLIPS/SUB/A001.mov"),
                        created: fileModified, modified: fileCreated)
    }

    func testFoldersKeepSourceDatesAfterManifestIsWritten() async throws {
        let (card, folderDates) = try makeCard()
        let dst = tmp.appendingPathComponent("dst")
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        let beforeRun = Date()

        let results = try await FanOutCopier(config: config(source: card, dests: [dst])).run()
        XCTAssertTrue(results.allSatisfy(\.success))
        let roll = dst.appendingPathComponent("CARD")
        XCTAssertTrue(fm.fileExists(atPath: roll.appendingPathComponent("ascmhl").path))
        for (rel, d) in folderDates {
            try assertDates(rel.isEmpty ? roll : roll.appendingPathComponent(rel), created: d.0, modified: d.1)
        }
        // FilmCan's own folders and the destination root keep their real dates.
        XCTAssertGreaterThan(try dates(roll.appendingPathComponent("ascmhl")).modified, beforeRun.addingTimeInterval(-5))
        XCTAssertGreaterThan(try dates(dst).modified, beforeRun.addingTimeInterval(-5))
    }

    func testResumeRunSkipsAndLeavesDatesIntact() async throws {
        let (card, folderDates) = try makeCard()
        let dst = tmp.appendingPathComponent("dst")
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)

        _ = try await FanOutCopier(config: config(source: card, dests: [dst])).run()
        let second = try await FanOutCopier(config: config(source: card, dests: [dst])).run()
        XCTAssertTrue(second.allSatisfy(\.success))
        XCTAssertEqual(second.first?.filesTransferred, 0, "nothing to copy on resume")

        let roll = dst.appendingPathComponent("CARD")
        try assertDates(roll.appendingPathComponent("CLIPS/SUB/A001.mov"),
                        created: fileCreated, modified: fileModified)
        for (rel, d) in folderDates {
            try assertDates(rel.isEmpty ? roll : roll.appendingPathComponent(rel), created: d.0, modified: d.1)
        }
    }

    func testDateFailureDoesNotFailTheFile() async throws {
        let (card, _) = try makeCard()
        let dst = tmp.appendingPathComponent("dst")
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        var cfg = config(source: card, dests: [dst])
        cfg._testForceDateFailure = true

        let results = try await FanOutCopier(config: cfg).run()
        XCTAssertTrue(results.allSatisfy(\.success), "a date that cannot be set never fails the file")
        XCTAssertEqual(results.first?.filesTransferred, 1)
        let copied = dst.appendingPathComponent("CARD/CLIPS/SUB/A001.mov")
        XCTAssertTrue(fm.fileExists(atPath: copied.path))
        XCTAssertGreaterThan(try dates(copied).modified, fileModified.addingTimeInterval(3600))
    }

    func testRepairFromSiblingKeepsDates() async throws {
        let (card, folderDates) = try makeCard()
        let sibling = tmp.appendingPathComponent("sibling")
        let failedRoot = tmp.appendingPathComponent("failed")
        for d in [sibling, failedRoot] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        let siblingRun = try await FanOutCopier(config: config(source: card, dests: [sibling])).run()
        let siblingResult = try XCTUnwrap(siblingRun.first)
        XCTAssertTrue(siblingResult.success)

        let failed = DestResult(destinationPath: failedRoot.path, displayName: "failed",
                                success: false, failureReason: .ioError("simulated"),
                                verifyMode: .fast)
        let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: siblingResult)
        XCTAssertFalse(outcome.perFile.isEmpty)
        XCTAssertTrue(outcome.perFile.allSatisfy(\.success))

        let roll = failedRoot.appendingPathComponent("CARD")
        try assertDates(roll.appendingPathComponent("CLIPS/SUB/A001.mov"),
                        created: fileCreated, modified: fileModified)
        for (rel, d) in folderDates {
            try assertDates(rel.isEmpty ? roll : roll.appendingPathComponent(rel), created: d.0, modified: d.1)
        }
    }

    /// A run that aborts on source corruption still dates the folders it filled
    /// with files that landed before the abort.
    func testAbortedRunStillDatesFilledFolders() async throws {
        let (card, folderDates) = try makeCard()
        let other = card.appendingPathComponent("CLIPS/ZZZ")
        try fm.createDirectory(at: other, withIntermediateDirectories: true)
        try Data(repeating: 9, count: 1000).write(to: other.appendingPathComponent("Z999.mov"))
        for rel in ["CLIPS/SUB", "CLIPS", ""] {
            let (c, m) = folderDates[rel]!
            try setDates(rel.isEmpty ? card : card.appendingPathComponent(rel), created: c, modified: m)
        }
        let dst = tmp.appendingPathComponent("dst")
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        var cfg = FanOutCopier.Configuration(
            sources: [card.path],
            destinations: [DestWriter.Config(destPath: dst.path, displayName: "dst",
                                             verifyMode: .paranoid, requiresFullFsync: false, chunkSize: nil)],
            verifyMode: .paranoid, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg._testCorruptSourceRereadFileNames = ["Z999.mov"]

        do {
            _ = try await FanOutCopier(config: cfg).run()
            XCTFail("source corruption aborts the run")
        } catch FanOutCopier.Error.sourceCorruption {}

        let roll = dst.appendingPathComponent("CARD")
        let sub = roll.appendingPathComponent("CLIPS/SUB")
        XCTAssertTrue(fm.fileExists(atPath: sub.appendingPathComponent("A001.mov").path))
        for (rel, d) in folderDates {
            try assertDates(rel.isEmpty ? roll : roll.appendingPathComponent(rel), created: d.0, modified: d.1)
        }
        try assertDates(sub.appendingPathComponent("A001.mov"), created: fileCreated, modified: fileModified)
    }

    private func assertRecent(_ url: URL, since: Date, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertGreaterThan(try dates(url).modified, since.addingTimeInterval(-5),
                             "\(url.path) must keep its real date", file: file, line: line)
    }

    /// Netflix Ingest: the template parents ({date}_…/Camera_Media/{format}) have no
    /// source counterpart and keep today's date; the roll folder and below get the card's.
    func testNetflixLayoutDatesRollAndSubfoldersOnly() async throws {
        let (card, folderDates) = try makeCard()
        let dst = tmp.appendingPathComponent("dst")
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        var cfg = config(source: card, dests: [dst])
        cfg.organizationPreset = OrganizationPreset.netflixIngest()
        cfg.shootMetadata = ShootMetadata(episode: "EP01", day: "Day01", unit: "MU", cameraFormat: "ARRI")
        let beforeRun = Date()

        let results = try await FanOutCopier(config: cfg).run()
        XCTAssertTrue(results.allSatisfy(\.success))
        let rollPath = try XCTUnwrap(results.first?.rollFolders[card.path])
        let roll = URL(fileURLWithPath: rollPath)
        XCTAssertTrue(rollPath.contains("/Camera_Media/"), rollPath)
        for (rel, d) in folderDates {
            try assertDates(rel.isEmpty ? roll : roll.appendingPathComponent(rel), created: d.0, modified: d.1)
        }
        var parent = roll.deletingLastPathComponent()
        while parent.path.count > dst.path.count {
            try assertRecent(parent, since: beforeRun)
            parent = parent.deletingLastPathComponent()
        }
        try assertRecent(dst, since: beforeRun)
    }

    /// Preset + copy folder contents: the card's contents are poured into the template
    /// folder, which is not the card's folder, so only the card's subfolders are dated.
    func testPresetWithFolderContentsDatesSubfoldersOnly() async throws {
        let (card, folderDates) = try makeCard()
        let dst = tmp.appendingPathComponent("dst")
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        var cfg = config(source: card, dests: [dst])
        cfg.organizationPreset = OrganizationPreset.netflixIngest()
        cfg.shootMetadata = ShootMetadata(episode: "EP01", day: "Day01", unit: "MU", cameraFormat: "ARRI")
        cfg.copyFolderContents = true
        let beforeRun = Date()

        let results = try await FanOutCopier(config: cfg).run()
        XCTAssertTrue(results.allSatisfy(\.success))
        let all = try fm.subpathsOfDirectory(atPath: dst.path)
        let clipRel = try XCTUnwrap(all.first { $0.hasSuffix("CLIPS/SUB/A001.mov") }, "\(all)")
        let clip = dst.appendingPathComponent(clipRel)
        let top = clip.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertFalse(top.lastPathComponent == "CARD", "contents poured into the template folder: \(clipRel)")
        try assertDates(clip, created: fileCreated, modified: fileModified)
        for rel in ["CLIPS", "CLIPS/SUB"] {
            try assertDates(top.appendingPathComponent(rel), created: folderDates[rel]!.0, modified: folderDates[rel]!.1)
        }
        var parent = top
        while parent.path.count > dst.path.count {
            try assertRecent(parent, since: beforeRun)
            parent = parent.deletingLastPathComponent()
        }
    }

    /// FilmCan's own folders are never dated: `ascmhl` right under the roll and
    /// `.filmcan` anywhere. A camera folder deeper down that happens to be named
    /// `ascmhl` is the card's own and is dated.
    func testFolderPairsSkipOnlyFilmCanFolders() {
        func dests(_ relDir: String) -> [String] {
            FileDates.folderPairs(sourceTop: "/s", destTop: "/d", relDir: relDir, includeTop: true).map(\.dest)
        }
        XCTAssertEqual(dests("ascmhl"), ["/d"])
        XCTAssertEqual(dests("CLIPS/ascmhl"), ["/d", "/d/CLIPS", "/d/CLIPS/ascmhl"])
        XCTAssertEqual(dests("CLIPS/.filmcan/x"), ["/d", "/d/CLIPS"])
    }
}
