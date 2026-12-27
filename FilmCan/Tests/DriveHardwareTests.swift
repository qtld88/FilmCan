import XCTest
@testable import FilmCan

/// What macOS reports above a volume, and the drive kind the engine and the advice read in it.
final class DriveHardwareTests: XCTestCase {

    private func node(_ name: String, id: UInt64 = 0, _ properties: [String: Any] = [:]) -> DriveHardware.Node {
        .init(className: name, id: id, properties: properties)
    }

    private func device(_ medium: String?, _ interconnect: String, _ location: String) -> DriveHardware.Node {
        var properties: [String: Any] = ["Protocol Characteristics": [
            "Physical Interconnect": interconnect, "Physical Interconnect Location": location]]
        properties["Device Characteristics"] = medium.map { ["Medium Type": $0] } ?? ["Product Name": "X"]
        return node("IOBlockStorageDevice", properties)
    }

    func test_thisMacsStartupDisk_isAnSSD() throws {
        #if arch(arm64)
        let info = DriveSpeedClassifier.info(for: "/")
        XCTAssertTrue(info.isSSD)
        XCTAssertEqual(info.bus, .internal_)
        XCTAssertEqual(DriveSpeedClassifier.slowestDestClass([info]), .nvmeLocal)
        XCTAssertNil(info.unknownKindKey)
        #endif
    }

    func test_externalAPFS_overUSB_isNotInternal() {
        let hw = DriveHardware(chain: [
            node("AppleAPFSVolume"), node("AppleAPFSContainer"), node("IOMedia"),
            device("Solid State", "USB", "External"), node("IOUSBMassStorageUASDriver"),
            node("IOUSBHostInterface"), node("IOUSBHostDevice", id: 7, ["UsbLinkSpeed": 10_000_000_000])])
        XCTAssertEqual(hw.isRotational, false)
        XCTAssertEqual(hw.bus, .usb3plus)
        XCTAssertEqual(hw.usbDeviceID, 7)
        XCTAssertNil(hw.hubID)
    }

    func test_usb2_isSeenWhicheverPropertyTellsIt() {
        for speed in [["UsbLinkSpeed": 480_000_000], ["Device Speed": 2], ["USBSpeed": 3]] {
            XCTAssertEqual(DriveHardware(chain: [node("IOUSBHostDevice", id: 1, speed)]).bus, .usb2, "\(speed)")
        }
        for speed in [["UsbLinkSpeed": 5_000_000_000], ["Device Speed": 3], ["USBSpeed": 4]] {
            XCTAssertEqual(DriveHardware(chain: [node("IOUSBHostDevice", id: 1, speed)]).bus, .usb3plus, "\(speed)")
        }
        XCTAssertEqual(DriveHardware(chain: [node("IOUSBHostDevice", id: 1)]).bus, .unknown)
    }

    func test_thunderboltSSD_andUSBDriveOnAThunderboltDock() {
        let ssd = DriveHardware(chain: [device("Solid State", "PCI-Express", "External"), node("IOPCIDevice")])
        XCTAssertEqual(ssd.bus, .thunderbolt)
        let behindDock = DriveHardware(chain: [
            device("Rotational", "USB", "External"), node("IOUSBHostDevice", id: 2, ["Device Speed": 3]),
            node("AppleUSBXHCI"), node("IOThunderboltPort")])
        XCTAssertEqual(behindDock.bus, .usb3plus, "the USB cable is the limit, not the dock")
        XCTAssertEqual(behindDock.isRotational, true)
    }

    func test_cardInTheMacsSlot_isNeitherSSDNorHardDrive() {
        let hw = DriveHardware(chain: [node("IOMedia"), device(nil, "Secure Digital", "Internal")])
        XCTAssertNil(hw.isRotational)
        XCTAssertEqual(hw.bus, .unknown)
        XCTAssertTrue(hw.isCardOrImage)
    }

    func test_hub_isTheOneAboveTheDrive_neverTheMacsOwn() {
        let drive = node("IOUSBHostDevice", id: 3, ["UsbLinkSpeed": 5_000_000_000])
        let hub = node("IOUSBHostDevice", id: 9, ["bDeviceClass": 9, "USB Product Name": "USB3.0 Hub"])
        let builtIn = node("IOUSBHostDevice", id: 8, ["bDeviceClass": 9, "Built-In": true])
        XCTAssertEqual(DriveHardware(chain: [drive, hub]).hubID, 9)
        XCTAssertNil(DriveHardware(chain: [drive, builtIn]).hubID)
    }

    // MARK: - The user's answer

    private var silent: DriveInfo {
        DriveInfo(isSSD: false, bus: .usb3plus, filesystem: .apfs, isInternal: false,
                  isExFAT: false, isNetwork: false, volumeUUID: "V")
    }

    func test_driveThatDoesNotTell_isAskedOnce_andTheAnswerCounts() {
        let asked = DriveSpeedClassifier.applying(nil, to: silent, key: "K")
        XCTAssertEqual(asked.unknownKindKey, "K")
        XCTAssertEqual(DriveSpeedClassifier.slowestDestClass([asked]), .unknown, "copied with the careful settings")

        let ssd = DriveSpeedClassifier.applying(.ssd, to: silent, key: "K")
        XCTAssertNil(ssd.unknownKindKey)
        XCTAssertEqual(DriveSpeedClassifier.slowestDestClass([ssd]), .ssdLocal)
        let hdd = DriveSpeedClassifier.applying(.hardDrive, to: silent, key: "K")
        XCTAssertEqual(DriveSpeedClassifier.slowestDestClass([hdd]), .hdd)
        let unsure = DriveSpeedClassifier.applying(.unsure, to: silent, key: "K")
        XCTAssertNil(unsure.unknownKindKey, "not asked again")
        XCTAssertEqual(DriveSpeedClassifier.slowestDestClass([unsure]), .unknown)
    }

    func test_answer_isRemembered() {
        let suite = "filmcan.tests.driveKind"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        XCTAssertNil(DriveKindAnswer.stored(for: "K", defaults: defaults))
        DriveKindAnswer.store(.hardDrive, for: "K", defaults: defaults)
        XCTAssertEqual(DriveKindAnswer.stored(for: "K", defaults: defaults), .hardDrive)
        XCTAssertNil(DriveKindAnswer.stored(for: "other", defaults: defaults))
    }

    func test_question_onlyForADriveWhoseKindChangesTheCopy() {
        func drive(_ change: (inout DriveInfo) -> Void) -> SpeedDrive {
            var info = DriveSpeedClassifier.applying(nil, to: silent, key: "K")
            change(&info)
            return SpeedDrive(path: "/Volumes/T7", name: "T7", role: .destination, info: info)
        }
        XCTAssertEqual(DriveKindQuestion.first(in: [drive { _ in }]), DriveKindQuestion(key: "K", name: "T7"))
        XCTAssertNil(DriveKindQuestion.first(in: [drive { $0.isExFAT = true }]))
        XCTAssertNil(DriveKindQuestion.first(in: [drive { $0.unknownKindKey = nil }]))
    }
}
