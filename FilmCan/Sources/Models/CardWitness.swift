import Foundation

/// A few files of each card a run copied. Credit and "Complete" hold only while they
/// are still there: a path or a volume id proves nothing about the card in the reader.
struct CardWitness: Codable, Hashable, Sendable {
    struct File: Codable, Hashable, Sendable {
        let relPath: String
        let size: Int64
        /// Whole seconds since 1970.
        let modified: Int64
    }

    struct Card: Codable, Hashable, Sendable {
        let source: String
        /// False for a loose file picked on its own: `source` is the file.
        let isFolder: Bool
        /// Empty when the source gave no file to the run.
        let files: [File]
        /// It gave none because the filters left all of them out.
        var leftOut = false
        /// Every file the run found on it. Nil: files added since are not looked for.
        var known: KnownFiles?
    }

    /// Compared by its digest: witnesses are looked up while the window draws.
    struct KnownFiles: Codable, Hashable, Sendable {
        private let files: Set<String>
        private let digest: Int

        init(_ planned: [PlannedSourceFile]) {
            files = Set(planned.map { Self.line($0.relPath, $0.size) })
            digest = files.hashValue
        }

        private static func line(_ relPath: String, _ size: Int64) -> String { "\(relPath)|\(size)" }

        /// False for what macOS writes on a card by itself.
        func lacks(_ relPath: String, size: Int64) -> Bool {
            let name = (relPath as NSString).lastPathComponent
            return !files.contains(Self.line(relPath, size))
                && !name.hasPrefix("._") && name != ".apdisk" && !FileEnumerator.isSystemClutter(relPath)
        }

        static func == (a: Self, b: Self) -> Bool { a.digest == b.digest && a.files.count == b.files.count }
        func hash(into hasher: inout Hasher) { hasher.combine(digest) }
    }

    /// The run's filters: a file they leave out is no new clip.
    struct Filter: Codable, Hashable, Sendable {
        let include: [String]
        let exclude: [String]
        let copyOnly: [String]

        init(_ preset: OrganizationPreset?) {
            include = preset?.includePatterns ?? []
            exclude = preset?.excludePatterns ?? []
            copyOnly = preset?.copyOnlyPatterns ?? []
        }

        var preset: OrganizationPreset {
            var preset = OrganizationPreset()
            preset.includePatterns = include
            preset.excludePatterns = exclude
            preset.copyOnlyPatterns = copyOnly
            return preset
        }
    }

    let cards: [Card]
    var filter: Filter?

    static let filesPerCard = 20

    /// `sources`: every source of the run, so that one without a file is known too.
    /// `filter`: given, a card that got new files since is not the one the run copied.
    static func from(plan: RunPlan, sources: [String] = [], filter: Filter? = nil) -> CardWitness {
        let copied = Set(plan.files.map { standardized($0.rootPath) })
        let without = sources.filter { !copied.contains(standardized($0)) }.map {
            Card(source: $0, isFolder: true, files: [], leftOut: (plan.leftOutByFilters[$0] ?? 0) > 0)
        }
        let cards = Dictionary(grouping: plan.files, by: \.rootPath).map { root, planned -> Card in
            let sorted = planned.sorted { $0.relPath < $1.relPath }
            let count = min(sorted.count, filesPerCard)
            let picked = (0..<count).map { sorted[count == 1 ? 0 : $0 * (sorted.count - 1) / (count - 1)] }
            return Card(source: root, isFolder: sorted[0].isDirectoryRoot,
                        files: picked.map { File(relPath: $0.relPath, size: $0.size, modified: $0.modified) },
                        known: filter == nil || !sorted[0].isDirectoryRoot ? nil : KnownFiles(planned))
        }
        return CardWitness(cards: (cards + without).sorted { $0.source < $1.source }, filter: filter)
    }

    var cardNames: [String] {
        cards.filter { !$0.files.isEmpty }.map { ($0.source as NSString).lastPathComponent }
    }

    /// Every card of the run is selected and holds its files. Blocking: off the main thread.
    func stillThere(selection: [String]) -> Bool { reading(selection: selection).stillThere }

    /// `contradicted`: something else than what the run copied is selected. A card that was
    /// taken out, or unticked, changes nothing to what the run did. One read of each card.
    /// Blocking: off the main thread.
    func reading(selection: [String]) -> (stillThere: Bool, contradicted: Bool) {
        let selected = Set(selection.map(Self.standardized))
        var stillThere = !cards.isEmpty, contradicted = !knows(selection)
        for card in cards {
            guard selected.contains(Self.standardized(card.source)) else { stillThere = false; continue }
            guard !isThere(card) else { continue }
            stillThere = false
            if !card.leftOut, FileManager.default.fileExists(atPath: card.source) { contradicted = true }
        }
        return (stillThere, contradicted)
    }

    /// `stillThere`, and nothing else is selected.
    func coversExactly(selection: [String]) -> Bool {
        selectsExactly(selection) && stillThere(selection: selection)
    }

    func selectsExactly(_ selection: [String]) -> Bool {
        Set(selection.map(Self.standardized)) == Set(cards.map { Self.standardized($0.source) })
    }

    /// Every selected source was in the run.
    func knows(_ selection: [String]) -> Bool {
        Set(selection.map(Self.standardized)).isSubset(of: cards.map { Self.standardized($0.source) })
    }

    private static func holdsNoFile(_ folder: String) -> Bool {
        guard FileManager.default.fileExists(atPath: folder),
              let items = FileManager.default.enumerator(
                at: URL(fileURLWithPath: folder), includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]) else { return false }
        for case let url as URL in items
        where (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { return false }
        return true
    }

    private func isThere(_ card: Card) -> Bool {
        if card.files.isEmpty { return !card.leftOut && Self.holdsNoFile(card.source) }
        var found: [(then: File, size: Int64, modified: Int64)] = []
        for file in card.files {
            let root = URL(fileURLWithPath: card.source)
            let url = card.isFolder ? root.appendingPathComponent(file.relPath) : root
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize, let date = values.contentModificationDate
            else { return false }
            found.append((file, Int64(size), Int64(date.timeIntervalSince1970)))
        }
        // One clock shift per card, as for the seal.
        let shift = CardFingerprint.cardClockShift(found.compactMap { f in
            f.then.size == f.size ? (f.then.modified, f.modified) : nil
        })
        return found.allSatisfy { f in
            f.then.size == f.size && (f.modified == f.then.modified || f.modified - f.then.modified == shift)
        } && !gotNewFiles(card)
    }

    private func gotNewFiles(_ card: Card) -> Bool {
        guard let filter, let known = card.known else { return false }
        var found = false
        _ = FileEnumerator.walk(sources: [card.source], preset: filter.preset) { relPath, size in
            found = known.lacks(relPath, size: size)
            return found
        }
        return found
    }

    private static func standardized(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }
}
