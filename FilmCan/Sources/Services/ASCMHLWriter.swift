import Foundation
import os

/// Writes a spec-faithful ASC MHL v2.0 manifest as a new generation in a roll's
/// `ascmhl/` folder, and records that generation (with its C4 hash) in the
/// `ascmhl_chain.xml` index. Each backup run creates a new generation
/// (`NNNN_<roll>_<date>Z.mhl`); the chain ties them into a chain of custody the
/// ASC MHL tooling requires.
actor ASCMHLWriter: MHLWriting {
    private let ascmhlDir: URL
    private let rollName: String
    private struct Location: Sendable {
        var sequence: Int
        var fileName: String
        var url: URL
    }
    /// Where this generation is written. Fixed at init, except when a card's history
    /// is refused at seal: the generation then moves back to its own number.
    private nonisolated let location: OSAllocatedUnfairLock<Location>
    /// Generation number (1-based), determined from the existing chain at init.
    nonisolated var sequence: Int { location.withLock { $0.sequence } }
    nonisolated var manifestFileName: String { location.withLock { $0.fileName } }
    /// Absolute path of this generation's manifest (for DestResult.mhlPath).
    nonisolated var manifestPath: String { location.withLock { $0.url.path } }
    private var manifestURL: URL { location.withLock { $0.url } }
    /// The number this generation takes without the card's history.
    private let ownSequence: Int
    private let fileStampString: String
    private var entries: [MHLEntry] = []
    private var indexByRelPath: [String: Int] = [:]
    private var finalized = false
    private var unlistable: [String] = []
    private var pace: MHLSavePace
    private let creationDate: String
    /// Unchained FilmCan partial generations this one replaces (same number).
    private let supersededPartials: [URL]
    /// Set for a Verification Off destination: the hashes were computed while copying
    /// and no file was read back, which a plain MHL cannot say (QA #16).
    private let unverifiedReason: String?
    /// The card's own history, continued at seal (never at a partial finalize).
    private let cardImport: CardHistoryImport?
    /// Why the card's history was not continued after all (found at seal).
    private var cardHistoryProblem: CardHistoryProblem?

    /// `cardHistory`: this generation follows the card's highest number, so neither a
    /// partial nor the sealed generation ever takes a number the card's history uses.
    init(ascmhlDir: URL, rollName: String, unverifiedReason: String? = nil,
         cardHistory: CardHistoryImport? = nil,
         saveInterval: TimeInterval = Constants.mhlSaveInterval,
         now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) throws {
        self.pace = MHLSavePace(interval: saveInterval, now: now)
        self.ascmhlDir = ascmhlDir
        self.rollName = rollName
        self.unverifiedReason = unverifiedReason
        self.cardImport = cardHistory
        // Do NOT create the ascmhl/ directory here — only when something is actually
        // written (render). A roll whose files aren't copied this run leaves no
        // empty ascmhl/ folder behind.
        let plan = ASCMHLChain.planGeneration(ascmhlDir: ascmhlDir)
        let seq = max(plan.sequence, (cardHistory?.history.maxSequence ?? 0) + 1)
        self.ownSequence = plan.sequence
        self.supersededPartials = plan.superseded
        let now = Date()
        self.creationDate = Self.iso8601(now)
        self.fileStampString = Self.fileStamp(now)
        let name = Self.freeName(ascmhlDir: ascmhlDir, sequence: seq, rollName: rollName, stamp: fileStampString)
        self.location = OSAllocatedUnfairLock(initialState: Location(
            sequence: seq, fileName: name, url: ascmhlDir.appendingPathComponent(name)))
    }

    /// `NNNN_<roll>_<stamp>.mhl`, or `…-N.mhl` when taken: a superseded partial
    /// written the same second would share the name, and cancel() must never delete
    /// the partial it was meant to replace.
    private static func freeName(ascmhlDir: URL, sequence: Int, rollName: String, stamp: String) -> String {
        let stem = String(format: "%04d_%@_%@", sequence, rollName, stamp)
        var name = "\(stem).mhl"
        var n = 2
        while FileManager.default.fileExists(atPath: ascmhlDir.appendingPathComponent(name).path) {
            name = "\(stem)-\(n).mhl"; n += 1
        }
        return name
    }

    /// The card's history is not continued: take back the generation's own number
    /// (no hole before it). The file earlier flushes wrote under N+1 goes only once the
    /// generation is written under its own name.
    private func moveToOwnSequence() {
        guard sequence != ownSequence else { return }
        let old = manifestURL
        let name = Self.freeName(ascmhlDir: ascmhlDir, sequence: ownSequence, rollName: rollName,
                                 stamp: fileStampString)
        location.withLock {
            $0 = Location(sequence: ownSequence, fileName: name, url: ascmhlDir.appendingPathComponent(name))
        }
        if (try? render()) != nil { try? FileManager.default.removeItem(at: old) }
    }

    func seed(_ existing: [MHLEntry]) {
        guard !finalized, !existing.isEmpty else { return }
        // Carried entries keep the algorithm, hashdate and action they were recorded
        // with: they were not hashed again by this generation.
        // A name listed twice (another tool's list) counts once: the first, as on resume.
        var seen = Set(indexByRelPath.keys)
        let fresh = existing.filter { MHLEntry.canBeListed($0.relPath) && seen.insert($0.relPath).inserted }
            .map { e -> MHLEntry in
                var c = e
                c.isCarried = true
                // A simple list records no size.
                if c.size <= 0 { c.size = sizeOnDisk(e.relPath) ?? c.size }
                return c
            }
        entries = fresh + entries
        indexByRelPath = Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($1.relPath, $0) })
    }

    private func sizeOnDisk(_ relPath: String) -> Int64? {
        let path = rollFolder.appendingPathComponent(relPath).path
        return ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.int64Value
    }

    /// Files of this generation whose name XML cannot hold: one would make the whole list unreadable.
    func unlistableNames() -> [String] { unlistable }

    struct UnreadableList: LocalizedError {
        var errorDescription: String? { L("the list could not be read back after it was written") }
    }

    func append(relPath: String, size: Int64, hash: String, mtime: Int64?) async throws {
        guard !finalized else { return }
        guard MHLEntry.canBeListed(relPath) else {
            if !unlistable.contains(relPath) { unlistable.append(relPath) }
            return
        }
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

    /// A checkpoint. Marked partial: if the app dies here, the next run replaces this
    /// file and closes the roll instead of taking it for a finished generation.
    func flush() throws {
        try render(partialReason: "Backup in progress")
        pace.saved()
    }

    /// Finalize this generation: write the manifest and record it (with its C4) in
    /// the chain index.
    func seal() async throws {
        guard !finalized else { return }
        // Nothing copied to this roll this run → no generation to write.
        guard !entries.isEmpty else { finalized = true; return }
        // The card's history is checked before anything is rendered: refused, this
        // generation goes back to its own number.
        var preceding: [ASCMHLChain.Ref] = []
        var cardFilesWritten: [URL] = []
        var markerCreated = false
        if let cardImport {
            if let problem = checkAgainstCard(cardImport.history) {
                cardHistoryProblem = CardHistoryProblem(reason: problem.reason, alreadyContinued: cardImport.alreadyImported,
                                                        disagrees: problem.disagrees)
                if !cardImport.alreadyImported { moveToOwnSequence() }
            } else if !cardImport.alreadyImported {
                do {
                    markerCreated = try CardHistoryMarker.record(cardImport.history, ascmhlDir: ascmhlDir)
                    cardFilesWritten = try writeCardGenerations(cardImport.history)
                    preceding = cardImport.history.refs
                } catch {
                    if markerCreated { CardHistoryMarker.remove(ascmhlDir: ascmhlDir) }
                    markerCreated = false
                    cardHistoryProblem = CardHistoryProblem(
                        reason: LF("its hash lists could not be written (%@)", String(describing: error.localizedDescription)),
                        alreadyContinued: false)
                    moveToOwnSequence()
                }
            } else {
                // Continued by an earlier run: the destination keeps knowing how far.
                _ = try? CardHistoryMarker.record(cardImport.history, ascmhlDir: ascmhlDir)
            }
        }
        // Sealed or not, this manifest now holds everything the superseded partials
        // carried; the chain error (if any) is rethrown after.
        do {
            try render()
            let data = try Data(contentsOf: manifestURL)
            finalized = true
            guard let readBack = try? ASCMHLReader.read(data: data), readBack.count == entries.count
            else { throw UnreadableList() }
            try ASCMHLChain.append(ascmhlDir: ascmhlDir, sequence: sequence,
                                   manifestFileName: manifestFileName, manifestData: data,
                                   preceding: preceding)
        } catch {
            // Never leave the card's generations outside any chain.
            for url in cardFilesWritten { try? FileManager.default.removeItem(at: url) }
            if markerCreated { CardHistoryMarker.remove(ascmhlDir: ascmhlDir) }
            throw error
        }
        for url in supersededPartials where url.lastPathComponent != manifestFileName {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// The card's history is in this roll's chain: continued now or by an earlier run.
    func cardHistoryContinued() -> Bool {
        guard cardImport != nil else { return false }
        return cardHistoryProblem.map(\.alreadyContinued) ?? true
    }

    /// The newest generation in this roll's `ascmhl/`, nil when there is none.
    nonisolated func newestManifestOnDisk() -> String? {
        ASCMHLChain.manifestFilesNewestFirst(ascmhlDir: ascmhlDir).first?.path
    }

    /// The roll folder this writer's `ascmhl/` sits in.
    nonisolated var rollFolder: URL { ascmhlDir.deletingLastPathComponent() }

    /// Why the card's history was not continued (nil: continued, or there was none).
    func cardHistoryNote() -> CardHistoryProblem? { cardHistoryProblem }

    /// Every file the card's history lists must be in this generation, hashed xxh128
    /// by FilmCan, with the same value the card recorded.
    private func checkAgainstCard(_ history: CardHistory) -> (reason: String, disagrees: Bool)? {
        var missing: [String] = [], disagree: [String] = []
        for path in history.listedPaths.sorted() {
            guard let i = indexByRelPath[path], entries[i].algorithm == MHLEntry.xxh128 else {
                missing.append(path); continue
            }
            if let card = history.xxh128ByPath[path], card.lowercased() != entries[i].hash.lowercased() {
                disagree.append(path)
            }
        }
        let list = CardHistory.shortList
        if !disagree.isEmpty {
            return (LF("it records another checksum than FilmCan read from the card for %@ file(s): %@. The card's files changed since that history was written; FilmCan's copy matches the card as it is now",
                       String(describing: disagree.count), list(disagree)), true)
        }
        if !history.failedPaths.isEmpty {
            return (LF("it says that %@ file(s) had already changed when the card was last checked: %@. FilmCan's copy matches the card as it is now",
                       String(describing: history.failedPaths.count), list(history.failedPaths.sorted())), true)
        }
        if !missing.isEmpty {
            return (LF("%@ file(s) it lists were not backed up with a checksum here: %@", String(describing: missing.count), list(missing)), false)
        }
        return nil
    }

    /// Writes the card's generations, byte for byte as loaded and checked. A file of
    /// the same name already there must be the same generation.
    private func writeCardGenerations(_ history: CardHistory) throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: ascmhlDir, withIntermediateDirectories: true)
        var written: [URL] = []
        do {
            for g in history.generations {
                let url = ascmhlDir.appendingPathComponent(g.fileName)
                if fm.fileExists(atPath: url.path) {
                    guard let existing = try? Data(contentsOf: url), C4Hash.id(of: existing) == g.c4 else {
                        throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path])
                    }
                    continue
                }
                try g.data.write(to: url, options: .atomic)
                written.append(url)
            }
        } catch {
            for url in written { try? fm.removeItem(at: url) }
            throw error
        }
        return written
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
         .replacingOccurrences(of: "\r", with: "&#13;")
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
