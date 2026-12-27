import Foundation

/// Drive-name rules ("A0*", "SOUND*/ZOOM*") and the mounted sources/destinations a
/// movie would pick up. Reads the disk, writes nothing: the main window's editor
/// saves what it finds into the movie, Quick Copy only fills its form.
enum FilmDriveDetector {

    struct Detected: Equatable {
        struct Source: Equatable {
            let path: String
            /// nil ⇒ let the caller guess from the content.
            let kind: SourceMediaKind?
        }
        var sources: [Source] = []
        var destinations: [String] = []
    }

    /// The movie's own sources and destinations that exist right now (excluded ones
    /// left out), plus the mounted drives its auto-detect rules match.
    static func detect(film: BackupConfiguration,
                       volumes: [URL] = mountedExternalVolumes(),
                       pathExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
                       cardRole: (String) -> CardRole? = detectedCardRole,
                       cardKey: (String) -> String = { RollNumberer.cardKey(forPath: $0) },
                       isRefusedCard: (URL) -> Bool = isRefusedCard,
                       today: Date = Date()) -> Detected {
        var result = Detected()

        var destinations = film.includedDestinationPaths.filter(pathExists)
        if film.destinationAutoDetectEnabled {
            for path in matchingPaths(rules: film.destinationAutoDetectPatterns, volumes: volumes, today: today)
            where !destinations.contains(path) && !film.excludedDestinationPaths.contains(path)
                && !FolderPick.hasDeeperPick(under: path, in: film.destinationPaths) {
                destinations.append(path)
            }
        }
        result.destinations = destinations

        func isOnDestination(_ path: String) -> Bool {
            destinations.contains { $0 == path || $0.hasPrefix(path + "/") || path.hasPrefix($0 + "/") }
        }
        let unticked = film.excludedSourcePaths.filter { path in
            guard let known = film.excludedSourceCards[path], pathExists(path) else { return true }
            return known == cardWitness(path, key: cardKey(path))
        }
        func add(_ path: String, _ kind: SourceMediaKind?) {
            guard !isOnDestination(path), !unticked.contains(path) else { return }
            if let index = result.sources.firstIndex(where: { $0.path == path }) {
                if result.sources[index].kind == nil, let kind {
                    result.sources[index] = .init(path: path, kind: kind)
                }
                return
            }
            result.sources.append(.init(path: path, kind: kind))
        }

        for path in film.sourcePaths where pathExists(path) {
            add(path, film.sourceMediaKinds[path])
        }
        let cards = volumes.filter { !isRefusedCard($0) }
        if film.sourceAutoDetectEnabled {
            for path in matchingPaths(rules: film.sourceAutoDetectPatterns, volumes: cards, today: today)
            where !FolderPick.hasDeeperPick(under: path, in: result.sources.map(\.path)) {
                add(path, film.sourceMediaKinds[path])
            }
        }
        func soundPaths(_ path: String) -> [String] {
            guard film.soundDayFolderAutoDetect else { return [path] }
            let days = DayFolderResolver.findDayFolders(in: path, today: today)
            return days.isEmpty ? [path] : days
        }
        if film.soundAutoDetectEnabled {
            for path in matchingPaths(rules: film.soundAutoDetectPatterns, volumes: cards, today: today) {
                for day in soundPaths(path) { add(day, .sound) }
            }
        }
        if film.cardAutoDetectEnabled {
            for volume in volumes {
                guard let role = cardRole(volume.path), role != .notACard else { continue }
                if role != .sound || !film.soundDayFolderAutoDetect,
                   FolderPick.hasDeeperPick(under: volume.path, in: result.sources.map(\.path)) { continue }
                if role == .sound {
                    for day in soundPaths(volume.path) { add(day, .sound) }
                } else {
                    add(volume.path, .camera)
                }
            }
        }
        return result
    }

    /// Camera/Sound tags a run uses: the movie's own, then the "Add sound drives by name"
    /// rules for a source without one. Same matching as the automatic add, so the switch
    /// on screen and the run always say the same.
    static func runMediaKinds(film: BackupConfiguration, sources: [String],
                              volumeOf: (String) -> URL? = volumeRoot,
                              today: Date = Date()) -> [String: SourceMediaKind] {
        var kinds = film.sourceMediaKinds
        guard film.soundAutoDetectEnabled else { return kinds }
        for source in sources where kinds[source] == nil {
            guard let volume = volumeOf(source) else { continue }
            let matched = matchingPaths(rules: film.soundAutoDetectPatterns, volumes: [volume], today: today)
            if matched.contains(where: { $0 == source || source.hasPrefix($0 + "/") }) { kinds[source] = .sound }
        }
        return kinds
    }

    static func volumeRoot(_ path: String) -> URL? {
        (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeURLKey]))?.volume
    }

    /// Card recognised on `path` (the user's "not a card" / role override wins).
    /// A drive holding rolls FilmCan wrote is a backup drive, whatever its files look
    /// like: one full of sound takes reads exactly like a recorder's card.
    static func detectedCardRole(_ path: String) -> CardRole? {
        if let override = FanOutCopier.sourceVolumeUUID(path).flatMap({ CardRoleOverrides.role(forVolumeUUID: $0) }) {
            return override
        }
        guard let signature = CameraCardDetector.detect(rootPath: path), !holdsBackup(path) else { return nil }
        return signature.brand.isSound ? .sound : .camera
    }

    /// True when a folder on the drive carries the marker FilmCan leaves in every roll it
    /// writes. A copied card carries only a seal, never this marker.
    static func holdsBackup(_ rootPath: String, maxDepth: Int = 6, maxFolders: Int = 2000) -> Bool {
        let fm = FileManager.default
        var queue: [(path: String, depth: Int)] = [(rootPath, 0)]
        var index = 0
        while index < queue.count {
            let folder = queue[index]
            index += 1
            if fm.fileExists(atPath: RollIdentityStore.sidecarURL(rollFolder: folder.path).path) { return true }
            guard folder.depth < maxDepth, queue.count < maxFolders,
                  let children = try? fm.contentsOfDirectory(
                    at: URL(fileURLWithPath: folder.path), includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]) else { continue }
            for child in children
            where (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                queue.append((child.path, folder.depth + 1))
            }
        }
        return false
    }

    // MARK: Rules

    static func matchingPaths(rules: [String], volumes: [URL], today: Date = Date()) -> [String] {
        let rules = rules
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var paths: [String] = []
        for volumeURL in volumes {
            for rule in rules {
                let (pattern, subpath) = splitRule(rule)
                guard matches(volumeURL.lastPathComponent, pattern: pattern) else { continue }
                for resolved in resolveSubpathMatches(rootURL: volumeURL, subpath: subpath, today: today)
                where !paths.contains(resolved) {
                    paths.append(resolved)
                }
            }
        }
        return paths
    }

    /// Drives the user said are not a card: no source rule adds them back.
    static func isRefusedCard(_ volume: URL) -> Bool {
        FanOutCopier.sourceVolumeUUID(volume.path).flatMap { CardRoleOverrides.role(forVolumeUUID: $0) } == .notACard
    }

    /// Tells the card at `path` from another one mounted there. A card without a volume
    /// identifier is known by its first clip.
    static func cardWitness(_ path: String, key: String) -> String {
        guard key.hasPrefix("nouuid|") else { return key }
        return key + "|" + (CardFingerprint.keys(forSource: path).first ?? "")
    }

    /// The card slot of a Mac is on an internal bus, but what sits in it can be taken out.
    static func isCardOrDrive(isInternal: Bool?, isRemovable: Bool?, isEjectable: Bool?) -> Bool {
        isInternal != true || isRemovable == true || isEjectable == true
    }

    /// External drives, and cards in the Mac's own slot.
    static func mountedExternalVolumes() -> [URL] {
        let volumesURL = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.volumeIsInternalKey, .volumeIsRemovableKey, .volumeIsEjectableKey]
        guard let entries = try? fm.contentsOfDirectory(at: volumesURL, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else {
            return []
        }
        return entries.filter { url in
            let values = try? url.resourceValues(forKeys: keys)
            return isCardOrDrive(isInternal: values?.volumeIsInternal, isRemovable: values?.volumeIsRemovable,
                                 isEjectable: values?.volumeIsEjectable)
        }
    }

    static func splitRule(_ rule: String) -> (String, String) {
        guard let separatorIndex = rule.firstIndex(of: "/") else {
            return (rule, "")
        }
        let drive = String(rule[..<separatorIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = String(rule[rule.index(after: separatorIndex)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (drive, folder)
    }

    static func matches(_ name: String, pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("*") {
            let escaped = NSRegularExpression.escapedPattern(for: trimmed)
            let regex = "^" + escaped.replacingOccurrences(of: "\\*", with: ".*") + "$"
            return name.range(of: regex, options: [.regularExpression, .caseInsensitive]) != nil
        }
        return name.compare(trimmed, options: [.caseInsensitive]) == .orderedSame
    }

    static func resolveSubpathMatches(rootURL: URL, subpath: String, today: Date = Date()) -> [String] {
        let trimmed = subpath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [rootURL.path] }

        if !trimmed.contains("*"), !trimmed.contains("{") {
            let resolvedURL = rootURL.appendingPathComponent(trimmed)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: resolvedURL.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                return [resolvedURL.path]
            }
            return []
        }

        let components = trimmed
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !components.isEmpty else { return [rootURL.path] }

        var currentURLs: [URL] = [rootURL]
        let fm = FileManager.default

        for componentPattern in components {
            if DayFolderResolver.isRuleToken(componentPattern) {
                currentURLs = DayFolderResolver.dayFolders(inAnyOf: currentURLs, today: today)
                if currentURLs.isEmpty { break }
                continue
            }
            var nextURLs: [URL] = []
            for baseURL in currentURLs {
                guard let children = try? fm.contentsOfDirectory(
                    at: baseURL,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }

                for child in children where matches(child.lastPathComponent, pattern: componentPattern) {
                    if (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                        nextURLs.append(child)
                    }
                }
            }
            currentURLs = nextURLs
            if currentURLs.isEmpty { break }
        }

        return currentURLs.map { $0.path }
    }
}
