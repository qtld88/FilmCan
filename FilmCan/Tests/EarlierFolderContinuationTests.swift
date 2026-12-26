import XCTest
@testable import FilmCan

/// A copy stopped before midnight goes on in its own dated folder, and only then.
@MainActor
final class EarlierFolderContinuationTests: XCTestCase {
    private var tmp: URL!
    private let fm = FileManager.default
    private let evening = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 23, minute: 50))!

    override func setUp() async throws {
        let base = realpath(fm.temporaryDirectory.path, nil).map { p in defer { free(p) }; return String(cString: p) }
        tmp = URL(fileURLWithPath: base ?? fm.temporaryDirectory.path).appendingPathComponent("carryon-\(UUID().uuidString)")
        try fm.createDirectory(at: url("d"), withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? fm.removeItem(at: tmp) }

    private func url(_ rel: String) -> URL { tmp.appendingPathComponent(rel) }
    private func write(_ rel: String, _ n: Int = 100_000) throws {
        try fm.createDirectory(at: url(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data(count: n)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, n) }
        try data.write(to: url(rel))
    }
    private func movie(_ cards: [String]) -> BackupConfiguration {
        var c = BackupConfiguration()
        c.sourcePaths = cards.map { url($0).path }
        c.destinationPaths = [url("d").path]
        c.logEnabled = false
        c.reportEnabled = false
        c.offOrganizationUseFolderTemplate = true
        c.offOrganizationFolderTemplate = "{date}/Camera"
        return c
    }
    private func run(_ config: BackupConfiguration, at date: Date, stopAfterFirst: Bool = false,
                     stopAfterClips: Int? = nil) async -> TransferViewModel {
        let vm = TransferViewModel(isBackgroundWorker: true)
        vm.now = { date }
        if let limit = stopAfterClips ?? (stopAfterFirst ? 1 : nil) {
            let root = url("d").path
            vm._testAdjustConfig = { cfg in
                cfg.shouldCancel = {
                    (FileManager.default.enumerator(atPath: root)?.allObjects as? [String] ?? [])
                        .filter { $0.hasSuffix(".MOV") && !$0.contains(".filmcan-") }.count >= limit
                }
            }
        }
        await vm.startTransfer(config: config)
        return vm
    }
    private var dayFolders: [String] {
        ((try? fm.contentsOfDirectory(atPath: url("d").path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }
    private var copiedClips: [String] {
        (fm.enumerator(atPath: url("d").path)?.allObjects as? [String] ?? [])
            .filter { $0.hasSuffix(".MOV") && !$0.contains(".filmcan") }.sorted()
    }
    private func warnings(_ vm: TransferViewModel) -> String {
        vm.results.compactMap(\.warningMessage).joined(separator: " ")
    }
    /// One clip of two lands, then the run is stopped.
    private func stoppedInTheEvening() async throws -> BackupConfiguration {
        try write("cards/A001/A1.MOV")
        try write("cards/A001/A2.MOV")
        let config = movie(["cards/A001"])
        _ = await run(config, at: evening, stopAfterFirst: true)
        XCTAssertEqual(copiedClips.count, 1, "setup: \(copiedClips)")
        XCTAssertEqual(dayFolders.count, 1, "setup: \(dayFolders)")
        let recorded = MediaCatalogStore.shared.rolls.filter { $0.configId == config.id }
        XCTAssertEqual(recorded.flatMap(\.copies).count, 1, "a stopped run is in the Catalog")
        XCTAssertNotNil(recorded.first?.clipKeys)
        return config
    }

    func test_stoppedBeforeMidnight_goesOnInItsFolder() async throws {
        let config = try await stoppedInTheEvening()
        let first = dayFolders
        let vm = await run(config, at: evening.addingTimeInterval(900))
        XCTAssertEqual(vm.results.first?.filesSkipped, 1, "\(dayFolders)")
        XCTAssertEqual(dayFolders, first)
        XCTAssertEqual(copiedClips.count, 2)
        XCTAssertTrue(warnings(vm).contains("Continued in \(first[0])/Camera/A001"), warnings(vm))
    }

    func test_stoppedAgainAfterMidnight_stillGoesOnInTheFirstFolder() async throws {
        try write("cards/A001/A1.MOV")
        try write("cards/A001/A2.MOV")
        try write("cards/A001/A3.MOV")
        let config = movie(["cards/A001"])
        _ = await run(config, at: evening, stopAfterFirst: true)
        let first = dayFolders
        try write("cards/A001/A4.MOV")
        _ = await run(config, at: evening.addingTimeInterval(900), stopAfterClips: 2)
        XCTAssertEqual(dayFolders, first, "setup")
        XCTAssertEqual(copiedClips.count, 2, "setup: \(copiedClips)")
        let vm = await run(config, at: evening.addingTimeInterval(1800))
        XCTAssertEqual(dayFolders, first)
        XCTAssertEqual(copiedClips.count, 4)
        XCTAssertTrue(warnings(vm).contains("Continued in"), warnings(vm))
    }

    func test_completeEarlierCopy_startsInTodaysFolder() async throws {
        try write("cards/A001/A1.MOV")
        let config = movie(["cards/A001"])
        _ = await run(config, at: evening)
        let vm = await run(config, at: evening.addingTimeInterval(900))
        XCTAssertEqual(dayFolders.count, 2, "\(dayFolders)")
        XCTAssertFalse(warnings(vm).contains("Continued in"), warnings(vm))
    }

    func test_anotherCardOfTheSameName_startsInTodaysFolder() async throws {
        let config = try await stoppedInTheEvening()
        try fm.removeItem(at: url("cards/A001"))
        try write("cards/A001/B1.MOV", 120_000)
        let vm = await run(config, at: evening.addingTimeInterval(900))
        XCTAssertEqual(dayFolders.count, 2, "\(dayFolders)")
        XCTAssertFalse(warnings(vm).contains("Continued in"), warnings(vm))
    }

    func test_onlyOneOfTwoCardsWasStarted_isSaidAndStartsInTodaysFolder() async throws {
        var config = try await stoppedInTheEvening()
        let first = dayFolders[0]
        try write("cards/B002/B1.MOV", 120_000)
        config.sourcePaths.append(url("cards/B002").path)
        let vm = await run(config, at: evening.addingTimeInterval(900))
        XCTAssertEqual(dayFolders.count, 2, "\(dayFolders)")
        let today = dayFolders.first { $0 != first } ?? "?"
        XCTAssertTrue(warnings(vm).contains("A001 was copied only in part in \(first)/Camera/A001. This run starts again in \(today)/Camera/A001."),
                      warnings(vm))
    }

    func test_completeEarlierCopy_withNewClipsNextMorning_startsInTodaysFolder() async throws {
        for (mode, card) in [(VerifyMode.fast, "A001"), (.off, "B001")] {
            try write("cards/\(card)/A1.MOV")
            var config = movie(["cards/\(card)"])
            config.engineOptions.verificationMode = mode
            _ = await run(config, at: evening)
            try write("cards/\(card)/A2.MOV")
            let vm = await run(config, at: evening.addingTimeInterval(10 * 3600))
            let days = dayFolders.filter { fm.fileExists(atPath: url("d/\($0)/Camera/\(card)").path) }
            XCTAssertEqual(days.count, 2, "\(mode) \(days)")
            XCTAssertEqual(warnings(vm), "", "\(mode)")
        }
    }

    func test_oneCardDoneAndTheOtherStopped_bothStayInTheirFolder() async throws {
        try write("cards/A001/A1.MOV")
        try write("cards/B002/B1.MOV")
        try write("cards/B002/B2.MOV")
        _ = await run(movie(["cards/A001"]), at: evening.addingTimeInterval(-60))
        var both = movie(["cards/A001", "cards/B002"])
        both.runInParallel = false
        _ = await run(both, at: evening, stopAfterClips: 2)
        let first = dayFolders
        XCTAssertEqual(copiedClips.count, 2, "setup: \(copiedClips)")
        let vm = await run(both, at: evening.addingTimeInterval(900))
        XCTAssertEqual(dayFolders, first)
        XCTAssertEqual(copiedClips.count, 3)
        XCTAssertTrue(warnings(vm).contains("Continued in"), warnings(vm))
    }

    /// Verification Off, stopped while the other card was copied: this one was finished.
    func test_cardFinishedInAStoppedRun_newClipsStartInTodaysFolder() async throws {
        try write("cards/A001/A1.MOV")
        for i in 1...3 { try write("cards/B002/B\(i).MOV") }
        var both = movie(["cards/A001", "cards/B002"])
        both.engineOptions.verificationMode = .off
        _ = await run(both, at: evening, stopAfterClips: 2)
        XCTAssertTrue(copiedClips.contains { $0.hasSuffix("A1.MOV") }, "scene \(copiedClips)")
        XCTAssertLessThan(copiedClips.count, 4, "scene")
        try write("cards/A001/A2.MOV")
        both.sourcePaths = [url("cards/A001").path]
        let vm = await run(both, at: evening.addingTimeInterval(900))
        XCTAssertEqual(dayFolders.count, 2, "\(dayFolders)")
        XCTAssertFalse(warnings(vm).contains("Continued in"), warnings(vm))
    }

    /// A clip left out because another file has its name does not leave the copy unfinished.
    func test_cardWithANameConflictLeftAside_newClipsStartInTodaysFolder() async throws {
        try write("cards/X001/X1.MOV")
        _ = await run(movie(["cards/X001"]), at: evening)
        try write("d/\(dayFolders[0])/Camera/A001/A1.MOV", 90_000)
        try write("cards/A001/A1.MOV")
        try write("cards/A001/A2.MOV")
        var config = movie(["cards/A001"])
        config.duplicatePolicy = .skip
        let first = await run(config, at: evening)
        XCTAssertEqual(first.results.first?.success, false, "scene: the conflict is a failure")
        try write("cards/A001/A3.MOV")
        let vm = await run(config, at: evening.addingTimeInterval(900))
        XCTAssertEqual(dayFolders.count, 2, "\(dayFolders)")
        XCTAssertFalse(warnings(vm).contains("Continued in"), warnings(vm))
    }

    /// What the Catalog holds of A001 (A1 and a small file) after an evening run, per drive.
    private func decide(_ copies: [(drive: String, holds: [String], finished: Bool)],
                        newClip: Bool = false) throws -> EarlierFolderContinuation.Outcome {
        try write("cards/A001/A1.MOV", 1_200_000)
        try write("cards/A001/A1.XML", 500)
        let card = url("cards/A001")
        var preset = OrganizationPreset()
        preset.useFolderTemplate = true
        preset.folderTemplate = "{date}/Camera"
        let placement = DestinationSpaceCheck.RunPlacement(
            preset: preset, copyFolderContents: false, date: evening, metadata: .empty, mediaKinds: [:], rollNames: [:])
        var roll = CatalogRoll(projectName: "t", shootDay: "d", rollName: "A001", mediaKind: .camera,
                               sourcePath: card.path, firstBackedUp: evening, files: [], copies: [])
        roll.clipKeys = CardFingerprint.keys(forSource: card.path)
        for copy in copies {
            let folder = FanOutCopier.resolveRollFolder(
                destRoot: url(copy.drive).path, rootName: "A001", rootPath: card.path, isDirectoryRoot: true,
                preset: preset, copyFolderContents: false, date: evening, metadata: .empty,
                mediaKind: .camera, rollNameIsAssigned: false)
            try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
            for name in copy.holds {
                try fm.copyItem(atPath: card.appendingPathComponent(name).path, toPath: folder + "/" + name)
            }
            roll.copies.append(.init(destVolumeUUID: copy.drive, destVolumeName: copy.drive, rollFolderPath: folder,
                                     verified: false, date: evening, finished: copy.finished))
        }
        if newClip { try write("cards/A001/A2.MOV", 1_300_000) }
        return EarlierFolderContinuation.decide(
            sources: [card.path], destinations: copies.map { url($0.drive).path }, rolls: [roll],
            placement: placement, now: evening.addingTimeInterval(900))
    }
    private func goesOn(_ outcome: EarlierFolderContinuation.Outcome) -> Bool {
        if case .continueAt = outcome { return true }
        return false
    }

    func test_oneDriveFinishedAndTheOtherStopped_goesOn() throws {
        XCTAssertTrue(goesOn(try decide([("d", ["A1.MOV", "A1.XML"], true), ("e", [], false)])))
    }
    func test_onlyASmallFileMissing_goesOn() throws {
        XCTAssertTrue(goesOn(try decide([("d", ["A1.MOV"], false)])))
    }
    func test_stoppedDuringTheVerification_goesOn() throws {
        XCTAssertTrue(goesOn(try decide([("d", ["A1.MOV", "A1.XML"], false)])))
    }
    func test_finishedWithoutAFileTheFiltersLeftOut_newClipsStartToday() throws {
        XCTAssertEqual(try decide([("d", ["A1.XML"], true)], newClip: true), .none)
    }

    func test_olderThanADay_startsInTodaysFolder() async throws {
        let config = try await stoppedInTheEvening()
        let vm = await run(config, at: evening.addingTimeInterval(25 * 3600))
        XCTAssertEqual(dayFolders.count, 2, "\(dayFolders)")
        XCTAssertFalse(warnings(vm).contains("Continued in"), warnings(vm))
    }
}
