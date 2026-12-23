import Foundation

/// Lightweight hidden hash list — no chain, no generations. For users who don't need a
/// Netflix/ASC delivery-grade manifest. It lives at `listURL`.
/// The format matches the legacy reader (`<file name="..."><hash>HEX</hash></file>`),
/// so resume-skip still works via `FanOutCopier.loadExistingMHLEntries`.
actor SimpleMHLWriter: MHLWriting {
    nonisolated let manifestPath: String

    private let dirURL: URL
    private let fileURL: URL
    private var entries: [MHLEntry] = []
    private var indexByRelPath: [String: Int] = [:]
    private var finalized = false
    private var pace: MHLSavePace
    /// Verification Off: see `ASCMHLWriter.unverifiedReason`.
    private let unverifiedReason: String?

    /// `<dest>/.filmcan/hashlists/<roll>.mhl` for a roll right at the destination. A roll
    /// inside folders of its own (by day, Camera / Sound…) keeps its list in the folder it
    /// sits in, or two rolls of one name would replace each other's list.
    static func listURL(destRoot: String, rollFolder: String, rollName: String) -> URL {
        let dest = URL(fileURLWithPath: destRoot), roll = URL(fileURLWithPath: rollFolder)
        let isPlain = roll.path == dest.path || roll.path == dest.appendingPathComponent(rollName).path
        return (isPlain ? dest : roll)
            .appendingPathComponent(".filmcan").appendingPathComponent("hashlists")
            .appendingPathComponent("\(rollName).mhl")
    }

    /// Every list on disk that may name files of `rollFolder`. Cards copied into one folder
    /// ("Copy folder contents only", loose files) each keep their own list there.
    static func listURLs(destRoot: String, rollFolder: String, rollName: String) -> [URL] {
        let own = listURL(destRoot: destRoot, rollFolder: rollFolder, rollName: rollName)
        let roll = URL(fileURLWithPath: rollFolder)
        guard roll.path != URL(fileURLWithPath: destRoot).appendingPathComponent(rollName).path else { return [own] }
        // Older versions kept the lists at the destination whatever the folder.
        let folders = Set([own, listURL(destRoot: destRoot, rollFolder: destRoot, rollName: rollName)]
            .map { $0.deletingLastPathComponent() })
        return folders.flatMap {
            (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? []
        }.filter { $0.pathExtension == "mhl" }
    }

    /// `rollFolder`: the folder the listed paths start from; the destination when nil.
    init(destRoot: String, rollFolder: String? = nil, rollName: String, unverifiedReason: String? = nil,
         saveInterval: TimeInterval = Constants.mhlSaveInterval,
         now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) throws {
        self.pace = MHLSavePace(interval: saveInterval, now: now)
        self.unverifiedReason = unverifiedReason
        // Directory is created lazily in render(), so a roll with nothing copied
        // this run leaves no hidden hash-list folder behind.
        let url = Self.listURL(destRoot: destRoot, rollFolder: rollFolder ?? destRoot, rollName: rollName)
        self.dirURL = url.deletingLastPathComponent()
        self.fileURL = url
        self.manifestPath = url.path
    }

    func seed(_ existing: [MHLEntry]) {
        guard !finalized, !existing.isEmpty else { return }
        // The format has no algorithm field and is read back as xxh128: an entry
        // recorded with another algorithm cannot be carried without relabelling it.
        // A name listed twice counts once: the first, as on resume.
        var seen = Set(indexByRelPath.keys)
        let fresh = existing.filter { $0.algorithm == MHLEntry.xxh128 && seen.insert($0.relPath).inserted }
        entries = fresh + entries
        indexByRelPath = Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($1.relPath, $0) })
    }

    func append(relPath: String, size: Int64, hash: String, mtime: Int64?) async throws {
        guard !finalized else { return }
        let entry = MHLEntry(relPath: relPath, size: size, hash: hash, mtime: mtime)
        if let i = indexByRelPath[relPath] {
            entries[i] = entry            // re-copied this run: the fresh hash replaces the seeded one
        } else {
            indexByRelPath[relPath] = entries.count
            entries.append(entry)
        }
        if pace.isDue { try flush() }
    }

    func forget(relPath: String) {
        guard !finalized, let i = indexByRelPath[relPath] else { return }
        entries.remove(at: i)
        indexByRelPath = Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($1.relPath, $0) })
    }

    func flush() throws {
        try render()
        pace.saved()
    }

    func seal() async throws {
        guard !finalized else { return }
        guard !entries.isEmpty else { finalized = true; return }
        try render()
        finalized = true
    }

    /// A simple hash list has no chain, so a partial run just leaves what it wrote.
    func finalizeAsPartial(reason: String) async throws {
        guard !finalized else { return }
        guard !entries.isEmpty else { finalized = true; return }
        try render()
        finalized = true
    }

    func cancel() {
        finalized = true
        entries.removeAll()
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func render() throws {
        try IOPerfProbe.shared.measure(
            .mhlRender, key: (manifestPath as NSString).lastPathComponent
        ) {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            var xml = #"<?xml version="1.0" encoding="UTF-8"?>"# + "\n<hashlist>\n"
            if let reason = unverifiedReason {
                xml += "<!-- filmcan:unverified reason=\"\(Self.esc(reason))\" -->\n"
            }
            for e in entries {
                let mt = e.mtime.map { " mtime=\"\($0)\"" } ?? ""
                xml += "<file name=\"\(Self.esc(e.relPath))\"\(mt)><hash>\(e.hash)</hash></file>\n"
            }
            xml += "</hashlist>\n"
            try xml.write(to: fileURL, atomically: true, encoding: .utf8)
        }
    }

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
         .replacingOccurrences(of: "'", with: "&apos;")
    }
}
