import Foundation

/// Size and file count of what a run would copy: the engine's own walk and filters.
enum PreviewCalculator {
    private struct CacheEntry {
        let size: Int64
        let files: Int
        let folders: Int
        let modified: Date?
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

    /// The cache is keyed on the source's own mtime, which does not change when
    /// files deeper in the tree are deleted — `bypassCache` forces a rescan.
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
            let modified = (try? fm.attributesOfItem(atPath: path)[.modificationDate]) as? Date
            let entry: CacheEntry
            if !bypassCache, let cached = cacheLock.withLock({ cache[key] }), cached.modified == modified {
                entry = cached
            } else {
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

    /// A card that comes back may hold new clips under an unchanged root date.
    static func forget(volume: String) {
        cacheLock.withLock {
            cache = cache.filter { $0.key.path != volume && !$0.key.path.hasPrefix(volume + "/") }
        }
    }
}
