import XCTest
@testable import FilmCan

/// Repairing a drive from another one writes in the folder planned for the repaired drive.
@MainActor
final class RepairOwnFolderTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path)
            .appendingPathComponent("repairown-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? fm.removeItem(at: tmp)
    }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }

    @discardableResult
    private func write(_ rel: String, _ n: Int = 40_000, date: Date? = nil) throws -> Data {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var d = Data(count: n)
        d.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try d.write(to: url(rel))
        if let date { try fm.setAttributes([.modificationDate: date], ofItemAtPath: url(rel).path) }
        return d
    }

    private func config(_ card: String, _ dests: [String]) throws -> FanOutCopier.Configuration {
        for d in dests { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        return FanOutCopier.Configuration(
            sources: [url(card).path],
            destinations: dests.map { DestWriter.Config(destPath: url($0).path, displayName: $0, verifyMode: .fast,
                                                        requiresFullFsync: false, chunkSize: nil) },
            verifyMode: .fast, mhlBasePath: nil, dryRun: false)
    }

    private var byDrive: OrganizationPreset {
        var p = OrganizationPreset(); p.useFolderTemplate = true; p.folderTemplate = "{destination}"
        return p
    }

    private func copy(_ card: String, _ drive: String, style: HashListStyle = .ascMHL,
                      preset: OrganizationPreset? = nil, failing: [String] = []) async throws -> DestResult {
        var cfg = try config(card, [drive])
        cfg.organizationPreset = preset
        cfg.hashListStyle = style
        cfg._testDestWriteFailsFileNames = Set(failing)
        let results = try await FanOutCopier(config: cfg).run()
        return try XCTUnwrap(results.first)
    }

    private func snapshot(_ rel: String) -> [String: Data] {
        let names = (try? fm.subpathsOfDirectory(atPath: url(rel).path)) ?? []
        return Dictionary(uniqueKeysWithValues: names.compactMap { p in
            (try? Data(contentsOf: url(rel + "/" + p))).map { (p, $0) }
        })
    }

    func test_folderNamedAfterTheDrive_isRepairedInThisDrivesFolder() async throws {
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            try write("CARD/a.mov")
            let good = try await copy("CARD", "SSD1", style: style, preset: byDrive)
            let bad = try await copy("CARD", "SSD2", style: style, preset: byDrive, failing: ["a.mov"])
            XCTAssertTrue(good.success, "scene"); XCTAssertFalse(bad.success, "scene")
            let planned = try XCTUnwrap(bad.plannedRollFolders.values.first)

            let outcome = await RepairCoordinator.repairFromSibling(failed: bad, sibling: good)

            XCTAssertTrue(outcome.allOK, "\(style)")
            XCTAssertTrue(fm.fileExists(atPath: planned + "/a.mov"), "\(style)")
            XCTAssertNotNil(HashListVerifier.newestList(rollFolder: planned, destination: url("SSD2").path),
                            "\(style)")
            try fm.removeItem(at: url("SSD1")); try fm.removeItem(at: url("SSD2"))
        }
    }

    func test_nameAlreadyTakenOnOneDrive_leavesTheOtherCardsFolderAsItWas() async throws {
        for style in [HashListStyle.ascMHL, .simpleHidden] {
            try write("other/A001/x.mov")
            let other = try await copy("other/A001", "SSD2", style: style)
            XCTAssertTrue(other.success, "scene")
            let before = snapshot("SSD2/A001")
            let beforeLists = snapshot("SSD2/.filmcan")
            try write("cards/A001/a.mov")
            let good = try await copy("cards/A001", "SSD1", style: style)
            let bad = try await copy("cards/A001", "SSD2", style: style, failing: ["a.mov"])
            XCTAssertTrue(good.success, "scene"); XCTAssertFalse(bad.success, "scene")
            let planned = try XCTUnwrap(bad.plannedRollFolders.values.first)
            XCTAssertEqual(planned, url("SSD2/A001-2").path, "scene")

            let outcome = await RepairCoordinator.repairFromSibling(failed: bad, sibling: good)

            XCTAssertTrue(outcome.allOK, "\(style)")
            XCTAssertTrue(fm.fileExists(atPath: planned + "/a.mov"), "\(style)")
            XCTAssertEqual(snapshot("SSD2/A001"), before, "\(style)")
            for (name, bytes) in beforeLists {
                XCTAssertEqual(snapshot("SSD2/.filmcan")[name], bytes, "\(style) \(name)")
            }
            XCTAssertNotNil(HashListVerifier.newestList(rollFolder: planned, destination: url("SSD2").path),
                            "\(style)")
            try fm.removeItem(at: url("SSD1")); try fm.removeItem(at: url("SSD2"))
        }
    }

    func test_repairAction_recordsTheListsOfThisDrivesFolder() async throws {
        try write("other/A001/x.mov")
        let other = try await copy("other/A001", "bad")
        XCTAssertTrue(other.success, "scene")
        try write("cards/A001/a.mov")
        try fm.createDirectory(at: url("bad/A001-2"), withIntermediateDirectories: true)
        chmod(url("bad/A001-2").path, 0o555)
        defer { chmod(url("bad/A001-2").path, 0o755) }
        for d in ["good", "bad"] { try fm.createDirectory(at: url(d), withIntermediateDirectories: true) }
        var c = BackupConfiguration()
        c.sourcePaths = [url("cards/A001").path]
        c.destinationPaths = [url("good").path, url("bad").path]
        c.logEnabled = false; c.reportEnabled = false
        c.engineOptions.verificationMode = .fast
        let vm = TransferViewModel(isBackgroundWorker: true)
        // The drive with the other card asks about the name: take the recommended answer.
        let answer = Task {
            while !Task.isCancelled {
                if let p = vm.activeRollIdentityPrompt {
                    vm.submitRollIdentity(isResume: RollIdentityResolver.defaultDecisionIsResume(p.recommendation))
                }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
        }
        defer { answer.cancel() }
        await vm.startTransfer(config: c)
        let all = vm.results.flatMap(\.destinationResults)
        let good = try XCTUnwrap(all.first { $0.destinationPath == url("good").path })
        let bad = try XCTUnwrap(all.first { $0.destinationPath == url("bad").path })
        XCTAssertTrue(good.success, "scene"); XCTAssertFalse(bad.success, "scene")
        chmod(url("bad/A001-2").path, 0o755)

        let ok = await vm.repairFailedDest(failed: bad, sibling: good, choice: .fromSibling)

        XCTAssertTrue(ok)
        XCTAssertTrue(fm.fileExists(atPath: url("bad/A001-2/a.mov").path))
        XCTAssertFalse(fm.fileExists(atPath: url("bad/A001/a.mov").path))
        let repaired = try XCTUnwrap(vm.results.flatMap(\.destinationResults)
            .first { $0.destinationPath == url("bad").path })
        XCTAssertFalse(repaired.mhlPaths.isEmpty)
        XCTAssertTrue(repaired.mhlPaths.allSatisfy { $0.hasPrefix(url("bad/A001-2").path + "/") })
    }
}
