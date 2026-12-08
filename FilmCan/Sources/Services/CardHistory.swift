import Foundation

/// The ASC MHL history a source root already carries in its own `ascmhl/` folder (a
/// card offloaded before, a shuttle drive). It is outside input: loaded once, checked
/// hard, and only ever continued at a destination, never copied as media.
///
/// The hardened loading (no link, plain generation names, sequence range, size cap)
/// is ported from AlphaReplica's `MHLHistory.load` (GPL-3, like FilmCan), made
/// stricter: every generation must match the C4 its chain records, the numbering
/// must run 1…N, and the bytes checked are the bytes later written.
struct CardHistory: Equatable, Sendable {
    struct Generation: Equatable, Sendable {
        let seq: Int
        let fileName: String
        let data: Data
        let c4: String
    }

    enum Load: Equatable, Sendable {
        /// No history at the root (no `ascmhl/`, or an empty chain).
        case none
        case loaded(CardHistory)
        /// A history that is there but cannot be trusted; the reason, for the operator.
        case refused(String)
    }

    static let folderName = "ascmhl"
    static let chainFileName = "ascmhl_chain.xml"
    /// Generation numbers ascmhl writes on four digits; anything outside is not a real history.
    static let sequenceRange = 1..<100_000
    nonisolated(unsafe) static var maxGenerationBytes: Int = 128 << 20
    static let maxChainBytes = 4 << 20
    static let maxTotalBytes = 512 << 20

    /// Oldest first, numbered 1…N.
    let generations: [Generation]
    /// Every file path the history lists.
    let listedPaths: Set<String>
    /// The newest xxh128 the history records for each path.
    let xxh128ByPath: [String: String]
    /// Paths listed only with another algorithm (md5, xxh64…): FilmCan hashes xxh128
    /// only, so it cannot check them.
    let uncheckablePaths: [String]

    var refs: [ASCMHLChain.Ref] { generations.map { .init(seq: $0.seq, path: $0.fileName, c4: $0.c4) } }
    var maxSequence: Int { generations.last?.seq ?? 0 }

    static func folder(sourceRoot: URL) -> URL { sourceRoot.appendingPathComponent(folderName) }

    /// Names of the `.mhl` files in the root's own `ascmhl/` (a real folder only).
    /// Whatever their state, a destination generation of the same name came from the
    /// card: it is never proof for resume.
    static func generationNames(sourceRoot: URL) -> Set<String> {
        let dir = folder(sourceRoot: sourceRoot)
        guard kind(dir) == S_IFDIR,
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        return Set(names.filter { $0.lowercased().hasSuffix(".mhl") })
    }

    static func load(sourceRoot: URL) -> Load {
        let dir = folder(sourceRoot: sourceRoot)
        guard let dirKind = kind(dir) else { return .none }
        if dirKind == S_IFLNK { return .refused("its ascmhl folder is a link") }
        guard dirKind == S_IFDIR else { return .none }
        let chainURL = dir.appendingPathComponent(chainFileName)
        guard let chainKind = kind(chainURL) else {
            return generationNames(sourceRoot: sourceRoot).isEmpty
                ? .none : .refused("it has hash lists but no \(chainFileName)")
        }
        guard chainKind == S_IFREG else { return .refused("its \(chainFileName) is not a plain file") }
        guard let chainData = readCapped(chainURL, max: maxChainBytes),
              let refs = ASCMHLChain.parse(data: chainData, strict: true) else {
            return .refused("its \(chainFileName) cannot be read")
        }
        guard !refs.isEmpty else { return .none }
        guard refs.allSatisfy({ sequenceRange.contains($0.seq) }) else {
            return .refused("a generation number is out of range")
        }
        guard refs.map(\.seq) == Array(1...refs.count) else {
            return .refused("its generations are not numbered 1 to \(refs.count)")
        }

        var generations: [Generation] = []
        var listed = Set<String>()
        var xxh128: [String: String] = [:]
        var total = 0
        for ref in refs {
            guard isPlainGenerationName(ref.path), sequence(inName: ref.path) == ref.seq else {
                return .refused("generation \(ref.seq) is not a hash list file inside ascmhl")
            }
            let url = dir.appendingPathComponent(ref.path)
            guard kind(url) == S_IFREG else {
                return .refused("generation \(ref.seq) is missing or is not a plain file")
            }
            guard let data = readCapped(url, max: maxGenerationBytes) else {
                return .refused("generation \(ref.seq) cannot be read or is too large")
            }
            total += data.count
            guard total <= maxTotalBytes else { return .refused("the history is too large") }
            guard C4Hash.id(of: data) == ref.c4 else {
                return .refused("generation \(ref.seq) does not match the C4 its chain records")
            }
            guard let entries = try? ASCMHLReader.read(data: data) else {
                return .refused("generation \(ref.seq) cannot be read")
            }
            for e in entries {
                guard isSafeRelativePath(e.relPath) else {
                    return .refused("generation \(ref.seq) lists a path outside the card")
                }
                listed.insert(e.relPath)
                if e.algorithm == MHLEntry.xxh128 { xxh128[e.relPath] = e.hash }
            }
            generations.append(Generation(seq: ref.seq, fileName: ref.path, data: data, c4: ref.c4))
        }
        return .loaded(CardHistory(
            generations: generations, listedPaths: listed, xxh128ByPath: xxh128,
            uncheckablePaths: listed.subtracting(xxh128.keys).sorted()))
    }

    // MARK: - Checks

    /// What `url` itself is (S_IFREG, S_IFDIR, S_IFLNK…), without following a link.
    static func kind(_ url: URL) -> mode_t? {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return nil }
        return st.st_mode & S_IFMT
    }

    /// "0003_A012_2026-12-01_101500Z.mhl": one name, no folder, no control character.
    static func isPlainGenerationName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("\\") && name != "." && name != ".."
            && !name.hasPrefix(".") && name.lowercased().hasSuffix(".mhl")
            && !name.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    }

    /// The leading NNNN of a generation file name (as `ASCMHLChain.manifestFilesOnDisk`).
    static func sequence(inName name: String) -> Int? {
        guard let underscore = name.firstIndex(of: "_") else { return nil }
        return Int(name[..<underscore])
    }

    /// A path below the card root: relative, no empty, "." or ".." part, no control
    /// character, and not inside the history itself.
    static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"),
              !path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return false }
        return parts.first?.lowercased() != folderName
    }

    /// The file's bytes, or nil when it is larger than `max` or cannot be read.
    private static func readCapped(_ url: URL, max: Int) -> Data? {
        var st = stat()
        guard lstat(url.path, &st) == 0, st.st_size <= off_t(max) else { return nil }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: max + 1), data.count <= max else {
            return (st.st_size == 0) ? Data() : nil
        }
        return data
    }
}

/// A card history one destination roll continues when its generation is sealed.
/// Built only when every plan-time check passed (layout 1:1, every listed file in the
/// plan, every listed file checkable, the destination's own history compatible).
struct CardHistoryImport: Sendable {
    let history: CardHistory
    /// The destination chain already holds every card generation (an earlier run
    /// continued it): nothing to write, only the checks.
    let alreadyImported: Bool
}
