import Foundation

enum DriveUtilities {
    enum IconStyle {
        case filled
        case regular
    }

    struct Summary {
        let id: String
        let name: String
        let isExternal: Bool
        let isRoot: Bool
        let formatDescription: String?
        let fileSystemType: String?
        let isReadOnly: Bool?

        var formatLabel: String? {
            if let formatDescription, !formatDescription.isEmpty {
                return formatDescription
            }
            if let fileSystemType, !fileSystemType.isEmpty {
                return fileSystemType.uppercased()
            }
            return nil
        }
    }
    
    /// UUID of the volume holding `path` (nil when not mounted or unknown).
    static func volumeUUID(for path: String) -> String? {
        // The volume root, not the folder: another drive mounted under the same name
        // may not have the folder at all.
        let probe = volumeRootPath(for: path) ?? path
        guard FileManager.default.fileExists(atPath: probe) else { return nil }
        return try? URL(fileURLWithPath: probe).resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
    }

    static func summary(for path: String) -> Summary {
        let url = URL(fileURLWithPath: path)
        let volumeFileSystemTypeKey = URLResourceKey(rawValue: "volumeFileSystemType")
        let values = try? url.resourceValues(forKeys: [
            .volumeUUIDStringKey,
            .volumeNameKey,
            .volumeIsInternalKey,
            .volumeIsRemovableKey,
            .volumeLocalizedFormatDescriptionKey,
            volumeFileSystemTypeKey,
            .volumeIsReadOnlyKey
        ])
        let fileSystemType = values?.allValues[volumeFileSystemTypeKey] as? String
        
        let id = values?.volumeUUIDString ?? volumeRootPath(for: path) ?? values?.volumeName ?? path
        let name = values?.volumeName ?? unmountedVolumeName(for: path) ?? L("Drive")
        let isExternal = (values?.volumeIsInternal == false) || (values?.volumeIsRemovable == true)
        let isRoot = isDriveRoot(path: path, volumeName: values?.volumeName)
        return Summary(
            id: id,
            name: name,
            isExternal: isExternal,
            isRoot: isRoot,
            formatDescription: values?.volumeLocalizedFormatDescription,
            fileSystemType: fileSystemType,
            isReadOnly: values?.volumeIsReadOnly
        )
    }
    
    /// "BACKUP1" for "/Volumes/BACKUP1/…": keeps the name of a drive that was unplugged.
    static func unmountedVolumeName(for path: String) -> String? {
        let parts = (path as NSString).standardizingPath.split(separator: "/", maxSplits: 2)
        guard parts.count >= 2, parts[0] == "Volumes" else { return nil }
        return String(parts[1])
    }

    static func driveId(for path: String) -> String {
        summary(for: path).id
    }

    static func driveIconName(isExternal: Bool, style: IconStyle = .filled) -> String {
        if isExternal {
            return style == .filled ? "externaldrive.fill" : "externaldrive"
        }
        return "internaldrive"
    }

    static func itemIconName(isDirectory: Bool, style: IconStyle = .filled) -> String {
        switch style {
        case .filled:
            return isDirectory ? "folder.fill" : "doc.fill"
        case .regular:
            return isDirectory ? "folder" : "doc"
        }
    }

    static func iconName(
        isExternal: Bool,
        isRoot: Bool,
        isDirectory: Bool,
        style: IconStyle = .filled,
        treatExternalAsDrive: Bool = true,
        treatRootAsDrive: Bool = true
    ) -> String {
        if (treatRootAsDrive && isRoot) || (treatExternalAsDrive && isExternal) {
            return driveIconName(isExternal: isExternal, style: style)
        }
        return itemIconName(isDirectory: isDirectory, style: style)
    }

    static func iconName(
        for path: String,
        style: IconStyle = .filled,
        treatExternalAsDrive: Bool = true,
        treatRootAsDrive: Bool = true
    ) -> String {
        let summary = summary(for: path)
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        return iconName(
            isExternal: summary.isExternal,
            isRoot: summary.isRoot,
            isDirectory: isDir.boolValue,
            style: style,
            treatExternalAsDrive: treatExternalAsDrive,
            treatRootAsDrive: treatRootAsDrive
        )
    }

    static func capacity(for path: String) -> (total: Int64?, available: Int64?) {
        let url = URL(fileURLWithPath: path)
        let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey
        ])
        var total: Int64? = nil

        if let values,
           let cap = values.volumeTotalCapacity,
           cap > 0 {
            total = Int64(cap)
        } else if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path),
                  let cap = attrs[.systemSize] as? Int64,
                  cap > 0 {
            total = cap
        }

        return (total, liveAvailableBytes(for: path))
    }

    /// Optimistic free space — matches what Finder shows, INCLUDING purgeable
    /// space (local snapshots, evictable caches) that macOS reclaims on demand
    /// during a real write. Used for the destination capacity display and the
    /// engine space gate, so FilmCan behaves like Finder and does not false-block
    /// a drive that only LOOKS full. When immediately-writable space (statfs,
    /// `immediatelyWritableBytes`) is short of the optimistic figure, the editor
    /// shows an overridable "purgeable space" warning so the user understands a
    /// real backup needs real bytes.
    static func liveAvailableBytes(for path: String) -> Int64? {
        let url = URL(fileURLWithPath: path)
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let cap = values.volumeAvailableCapacityForImportantUsage,
           cap > 0 {
            return cap
        }
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path),
           let cap = attrs[.systemFreeSize] as? Int64,
           cap > 0 {
            return cap
        }
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
           let cap = values.volumeAvailableCapacity,
           cap > 0 {
            return Int64(cap)
        }
        return isFull(path) ? 0 : nil
    }

    /// A network share may say 0 for "unknown": only a local drive is believed.
    private static func isFull(_ path: String) -> Bool {
        guard (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == true,
              let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path) else { return false }
        return isFull(size: attrs[.systemSize] as? Int64, free: attrs[.systemFreeSize] as? Int64)
    }

    static func isFull(size: Int64?, free: Int64?) -> Bool {
        guard let size, let free else { return false }
        return size > 0 && free <= 0
    }

    /// Bytes writable RIGHT NOW without macOS reclaiming anything — `statfs`
    /// live free-block count, which on APFS excludes purgeable space. Used only
    /// to decide whether a proactive purgeable reclaim is needed before copying;
    /// NOT for the user-facing capacity display.
    static func immediatelyWritableBytes(for path: String) -> Int64? {
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path),
           let cap = attrs[.systemFreeSize] as? Int64,
           cap > 0 {
            return cap
        }
        return isFull(path) ? 0 : nil
    }

    static func isExFAT(path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        let volumeFileSystemTypeKey = URLResourceKey(rawValue: "volumeFileSystemType")
        let values = try? url.resourceValues(forKeys: [
            .volumeLocalizedFormatDescriptionKey,
            volumeFileSystemTypeKey
        ])

        if let format = values?.volumeLocalizedFormatDescription?.lowercased(),
           format.contains("exfat") {
            return true
        }

        if let fsType = values?.allValues[volumeFileSystemTypeKey] as? String,
           fsType.lowercased() == "exfat" {
            return true
        }

        return false
    }
    
    private static func isDriveRoot(path: String, volumeName: String?) -> Bool {
        let normalizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
        if normalizedPath == "/" {
            return true
        }
        if let root = volumeRootPath(for: path) {
            return normalizedPath == root
        }
        guard let volumeName, !volumeName.isEmpty else { return false }
        let expectedRoot = "/Volumes/\(volumeName)"
        return normalizedPath == expectedRoot
    }

    /// Name of the external drive a `/Volumes/<name>/...` path lives on when that
    /// drive is not mounted, else nil. Lets the UI say "NAV_B is not connected"
    /// instead of the raw permission error macOS returns for /Volumes.
    static func disconnectedDriveName(
        for path: String,
        exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> String? {
        guard let root = volumeRootPath(for: path), !exists(root) else { return nil }
        return (root as NSString).lastPathComponent
    }

    /// Whether a drive is really mounted at `/Volumes/<name>`. Its folder can outlive the
    /// drive for a moment after it is pulled out: then it is a plain folder of the startup
    /// disk, on the same device as `/Volumes`. A link (the startup disk's own name) counts.
    static func volumeIsMounted(_ root: String, volumesFolder: String = "/Volumes") -> Bool {
        var entry = stat(), parent = stat()
        guard lstat(root, &entry) == 0 else { return false }
        if entry.st_mode & S_IFMT == S_IFLNK { return true }
        guard stat(volumesFolder, &parent) == 0 else { return true }
        return entry.st_dev != parent.st_dev
    }

    /// User-facing sentence for a destination whose drive is not connected.
    static func driveNotConnectedMessage(driveName: String) -> String {
        LF("The drive \"%@\" is not connected. Connect it, or untick it in Save To.", String(describing: driveName))
    }

    static func volumeRootPath(for path: String) -> String? {
        let components = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        guard components.count >= 3, components[1] == "Volumes" else { return nil }
        return "/Volumes/\(components[2])"
    }
}
