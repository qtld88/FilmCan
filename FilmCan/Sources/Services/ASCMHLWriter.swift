import Foundation

/// Writes a spec-faithful ASC MHL v2.0 manifest as a new generation in a roll's
/// `ascmhl/` folder, and records that generation (with its C4 hash) in the
/// `ascmhl_chain.xml` index. Each backup run creates a new generation
/// (`NNNN_<roll>_<date>Z.mhl`); the chain ties them into a chain of custody the
/// ASC MHL tooling requires.
actor ASCMHLWriter: MHLWriting {
    private let ascmhlDir: URL
    private let rollName: String
    /// Generation number (1-based), determined from the existing chain at init.
    nonisolated let sequence: Int
    nonisolated let manifestFileName: String
    /// Absolute path of this generation's manifest (for DestResult.mhlPath).
    nonisolated let manifestPath: String
    private let manifestURL: URL
    private var entries: [MHLEntry] = []
    private var indexByRelPath: [String: Int] = [:]
    private var finalized = false
    private let creationDate: String
    /// Unchained FilmCan partial generations this one replaces (same number).
    private let supersededPartials: [URL]
    /// Set for a Verification Off destination: the hashes were computed while copying
    /// and no file was read back, which a plain MHL cannot say (QA #16).
    private let unverifiedReason: String?

    init(ascmhlDir: URL, rollName: String, unverifiedReason: String? = nil) throws {
        self.ascmhlDir = ascmhlDir
        self.rollName = rollName
        self.unverifiedReason = unverifiedReason
        // Do NOT create the ascmhl/ directory here — only when something is actually
        // written (render). A roll whose files aren't copied this run leaves no
        // empty ascmhl/ folder behind.
        let plan = ASCMHLChain.planGeneration(ascmhlDir: ascmhlDir)
        let seq = plan.sequence
        self.sequence = seq
        self.supersededPartials = plan.superseded
        let now = Date()
        self.creationDate = Self.iso8601(now)
        // A superseded partial written the same second would share the name: keep
        // ours distinct so cancel() never deletes the partial it was meant to replace.
        let stem = String(format: "%04d_%@_%@", seq, rollName, Self.fileStamp(now))
        var name = "\(stem).mhl"
        var n = 2
        while FileManager.default.fileExists(atPath: ascmhlDir.appendingPathComponent(name).path) {
            name = "\(stem)-\(n).mhl"; n += 1
        }
        self.manifestFileName = name
        let url = ascmhlDir.appendingPathComponent(name)
        self.manifestURL = url
        self.manifestPath = url.path
    }

    func seed(_ existing: [MHLEntry]) {
        guard !finalized, !existing.isEmpty else { return }
        // Carried entries keep the algorithm, hashdate and action they were recorded
        // with: they were not hashed again by this generation.
        let fresh = existing.filter { indexByRelPath[$0.relPath] == nil }
            .map { e -> MHLEntry in var c = e; c.isCarried = true; return c }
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

    /// Finalize this generation: write the manifest and record it (with its C4) in
    /// the chain index.
    func seal() async throws {
        guard !finalized else { return }
        // Nothing copied to this roll this run → no generation to write.
        guard !entries.isEmpty else { finalized = true; return }
        try render()
        let data = try Data(contentsOf: manifestURL)
        // Sealed or not, this manifest now holds everything the superseded partials
        // carried; the chain error (if any) is rethrown after.
        finalized = true
        try ASCMHLChain.append(ascmhlDir: ascmhlDir, sequence: sequence,
                               manifestFileName: manifestFileName, manifestData: data)
        for url in supersededPartials where url.lastPathComponent != manifestFileName {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// A partial generation writes its manifest but is NOT added to the chain, so
    /// resume falls back to the last complete generation.
    func finalizeAsPartial(reason: String) async throws {
        guard !finalized else { return }
        guard !entries.isEmpty else { finalized = true; return }
        try render(partialReason: reason)
        finalized = true
    }

    func cancel() {
        finalized = true
        entries.removeAll()
        try? FileManager.default.removeItem(at: manifestURL)
    }

    // MARK: - Rendering

    private func render(partialReason: String? = nil) throws {
        try IOPerfProbe.shared.measure(.mhlRender, key: rollName) {
            // Create the ascmhl/ folder lazily, only when there is something to write.
            try FileManager.default.createDirectory(at: ascmhlDir, withIntermediateDirectories: true)
            let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0"
            let host = Host.current().localizedName ?? "unknown"
            var xml = #"<?xml version="1.0" encoding="UTF-8"?>"# + "\n"
            xml += #"<hashlist version="2.0" xmlns="urn:ASC:MHL:v2.0">"# + "\n"
            xml += "  <creatorinfo>\n"
            xml += "    <creationdate>\(creationDate)</creationdate>\n"
            xml += "    <hostname>\(Self.esc(host))</hostname>\n"
            xml += "    <tool version=\"\(Self.esc(appVersion))\">FilmCan</tool>\n"
            xml += "  </creatorinfo>\n"
            xml += "  <processinfo>\n"
            xml += "    <process>in-place</process>\n"
            if let reason = partialReason {
                xml += "    <!-- filmcan:partial reason=\"\(Self.esc(reason))\" -->\n"
            }
            if let reason = unverifiedReason {
                xml += "    <!-- filmcan:unverified reason=\"\(Self.esc(reason))\" -->\n"
            }
            xml += "    <ignore>\n      <pattern>.DS_Store</pattern>\n      <pattern>ascmhl</pattern>\n    </ignore>\n"
            xml += "  </processinfo>\n"
            xml += "  <hashes>\n"
            for e in entries {
                // lastmodificationdate and hashdate are xs:dateTime in ASC MHL v2.0.
                let modified = e.mtime.map {
                    " lastmodificationdate=\"\(Self.iso8601(Date(timeIntervalSince1970: TimeInterval($0))))\""
                } ?? ""
                // A fresh entry was hashed by this generation: original, today. A carried
                // one keeps what its own generation recorded. Without a recorded action
                // (legacy simple list) it is written `original` with no invented date:
                // the reference `ascmhl` ignores a hash entry that has no action.
                let action = e.isCarried ? (e.action ?? "original") : "original"
                let hashDate = e.isCarried ? e.hashDate : creationDate
                // The element the value was recorded under: an md5 value is never
                // relabelled xxh128. (Carried names come from ASCMHLReader's list.)
                let tag = e.algorithm
                var attrs = " action=\"\(Self.esc(action))\""
                if let hashDate { attrs += " hashdate=\"\(Self.esc(hashDate))\"" }
                xml += "    <hash>\n"
                xml += "      <path size=\"\(e.size)\"\(modified)>\(Self.esc(e.relPath))</path>\n"
                xml += "      <\(tag)\(attrs)>\(Self.esc(e.hash))</\(tag)>\n"
                xml += "    </hash>\n"
            }
            xml += "  </hashes>\n"
            xml += "</hashlist>\n"
            try xml.write(to: manifestURL, atomically: true, encoding: .utf8)
        }
    }

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
         .replacingOccurrences(of: "'", with: "&apos;")
    }

    /// Shared: render() runs after every appended file, over every entry.
    /// ISO8601DateFormatter is thread-safe.
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(secondsFromGMT: 0)
        return f
    }()

    private static func iso8601(_ date: Date) -> String {
        isoFormatter.string(from: date).replacingOccurrences(of: "Z", with: "+00:00")
    }

    /// Filename timestamp like the reference tool: `2026-06-15_120000Z` (UTC).
    private static func fileStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date) + "Z"
    }
}
