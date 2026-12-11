import Foundation

/// The editor's "is there room?" check before Run.
///
/// Only checked destinations count, and only those whose drive is mounted: an
/// unchecked drive receives nothing, and an unplugged one has no free space to read
/// (the run reports it as unreachable instead). Destinations on the same drive share
/// its free space, so their needs add up, as in `FanOutCopier`'s own space gate.
enum DestinationSpaceCheck {

    struct Shortfall: Equatable {
        let destination: String
        let needed: Int64
        let available: Int64
        let writableNow: Int64
    }

    /// What a destination's drive says right now.
    struct Probe: Equatable {
        /// Same value for every destination on one drive.
        let volumeKey: String
        let available: Int64?
        let writableNow: Int64?
    }

    /// Destinations that may not fit. `probe` returns nil when the drive is not mounted.
    /// `held`: bytes of this job a destination already holds (a verified earlier run);
    /// only the rest is needed there, so a rerun after the card grew still warns.
    static func shortfalls(destinations: [String],
                           requiredBytes: Int64,
                           probe: (String) -> Probe?,
                           held: [String: Int64] = [:]) -> [Shortfall] {
        guard requiredBytes > 0 else { return [] }

        var order: [String] = []
        var byVolume: [String: (paths: [String], probe: Probe)] = [:]
        for dest in destinations where requiredBytes - (held[dest] ?? 0) > 0 {
            guard let p = probe(dest) else { continue }
            // Unknown free space is not a shortfall; the engine checks again.
            guard p.available != nil || p.writableNow != nil else { continue }
            if byVolume[p.volumeKey] == nil {
                order.append(p.volumeKey)
                byVolume[p.volumeKey] = ([dest], p)
            } else {
                byVolume[p.volumeKey]?.paths.append(dest)
            }
        }

        var result: [Shortfall] = []
        for key in order {
            guard let group = byVolume[key] else { continue }
            let needed = group.paths.reduce(Int64(0)) { $0 + max(0, requiredBytes - (held[$1] ?? 0)) }
            let available = group.probe.available ?? 0
            let writableNow = group.probe.writableNow ?? available
            guard needed > writableNow else { continue }
            for path in group.paths {
                result.append(Shortfall(destination: path, needed: needed,
                                        available: available, writableNow: writableNow))
            }
        }
        return result
    }

    /// Bytes of the job each unfinished destination already holds verified (a run that
    /// was stopped or lost a drive). The next run only copies the rest there, so the
    /// space check and the capacity bar must not ask for the whole job again.
    /// Destinations that finished are credited in full elsewhere (`heldBytes`).
    static func partialHeld(_ destResults: [DestResult], plan: RunPlan) -> [String: Int64] {
        var sizes: [String: Int64] = [:]
        for file in plan.files { sizes[file.sourcePath] = file.size }
        var held: [String: Int64] = [:]
        for dr in destResults where !dr.success {
            let bytes = dr.verifiedSourcePaths.reduce(Int64(0)) { $0 + (sizes[$1] ?? 0) }
            if bytes > 0 { held[dr.destinationPath] = bytes }
        }
        return held
    }

    /// The nearest existing folder at or above `path`, without leaving its drive.
    /// A destination folder that a run will create still has its drive's space.
    /// Nil when the drive itself is missing: climbing out of `/Volumes/<name>`
    /// would land on the startup disk and report its space instead.
    static func existingFolder(for path: String, fileExists: (String) -> Bool) -> String? {
        var current = (path as NSString).standardizingPath
        while true {
            if fileExists(current) { return current }
            let parent = (current as NSString).deletingLastPathComponent
            if parent == current || parent == "/Volumes" { return nil }
            current = parent
        }
    }

    /// The drive a destination is on, as the user knows it: QA 2026-12-10 saw the
    /// space warning list folder names ("r8, r8") for two drives.
    static func driveName(for path: String, liveVolumeName: (String) -> String? = DestinationSpaceCheck.liveVolumeName) -> String {
        let parts = (path as NSString).standardizingPath.split(separator: "/").map(String.init)
        if parts.count >= 2, parts[0] == "Volumes" { return parts[1] }
        if let name = liveVolumeName(path), !name.isEmpty { return name }
        return (path as NSString).lastPathComponent
    }

    /// Ordered drive names of these destinations, each once.
    static func driveNames(_ destinations: [String], liveVolumeName: (String) -> String? = DestinationSpaceCheck.liveVolumeName) -> [String] {
        var seen = Set<String>()
        return destinations.map { driveName(for: $0, liveVolumeName: liveVolumeName) }
            .filter { seen.insert($0).inserted }
    }

    static func liveVolumeName(_ path: String) -> String? {
        let fm = FileManager.default
        guard let folder = existingFolder(for: path, fileExists: { fm.fileExists(atPath: $0) }) else { return nil }
        return (try? URL(fileURLWithPath: folder).resourceValues(forKeys: [.volumeNameKey]))?.volumeName
    }

    /// The real drive, as the editor sees it now.
    static func liveProbe(_ path: String) -> Probe? {
        let fm = FileManager.default
        guard let folder = existingFolder(for: path, fileExists: { fm.fileExists(atPath: $0) })
        else { return nil }
        let volume = (try? URL(fileURLWithPath: folder).resourceValues(forKeys: [.volumeURLKey]))?
            .volume?.path ?? folder
        return Probe(volumeKey: volume,
                     available: DriveUtilities.liveAvailableBytes(for: folder),
                     writableNow: DriveUtilities.immediatelyWritableBytes(for: folder))
    }
}
