import Foundation

/// The disk answers the drive detection of a movie needs, read off the main thread. The
/// editor then applies its rules to them without touching a disk; what is not in here
/// (a rule typed meanwhile) is read as usual.
struct DriveScan: Sendable {
    private(set) var volumes: [URL] = []
    private(set) var refused: Set<String> = []
    /// Folders a rule matches on a drive, by `folderKey`.
    private(set) var folders: [String: [String]] = [:]
    /// Day folders of a sound drive or folder.
    private(set) var days: [String: [String]] = [:]
    private(set) var roles: [String: CardRole] = [:]
    private(set) var signatures: [String: CardSignature?] = [:]
    /// Card key and witness of each listed source that is connected.
    private(set) var keys: [String: String] = [:]
    private(set) var witnesses: [String: String] = [:]
    /// Camera or Sound, for sources whose card has not been looked at yet.
    private(set) var guesses: [String: SourceMediaKind] = [:]

    static func folderKey(_ volume: URL, _ subpath: String) -> String { volume.path + "\u{0}" + subpath }

    /// `lookedAt`: source → card key of the cards already guessed.
    static func read(film: BackupConfiguration, lookedAt: [String: String] = [:],
                     volumes: [URL] = FilmDriveDetector.mountedExternalVolumes()) -> DriveScan {
        var scan = DriveScan()
        scan.volumes = volumes
        scan.refused = Set(volumes.filter(FilmDriveDetector.isRefusedCard).map(\.path))

        func matches(_ patterns: [String], on volume: URL) -> [String] {
            var found: [String] = []
            for rule in patterns {
                let rule = rule.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !rule.isEmpty else { continue }
                let (pattern, subpath) = FilmDriveDetector.splitRule(rule)
                guard FilmDriveDetector.matches(volume.lastPathComponent, pattern: pattern) else { continue }
                let key = folderKey(volume, subpath)
                let hits = scan.folders[key] ?? FilmDriveDetector.resolveSubpathMatches(rootURL: volume, subpath: subpath)
                scan.folders[key] = hits
                found += hits
            }
            return found
        }
        func readDays(_ path: String) {
            guard film.soundDayFolderAutoDetect, scan.days[path] == nil else { return }
            scan.days[path] = DayFolderResolver.findDayFolders(in: path)
        }
        for volume in volumes {
            if film.sourceAutoDetectEnabled { _ = matches(film.sourceAutoDetectPatterns, on: volume) }
            if film.destinationAutoDetectEnabled { _ = matches(film.destinationAutoDetectPatterns, on: volume) }
            if film.soundAutoDetectEnabled { matches(film.soundAutoDetectPatterns, on: volume).forEach(readDays) }
            if film.cardAutoDetectEnabled {
                scan.roles[volume.path] = FilmDriveDetector.detectedCardRole(volume.path) ?? .notACard
                if scan.roles[volume.path] == .sound { readDays(volume.path) }
            }
        }

        for path in Set(film.sourcePaths).union(film.excludedSourcePaths)
        where FileManager.default.fileExists(atPath: path) {
            let key = RollNumberer.cardKey(forPath: path)
            scan.keys[path] = key
            scan.signatures[path] = .some(CameraCardDetector.detect(rootPath: path))
            if film.excludedSourcePaths.contains(path) {
                scan.witnesses[path] = FilmDriveDetector.cardWitness(path, key: key)
            }
            let isNew = film.sourceMediaKinds[path] == nil ? lookedAt[path] != key
                : film.sourceMediaKindCards[path].map { $0 != key } ?? false
            if isNew { scan.guesses[path] = MediaKindGuesser.guess(path: path) }
        }
        return scan
    }

    /// nil when a drive does not answer within `seconds`: the read goes on alone.
    static func read(film: BackupConfiguration, lookedAt: [String: String],
                     within seconds: TimeInterval) async -> DriveScan? {
        await firstAnswer(within: seconds) { read(film: film, lookedAt: lookedAt) }
    }

    static func firstAnswer<T: Sendable>(within seconds: TimeInterval,
                                         _ work: @escaping @Sendable () -> T) async -> T? {
        let gate = OnceGate()
        return await withCheckedContinuation { (reply: CheckedContinuation<T?, Never>) in
            // A silent drive blocks its thread: not one of the few Swift tasks share.
            DispatchQueue.global(qos: .userInitiated).async {
                let answer = work()
                if gate.pass() { reply.resume(returning: answer) }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds) {
                if gate.pass() { reply.resume(returning: nil) }
            }
        }
    }
}

private final class OnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = true

    func pass() -> Bool {
        lock.lock(); defer { lock.unlock() }
        defer { isOpen = false }
        return isOpen
    }
}
