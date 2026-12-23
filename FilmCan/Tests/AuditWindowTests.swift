import XCTest
@testable import FilmCan

/// Main window and eject findings of the 2026-12-22 audit.
final class AuditWindowTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("audit-window-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    private func write(_ rel: String, bytes: Int) throws -> URL {
        let url = root.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        return url
    }

    // MARK: MOV-08

    func test_MOV08_previewCountsOnlyWhatTheFiltersCopy() throws {
        for i in 1...4 { try write("CARD/PROXY/P\(i).MP4", bytes: 200_000) }
        try write("CARD/CLIP/C1.MOV", bytes: 100_000)
        var preset = OrganizationPreset()
        preset.excludePatterns = ["*.MP4"]
        let card = root.appendingPathComponent("CARD").path

        let all = PreviewCalculator.calculateTotalsAndSizes(for: [card])
        XCTAssertEqual(all.1, 5)
        // The other filters of the same movie must not get the cached total of the first ones.
        let filtered = PreviewCalculator.calculateTotalsAndSizes(for: [card], preset: preset)
        XCTAssertEqual(filtered.1, 1)
        XCTAssertEqual(filtered.2, 1, "only the folder that holds a copied file")
        XCTAssertLessThan(filtered.0, 200_000)
        XCTAssertGreaterThanOrEqual(filtered.0, 100_000)
    }

    // MARK: WIN-09

    func test_WIN09_cardThatComesBackWithMoreClips_isCountedAgain() throws {
        try write("CARD/CLIP/C1.MOV", bytes: 10_000)
        let card = root.appendingPathComponent("CARD").path
        XCTAssertEqual(PreviewCalculator.calculateTotalsAndSizes(for: [card]).1, 1)
        // The date of the card's root does not move: only the folder below gets a clip.
        try write("CARD/CLIP/C2.MOV", bytes: 10_000)
        PreviewCalculator.forget(volume: card)
        XCTAssertEqual(PreviewCalculator.calculateTotalsAndSizes(for: [card]).1, 2)
    }

    /// Save To kept saying "180 MB already there" after three clips were added to a copied card.
    @MainActor func test_WIN09_driveNoLongerHoldsACardThatGrew() {
        let vm = TransferViewModel()
        let movie = UUID()
        vm.setVerifiedDestinations(["/Volumes/BK1"], for: movie, jobBytes: 120)
        XCTAssertEqual(vm.destinationsHolding(120, for: movie), ["/Volumes/BK1"])
        XCTAssertEqual(vm.destinationsHolding(0, for: movie), ["/Volumes/BK1"], "card ejected")
        XCTAssertEqual(vm.destinationsHolding(180, for: movie), [], "60 bytes are nowhere yet")
    }

    // MARK: VER-13

    func test_VER13_keptSealOfALockedCard_neverHidesTheSealOfAnotherCard() async throws {
        let fm = FileManager.default
        let card = root.appendingPathComponent("CARD")
        try write("CARD/A1.MOV", bytes: 10)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: card.path)
        try? await CardSealService.seal(source: card, preset: nil, destinationsVerified: ["/d"], mhlRef: nil)
        XCTAssertTrue(CardSealService.sealIsOnlyInMemory(source: card))
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: card.path)

        // Another card, sealed on another Mac, mounted under the same name.
        let other = root.appendingPathComponent("OTHER")
        try write("OTHER/B1.MOV", bytes: 20)
        try await CardSealService.seal(source: other, preset: nil, destinationsVerified: ["/d"], mhlRef: nil)
        try fm.removeItem(at: card)
        try fm.moveItem(at: other, to: card)

        let state = await CardSealService.evaluate(source: card)
        XCTAssertEqual(state, .sealed)
        XCTAssertFalse(CardSealService.sealIsOnlyInMemory(source: card))
    }

    // MARK: EJC-03

    @MainActor func test_EJC03_unsealedMessage_namesTheCardThatWasNeverCopied() {
        let several = VolumeEjectFlow.unsealedMessage(["/Volumes/SHUTTLE/A002"], listed: 2)
        XCTAssertTrue(several.text.contains("A002"))
        XCTAssertTrue(several.title.contains("Not everything"))
        let one = VolumeEjectFlow.unsealedMessage(["/Volumes/CARD"], listed: 1)
        XCTAssertTrue(one.title.contains("This card"))
    }

    func test_EJC03_onlyTheCardsOfTheEjectedDiskAreChecked() async {
        let unsealed = await VolumeEjectFlow.unsealedCards(
            among: ["/Volumes/SHUTTLE-none/A001", "/Volumes/SHUTTLE-none/A002", "/Volumes/ELSEWHERE-none/B001",
                    root.path],
            on: ["/Volumes/SHUTTLE-none"])
        XCTAssertEqual(unsealed, ["/Volumes/SHUTTLE-none/A001", "/Volumes/SHUTTLE-none/A002"])
    }

    // MARK: WIN-14

    func test_WIN14_logsFolder_isWhereTheLastRunWrote() {
        var config = BackupConfiguration()
        config.destinationPaths = ["/Volumes/BK1"]
        config.logLocation = .custom
        config.customLogPath = "Reports"
        let log = "/Volumes/BK1/20261222/Reports/transfer.txt"
        XCTAssertEqual(logsFolder(for: config, lastLogs: [log], exists: { _ in true }), "/Volumes/BK1/20261222/Reports")
        XCTAssertEqual(logsFolder(for: config, lastLogs: [], exists: { _ in true }), "/Volumes/BK1",
                       "a relative path is never opened as it is")
        XCTAssertNil(logsFolder(for: config, lastLogs: [log], exists: { _ in false }))
        config.customLogPath = "/Users/me/Logs"
        XCTAssertEqual(logsFolder(for: config, lastLogs: [], exists: { _ in true }), "/Users/me/Logs")
    }

    // MARK: EJC-09

    func test_EJC09_aNetworkShareIsNotEjectable_aDriveIs() {
        let mounts = { [(root: "/", isLocal: true), (root: "/Volumes/SSD", isLocal: true), (root: "/Volumes/NAS", isLocal: false)] }
        XCTAssertTrue(VolumesInUse.isNetworkShare("/Volumes/NAS/Rushes", mounts: mounts))
        XCTAssertFalse(VolumesInUse.isNetworkShare("/Volumes/SSD/Rushes", mounts: mounts))
        XCTAssertFalse(VolumesInUse.isNetworkShare("/Users/me/Rushes", mounts: mounts))
        XCTAssertTrue(VolumesInUse.mountTable().contains { $0.root == "/" && $0.isLocal })
    }
}
