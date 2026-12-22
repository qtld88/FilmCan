import Foundation

enum HashListVerifier {
    struct Report {
        /// Files compared or missing.
        let total: Int
        let missing: Int
        let mismatched: Int
        /// Files present whose checksum is of a type FilmCan does not compute (md5, xxh64…,
        /// kept from another tool's list): not compared, and not in `total`.
        var otherAlgorithm = 0
        /// Files that could not be read, or whose drive is gone: neither missing nor
        /// different, and not in `total`.
        var unread = 0
    }

    /// The directory the manifest's relPaths are relative to.
    /// ASC MHL lives at `<rollFolder>/ascmhl/<name>.mhl` → two levels up.
    /// The simple hidden list lives at `<folder>/.filmcan/hashlists/<roll>.mhl`, where the
    /// folder is the destination or the roll's own → three up.
    /// Anything else falls back to a single supplied root, then the manifest's own directory.
    static func rollFolder(forManifestPath path: String, rootsFallback: [String]) -> String {
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent()
        if parent.lastPathComponent == "ascmhl" {
            return parent.deletingLastPathComponent().path
        }
        if parent.lastPathComponent == "hashlists",
           parent.deletingLastPathComponent().lastPathComponent == FilmCanPaths.hidden {
            let destRoot = parent.deletingLastPathComponent().deletingLastPathComponent()
            return simpleListFolder(url: url, destRoot: destRoot, rollFolders: rootsFallback)
        }
        if rootsFallback.count == 1, let root = rootsFallback.first { return root }
        return parent.path
    }

    /// A simple list names files relative to their roll folder but sits at the destination
    /// root: the roll folder is the recorded one named like the list, else the folder of
    /// that name, whichever holds the listed files; the destination root for old lists.
    private static func simpleListFolder(url: URL, destRoot: URL, rollFolders: [String]) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let named = rollFolders.filter { ($0 as NSString).lastPathComponent == name }
        let candidates = named + [destRoot.appendingPathComponent(name).path] + rollFolders + [destRoot.path]
        let sample = ((try? SimpleMHLReader.read(url: url)) ?? []).prefix(50)
        func found(_ folder: String) -> Int {
            sample.filter {
                FileManager.default.fileExists(atPath: (folder as NSString).appendingPathComponent($0.relPath))
            }.count
        }
        var best = destRoot.path, most = 0
        for folder in candidates {
            let count = found(folder)
            if count > most { (best, most) = (folder, count) }
        }
        return best
    }

    /// The newest readable list of one roll at a destination: its ASC MHL generations or
    /// its own simple hidden list (the movie's style can change between two runs), then the
    /// simple list older versions kept at the destination.
    static func newestList(rollFolder: String, destination: String) -> URL? {
        let asc = URL(fileURLWithPath: rollFolder).appendingPathComponent("ascmhl")
        let simple = simpleLists(rollName: (rollFolder as NSString).lastPathComponent,
                                 rollFolder: rollFolder, destination: destination)
        func readable(_ lists: [URL]) -> URL? { lists.first { readEntries(url: $0) != nil } }
        guard let newestASC = readable(ASCMHLChain.manifestFilesNewestFirst(ascmhlDir: asc)) else { return readable(simple) }
        let own = SimpleMHLWriter.listURL(destRoot: destination, rollFolder: rollFolder,
                                          rollName: (rollFolder as NSString).lastPathComponent).path
        if let ownSimple = readable(simple.filter { $0.path == own }), modified(ownSimple) > modified(newestASC) {
            return ownSimple
        }
        return newestASC
    }

    private static func modified(_ url: URL) -> Date {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date ?? .distantPast
    }

    /// The simple hidden lists that can be one roll's, best first: the one of its name, any
    /// other in its own folder (a renamed roll), then the destination's (see
    /// `SimpleMHLWriter.listURL`). Only files that exist.
    static func simpleLists(rollName: String, rollFolder: String, destination: String) -> [URL] {
        func list(in folder: String) -> URL {
            SimpleMHLWriter.listURL(destRoot: folder, rollFolder: folder, rollName: rollName)
        }
        var lists = [list(in: rollFolder)]
        if URL(fileURLWithPath: rollFolder).path != URL(fileURLWithPath: destination).path {
            let others = (try? FileManager.default.contentsOfDirectory(
                at: lists[0].deletingLastPathComponent(), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            lists += others.filter { $0.pathExtension == "mhl" && $0.lastPathComponent != lists[0].lastPathComponent }
                .sorted { modified($0) > modified($1) }
            lists.append(list(in: destination))
        }
        return lists.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Verify every entry in a manifest against the files on disk.
    /// Returns `nil` when the manifest cannot be read OR carries no entries —
    /// an empty result must never present as a clean bill of health.
    static func verify(hashListPath: String, rootsFallback: [String] = []) -> Report? {
        let url = URL(fileURLWithPath: hashListPath)
        guard let entries = readEntries(url: url), !entries.isEmpty else { return nil }

        let base = rollFolder(forManifestPath: hashListPath, rootsFallback: rootsFallback)
        return verify(entries: entries, base: base)
    }

    /// Verify entries whose paths are relative to `base`. Nil when there are none.
    static func verify(entries: [MHLEntry], base: String) -> Report? {
        guard !entries.isEmpty else { return nil }
        var missing = 0, mismatched = 0, otherAlgorithm = 0, unread = 0
        let volume = DriveUtilities.volumeRootPath(for: base)
        func driveIsGone() -> Bool { volume.map { !DriveUtilities.volumeIsMounted($0) } ?? false }
        for e in entries {
            let filePath = e.relPath.hasPrefix("/")
                ? e.relPath
                : (base as NSString).appendingPathComponent(e.relPath)
            guard FileManager.default.fileExists(atPath: filePath) else {
                if driveIsGone() { unread += 1 } else { missing += 1 }
                continue
            }
            guard e.algorithm == MHLEntry.xxh128 else { otherAlgorithm += 1; continue }
            guard let actual = Hashing.hash(for: URL(fileURLWithPath: filePath), algorithm: .xxh128) else {
                unread += 1; continue
            }
            if actual.lowercased() != e.hash.lowercased() { mismatched += 1 }
        }
        return Report(total: entries.count - otherAlgorithm - unread, missing: missing,
                      mismatched: mismatched, otherAlgorithm: otherAlgorithm, unread: unread)
    }

    /// ASC MHL first (the default style); fall back to the simple hidden format.
    static func readEntries(url: URL) -> [MHLEntry]? {
        if let asc = try? ASCMHLReader.read(url: url), !asc.isEmpty {
            return asc.map { MHLEntry(relPath: $0.relPath, size: $0.size ?? 0, hash: $0.hash, mtime: $0.mtime,
                                      algorithm: $0.algorithm ?? MHLEntry.xxh128) }
        }
        if let simple = try? SimpleMHLReader.read(url: url), !simple.isEmpty {
            return simple
        }
        return nil
    }
}

/// "Check data" in History: every checksum list of one destination of one run, read
/// again. Says what was really checked, and never turns a failed backup green.
struct HistoryDataCheck: Equatable {
    var destination: String
    var recordedSuccess: Bool
    var total = 0
    var missing = 0
    var mismatched = 0
    /// Files listed with a checksum type of another tool only (see `HashListVerifier.Report`).
    var otherAlgorithm = 0
    /// Files that could not be read (see `HashListVerifier.Report`).
    var unread = 0
    /// Cards whose list could not be read.
    var unreadable: [String] = []
    /// The one card checked, when an older entry kept a single list for several cards.
    var onlyCard: String?

    var filesMatch: Bool { total > 0 && missing == 0 && mismatched == 0 && unread == 0 && unreadable.isEmpty }
    /// Green only when the backup itself succeeded: a list never names the files that failed.
    var isConfirmed: Bool { recordedSuccess && filesMatch }

    static func lists(for result: TransferResultRecord, entry: TransferHistoryEntry) -> [String] {
        if !result.hashListPaths.isEmpty { return result.hashListPaths }
        return [result.hashListPath ?? entry.hashListPath].compactMap { $0 }
    }

    /// Blocking: call off the main thread.
    static func run(entry: TransferHistoryEntry, result: TransferResultRecord) -> HistoryDataCheck {
        var check = HistoryDataCheck(destination: result.destination, recordedSuccess: result.success)
        let lists = lists(for: result, entry: entry)
        let roots = result.hashRoots.isEmpty ? entry.hashRoots : result.hashRoots
        for path in lists {
            guard let report = HashListVerifier.verify(hashListPath: path, rootsFallback: roots) else {
                check.unreadable.append(cardName(ofList: path))
                continue
            }
            check.total += report.total
            check.missing += report.missing
            check.mismatched += report.mismatched
            check.otherAlgorithm += report.otherAlgorithm
            check.unread += report.unread
        }
        if result.hashListPaths.isEmpty, entry.sources.count > 1, let path = lists.first {
            check.onlyCard = cardName(ofList: path)
        }
        return check
    }

    static func cardName(ofList path: String) -> String {
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent()
        return parent.lastPathComponent == "ascmhl"
            ? parent.deletingLastPathComponent().lastPathComponent
            : url.deletingPathExtension().lastPathComponent
    }

    var lines: [String] {
        let drive = (destination as NSString).lastPathComponent
        var out: [String] = []
        if total > 0 {
            let files = UIStrings.files(total)
            out.append(missing == 0 && mismatched == 0
                ? LF("%@ checked, all match their checksum.", String(describing: files))
                : LF("%@ checked: %@ missing, %@ different.", String(describing: files), String(describing: missing), String(describing: mismatched)))
        }
        if unread > 0 {
            out.append(LF("%@ could not be read, so not checked. Is %@ still connected?", String(describing: UIStrings.files(unread)), String(describing: DestinationSpaceCheck.driveName(for: destination))))
        }
        if otherAlgorithm > 0 {
            out.append(LFPlural(otherAlgorithm,
                                "%lld file not checked: another tool listed it with a checksum type FilmCan does not compute.",
                                "%lld files not checked: another tool listed them with a checksum type FilmCan does not compute."))
        }
        if !unreadable.isEmpty {
            out.append(LF("The checksum list of %@ could not be read: nothing was checked there.", unreadable.joined(separator: listSeparator)))
        }
        if let onlyCard {
            out.append(LF("Only %@ was checked. This older entry does not say where the lists of the other cards are.", String(describing: onlyCard)))
        }
        if !recordedSuccess {
            out.append(LF("This backup did not finish on %@: it is incomplete, and the files that were never copied are not in the list. Run the backup again to complete it.", String(describing: drive)))
        }
        return out
    }
}
