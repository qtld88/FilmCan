import Foundation

/// Gives a copied item the creation and modification dates of its original, so
/// relink tools and size+date comparisons see the shooting dates, not the copy time.
/// Best effort: a failure is reported to the caller, never thrown.
enum FileDates {
    /// Nil when both dates landed, else what went wrong.
    static func copy(from sourcePath: String, to destPath: String, simulateFailure: Bool = false) -> String? {
        if simulateFailure { return "simulated failure (test hook)" }
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: sourcePath) else {
            return "dates of \(sourcePath) unreadable"
        }
        // Each date on its own: a volume that refuses the creation date still gets the
        // modification date, the one relink and comparison tools read. Modification
        // first: setting it earlier than the creation date drags that one back.
        var failures: [String] = []
        for key in [FileAttributeKey.modificationDate, .creationDate] {
            guard let date = attrs[key] as? Date else { continue }
            do {
                try fm.setAttributes([key: date], ofItemAtPath: destPath)
            } catch {
                failures.append("\(key.rawValue): \(error.localizedDescription)")
            }
        }
        return failures.isEmpty ? nil : failures.joined(separator: "; ")
    }

    /// Source/destination folder pairs for the folders of `relDir` (a source
    /// file's folder, relative to its root), the roll level (`sourceTop` ↔ `destTop`)
    /// first when `includeTop`. Stops at FilmCan's own folders: `.filmcan` anywhere,
    /// `ascmhl` directly under the roll.
    static func folderPairs(sourceTop: String, destTop: String, relDir: String,
                            includeTop: Bool) -> [(source: String, dest: String)] {
        var pairs: [(source: String, dest: String)] = includeTop ? [(sourceTop, destTop)] : []
        var src = sourceTop
        var dst = destTop
        for (index, part) in relDir.split(separator: "/").map(String.init).enumerated() {
            if part == FilmCanPaths.hidden || (index == 0 && part == "ascmhl") { break }
            src = (src as NSString).appendingPathComponent(part)
            dst = (dst as NSString).appendingPathComponent(part)
            pairs.append((src, dst))
        }
        return pairs
    }
}

/// The destination folders one run (or repair) filled, each with its source folder,
/// dated together at the end. Also logs date failures once per destination volume.
/// Thread-safe: writer tasks record without an actor hop.
final class FolderDateLedger: @unchecked Sendable {
    private let lock = NSLock()
    private var sourceByDestFolder: [String: String] = [:]
    private var warnedVolumes: Set<String> = []

    func reset() {
        lock.lock(); defer { lock.unlock() }
        sourceByDestFolder.removeAll()
        warnedVolumes.removeAll()
    }

    /// Forgets the recorded folders, keeps the per-volume warning memory.
    func clearFolders() {
        lock.lock(); defer { lock.unlock() }
        sourceByDestFolder.removeAll()
    }

    func covers(_ destFolder: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return sourceByDestFolder[destFolder] != nil
    }

    func record(_ pairs: [(source: String, dest: String)]) {
        lock.lock(); defer { lock.unlock() }
        for pair in pairs { sourceByDestFolder[pair.dest] = pair.source }
    }

    /// Copies a file's dates, logging a failure once per volume.
    func copyDates(from source: String, to dest: String, simulateFailure: Bool = false) {
        if let failure = FileDates.copy(from: source, to: dest, simulateFailure: simulateFailure) {
            warnOnce(path: dest, failure)
        }
    }

    /// Dates every recorded folder from its source folder, deepest first, except those
    /// inside `except`.
    func applyFolderDates(simulateFailure: Bool = false, except: [String] = []) {
        lock.lock()
        let snapshot = sourceByDestFolder
        lock.unlock()
        let ordered = snapshot.keys.sorted {
            let a = $0.split(separator: "/").count, b = $1.split(separator: "/").count
            return a != b ? a > b : $0 > $1
        }
        for dest in ordered {
            guard let source = snapshot[dest],
                  !except.contains(where: { dest == $0 || dest.hasPrefix($0 + "/") }) else { continue }
            copyDates(from: source, to: dest, simulateFailure: simulateFailure)
        }
    }

    private func warnOnce(path: String, _ failure: String) {
        let volume = (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeURLKey]))?
            .volume?.path ?? path
        lock.lock()
        let first = warnedVolumes.insert(volume).inserted
        lock.unlock()
        guard first else { return }
        DebugLog.warn("Dates not kept on \(volume) (\(path)): \(failure). Further date failures on this volume are not logged.")
    }
}
