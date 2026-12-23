import Foundation

/// Rejects source sets where two sources would land in the SAME destination root
/// folder (their resolved roll/root folder collides). Generalizes the Netflix
/// roll-uniqueness rule to all presets.
enum SourceCollisionValidator {
    /// `resolvedRoots` is the resolved destination root folder per source (order-stable).
    /// Returns the colliding folder names, empty if none.
    static func collisions(resolvedRoots: [String]) -> [String] {
        // "CARD" and "Card" are one folder on APFS and exFAT.
        return Dictionary(grouping: resolvedRoots, by: TakenNames.key).values
            .filter { $0.count > 1 }
            .map { ($0[0] as NSString).lastPathComponent }.sorted()
    }
}

/// Rejects a plan where two different source files resolve to the same destination
/// file. Paths compare case- and normalization-insensitively, as on APFS and exFAT
/// by default: "A001.MOV" and "a001.mov" are one file there.
enum TargetPathValidator {
    /// `targets`: one (source file, resolved destination file) per planned file.
    /// Returns the clashing destination paths relative to `destRoot`, sorted.
    static func collisions(targets: [(source: String, target: String)], destRoot: String) -> [String] {
        var firstSourceByKey: [String: String] = [:]
        var clashes = Set<String>()
        for t in targets {
            let key = (t.target as NSString).standardizingPath
                .precomposedStringWithCanonicalMapping.lowercased()
            if let other = firstSourceByKey[key] {
                if other != t.source { clashes.insert(display(t.target, destRoot: destRoot)) }
            } else {
                firstSourceByKey[key] = t.source
            }
        }
        return clashes.sorted()
    }

    /// Rejects a planned file that would land in ANOTHER roll's `ascmhl/` folder, where
    /// FilmCan writes that roll's checksum lists (e.g. a source folder named `ascmhl`
    /// beside a loose clip whose roll folder is the destination root). A card's own
    /// `ascmhl/` copied into its own roll folder is left alone.
    static func hashListFolderCollisions(targets: [(target: String, rollFolder: String)],
                                         destRoot: String) -> [String] {
        // Not `standardizingPath`: it drops `/private` only for paths that already
        // exist, so an existing roll folder and a not-yet-written target would differ.
        func key(_ p: String) -> String {
            URL(fileURLWithPath: p).standardized.path.precomposedStringWithCanonicalMapping.lowercased()
        }
        let hashDirs = Set(targets.map { key($0.rollFolder) + "/ascmhl/" })
        var clashes = Set<String>()
        for t in targets {
            let ownDir = key(t.rollFolder) + "/ascmhl/"
            let target = key(t.target)
            if hashDirs.contains(where: { $0 != ownDir && target.hasPrefix($0) }) {
                clashes.insert(display(t.target, destRoot: destRoot))
            }
        }
        return clashes.sorted()
    }

    static func display(_ path: String, destRoot: String) -> String {
        let root = destRoot.hasSuffix("/") ? destRoot : destRoot + "/"
        return path.hasPrefix(root) ? String(path.dropFirst(root.count)) : path
    }
}

/// Rejects a run that would "copy" a source onto itself: the target of a planned file is
/// a source file, or the destination sits inside a source folder. Paths compare after
/// `realpath`, which resolves links and gives the case on disk.
enum SelfCopyValidator {
    /// `destination` is `sourceFolder` or a folder inside it. False for a loose file.
    static func isInside(_ destination: String, sourceFolder: String) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: sourceFolder, isDirectory: &isDir), isDir.boolValue
        else { return false }
        return contains(canonical(sourceFolder), canonical(destination))
    }

    /// True when the tree about to be written at `top` holds one of `sources` or is held
    /// by one. Only then can a target be a source file, so only then is each one checked.
    static func treesOverlap(_ top: String, sources: [String]) -> Bool {
        let t = canonical(top)
        return sources.map(canonical).contains { contains($0, t) || contains(t, $0) }
    }

    /// The targets that already are one of the `sourceFiles`, relative to `destRoot`.
    static func filesOntoASource(targets: [String], sourceFiles: [String], destRoot: String) -> [String] {
        let sources = Set(sourceFiles.compactMap(real))
        return targets.filter { real($0).map(sources.contains) ?? false }
            .map { TargetPathValidator.display($0, destRoot: destRoot) }.sorted()
    }

    private static func contains(_ folder: String, _ path: String) -> Bool {
        path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/")
    }

    private static func real(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// `realpath` of the deepest part of `path` that exists, plus the rest as given.
    private static func canonical(_ path: String) -> String {
        var existing = URL(fileURLWithPath: path).path
        var rest: [String] = []
        while true {
            if let resolved = real(existing) {
                return rest.reversed().reduce(resolved) { ($0 as NSString).appendingPathComponent($1) }
            }
            let parent = (existing as NSString).deletingLastPathComponent
            guard parent != existing, !parent.isEmpty else { return path }
            rest.append((existing as NSString).lastPathComponent)
            existing = parent
        }
    }
}
