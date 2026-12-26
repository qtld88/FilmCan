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
    static let refusedCopyFolderName = "card-ascmhl-refused"
    static let chainFileName = "ascmhl_chain.xml"
    /// Generation numbers ascmhl writes on four digits; anything outside is not a real history.
    static let sequenceRange = 1..<100_000

    /// Size caps on what is read from the card.
    struct Limits: Sendable {
        var generationBytes = 128 << 20
        var chainBytes = 4 << 20
        var totalBytes = 512 << 20
        static let standard = Limits()
    }

    /// Oldest first, numbered 1…N.
    let generations: [Generation]
    /// Every file path the history lists.
    let listedPaths: Set<String>
    /// The newest xxh128 the history records for each path.
    let xxh128ByPath: [String: String]
    /// Paths listed only with another algorithm (md5, xxh64…): FilmCan hashes xxh128
    /// only, so it cannot check them.
    let uncheckablePaths: [String]

    /// Paths whose newest xxh128 entry is marked "failed": altered before this backup.
    var failedPaths: Set<String> = []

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

    static func load(sourceRoot: URL, limits: Limits = .standard) -> Load {
        let dir = folder(sourceRoot: sourceRoot)
        guard let dirKind = kind(dir) else { return .none }
        if dirKind == S_IFLNK { return .refused(L("its ascmhl folder is a link")) }
        guard dirKind == S_IFDIR else { return .none }
        // Every read goes through this descriptor: a file swapped for a link after
        // the checks is never followed.
        let dirFD = open(dir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else { return .refused(L("its ascmhl folder cannot be opened")) }
        defer { close(dirFD) }
        let chainData: Data
        switch readPlain(chainFileName, in: dirFD, max: limits.chainBytes) {
        case .missing:
            return generationNames(sourceRoot: sourceRoot).isEmpty
                ? .none : .refused(LF("it has hash lists but no %@", String(describing: chainFileName)))
        case .notPlain: return .refused(LF("its %@ is not a plain file", String(describing: chainFileName)))
        case .unreadable: return .refused(LF("its %@ cannot be read", String(describing: chainFileName)))
        case .data(let data): chainData = data
        }
        guard let refs = ASCMHLChain.parse(data: chainData, strict: true) else {
            return .refused(LF("its %@ cannot be read", String(describing: chainFileName)))
        }
        guard !refs.isEmpty else { return .none }
        guard refs.allSatisfy({ sequenceRange.contains($0.seq) }) else {
            return .refused(L("a generation number is out of range"))
        }
        guard refs.map(\.seq) == Array(1...refs.count) else {
            return .refused(LF("its generations are not numbered 1 to %@", String(describing: refs.count)))
        }

        var generations: [Generation] = []
        var listed = Set<String>()
        var xxh128: [String: String] = [:]
        var failed = Set<String>()
        var total = 0
        for ref in refs {
            guard isPlainGenerationName(ref.path), sequence(inName: ref.path) == ref.seq else {
                return .refused(LF("generation %@ is not a hash list file inside ascmhl", String(describing: ref.seq)))
            }
            let data: Data
            switch readPlain(ref.path, in: dirFD, max: limits.generationBytes) {
            case .missing, .notPlain: return .refused(LF("generation %@ is missing or is not a plain file", String(describing: ref.seq)))
            case .unreadable: return .refused(LF("generation %@ cannot be read or is too large", String(describing: ref.seq)))
            case .data(let d): data = d
            }
            total += data.count
            guard total <= limits.totalBytes else { return .refused(L("the history is too large")) }
            guard C4Hash.id(of: data) == ref.c4 else {
                return .refused(LF("generation %@ does not match the C4 its chain records", String(describing: ref.seq)))
            }
            guard let entries = try? ASCMHLReader.read(data: data) else {
                return .refused(LF("generation %@ cannot be read", String(describing: ref.seq)))
            }
            for e in entries {
                guard isSafeRelativePath(e.relPath) else {
                    return .refused(LF("generation %@ lists a path outside the card", String(describing: ref.seq)))
                }
                listed.insert(e.relPath)
                guard e.algorithm == MHLEntry.xxh128 else { continue }
                xxh128[e.relPath] = e.hash
                if e.action?.lowercased() == "failed" { failed.insert(e.relPath) } else { failed.remove(e.relPath) }
            }
            generations.append(Generation(seq: ref.seq, fileName: ref.path, data: data, c4: ref.c4))
        }
        return .loaded(CardHistory(
            generations: generations, listedPaths: listed, xxh128ByPath: xxh128,
            uncheckablePaths: listed.subtracting(xxh128.keys).sorted(), failedPaths: failed))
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

    private enum Read { case data(Data), missing, notPlain, unreadable }

    /// `name` inside the open folder `dirFD`, never through a link, checked on the
    /// descriptor itself (a plain file of at most `max` bytes). Non-blocking open:
    /// a FIFO is refused, not waited on.
    private static func readPlain(_ name: String, in dirFD: Int32, max: Int) -> Read {
        let fd = openat(dirFD, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            switch errno {
            case ENOENT: return .missing
            case ELOOP: return .notPlain
            default: return .unreadable
            }
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var st = stat()
        guard fstat(fd, &st) == 0 else { return .unreadable }
        guard st.st_mode & S_IFMT == S_IFREG else { return .notPlain }
        guard st.st_size <= off_t(max) else { return .unreadable }
        guard st.st_size > 0 else { return .data(Data()) }
        guard let data = try? handle.read(upToCount: max + 1), data.count <= max else { return .unreadable }
        return .data(data)
    }

    /// Up to five paths, for a message.
    static func shortList(_ paths: [String]) -> String {
        paths.prefix(5).joined(separator: listSeparator) + (paths.count > 5 ? ", …" : "")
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

/// Why a card's history was not continued at one destination, found at seal.
struct CardHistoryProblem: Equatable, Sendable {
    let reason: String
    /// An earlier run already continued it there (its generations stay in the chain).
    let alreadyContinued: Bool
    /// The card records another checksum than FilmCan read for a file it lists.
    var disagrees = false
}

/// `<roll>/.filmcan/card-history.json`: how far the card history a destination roll
/// continued goes. The generations it brought in are no proof for FilmCan (it never
/// compared those hashes), whatever tool wrote them; this keeps knowing it after the
/// card's own ascmhl/ is gone and when FilmCan's own newest generation is damaged.
enum CardHistoryMarker {
    struct Body: Codable, Equatable {
        var importedThrough: Int
        var generations: [String]
    }

    static func url(ascmhlDir: URL) -> URL {
        ascmhlDir.deletingLastPathComponent()
            .appendingPathComponent(FilmCanPaths.hidden, isDirectory: true)
            .appendingPathComponent("card-history.json")
    }

    /// The highest imported generation number; 0 without a marker. A marker that
    /// cannot be read proves nothing either way, so nothing is proof (Int.max).
    static func importedThrough(ascmhlDir: URL) -> Int {
        let file = url(ascmhlDir: ascmhlDir)
        guard FileManager.default.fileExists(atPath: file.path) else { return 0 }
        guard let data = try? Data(contentsOf: file),
              let body = try? JSONDecoder().decode(Body.self, from: data) else { return Int.max }
        return body.importedThrough
    }

    /// Records `history` as continued (keeping any higher number already recorded).
    /// Returns whether the marker was created by this call.
    @discardableResult
    static func record(_ history: CardHistory, ascmhlDir: URL) throws -> Bool {
        let file = url(ascmhlDir: ascmhlDir)
        let existed = FileManager.default.fileExists(atPath: file.path)
        var body = Body(importedThrough: history.maxSequence, generations: history.generations.map(\.fileName))
        if existed {
            let old = try JSONDecoder().decode(Body.self, from: Data(contentsOf: file))
            guard old.importedThrough < history.maxSequence else { return false }
            body.generations = Array(Set(old.generations).union(body.generations)).sorted()
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(body).write(to: file, options: .atomic)
        return !existed
    }

    static func remove(ascmhlDir: URL) {
        try? FileManager.default.removeItem(at: url(ascmhlDir: ascmhlDir))
    }
}

/// A card history that was not continued is still kept: copied as it is under the
/// roll's `.filmcan/` (out of the roll's hash list, never loaded as its history,
/// skipped by the report and by a later backup of this drive).
enum RefusedCardHistory {
    /// The card's `ascmhl/` as read once: kept at every destination that refused it.
    struct Snapshot: Equatable, Sendable {
        /// Relative path → byte count, as listed before reading.
        let sizes: [String: Int]
        /// Relative path → bytes.
        let files: [String: Data]
    }

    /// Reads `<sourceRoot>/ascmhl` once. Folders and plain files only: links are left
    /// out. Nil when the root has no real `ascmhl/` folder. The total size is checked
    /// on the listing, before any file is read.
    static func snapshot(sourceRoot: URL,
                         maxBytes: Int = CardHistory.Limits.standard.totalBytes) throws -> Snapshot? {
        let src = CardHistory.folder(sourceRoot: sourceRoot)
        guard let type = try? FileManager.default.attributesOfItem(atPath: src.path)[.type] as? FileAttributeType,
              type == .typeDirectory else { return nil }
        let sizes = try listing(src, maxBytes: maxBytes)
        return Snapshot(sizes: sizes, files: try read(src, sizes: sizes))
    }

    /// Copies `<sourceRoot>/ascmhl` into `<rollFolder>/.filmcan/card-ascmhl-refused`.
    /// Nil when the root has no real `ascmhl/` folder. See `keep(_:rollFolder:now:)`.
    static func keep(sourceRoot: URL, rollFolder: URL, now: Date = Date(),
                     maxBytes: Int = CardHistory.Limits.standard.totalBytes) throws -> URL? {
        guard let snap = try snapshot(sourceRoot: sourceRoot, maxBytes: maxBytes) else { return nil }
        return try keep(snap, rollFolder: rollFolder, now: now)
    }

    /// Writes a snapshot into `<rollFolder>/.filmcan/card-ascmhl-refused`. An identical
    /// earlier copy is reused (listing compared first, bytes only when it matches);
    /// another folder of that name is never overwritten (the copy gets `-<UTC stamp>`).
    static func keep(_ snap: Snapshot, rollFolder: URL, now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        let total = snap.sizes.values.reduce(0, +)
        let parent = rollFolder.appendingPathComponent(FilmCanPaths.hidden, isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let base = CardHistory.refusedCopyFolderName
        let existing = ((try? fm.contentsOfDirectory(atPath: parent.path)) ?? [])
            .filter { $0 == base || $0.hasPrefix(base + "-") }.sorted()
        for name in existing {
            let dir = parent.appendingPathComponent(name)
            guard let sizes = try? listing(dir, maxBytes: total), sizes == snap.sizes else { continue }
            if (try? read(dir, sizes: sizes)) == snap.files { return dir }
        }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "UTC")
        df.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        var name = base
        var n = 1
        while fm.fileExists(atPath: parent.appendingPathComponent(name).path) {
            name = "\(base)-\(df.string(from: now))" + (n > 1 ? "-\(n)" : "")
            n += 1
        }
        let temp = parent.appendingPathComponent(".\(base).partial-\(UUID().uuidString)")
        do {
            for (rel, data) in snap.files {
                let url = temp.appendingPathComponent(rel)
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url)
            }
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            let target = parent.appendingPathComponent(name)
            try fm.moveItem(at: temp, to: target)
            return target
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
    }

    /// Relative path → byte count of every plain file under `dir` (links never
    /// followed), without reading any. Throws `fileReadTooLarge` past `maxBytes`.
    private static func listing(_ dir: URL, maxBytes: Int) throws -> [String: Int] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: keys,
                                                      options: []) else { return [:] }
        let depth = dir.standardizedFileURL.pathComponents.count
        var out: [String: Int] = [:]
        var total = 0
        for case let url as URL in en {
            let v = try url.resourceValues(forKeys: Set(keys))
            if v.isSymbolicLink == true { continue }
            guard v.isRegularFile == true else { continue }
            let size = v.fileSize ?? 0
            total += size
            guard total <= maxBytes else { throw CocoaError(.fileReadTooLarge) }
            out[url.standardizedFileURL.pathComponents.dropFirst(depth).joined(separator: "/")] = size
        }
        return out
    }

    /// The bytes of a listing. A file whose size moved since it was listed fails the
    /// read, so the size check stays true.
    private static func read(_ dir: URL, sizes: [String: Int]) throws -> [String: Data] {
        var out: [String: Data] = [:]
        for (rel, size) in sizes {
            let data = try Data(contentsOf: dir.appendingPathComponent(rel))
            guard data.count == size else { throw CocoaError(.fileReadCorruptFile) }
            out[rel] = data
        }
        return out
    }

    static func notKeptNote(root: String, error: Swift.Error) -> String {
        LF("%@: the card's ascmhl folder could not be kept at this destination (%@). It is still on the card.",
           (root as NSString).lastPathComponent, error.localizedDescription)
    }

    static func note(root: String, kept: URL, rollFolder: URL) -> String {
        let rel = kept.path.hasPrefix(rollFolder.path + "/")
            ? String(kept.path.dropFirst(rollFolder.path.count + 1)) : kept.path
        return LF("%@: the card's ascmhl folder was kept as it is in %@ (not part of the roll's hash list).",
                  (root as NSString).lastPathComponent, "\(rollFolder.lastPathComponent)/\(rel)")
    }
}

/// Why a card's history is not continued at one destination roll.
struct CardHistoryRefusal: Error, Equatable { let reason: String }

/// Whether a destination roll continues a card's history, and what the operator reads
/// when it does not.
enum CardHistoryPlanner {
    /// What the operator reads when a root's own history is not continued.
    static func note(root: String, reason: String) -> String {
        LF("%@: the card's own ASC MHL history (its ascmhl folder) was not continued: %@. Its media was backed up and verified as usual; the destination's history starts with FilmCan's own hash list.",
           (root as NSString).lastPathComponent, reason)
    }

    /// For a history that is not continued: the seal, which says it otherwise, never reads it.
    static func failedClipsAlarm(root: String, history: CardHistory) -> [String] {
        guard !history.failedPaths.isEmpty else { return [] }
        return [LF("%@: the card's own ASC MHL history says that %@ file(s) had already changed when the card was last checked: %@.",
                   (root as NSString).lastPathComponent, String(describing: history.failedPaths.count),
                   CardHistory.shortList(history.failedPaths.sorted()))]
    }

    /// Whether one destination roll can continue a card's history, checked before any
    /// writer exists (so its generation number follows the card's): ASC MHL output, a
    /// roll folder that mirrors the card 1:1, every listed file planned and checkable,
    /// and a destination history that is empty or already continues this one.
    static func importPlan(
        history: CardHistory, ascmhlDir: URL, style: HashListStyle,
        isOneToOne: Bool, plannedRelPaths: Set<String>
    ) -> Result<CardHistoryImport, CardHistoryRefusal> {
        func refuse(_ s: String) -> Result<CardHistoryImport, CardHistoryRefusal> { .failure(.init(reason: s)) }
        let list = CardHistory.shortList
        guard style == .ascMHL else { return refuse(L("this backup writes the simple hidden hash list, not ASC MHL")) }
        guard isOneToOne else {
            return refuse(L("the folder layout does not keep the card's folders as they are under the roll folder (for example, \"Copy folder contents only\" is on)"))
        }
        guard history.uncheckablePaths.isEmpty else {
            return refuse(LF("it records no xxh128 checksum, only another type FilmCan does not compute, for %@ file(s): %@",
                             String(describing: history.uncheckablePaths.count), list(history.uncheckablePaths)))
        }
        let absent = history.listedPaths.subtracting(plannedRelPaths).sorted()
        guard absent.isEmpty else {
            return refuse(LF("%@ file(s) it lists are not part of this backup (left out or no longer on the card): %@",
                             String(describing: absent.count), list(absent)))
        }
        let existing: [ASCMHLChain.Ref]
        do { existing = try ASCMHLChain.readStrict(ascmhlDir: ascmhlDir) } catch {
            return refuse(L("the destination's own hash list chain cannot be read"))
        }
        if !existing.isEmpty {
            guard Set(history.refs).isSubset(of: Set(existing)) else {
                return refuse(L("the destination roll already has its own ASC MHL history"))
            }
            return .success(CardHistoryImport(history: history, alreadyImported: true))
        }
        // No chain yet: only FilmCan partials the next generation supersedes, or the
        // card's own generations (same name, same bytes), may already be there.
        let superseded = Set(ASCMHLChain.planGeneration(ascmhlDir: ascmhlDir).superseded.map(\.lastPathComponent))
        let cardC4 = Dictionary(history.generations.map { ($0.fileName, $0.c4) }, uniquingKeysWith: { a, _ in a })
        for file in ASCMHLChain.manifestFilesOnDisk(ascmhlDir: ascmhlDir) {
            let name = file.url.lastPathComponent
            if superseded.contains(name) { continue }
            if let c4 = cardC4[name], let data = try? Data(contentsOf: file.url), C4Hash.id(of: data) == c4 { continue }
            return refuse(L("the destination's ascmhl folder already holds other hash lists"))
        }
        return .success(CardHistoryImport(history: history, alreadyImported: false))
    }

    /// A disagreement found at seal. Already continued here by an earlier backup, the
    /// card's generations stay in the destination's chain: say so.
    static func note(root: String, problem: CardHistoryProblem) -> String {
        guard problem.alreadyContinued else { return note(root: root, reason: problem.reason) }
        return LF("%@: the card's own ASC MHL history was already continued at this destination by an earlier backup, but this backup does not agree with it: %@. Its media was backed up and verified as usual; this backup's hash list follows the earlier ones.",
                  (root as NSString).lastPathComponent, problem.reason)
    }
}
