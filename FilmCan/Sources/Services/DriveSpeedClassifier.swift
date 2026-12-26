import Foundation

enum DriveBus: Equatable {
    case thunderbolt
    case usb3plus
    case usb2
    case internal_
    case network
    case unknown
}

enum DriveFilesystem: Equatable {
    case apfs
    case hfsplus
    case exfat
    case ntfs
    case smb
    case afp
    case unknown
}

struct DriveInfo: Equatable {
    var isSSD: Bool
    var bus: DriveBus
    var filesystem: DriveFilesystem
    var isInternal: Bool
    var isExFAT: Bool
    var isNetwork: Bool
    var volumeUUID: String?
    /// nil: neither the drive nor the user says whether it spins.
    var isRotational: Bool? = nil
    /// Set when only the user can tell the kind of this drive: where the answer is kept.
    var unknownKindKey: String? = nil
}

enum DriveSpeedClassifier {
    static func expectedSpeedMBps(_ info: DriveInfo) -> Double {
        let base: Double
        switch (info.isSSD, info.bus) {
        case (true, .thunderbolt), (true, .usb3plus), (true, .internal_):
            base = 400
        case (true, .usb2):
            base = 35
        case (false, .thunderbolt), (false, .usb3plus):
            base = 120
        case (false, .usb2):
            base = 35
        default:
            base = 100
        }
        return info.isExFAT ? base * 0.6 : base
    }

    static func requiresFullFsync(_ info: DriveInfo) -> Bool {
        if info.isExFAT { return true }
        if info.filesystem == .ntfs { return true }
        if info.filesystem == .smb || info.filesystem == .afp { return true }
        if !info.isInternal { return true }
        return false
    }

    static func slowestDestClass(_ infos: [DriveInfo]) -> Constants.SlowestDestClass {
        let classes = infos.map { classify($0) }
        let order: [Constants.SlowestDestClass] = [.exfat, .hdd, .network, .unknown, .ssdLocal, .nvmeLocal]
        for c in order {
            if classes.contains(c) { return c }
        }
        return .unknown
    }

    private static func classify(_ info: DriveInfo) -> Constants.SlowestDestClass {
        if info.isExFAT { return .exfat }
        if info.isNetwork { return .network }
        if !info.isSSD { return info.isRotational == true ? .hdd : .unknown }
        if info.bus == .thunderbolt || info.bus == .internal_ { return .nvmeLocal }
        if info.bus == .usb3plus { return .ssdLocal }
        return .unknown
    }
}

// MARK: - Live probe

extension DriveSpeedClassifier {
    static func info(for path: String) -> DriveInfo {
        let url = URL(fileURLWithPath: path)
        let isExFAT = DriveUtilities.isExFAT(path: path)
        let (fs, isNetwork) = filesystem(for: url)
        let hardware = isNetwork ? DriveHardware() : DriveHardware.read(path)
        let uuid = volumeUUID(for: url)
        var info = DriveInfo(
            isSSD: false,
            bus: isNetwork ? .network : hardware.bus,
            filesystem: fs,
            isInternal: volumeIsInternal(url: url),
            isExFAT: isExFAT,
            isNetwork: isNetwork,
            volumeUUID: uuid,
            isRotational: hardware.isRotational
        )
        if hardware.isRotational == nil, !isNetwork, !hardware.isCardOrImage, !info.isInternal,
           let key = PhysicalDrive.key(for: path).flatMap({ PhysicalDrive.isLasting($0) ? $0 : nil }) ?? uuid {
            info = applying(DriveKindAnswer.stored(for: key), to: info, key: key)
        }
        info.isSSD = info.isRotational == false
        return info
    }

    static func applying(_ answer: DriveKindAnswer?, to info: DriveInfo, key: String) -> DriveInfo {
        var out = info
        switch answer {
        case .ssd: out.isRotational = false
        case .hardDrive: out.isRotational = true
        case .unsure: break
        case nil: out.unknownKindKey = key
        }
        out.isSSD = out.isRotational == false
        return out
    }

    private static func volumeIsInternal(url: URL) -> Bool {
        if let values = try? url.resourceValues(forKeys: [.volumeIsInternalKey]),
           let b = values.volumeIsInternal {
            return b
        }
        return false
    }

    private static func volumeUUID(for url: URL) -> String? {
        if let values = try? url.resourceValues(forKeys: [.volumeUUIDStringKey]),
           let s = values.volumeUUIDString {
            return s
        }
        return nil
    }

    private static func filesystem(for url: URL) -> (DriveFilesystem, Bool) {
        let key = URLResourceKey(rawValue: "NSURLVolumeLocalizedFormatDescriptionKey")
        let typeKey = URLResourceKey(rawValue: "NSURLVolumeTypeNameKey")
        var fs: DriveFilesystem = .unknown
        var isNet = false
        if let values = try? url.resourceValues(forKeys: [key, typeKey, .volumeIsLocalKey]) {
            if let local = values.allValues[.volumeIsLocalKey] as? Bool {
                isNet = !local
            }
            let typeName = (values.allValues[typeKey] as? String ?? "").lowercased()
            if typeName.contains("apfs") { fs = .apfs }
            else if typeName.contains("exfat") { fs = .exfat }
            else if typeName.contains("ntfs") { fs = .ntfs }
            else if typeName.contains("smb") { fs = .smb; isNet = true }
            else if typeName.contains("afp") { fs = .afp; isNet = true }
            else if typeName.contains("hfs") { fs = .hfsplus }
        }
        return (fs, isNet)
    }

    static func bsdNameForVolume(url: URL) -> String? {
        var fsInfo = statfs()
        guard statfs(url.path, &fsInfo) == 0 else { return nil }
        let mntfromname = withUnsafePointer(to: &fsInfo.f_mntfromname) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) {
                String(cString: $0)
            }
        }
        if mntfromname.hasPrefix("/dev/") {
            return String(mntfromname.dropFirst("/dev/".count))
        }
        return nil
    }
}
