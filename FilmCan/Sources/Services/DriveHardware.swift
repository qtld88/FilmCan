import Foundation
import IOKit

/// What the devices above a volume say about it, nearest first.
struct DriveHardware: Equatable {
    struct Node {
        var className: String
        var id: UInt64 = 0
        var properties: [String: Any] = [:]
    }

    /// nil: the drive does not say whether it spins.
    var isRotational: Bool?
    var bus: DriveBus = .unknown
    /// A card in the Mac's own slot, or a disk image: never a hard drive.
    var isCardOrImage = false
    /// The USB device that holds the volume: two cards of one reader share it.
    var usbDeviceID: UInt64?
    /// The nearest external USB hub above that device.
    var hubID: UInt64?

    init() {}

    init(chain: [Node]) {
        var interconnect: String?
        var location: String?
        for node in chain {
            if isRotational == nil,
               let device = node.properties["Device Characteristics"] as? [String: Any] {
                switch device["Medium Type"] as? String {
                case "Rotational": isRotational = true
                case "Solid State": isRotational = false
                default: break
                }
            }
            if interconnect == nil,
               let link = node.properties["Protocol Characteristics"] as? [String: Any] {
                interconnect = link["Physical Interconnect"] as? String
                location = link["Physical Interconnect Location"] as? String
            }
            if node.className.contains("IOUSBHostDevice") {
                if usbDeviceID == nil {
                    usbDeviceID = node.id
                    if bus == .unknown { bus = Self.usbSpeed(node.properties) }
                } else if hubID == nil, Self.isExternalHub(node.properties) {
                    hubID = node.id
                }
            } else if bus == .unknown, usbDeviceID == nil, node.className.contains("Thunderbolt") {
                bus = .thunderbolt
            }
        }
        switch interconnect {
        case "Secure Digital", "Virtual Interface":
            isCardOrImage = true
            bus = .unknown
        case "Apple Fabric":
            if isRotational == nil { isRotational = false }
            bus = .internal_
        case "PCI-Express", "PCI", "SATA", "ATA", "SAS":
            if location == "Internal" { bus = .internal_ }
            else if bus == .unknown, interconnect == "PCI-Express" { bus = .thunderbolt }
        default: break
        }
    }

    /// Blocking: call off the main thread.
    static func read(_ path: String) -> DriveHardware {
        guard let bsd = DriveSpeedClassifier.bsdNameForVolume(url: URL(fileURLWithPath: path)),
              let matching = IOBSDNameMatching(kIOMainPortDefault, 0, bsd) else { return DriveHardware() }
        var current = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        var chain: [Node] = []
        while current != 0, chain.count < 60 {
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(current, &id)
            var properties: [String: Any] = [:]
            for key in wanted {
                properties[key] = IORegistryEntryCreateCFProperty(
                    current, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            let name = IOObjectCopyClass(current)?.takeRetainedValue() as String? ?? ""
            chain.append(Node(className: name, id: id, properties: properties))
            var parent: io_registry_entry_t = 0
            let hasParent = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS
            IOObjectRelease(current)
            current = hasParent ? parent : 0
        }
        if current != 0 { IOObjectRelease(current) }
        return DriveHardware(chain: chain)
    }

    private static let wanted = ["Device Characteristics", "Protocol Characteristics", "UsbLinkSpeed",
                                 "Device Speed", "USBSpeed", "bDeviceClass", "Built-In", "USB Product Name"]

    private static func usbSpeed(_ properties: [String: Any]) -> DriveBus {
        if let bitsPerSecond = properties["UsbLinkSpeed"] as? Int, bitsPerSecond > 0 {
            return bitsPerSecond >= 5_000_000_000 ? .usb3plus : .usb2
        }
        // The two scales are one step apart (IOKit's USB.h and IOUSBHostFamilyDefinitions.h).
        if let speed = properties["Device Speed"] as? Int { return speed >= 3 ? .usb3plus : .usb2 }
        if let speed = properties["USBSpeed"] as? Int, speed > 0 { return speed >= 4 ? .usb3plus : .usb2 }
        return .unknown
    }

    private static func isExternalHub(_ properties: [String: Any]) -> Bool {
        guard properties["bDeviceClass"] as? Int == 9, properties["Built-In"] as? Bool != true else { return false }
        return !(properties["USB Product Name"] as? String ?? "").lowercased().contains("internal")
    }
}

/// What the user said about a drive that does not tell whether it spins.
enum DriveKindAnswer: String {
    case ssd, hardDrive, unsure

    private static let defaultsKey = "filmcan.driveKindAnswers"

    static func stored(for key: String, defaults: UserDefaults = .standard) -> DriveKindAnswer? {
        (defaults.dictionary(forKey: defaultsKey) as? [String: String])?[key].flatMap(Self.init(rawValue:))
    }

    static func store(_ answer: DriveKindAnswer, for key: String, defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]
        all[key] = answer.rawValue
        defaults.set(all, forKey: defaultsKey)
    }
}
