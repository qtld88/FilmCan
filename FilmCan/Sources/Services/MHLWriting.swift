import Foundation

/// One file's manifest entry, shared by the ASC MHL and the simple hidden writers.
struct MHLEntry: Sendable {
    let relPath: String
    var size: Int64
    let hash: String
    let mtime: Int64?
    /// Hash element the value belongs to ("xxh128", "md5", …). FilmCan only hashes
    /// xxh128; another algorithm comes from a carried entry of another tool.
    var algorithm: String = MHLEntry.xxh128
    /// For an entry carried from an earlier generation: the `hashdate` and `action`
    /// it was recorded with (nil = absent there). A fresh entry leaves both nil and
    /// the ASC writer stamps it `original` with this generation's date.
    var hashDate: String? = nil
    var action: String? = nil
    /// True when the entry comes from an earlier manifest rather than this run.
    var isCarried: Bool = false

    static let xxh128 = "xxh128"

    /// XML 1.0 has no way to write these characters, escaped or not.
    private static func isForbidden(_ c: Unicode.Scalar) -> Bool {
        (c.value < 0x20 && c != "\t" && c != "\n" && c != "\r") || c.value == 0xFFFE || c.value == 0xFFFF
    }

    static func canBeListed(_ name: String) -> Bool { !name.unicodeScalars.contains(where: isForbidden) }

    /// The name with a visible mark in place of each such character.
    static func printable(_ name: String) -> String {
        String(String.UnicodeScalarView(name.unicodeScalars.map { isForbidden($0) ? "\u{FFFD}" : $0 }))
    }
}

/// When a growing hash list is due for a save: at the first entry, then at most once per
/// interval, counted from the end of the last save.
struct MHLSavePace: Sendable {
    let interval: TimeInterval
    /// Monotonic: a clock change must neither block the saves nor cause one per file.
    let now: @Sendable () -> TimeInterval
    private var lastSave: TimeInterval?

    init(interval: TimeInterval, now: @escaping @Sendable () -> TimeInterval) {
        self.interval = interval
        self.now = now
    }

    var isDue: Bool { lastSave.map { now() - $0 >= interval } ?? true }
    mutating func saved() { lastSave = now() }
}

/// Common interface for hash-list writers so the fan-out engine can target either
/// the ASC MHL format (Netflix-ready: visible `ascmhl/` + generation chain) or a
/// lightweight hidden `.filmcan/hashlists/<roll>.mhl`. Both implementors are actors.
protocol MHLWriting: Actor {
    /// Absolute path of the manifest this writer produces (for history / DestResult).
    nonisolated var manifestPath: String { get }
    func seed(_ existing: [MHLEntry])
    func append(relPath: String, size: Int64, hash: String, mtime: Int64?) async throws
    /// Drops a seeded entry: the file was written again and nobody checked the new copy.
    func forget(relPath: String)
    func flush() throws
    func seal() async throws
    func finalizeAsPartial(reason: String) async throws
    func cancel()
}
