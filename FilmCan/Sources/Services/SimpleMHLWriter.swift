import Foundation

/// Lightweight hidden hash list at `<dest>/.filmcan/hashlists/<roll>.mhl` — no chain,
/// no generations. For users who don't need a Netflix/ASC delivery-grade manifest.
/// The format matches the legacy reader (`<file name="..."><hash>HEX</hash></file>`),
/// so resume-skip still works via `FanOutCopier.loadExistingMHLEntries`.
actor SimpleMHLWriter: MHLWriting {
    nonisolated let manifestPath: String

    private let dirURL: URL
    private let fileURL: URL
    private var entries: [MHLEntry] = []
    private var indexByRelPath: [String: Int] = [:]
    private var finalized = false
    /// Verification Off: see `ASCMHLWriter.unverifiedReason`.
    private let unverifiedReason: String?

    init(destRoot: String, rollName: String, unverifiedReason: String? = nil) throws {
        self.unverifiedReason = unverifiedReason
        // Directory is created lazily in render(), so a roll with nothing copied
        // this run leaves no hidden hash-list folder behind.
        let dir = URL(fileURLWithPath: destRoot)
            .appendingPathComponent(".filmcan").appendingPathComponent("hashlists")
        let url = dir.appendingPathComponent("\(rollName).mhl")
        self.dirURL = dir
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
        if entries.count % Constants.mhlFlushEveryFiles == 0 { try render() }
    }

    func flush() throws { try render() }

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
