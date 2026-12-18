import XCTest
@testable import FilmCan

/// "Copy folder contents only" (`copyFolderContents == true`): the roll's ASC MHL must
/// describe the files where they really are. ASC MHL entry paths are relative to the
/// folder that holds `ascmhl/`, and repair from a sibling relies on that.
/// Real disk I/O in a temp folder, no mocks.
@MainActor
final class CopyFolderContentsManifestTests: XCTestCase {

    var tmpDir: URL!
    let fm = FileManager.default

    override func setUp() async throws {
        // Resolved: FileManager's enumerator reports /private/var/…, and a /var/… root
        // would make every relative path fall back to the bare file name.
        let real = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmpDir = URL(fileURLWithPath: real ?? fm.temporaryDirectory.path)
            .appendingPathComponent("cfc-mhl-\(UUID().uuidString)")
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

    private func makeDir(_ rel: String) throws -> URL {
        let url = tmpDir.appendingPathComponent(rel)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A card laid out like a stills/video camera: files below DCIM/.
    private func makeCard() throws -> (card: URL, relPaths: [String]) {
        let card = try makeDir("A001_C001")
        let rels = ["DCIM/100CANON/A001C001.MOV", "DCIM/100CANON/A001C002.MOV", "MISC/info.xml"]
        for rel in rels {
            let url = card.appendingPathComponent(rel)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try randomData(48 * 1024).write(to: url)
        }
        return (card, rels)
    }

    private func run(source: URL, dest: URL, preset: OrganizationPreset? = nil) async throws -> DestResult {
        var cfg = FanOutCopier.Configuration(
            sources: [source.path],
            destinations: [DestWriter.Config(destPath: dest.path, displayName: dest.lastPathComponent,
                                             verifyMode: .fast, requiresFullFsync: false, chunkSize: 32 * 1024)],
            verifyMode: .fast, mhlBasePath: nil, dryRun: false, progressHandler: nil)
        cfg.copyFolderContents = true
        cfg.organizationPreset = preset
        let results = try await FanOutCopier(config: cfg).run()
        return try XCTUnwrap(results.first)
    }

    /// Every manifest the run wrote, as (folder holding ascmhl/, entries).
    private func manifests(of result: DestResult) throws -> [(base: URL, entries: [ASCMHLReader.Entry])] {
        var paths = result.mhlPaths
        if paths.isEmpty, let single = result.mhlPath { paths = [single] }
        XCTAssertFalse(paths.isEmpty, "the run wrote no manifest")
        return try paths.map { p in
            let url = URL(fileURLWithPath: p)
            return (url.deletingLastPathComponent().deletingLastPathComponent(), try ASCMHLReader.read(url: url))
        }
    }

    /// The manifest validates: every entry path, joined onto the folder that holds
    /// `ascmhl/`, is a file on disk with the recorded size.
    func test_copyFolderContents_manifestPathsResolveFromAscmhlParent() async throws {
        let (card, rels) = try makeCard()
        let dest = try makeDir("dest")
        let result = try await run(source: card, dest: dest)
        XCTAssertTrue(result.success)

        let listed = try manifests(of: result)
        var resolved = 0
        for (base, entries) in listed {
            for e in entries {
                let file = base.appendingPathComponent(e.relPath)
                XCTAssertTrue(fm.fileExists(atPath: file.path),
                              "manifest entry \(e.relPath) does not resolve from \(base.path)")
                if let size = e.size {
                    let onDisk = (try? fm.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value
                    XCTAssertEqual(onDisk, size, e.relPath)
                }
                resolved += 1
            }
        }
        XCTAssertEqual(resolved, rels.count)
        // Contents only: no folder named after the card above the copied files.
        for rel in rels {
            XCTAssertTrue(fm.fileExists(atPath: dest.appendingPathComponent(rel).path), rel)
        }
    }

    /// Same check under an organization preset folder (files land in the preset folder).
    func test_copyFolderContents_withPreset_manifestPathsResolve() async throws {
        let (card, rels) = try makeCard()
        let dest = try makeDir("dest-preset")
        var preset = OrganizationPreset()
        preset.name = "Rushes"
        preset.folderTemplate = "RUSHES"
        let result = try await run(source: card, dest: dest, preset: preset)
        XCTAssertTrue(result.success)

        var resolved = 0
        for (base, entries) in try manifests(of: result) {
            for e in entries {
                XCTAssertTrue(fm.fileExists(atPath: base.appendingPathComponent(e.relPath).path),
                              "manifest entry \(e.relPath) does not resolve from \(base.path)")
                resolved += 1
            }
        }
        XCTAssertEqual(resolved, rels.count)
    }

    /// The 2026-12-18 field case: one destination lost, Retry → Sibling must restore
    /// every file at the same place as on the sibling.
    func test_copyFolderContents_repairFromSibling_restoresEveryFile() async throws {
        let (card, rels) = try makeCard()
        let sibling = try makeDir("sibling")
        let failedRoot = try makeDir("failed")
        let siblingResult = try await run(source: card, dest: sibling)
        XCTAssertTrue(siblingResult.success)

        let failed = DestResult(destinationPath: failedRoot.path, displayName: "failed",
                                success: false, failureReason: .ioError("simulated"),
                                verifyMode: .fast)
        let outcome = await RepairCoordinator.repairFromSibling(failed: failed, sibling: siblingResult)

        XCTAssertTrue(outcome.allOK, "repair results: \(outcome.perFile)")
        XCTAssertEqual(outcome.fileCount, rels.count)
        for rel in rels {
            let repaired = failedRoot.appendingPathComponent(rel)
            XCTAssertTrue(fm.fileExists(atPath: repaired.path), "\(rel) not repaired")
            XCTAssertEqual(try? Data(contentsOf: repaired),
                           try? Data(contentsOf: sibling.appendingPathComponent(rel)), rel)
        }
    }
}
