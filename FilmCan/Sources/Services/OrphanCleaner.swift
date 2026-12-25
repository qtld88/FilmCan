import Foundation

actor OrphanCleaner {
    static let shared = OrphanCleaner()
    private let fm = FileManager.default
    /// Temp and set-aside names in use. Counted: every destination of a file sets the same
    /// name aside.
    /// Behind its own lock: a writer never waits for a sweep, which can last long or hang on
    /// a drive that no longer answers.
    private final class ActiveNames: @unchecked Sendable {
        private let lock = NSLock()
        private var counts: [String: Int] = [:]
        func add(_ name: String) { lock.withLock { counts[name, default: 0] += 1 } }
        func remove(_ name: String) {
            lock.withLock {
                guard let count = counts[name] else { return }
                counts[name] = count > 1 ? count - 1 : nil
            }
        }
        func contains(_ name: String) -> Bool { lock.withLock { counts[name] != nil } }
    }
    private nonisolated let active = ActiveNames()

    nonisolated func registerActive(_ name: String) { active.add(name) }
    nonisolated func unregisterActive(_ name: String) { active.remove(name) }

    /// Remove crash-leftover `.filmcan-*` temp files, scoped to the work this job
    /// touches: a recursive sweep of each roll folder (where copy writes its temps)
    /// plus a shallow sweep of each dest root (catches root-level probes). Scoping
    /// avoids a full recursive walk of the whole destination volume — on an SSD that
    /// already holds prior backups that walk was the bulk of the "Preparing" delay.
    /// A copy a crashed run had set aside (`FanOutCopier.replacedSuffix`) is put back.
    /// Returns true when a doubtful copy (`FanOutCopier.doubtfulSuffix`) was seen.
    @discardableResult
    func cleanOrphans(rollFolders: [URL], destRoots: [URL]) async -> Bool {
        var found = Found()
        for dir in rollFolders {
            cleanRecursive(dir, &found)
        }
        for root in destRoots {
            cleanShallow(root, &found)
        }
        return found.doubtful
    }

    private struct Found {
        var asides: [URL] = []
        var doubtful = false
    }

    private func cleanRecursive(_ dir: URL, _ found: inout Found) {
        guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return }
        while let fileURL = enumerator.nextObject() as? URL {
            removeIfOrphan(fileURL, &found)
        }
        restoreAll(&found)
    }

    private func cleanShallow(_ dir: URL, _ found: inout Found) {
        guard let items = try? fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil, options: []) else { return }
        for fileURL in items {
            removeIfOrphan(fileURL, &found)
        }
        restoreAll(&found)
    }

    private func restoreAll(_ found: inout Found) {
        found.asides.forEach(restore)
        found.asides.removeAll()
    }

    private func removeIfOrphan(_ fileURL: URL, _ found: inout Found) {
        let name = fileURL.lastPathComponent
        guard !active.contains(name) else { return }
        if name.hasPrefix(".filmcan-") {
            try? fm.removeItem(at: fileURL)
        } else if name.hasSuffix(FanOutCopier.replacedSuffix) {
            found.asides.append(fileURL)
        } else if name.hasSuffix(FanOutCopier.doubtfulSuffix) {
            found.doubtful = true
        }
    }

    /// The interrupted run never proved what it wrote under the real name: that file is
    /// moved aside as unverified, and the earlier copy takes its name back.
    private func restore(_ aside: URL) {
        // Set aside by a writer that started during the sweep.
        guard !active.contains(aside.lastPathComponent) else { return }
        let path = String(aside.path.dropLast(FanOutCopier.replacedSuffix.count))
        if fm.fileExists(atPath: path) { FanOutCopier.quarantine(path) }
        // `rename` would replace a file that could not be moved out of the way.
        guard !fm.fileExists(atPath: path) else { return }
        _ = Darwin.rename(aside.path, path)
    }
}
