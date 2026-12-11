import XCTest
@testable import FilmCan

final class DestinationSpaceCheckTests: XCTestCase {

    private let gb: Int64 = 1_000_000_000

    private func probe(_ table: [String: DestinationSpaceCheck.Probe]) -> (String) -> DestinationSpaceCheck.Probe? {
        { table[$0] }
    }

    /// Field report: "Insufficient Space … NAV_B, TLF" with NAV_B unplugged and TLF
    /// roomy. An unplugged drive is not a shortfall; a roomy one is not either.
    func test_unpluggedDrive_andRoomyDrive_noWarning() {
        let result = DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/NAV_B", "/Volumes/TLF"],
            requiredBytes: 72 * gb,
            probe: probe(["/Volumes/TLF": .init(volumeKey: "/Volumes/TLF",
                                                available: 1_290 * gb, writableNow: 1_290 * gb)]))
        XCTAssertEqual(result, [])
    }

    func test_fullDrive_isReported() {
        let result = DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/SMALL"],
            requiredBytes: 72 * gb,
            probe: probe(["/Volumes/SMALL": .init(volumeKey: "/Volumes/SMALL",
                                                  available: 50 * gb, writableNow: 40 * gb)]))
        XCTAssertEqual(result.map(\.destination), ["/Volumes/SMALL"])
        XCTAssertEqual(result.first?.writableNow, 40 * gb)
    }

    /// Two destinations on one drive each get the full backup: their needs add up.
    func test_twoPlacesOnOneDrive_needsAddUp() {
        let drive = DestinationSpaceCheck.Probe(volumeKey: "/Volumes/NAV_B",
                                                available: 100 * gb, writableNow: 100 * gb)
        let result = DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/NAV_B", "/Volumes/NAV_B/TLF"],
            requiredBytes: 72 * gb,
            probe: probe(["/Volumes/NAV_B": drive, "/Volumes/NAV_B/TLF": drive]))
        XCTAssertEqual(result.map(\.destination), ["/Volumes/NAV_B", "/Volumes/NAV_B/TLF"])
        XCTAssertEqual(result.first?.needed, 144 * gb)

        let roomy = DestinationSpaceCheck.Probe(volumeKey: "/Volumes/NAV_B",
                                                available: 1_290 * gb, writableNow: 1_290 * gb)
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/NAV_B", "/Volumes/NAV_B/TLF"],
            requiredBytes: 72 * gb,
            probe: probe(["/Volumes/NAV_B": roomy, "/Volumes/NAV_B/TLF": roomy])), [])
    }

    func test_unknownFreeSpace_orNothingToCopy_noWarning() {
        let unknown = DestinationSpaceCheck.Probe(volumeKey: "/Volumes/X", available: nil, writableNow: nil)
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/X"], requiredBytes: 72 * gb,
            probe: probe(["/Volumes/X": unknown])), [])
        let full = DestinationSpaceCheck.Probe(volumeKey: "/Volumes/X", available: 1, writableNow: 1)
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/X"], requiredBytes: 0,
            probe: probe(["/Volumes/X": full])), [])
    }

    func test_existingFolder_climbsWithinDrive_neverToStartupDisk() {
        let existing: Set<String> = ["/", "/Volumes", "/Volumes/NAV_B", "/Users/me"]
        let exists: (String) -> Bool = { existing.contains($0) }
        XCTAssertEqual(DestinationSpaceCheck.existingFolder(for: "/Volumes/NAV_B/TLF", fileExists: exists),
                       "/Volumes/NAV_B")
        XCTAssertEqual(DestinationSpaceCheck.existingFolder(for: "/Volumes/NAV_B", fileExists: exists),
                       "/Volumes/NAV_B")
        XCTAssertNil(DestinationSpaceCheck.existingFolder(for: "/Volumes/GONE/TLF", fileExists: exists))
        XCTAssertNil(DestinationSpaceCheck.existingFolder(for: "/Volumes/GONE", fileExists: exists))
        XCTAssertEqual(DestinationSpaceCheck.existingFolder(for: "/Users/me/Backups/New", fileExists: exists),
                       "/Users/me")
    }

    func test_liveProbe_realTempFolder_andMissingVolume() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("spacecheck-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let here = try XCTUnwrap(DestinationSpaceCheck.liveProbe(dir.path))
        let notYetCreated = try XCTUnwrap(DestinationSpaceCheck.liveProbe(dir.appendingPathComponent("TLF").path))
        XCTAssertEqual(here.volumeKey, notYetCreated.volumeKey)
        XCTAssertNotNil(here.available ?? here.writableNow)

        XCTAssertNil(DestinationSpaceCheck.liveProbe("/Volumes/FilmCanNoSuchDrive-\(UUID().uuidString)/TLF"))
    }

    func test_placesOnDriveText() {
        XCTAssertEqual(DestinationListView.placesOnDriveText(included: 2, total: 2),
                       "Copies to 2 places on this drive — each gets the full backup")
        XCTAssertEqual(DestinationListView.placesOnDriveText(included: 1, total: 2),
                       "Copies to 1 of 2 places on this drive")
        XCTAssertEqual(DestinationListView.placesOnDriveText(included: 0, total: 2),
                       "2 places on this drive, none checked")
    }

    /// QA 2026-12-10 #17/#18: a rerun on a drive that already holds the backup
    /// warned "Insufficient Space" for the whole job.
    func test_destinationHoldingTheBackup_isNotAShortfall() {
        let table: [String: DestinationSpaceCheck.Probe] = [
            "/Volumes/TINY_SSD/m16": .init(volumeKey: "tiny", available: 1 * gb, writableNow: 1 * gb)]
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/TINY_SSD/m16"], requiredBytes: 3 * gb,
            probe: probe(table), held: ["/Volumes/TINY_SSD/m16": 3 * gb]), [])
        XCTAssertEqual(DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/TINY_SSD/m16"], requiredBytes: 3 * gb,
            probe: probe(table)).count, 1)
    }

    /// The card gained 2 GB since the verified run: only those 2 GB are needed, and
    /// a drive with 1 GB free must still warn.
    func test_destinationHoldingAnOlderBackup_warnsForTheNewBytesOnly() {
        let table: [String: DestinationSpaceCheck.Probe] = [
            "/Volumes/TINY_SSD/m16": .init(volumeKey: "tiny", available: 1 * gb, writableNow: 1 * gb)]
        let short = DestinationSpaceCheck.shortfalls(
            destinations: ["/Volumes/TINY_SSD/m16"], requiredBytes: 5 * gb,
            probe: probe(table), held: ["/Volumes/TINY_SSD/m16": 3 * gb])
        XCTAssertEqual(short.map(\.needed), [2 * gb])
    }

    /// A verified path stays verified while its drive is unplugged or plugged back,
    /// and drops when another drive is mounted under the same name.
    func test_verifiedPath_dropsOnlyWhenAnotherDriveIsMountedThere() {
        let id = UUID()
        let byConfig = [id: Set(["/Volumes/SSD/m", "/Volumes/GONE/m", "/Volumes/SWAP/m"])]
        let recorded = ["/Volumes/SSD/m": "U1", "/Volumes/GONE/m": "U2", "/Volumes/SWAP/m": "U3"]
        let now: [String: String] = ["/Volumes/SSD/m": "U1", "/Volumes/SWAP/m": "OTHER"]
        let pruned = TransferViewModel.prunedVerified(byConfig, recorded: recorded, current: { now[$0] })
        XCTAssertEqual(pruned[id], ["/Volumes/SSD/m", "/Volumes/GONE/m"])
    }

    /// QA 2026-12-11: the space warning named folders ("r8, r8"), not drives.
    func test_driveNames_areDrives_eachOnce() {
        XCTAssertEqual(DestinationSpaceCheck.driveNames(
            ["/Volumes/SHUTTLE_A/r8", "/Volumes/SHUTTLE_B/r8", "/Volumes/SHUTTLE_B/other"],
            liveVolumeName: { _ in nil }), ["SHUTTLE_A", "SHUTTLE_B"])
        XCTAssertEqual(DestinationSpaceCheck.driveName(
            for: "/Users/me/Backups/r20", liveVolumeName: { _ in "Macintosh HD" }), "Macintosh HD")
    }
}
