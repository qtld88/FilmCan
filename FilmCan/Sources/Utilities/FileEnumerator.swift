import Foundation

struct SourceFileEntry {
    let sourcePath: String
    let sourceRoot: String
    let relativePath: String
    /// The file's byte count — what goes in the manifest and the card seal.
    let logicalSize: Int64
    /// max(logical, allocated) — what the progress bars and the space preflight need.
    let allocatedSize: Int64
    let sourceIsDirectory: Bool
    /// Modification time, whole seconds since 1970.
    var modified: Int64 = 0
}

struct EnumerationResult {
    let entries: [SourceFileEntry]
    /// What cannot be copied: unreadable items, and links (`LeftOutItem.link`).
    let unreadable: [String]
    /// Sources whose every file is left out by the movie's include and exclude patterns.
    var filteredOutSources: [String] = []
    /// Per source root, the files the patterns leave out, system clutter not counted.
    var leftOutByFilters: [String: Int] = [:]
}

enum FileEnumerator {
    static func enumerateFiles(
        sources: [String],
        preset: OrganizationPreset?
    ) async -> EnumerationResult {
        await Task.detached(priority: .utility) { walk(sources: sources, preset: preset) }.value
    }

    /// Blocking: call off the main thread. `stopPast`: gives up on a folder as soon as it
    /// has more files than that, system clutter not counted.
    static func walk(sources: [String], preset: OrganizationPreset?, stopPast: Int? = nil) -> EnumerationResult {
        var entries: [SourceFileEntry] = []
        var unreadable: [String] = []
        var leftOut: [String: Int] = [:]
        var looseLeftOut = Set<String>()
        let fm = FileManager.default

        let includePatterns = normalizedPatterns(preset?.includePatterns ?? [])
        let copyOnlyPatterns = normalizedPatterns(preset?.copyOnlyPatterns ?? [])
        var excludePatterns = normalizedPatterns(preset?.excludePatterns ?? [])
        if excludePatterns.isEmpty {
            excludePatterns = DefaultExcludes.patterns
        }

        let excludedDirectoryNames: Set<String> = [
            ".Trashes",
            ".fseventsd",
            ".Spotlight-V100",
            ".DocumentRevisions-V100",
            ".TemporaryItems",
            FilmCanPaths.hidden
        ]
        let excludedDirs = excludedDirectoryNames.union([FilmCanPaths.hidden])

        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .fileAllocatedSizeKey,
            .totalFileAllocatedSizeKey
        ]

        for source in sources {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: source, isDirectory: &isDir) else { continue }

            if isDir.boolValue {
                // Walk the canonical folder: the enumerator reports resolved paths
                // (`/private/var/…`) and refuses a root that is itself a symlink.
                // Every path handed out stays in the form the user gave (`source`).
                let walkRoot = canonicalPath(source) ?? source
                let walkURL = URL(fileURLWithPath: walkRoot, isDirectory: true)
                if let enumerator = fm.enumerator(
                    at: walkURL,
                    includingPropertiesForKeys: Array(keys),
                    options: [],
                    errorHandler: { url, _ in
                        unreadable.append(url.path)
                        return true
                    }
                ) {
                    var clips = 0
                    while let fileURL = enumerator.nextObject() as? URL {
                        let path = fileURL.path
                        if FilmCanPaths.isHidden(path) {
                            enumerator.skipDescendants()
                            continue
                        }
                        let values = try? fileURL.resourceValues(forKeys: keys)
                        if values?.isSymbolicLink == true {
                            // Not followed (it may lead anywhere, even back here), but said.
                            let name = fileURL.lastPathComponent
                            let isHistory = enumerator.level == 1 && name.lowercased() == CardHistory.folderName
                            if !excludedDirs.contains(name), !isHistory,
                               let relative = relativePath(roots: [walkRoot, source], fileURL: fileURL),
                               wantsLink(at: fileURL, relativePath: relative, includePatterns: includePatterns,
                                         copyOnlyPatterns: copyOnlyPatterns, excludePatterns: excludePatterns) {
                                unreadable.append(LeftOutItem.link(joined(source, relative)))
                            }
                            continue
                        }
                        if values?.isDirectory == true {
                            // The root's own ASC MHL history is never media: it is
                            // continued at the destination or left out (CardHistory).
                            // Structural, so a preset's own excludes cannot bring it back.
                            let isRootHistory = enumerator.level == 1
                                && fileURL.lastPathComponent.lowercased() == CardHistory.folderName
                            if excludedDirs.contains(fileURL.lastPathComponent) || isRootHistory {
                                enumerator.skipDescendants()
                            }
                            continue
                        }
                        guard values?.isRegularFile == true else { continue }
                        if enumerator.level == 1, fileURL.lastPathComponent == SpotlightIndexing.markerName,
                           values?.fileSize == 0, !historyListsIndexingMarker(root: walkRoot) {
                            continue
                        }

                        guard let relative = relativePath(roots: [walkRoot, source], fileURL: fileURL),
                              !relative.isEmpty else {
                            // Never flatten a file to its bare name: that loses its folder.
                            unreadable.append(path)
                            continue
                        }

                        if shouldInclude(
                            relativePath: relative,
                            fileName: fileURL.lastPathComponent,
                            includePatterns: includePatterns,
                            copyOnlyPatterns: copyOnlyPatterns,
                            excludePatterns: excludePatterns
                        ) {
                            let logicalSize = Int64(values?.fileSize ?? 0)
                            let allocatedSize = Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
                            entries.append(
                                SourceFileEntry(
                                    sourcePath: joined(source, relative),
                                    sourceRoot: source,
                                    relativePath: relative,
                                    logicalSize: logicalSize,
                                    allocatedSize: max(logicalSize, allocatedSize),
                                    sourceIsDirectory: true,
                                    modified: Int64(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)
                                )
                            )
                            if let stopPast, !isSystemClutter(relative) {
                                clips += 1
                                if clips > stopPast { break }
                            }
                        } else if !isSystemClutter(relative) {
                            leftOut[source, default: 0] += 1
                        }
                    }
                }
            } else {
                let fileURL = URL(fileURLWithPath: source)
                let relative = fileURL.lastPathComponent
                if shouldInclude(
                    relativePath: relative,
                    fileName: fileURL.lastPathComponent,
                    includePatterns: includePatterns,
                    copyOnlyPatterns: copyOnlyPatterns,
                    excludePatterns: excludePatterns
                ) {
                    let values = try? fileURL.resourceValues(forKeys: keys)
                    let logicalSize = Int64(values?.fileSize ?? 0)
                    let allocatedSize = Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
                    entries.append(
                        SourceFileEntry(
                            sourcePath: source,
                            sourceRoot: source,
                            relativePath: relative,
                            logicalSize: logicalSize,
                            allocatedSize: max(logicalSize, allocatedSize),
                            sourceIsDirectory: false,
                            modified: Int64(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)
                        )
                    )
                } else {
                    looseLeftOut.insert(source)
                    if !isSystemClutter(relative) { leftOut[source, default: 0] += 1 }
                }
            }
        }

        let kept = Set(entries.map(\.sourceRoot))
        return EnumerationResult(entries: entries, unreadable: unreadable,
                                 filteredOutSources: sources.filter {
                                     (leftOut[$0] != nil || looseLeftOut.contains($0)) && !kept.contains($0)
                                 },
                                 leftOutByFilters: leftOut)
    }

    /// A file nobody expects in a backup (`DefaultExcludes`): leaving it out is not said.
    static func isSystemClutter(_ relativePath: String) -> Bool {
        matchesAny(patterns: DefaultExcludes.patterns, relativePath: relativePath,
                   fileName: (relativePath as NSString).lastPathComponent)
    }

    /// FilmCan leaves an empty `.metadata_never_index` at the root of a card: never media.
    /// Except in a roll whose own ASC MHL history lists it (an earlier version copied it):
    /// it goes on with that roll, or its history could not be continued.
    private static func historyListsIndexingMarker(root: String) -> Bool {
        let ascmhl = URL(fileURLWithPath: root).appendingPathComponent(CardHistory.folderName)
        return ASCMHLChain.manifestFilesOnDisk(ascmhlDir: ascmhl).contains {
            (try? ASCMHLReader.read(url: $0.url))?
                .contains { $0.relPath == SpotlightIndexing.markerName } == true
        }
    }

    /// The file's path below the first root it lies under; the file's own canonical
    /// path is tried last. Nil when it lies under none (never guessed from its name).
    static func relativePath(roots: [String], fileURL: URL) -> String? {
        func below(_ candidate: String) -> String? {
            for root in roots {
                let prefix = root.hasSuffix("/") ? root : root + "/"
                if candidate.hasPrefix(prefix) { return String(candidate.dropFirst(prefix.count)) }
            }
            return nil
        }
        let filePath = fileURL.path
        if let rel = below(filePath) { return rel }
        guard let real = canonicalPath(filePath), real != filePath else { return nil }
        return below(real)
    }

    /// `realpath(3)`: every symlink resolved, `/var` → `/private/var`. Unlike
    /// `URL.resolvingSymlinksInPath`, it never strips `/private` back off.
    static func canonicalPath(_ path: String) -> String? {
        guard let p = realpath(path, nil) else { return nil }
        defer { free(p) }
        return String(cString: p)
    }

    private static func joined(_ root: String, _ relative: String) -> String {
        root.hasSuffix("/") ? root + relative : root + "/" + relative
    }

    private static func normalizedPatterns(_ patterns: [String]) -> [String] {
        patterns
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Would the filters keep what this link stands for? Include patterns name files, so
    /// they say nothing about a link to a folder, or to a place that is not there now.
    private static func wantsLink(at url: URL, relativePath: String, includePatterns: [String],
                                  copyOnlyPatterns: [String], excludePatterns: [String]) -> Bool {
        let name = url.lastPathComponent
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
            return shouldInclude(relativePath: relativePath, fileName: name, includePatterns: includePatterns,
                                 copyOnlyPatterns: copyOnlyPatterns, excludePatterns: excludePatterns)
        }
        return !matchesAny(patterns: excludePatterns, relativePath: relativePath, fileName: name)
            && !matchesAny(patterns: excludePatterns, relativePath: relativePath + "/-", fileName: name)
    }

    private static func shouldInclude(
        relativePath: String,
        fileName: String,
        includePatterns: [String],
        copyOnlyPatterns: [String],
        excludePatterns: [String]
    ) -> Bool {
        if matchesAny(patterns: excludePatterns, relativePath: relativePath, fileName: fileName) {
            return false
        }
        if !includePatterns.isEmpty {
            return matchesAny(patterns: includePatterns, relativePath: relativePath, fileName: fileName)
        }
        if !copyOnlyPatterns.isEmpty {
            return matchesAny(patterns: copyOnlyPatterns, relativePath: relativePath, fileName: fileName)
        }
        return true
    }

    private static func matchesAny(patterns: [String], relativePath: String, fileName: String) -> Bool {
        for pattern in patterns {
            if namesAFolder(pattern) {
                if liesInFolder(relativePath, pattern: pattern) { return true }
                continue
            }
            let target = pattern.contains("/") ? relativePath : fileName
            if matches(target, pattern: pattern) {
                return true
            }
        }
        return false
    }

    /// A pattern that ends with "/" stands for everything in the folder it names. One that
    /// names none ("/", "*/") matches nothing.
    private static func namesAFolder(_ pattern: String) -> Bool {
        pattern.hasSuffix("/") && pattern.contains { $0 != "/" && $0 != "*" }
    }

    /// "Cache/" and "*/Cache/": any folder of that name, at the top of the card too.
    /// "CLIPS/Cache/": the path from the top of the card.
    private static func liesInFolder(_ relativePath: String, pattern: String) -> Bool {
        let isPath = pattern.dropLast().contains("/")
        var folder = (relativePath as NSString).deletingLastPathComponent
        while !folder.isEmpty, folder != "/" {
            let targets = isPath ? [folder + "/", "/" + folder + "/"] : [(folder as NSString).lastPathComponent + "/"]
            if targets.contains(where: { matches($0, pattern: pattern) }) { return true }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return false
    }

    private static func matches(_ name: String, pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("*") {
            let escaped = NSRegularExpression.escapedPattern(for: trimmed)
            let regex = "^" + escaped.replacingOccurrences(of: "\\*", with: ".*") + "$"
            return name.range(of: regex, options: [.regularExpression, .caseInsensitive]) != nil
        }
        return name.compare(trimmed, options: [.caseInsensitive]) == .orderedSame
    }
}
