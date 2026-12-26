import XCTest
@testable import FilmCan

/// The verified part a stopped run left on a drive must survive a relaunch, or the
/// next Run warns "Insufficient Space" for the whole job (seen in QA 2026-12-14).
final class PartialHeldStoreTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "partial-held-\(UUID().uuidString)")!
    }

    func test_savedCredit_isReadBackByAnotherStore() {
        let defaults = freshDefaults()
        let film = UUID()
        PartialHeldStore(defaults: defaults).save(
            ["/Volumes/SHUTTLE_C/t6b": .init(bytes: 3_154_116_608, volumeId: "VOL-C")], for: film)

        let loaded = PartialHeldStore(defaults: defaults).load()
        XCTAssertEqual(loaded[film]?["/Volumes/SHUTTLE_C/t6b"],
                       .init(bytes: 3_154_116_608, volumeId: "VOL-C"))
    }

    func test_savingOneMovie_keepsTheOthers_andNilRemoves() {
        let defaults = freshDefaults()
        let a = UUID(), b = UUID()
        let store = PartialHeldStore(defaults: defaults)
        store.save(["/Volumes/A/x": .init(bytes: 10, volumeId: nil)], for: a)
        store.save(["/Volumes/B/y": .init(bytes: 20, volumeId: "B")], for: b)
        store.save(nil, for: a)

        let loaded = store.load()
        XCTAssertNil(loaded[a])
        XCTAssertEqual(loaded[b]?["/Volumes/B/y"]?.bytes, 20)
    }

    func test_unreadableData_givesNoCredit() {
        let defaults = freshDefaults()
        defaults.set(Data("not json".utf8), forKey: PartialHeldStore.key)
        XCTAssertTrue(PartialHeldStore(defaults: defaults).load().isEmpty)
    }

    @MainActor
    func test_newViewModel_restoresCredit_onTheSameDriveOnly() async throws {
        let defaults = freshDefaults()
        let film = UUID()
        let tmp = FileManager.default.temporaryDirectory.path
        let sameDrive = DriveUtilities.volumeUUID(for: tmp)
        let card = URL(fileURLWithPath: tmp).appendingPathComponent("heldcard-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: card) }
        try Data(count: 10).write(to: card.appendingPathComponent("a.mov"))
        let date = try XCTUnwrap(card.appendingPathComponent("a.mov")
            .resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        let witness = CardWitness(cards: [.init(source: card.path, isFolder: true, files: [
            .init(relPath: "a.mov", size: 10, modified: Int64(date.timeIntervalSince1970))])])
        PartialHeldStore(defaults: defaults).save([
            tmp: .init(bytes: 500, volumeId: sameDrive, witness: witness),
            "/Volumes/Gone/x": .init(bytes: 700, volumeId: "UNPLUGGED", witness: witness),
        ], for: film)

        let vm = TransferViewModel(isBackgroundWorker: false, partialHeldStore: PartialHeldStore(defaults: defaults))
        await vm.refreshCardWitnesses(for: film, selection: [card.path])
        let held = vm.partialHeldBytes(for: film)
        XCTAssertEqual(held[tmp], 500)
        // Unplugged drive keeps its credit until another drive is mounted there.
        XCTAssertEqual(held["/Volumes/Gone/x"], 700)
    }

    @MainActor
    func test_creditRecordedOnAnotherDrive_isDropped() throws {
        let defaults = freshDefaults()
        let film = UUID()
        let tmp = FileManager.default.temporaryDirectory.path
        try XCTSkipIf(DriveUtilities.volumeUUID(for: tmp) == nil, "no volume id for temp dir")
        PartialHeldStore(defaults: defaults).save(
            [tmp: .init(bytes: 500, volumeId: "SOME-OTHER-DRIVE")], for: film)

        let vm = TransferViewModel(isBackgroundWorker: false, partialHeldStore: PartialHeldStore(defaults: defaults))
        XCTAssertNil(vm.partialHeldBytes(for: film)[tmp])
    }
}
