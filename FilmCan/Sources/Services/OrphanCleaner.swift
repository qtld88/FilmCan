import Foundation

actor OrphanCleaner {
    static let shared = OrphanCleaner()
    private let fm = FileManager.default
    /// Temp and set-aside names in use. Counted: every destination of a file sets the same
    /// name aside.
    private var activeTempNames: [String: Int] = [:]

    func registerActive(_ name: String) { activeTempNames[name, default: 0] += 1 }
    func unregisterActive(_ name: String) {
        guard let count = activeTempNames[name] else { return }
        activeTempNames[name] = count > 1 ? count - 1 : nil
    }

    /// Remove crash-leftover `.filmcan-*` temp files, scoped to the work this job
    /// touches: a recursive sweep of each roll folder (where copy writes its temps)
    /// plus a shallow sweep of each dest root (catches root-level probes). Scoping
    /// avoids a full recursive walk of the whole destination volume — on an SSD that
    /// already holds prior backups that walk was the bulk of the "Preparing" delay.
    /// A copy a crashed run had set aside (`FanOutCopier.replacedSuffix`) is put back.
    func cleanOrphans(rollFolders: [URL], destRoots: [URL]) async {
        for dir in rollFolders {
            await cleanRecursive(dir)
        }
        for root in destRoots {
            cleanShallow(root)
        }
    }

    private func cleanRecursive(_ dir: URL) async {
        guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return }
        var asides: [URL] = []
        while let fileURL = enumerator.nextObject() as? URL {
            removeIfOrphan(fileURL, asides: &asides)
        }
        asides.forEach(restore)
    }

    private func cleanShallow(_ dir: URL) {
        guard let items = try? fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil, options: []) else { return }
        var asides: [URL] = []
        for fileURL in items {
            removeIfOrphan(fileURL, asides: &asides)
        }
        asides.forEach(restore)
    }

    private func removeIfOrphan(_ fileURL: URL, asides: inout [URL]) {
        let name = fileURL.lastPathComponent
        guard activeTempNames[name] == nil else { return }
        if name.hasPrefix(".filmcan-") {
            try? fm.removeItem(at: fileURL)
        } else if name.hasSuffix(FanOutCopier.replacedSuffix) {
            asides.append(fileURL)
        }
    }

    /// The interrupted run never proved what it wrote under the real name: that file is
    /// moved aside as unverified, and the earlier copy takes its name back.
    private func restore(_ aside: URL) {
        let path = String(aside.path.dropLast(FanOutCopier.replacedSuffix.count))
        if fm.fileExists(atPath: path) { FanOutCopier.quarantine(path) }
        // `rename` would replace a file that could not be moved out of the way.
        guard !fm.fileExists(atPath: path) else { return }
        _ = Darwin.rename(aside.path, path)
    }
}
