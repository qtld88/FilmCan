import Foundation

/// Size and file count of what a run would copy: the engine's own walk and filters.
enum PreviewCalculator {
    private struct CacheEntry {
        let size: Int64
        let files: Int
        let folders: Int
        /// Modification date of every folder walked (the source itself for a loose file).
        let modified: [String: Date]
    }

    private struct CacheKey: Hashable {
        let path: String
        let filters: [[String]]
    }

    private static var cache: [CacheKey: CacheEntry] = [:]
    private static let cacheLock = NSLock()

    static func filters(of preset: OrganizationPreset?) -> [[String]] {
        [preset?.includePatterns ?? [], preset?.copyOnlyPatterns ?? [], preset?.excludePatterns ?? []]
    }

    /// A cached total holds while no folder of the source changed. A file that only
    /// grows changes no folder — `bypassCache` forces a rescan.
    static func calculateTotalsAndSizes(
        for sources: [String],
        preset: OrganizationPreset? = nil,
        bypassCache: Bool = false
    ) -> (Int64, Int, Int, [String: Int64], [String: Int]) {
        var totalBytes: Int64 = 0
        var totalFiles = 0
        var totalFolders = 0
        var sizes: [String: Int64] = [:]
        var itemCounts: [String: Int] = [:]
        let fm = FileManager.default

        for path in sources where fm.fileExists(atPath: path) {
            let key = CacheKey(path: path, filters: filters(of: preset))
            let entry: CacheEntry
            if !bypassCache, let cached = cacheLock.withLock({ cache[key] }),
               cached.modified.allSatisfy({ modificationDate(of: $0.key) == $0.value }) {
                entry = cached
            } else {
                // Read before the files: what lands during the walk is seen next time.
                let modified = folderDates(under: path)
                let files = FileEnumerator.walk(sources: [path], preset: preset).entries
                var folders: Set<String> = []
                for file in files {
                    var folder = (file.relativePath as NSString).deletingLastPathComponent
                    while !folder.isEmpty, folders.insert(folder).inserted {
                        folder = (folder as NSString).deletingLastPathComponent
                    }
                }
                entry = CacheEntry(size: files.reduce(0) { $0 + $1.allocatedSize }, files: files.count,
                                   folders: folders.count, modified: modified)
                cacheLock.withLock { cache[key] = entry }
            }
            totalBytes += entry.size
            totalFiles += entry.files
            totalFolders += entry.folders
            sizes[path] = entry.size
            itemCounts[path] = entry.files
        }

        return (totalBytes, totalFiles, totalFolders, sizes, itemCounts)
    }

    private static func folderDates(under source: String) -> [String: Date] {
        let root = FileEnumerator.canonicalPath(source) ?? source
        var out: [String: Date] = [:]
        out[root] = modificationDate(of: root)
        let enumerator = FileManager.default.enumerator(
            at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isDirectoryKey], options: [])
        while let url = enumerator?.nextObject() as? URL {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            // What the run's walk does not enter, and macOS rewrites all the time.
            if FilmCanPaths.isHidden(url.path) || systemFolders.contains(url.lastPathComponent) {
                enumerator?.skipDescendants()
                continue
            }
            out[url.path] = modificationDate(of: url.path)
        }
        return out
    }

    private static let systemFolders: Set<String> = [
        ".Trashes", ".fseventsd", ".Spotlight-V100", ".DocumentRevisions-V100", ".TemporaryItems",
    ]

    /// `lstat`: never a cached URL value, and a link is not followed.
    private static func modificationDate(of path: String) -> Date? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec)
                    + Double(info.st_mtimespec.tv_nsec) / 1_000_000_000)
    }

    /// A card that comes back may hold new clips under an unchanged root date.
    static func forget(volume: String) {
        cacheLock.withLock {
            cache = cache.filter { $0.key.path != volume && !$0.key.path.hasPrefix(volume + "/") }
        }
    }
}
