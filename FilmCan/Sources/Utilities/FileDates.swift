import Foundation

/// Gives a copied item the creation and modification dates of its original, so
/// relink tools and size+date comparisons see the shooting dates, not the copy time.
/// Best effort: a failure is logged and reported, never thrown.
enum FileDates {
    @discardableResult
    static func copy(from sourcePath: String, to destPath: String, simulateFailure: Bool = false) -> Bool {
        let fm = FileManager.default
        guard !simulateFailure,
              let attrs = try? fm.attributesOfItem(atPath: sourcePath) else {
            DebugLog.warn("Dates not copied from \(sourcePath) to \(destPath): source dates unreadable")
            return false
        }
        // Each date on its own: a volume that refuses the creation date still gets the
        // modification date, the one relink and comparison tools read. Modification
        // first: setting it earlier than the creation date drags that one back.
        var ok = true
        for key in [FileAttributeKey.modificationDate, .creationDate] {
            guard let date = attrs[key] as? Date else { continue }
            do {
                try fm.setAttributes([key: date], ofItemAtPath: destPath)
            } catch {
                DebugLog.warn("\(key.rawValue) not set on \(destPath): \(error.localizedDescription)")
                ok = false
            }
        }
        return ok
    }

    /// Source/destination folder pairs for the folders of `relDir` (a source
    /// file's folder, relative to its root), the roll level (`sourceTop` ↔ `destTop`)
    /// first when `includeTop`. Stops at FilmCan's own folders (`ascmhl`, `.filmcan`).
    static func folderPairs(sourceTop: String, destTop: String, relDir: String,
                            includeTop: Bool) -> [(source: String, dest: String)] {
        var pairs: [(source: String, dest: String)] = includeTop ? [(sourceTop, destTop)] : []
        var src = sourceTop
        var dst = destTop
        for part in relDir.split(separator: "/").map(String.init) {
            if part == "ascmhl" || part == FilmCanPaths.hidden { break }
            src = (src as NSString).appendingPathComponent(part)
            dst = (dst as NSString).appendingPathComponent(part)
            pairs.append((src, dst))
        }
        return pairs
    }

    /// Dates each destination folder from its source folder, deepest first.
    static func applyFolderDates(_ sourceByDest: [String: String], simulateFailure: Bool = false) {
        let ordered = sourceByDest.keys.sorted {
            let a = $0.split(separator: "/").count, b = $1.split(separator: "/").count
            return a != b ? a > b : $0 > $1
        }
        for dest in ordered {
            guard let source = sourceByDest[dest] else { continue }
            copy(from: source, to: dest, simulateFailure: simulateFailure)
        }
    }
}
