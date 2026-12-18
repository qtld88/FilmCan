import XCTest
@testable import FilmCan

/// A card reached through a path that contains a symlink (`/var/…` → `/private/var/…`,
/// a symlinked folder, an alias the user picked) must keep its folder structure at
/// every destination. FileManager's enumerator reports resolved paths, so a relative
/// path computed against the unresolved root used to fall back to the bare file name.
/// Real disk I/O in a temp folder, no mocks.
@MainActor
final class SymlinkedSourcePathTests: XCTestCase {

    /// Deliberately NOT resolved: on macOS this is `/var/folders/…`, a symlinked path.
    var tmpDir: URL!
    let fm = FileManager.default
    let rels = ["DCIM/100CANON/A001C001.MOV", "DCIM/100CANON/A001C002.MOV", "MISC/info.xml"]

    override func setUp() async throws {
        tmpDir = fm.temporaryDirectory.appendingPathComponent("symsrc-\(UUID().uuidString)")
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tmpDir { try? fm.removeItem(at: tmpDir) }
    }

    private func randomData(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        return Data(bytes)
    }

    private func makeCard(_ name: String = "A001_C001") throws -> URL {
        let card = tmpDir.appendingPathComponent(name)
        for rel in rels {
            let url = card.appendingPathComponent(rel)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try randomData(48 * 1024).write(to: url)
        }
        return card
    }

    private func makeDests(_ n: Int) throws -> [URL] {
        try (1...n).map { i in
            let url = tmpDir.appendingPathComponent("dest\(i)")
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
    }

    private func run(source: String, dests: [URL]) async throws -> (results: [DestResult], plan: RunPlan) {
        let cfg = FanOutCopier.Configuration(
            sources: [source],
            destinations: dests.map {
                DestWriter.Config(destPath: $0.path, displayName: $0.lastPathComponent,
                                  verifyMode: .fast, requiresFullFsync: false, chunkSize: 32 * 1024)
            },
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        let copier = FanOutCopier(config: cfg)
        let results = try await copier.run()
        return (results, await copier.runPlan)
    }

    private func inode(_ url: URL) -> UInt64? {
        (try? fm.attributesOfItem(atPath: url.path)[.systemFileNumber] as? NSNumber)?.uint64Value
    }

    private func assertStructureKept(roll: String, dests: [URL], file: StaticString = #filePath, line: UInt = #line) {
        for dest in dests {
            for rel in rels {
                let path = dest.appendingPathComponent(roll).appendingPathComponent(rel).path
                XCTAssertTrue(fm.fileExists(atPath: path), "missing \(path)", file: file, line: line)
            }
            for rel in rels {
                let flat = dest.appendingPathComponent(roll)
                    .appendingPathComponent((rel as NSString).lastPathComponent).path
                XCTAssertFalse(fm.fileExists(atPath: flat), "flattened copy at \(flat)", file: file, line: line)
            }
        }
    }

    func test_tempDirPrecondition_isSymlinked() {
        let real = realpath(tmpDir.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        XCTAssertNotEqual(real, tmpDir.path, "temp dir is not reached through a symlink; the test proves nothing")
    }

    func test_enumerator_keepsRelativePathsAndRootForm_throughSymlinkedRoot() async throws {
        let card = try makeCard()
        let result = await FileEnumerator.enumerateFiles(sources: [card.path], preset: nil)
        XCTAssertEqual(Set(result.entries.map(\.relativePath)), Set(rels))
        for e in result.entries {
            XCTAssertEqual(e.sourceRoot, card.path)
            XCTAssertEqual(e.sourcePath, card.path + "/" + e.relativePath,
                           "sourcePath must stay in the form the root was given")
            XCTAssertTrue(fm.fileExists(atPath: e.sourcePath))
        }
    }

    func test_copy_throughVarSymlink_keepsFolderStructureAtEveryDestination() async throws {
        let card = try makeCard()
        let dests = try makeDests(2)
        let (results, plan) = try await run(source: card.path, dests: dests)
        XCTAssertEqual(results.count, 2)
        XCTAssertTrue(results.allSatisfy(\.success))
        assertStructureKept(roll: "A001_C001", dests: dests)

        // ASC MHL entries carry the subfolders too.
        for r in results {
            let mhl = try XCTUnwrap(r.mhlPaths.first ?? r.mhlPath)
            let entries = try ASCMHLReader.read(url: URL(fileURLWithPath: mhl))
            XCTAssertEqual(Set(entries.map(\.relPath)), Set(rels))
        }
        // The plan (card seal, catalog) lists the same relative paths, and every
        // destination proves every planned file.
        XCTAssertEqual(Set(plan.files.map(\.relPath)), Set(rels))
        let needed = Set(plan.files.map(\.sourcePath))
        for r in results {
            XCTAssertTrue(needed.isSubset(of: r.verifiedSourcePaths),
                          "\(r.destinationPath) does not prove every planned file (seal would be refused)")
        }
    }

    func test_copy_throughUserSymlinkedFolder_keepsFolderStructure() async throws {
        let card = try makeCard("REAL_CARD")
        let link = tmpDir.appendingPathComponent("A002_C001")
        try fm.createSymbolicLink(at: link, withDestinationURL: card)
        let dests = try makeDests(1)
        let (results, _) = try await run(source: link.path, dests: dests)
        XCTAssertTrue(results.allSatisfy(\.success))
        assertStructureKept(roll: "A002_C001", dests: dests)
    }

    func test_rerun_throughSymlinkedPath_resumesWithoutRewriting() async throws {
        let card = try makeCard()
        let dests = try makeDests(1)
        _ = try await run(source: card.path, dests: dests)
        let target = dests[0].appendingPathComponent("A001_C001").appendingPathComponent(rels[0])
        let before = try XCTUnwrap(inode(target))

        let (results, _) = try await run(source: card.path, dests: dests)
        XCTAssertTrue(results.allSatisfy(\.success))
        XCTAssertEqual(inode(target), before, "resume rewrote a file already copied and recorded")
        assertStructureKept(roll: "A001_C001", dests: dests)
    }

    func test_cardFingerprint_throughUserSymlinkedFolder_matchesRealCard() throws {
        let card = try makeCard("REAL_CARD")
        try randomData(200 * 1024).write(to: card.appendingPathComponent("DCIM/100CANON/A001C003.MOV"))
        let link = tmpDir.appendingPathComponent("LINKED")
        try fm.createSymbolicLink(at: link, withDestinationURL: card)
        let real = CardFingerprint.keys(forSource: card.path)
        XCTAssertFalse(real.isEmpty)
        XCTAssertEqual(CardFingerprint.keys(forSource: link.path), real)
    }

    /// Run 1 through `/var/…`, run 2 through the canonical `/private/var/…`: same card,
    /// same roll folder, nothing rewritten, no "-2" roll.
    func test_rerun_throughOtherPathForm_resumesSameRoll() async throws {
        let card = try makeCard()
        let dests = try makeDests(1)
        _ = try await run(source: card.path, dests: dests)
        let target = dests[0].appendingPathComponent("A001_C001").appendingPathComponent(rels[0])
        let before = try XCTUnwrap(inode(target))

        let canonical = try XCTUnwrap(FileEnumerator.canonicalPath(card.path))
        XCTAssertNotEqual(canonical, card.path)
        let (results, _) = try await run(source: canonical, dests: dests)
        XCTAssertTrue(results.allSatisfy(\.success))
        XCTAssertEqual(inode(target), before, "resume rewrote a file already copied and recorded")
        let rolls = try fm.contentsOfDirectory(atPath: dests[0].path).filter { !$0.hasPrefix(".") }
        XCTAssertEqual(rolls, ["A001_C001"], "a second roll folder was created")
    }
}
