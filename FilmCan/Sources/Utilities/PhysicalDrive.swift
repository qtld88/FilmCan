import Foundation
import IOKit

/// The device behind a path. Two partitions, or two APFS volumes, of one drive fail together.
enum PhysicalDrive {
    typealias Lookup = @Sendable (String) -> String?

    /// Tests copy between folders of one disk: there, no drive is known.
    static let lookup: Lookup = { AppFolders.isRunningTests ? nil : key(for: $0) }

    private static let sessionPrefix = "io:"

    /// The same for every volume of one device; nil for a network share or an unknown path.
    /// Blocking: call off the main thread.
    static func key(for path: String) -> String? {
        guard let disk = wholeDisk(of: path) else { return nil }
        defer { IOObjectRelease(disk) }
        if let id = firstPartitionUUID(of: disk) { return id }
        var entry: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(disk, &entry) == KERN_SUCCESS else { return nil }
        return sessionPrefix + String(entry)
    }

    /// Whether a key still names the same device after it was unplugged.
    static func isLasting(_ key: String) -> Bool { !key.hasPrefix(sessionPrefix) }

    /// True when every copy sits on the device of the original. An unknown drive counts as another one.
    static func holdsOriginalAndCopies(original: String, copies: [String], lookup: Lookup) -> Bool {
        guard !copies.isEmpty, let own = lookup(original) else { return false }
        return copies.allSatisfy { lookup($0) == own }
    }

    /// The last whole disk on the way up: an APFS volume climbs through its container.
    private static func wholeDisk(of path: String) -> io_object_t? {
        guard let bsd = DriveSpeedClassifier.bsdNameForVolume(url: URL(fileURLWithPath: path)),
              let matching = IOBSDNameMatching(kIOMainPortDefault, 0, bsd) else { return nil }
        var current = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        var found: io_object_t?
        while current != 0 {
            if IOObjectConformsTo(current, "IOMedia") != 0, property("Whole", of: current) as? Bool == true {
                if let found { IOObjectRelease(found) }
                IOObjectRetain(current)
                found = current
            }
            var parent: io_object_t = 0
            let hasParent = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS
            IOObjectRelease(current)
            current = hasParent ? parent : 0
        }
        return found
    }

    private static func firstPartitionUUID(of disk: io_object_t) -> String? {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(disk, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                                            &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: (id: Int, uuid: String)?
        while case let child = IOIteratorNext(iterator), child != 0 {
            defer { IOObjectRelease(child) }
            // "Partition ID" is only on a partition of the device itself, not on an APFS volume.
            guard IOObjectConformsTo(child, "IOMedia") != 0,
                  let id = property("Partition ID", of: child) as? Int,
                  let uuid = property("UUID", of: child) as? String else { continue }
            if best == nil || id < best!.id { best = (id, uuid) }
        }
        return best?.uuid
    }

    private static func property(_ name: String, of object: io_object_t) -> Any? {
        IORegistryEntryCreateCFProperty(object, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
