import Foundation

/// Names a run with Verification Off wrote into a roll's manifest without comparing
/// a single hash. The manifest itself carries no such marker (and ASC MHL has no place
/// for one), yet a later Fast/Paranoid run skips every file the manifest lists. It
/// consults this ledger first: a listed file is not trusted — it is re-hashed against
/// the manifest entry, and recopied if that does not match.
///
/// Stored at `<roll folder>/.filmcan/unverified.json`. An Off run writes the
/// `allUnverified` wildcard before its first byte, then the precise list at the end, so
/// a crash in between can only make the next verified run slower, never trust more.
struct UnverifiedLedger: Equatable {
    var allUnverified = false
    var names: Set<String> = []
    /// Copies a data check found different from their list: re-hashed by the next run
    /// whatever its mode, so also with Verification Off.
    var damaged: Set<String> = []

    var isEmpty: Bool { !allUnverified && names.isEmpty && damaged.isEmpty }

    func contains(_ name: String) -> Bool { allUnverified || names.contains(name) || damaged.contains(name) }

    private struct Stored: Codable {
        var schemaVersion: Int
        var allUnverified: Bool
        var names: [String]
        var damaged: [String]?
    }

    static let schemaVersion = 1

    static func url(rollFolder: String) -> URL {
        URL(fileURLWithPath: rollFolder, isDirectory: true)
            .appendingPathComponent(FilmCanPaths.hidden, isDirectory: true)
            .appendingPathComponent("unverified.json")
    }

    /// Missing file: nothing unverified. Unreadable or unknown file: everything is.
    static func load(rollFolder: String) -> UnverifiedLedger {
        let url = url(rollFolder: rollFolder)
        guard FileManager.default.fileExists(atPath: url.path) else { return UnverifiedLedger() }
        guard let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.schemaVersion == schemaVersion
        else { return UnverifiedLedger(allUnverified: true, names: []) }
        return UnverifiedLedger(allUnverified: stored.allUnverified, names: Set(stored.names),
                                damaged: Set(stored.damaged ?? []))
    }

    /// Blocking.
    static func addDamaged(_ names: Set<String>, rollFolder: String) throws {
        var ledger = load(rollFolder: rollFolder)
        ledger.damaged.formUnion(names)
        try save(ledger, rollFolder: rollFolder)
    }

    /// An empty ledger removes the file.
    static func save(_ ledger: UnverifiedLedger, rollFolder: String) throws {
        let url = url(rollFolder: rollFolder)
        if ledger.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let stored = Stored(schemaVersion: schemaVersion,
                            allUnverified: ledger.allUnverified,
                            names: ledger.names.sorted(),
                            damaged: ledger.damaged.isEmpty ? nil : ledger.damaged.sorted())
        try JSONEncoder().encode(stored).write(to: url, options: .atomic)
    }
}

/// Names Fast kept although the card failed its second read: the destination copy
/// matches the hash read during the copy, but the card was read only once. The manifest
/// entry is a normal one, so a later run would skip the file and count it as proven.
/// A verifying run consults this ledger first: a listed file is read again from the
/// card and compared with the manifest hash. A match clears the entry; anything else
/// leaves the file unproven, so the card is never sealed while an entry remains.
///
/// Stored at `<roll folder>/.filmcan/not-reread.json`. An unreadable file lists
/// everything, so the next run reads every skipped file of the roll again.
struct NotRereadLedger: Equatable {
    var all = false
    var names: Set<String> = []

    var isEmpty: Bool { !all && names.isEmpty }

    func contains(_ name: String) -> Bool { all || names.contains(name) }

    private struct Stored: Codable {
        var schemaVersion: Int
        var names: [String]
    }

    static let schemaVersion = 1

    static func url(rollFolder: String) -> URL {
        URL(fileURLWithPath: rollFolder, isDirectory: true)
            .appendingPathComponent(FilmCanPaths.hidden, isDirectory: true)
            .appendingPathComponent("not-reread.json")
    }

    static func load(rollFolder: String) -> NotRereadLedger {
        let url = url(rollFolder: rollFolder)
        guard FileManager.default.fileExists(atPath: url.path) else { return NotRereadLedger() }
        guard let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.schemaVersion == schemaVersion
        else { return NotRereadLedger(all: true, names: []) }
        return NotRereadLedger(all: false, names: Set(stored.names))
    }

    /// Blocking.
    static func add(_ names: Set<String>, rollFolder: String) throws {
        var ledger = load(rollFolder: rollFolder)
        guard !ledger.all, !ledger.names.isSuperset(of: names) else { return }
        ledger.names.formUnion(names)
        try save(ledger, rollFolder: rollFolder)
    }

    /// An empty ledger removes the file. `all` is never written back: the caller
    /// resolves it into names first.
    static func save(_ ledger: NotRereadLedger, rollFolder: String) throws {
        let url = url(rollFolder: rollFolder)
        if ledger.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let stored = Stored(schemaVersion: schemaVersion, names: ledger.names.sorted())
        try JSONEncoder().encode(stored).write(to: url, options: .atomic)
    }
}

/// Names Fast checked against samples of the card, never all of it. The proof stands as Fast
/// gives it: nothing is copied or read again because of this list. A Paranoid run that skips
/// such a file counts it in a warning, since it did not check it the Paranoid way.
///
/// Stored at `<roll folder>/.filmcan/sampled.json`. A roll written before FilmCan kept this
/// list has none, and nothing is said about it.
enum SampledLedger {
    private struct Stored: Codable {
        var schemaVersion: Int
        var names: [String]
    }

    static let schemaVersion = 1

    static func url(rollFolder: String) -> URL {
        URL(fileURLWithPath: rollFolder, isDirectory: true)
            .appendingPathComponent(FilmCanPaths.hidden, isDirectory: true)
            .appendingPathComponent("sampled.json")
    }

    /// Nil: the file is there but cannot be read, so any name may be on it.
    static func load(rollFolder: String) -> Set<String>? {
        let url = url(rollFolder: rollFolder)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        guard let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.schemaVersion == schemaVersion
        else { return nil }
        return Set(stored.names)
    }

    /// Blocking, best effort. No name removes the file.
    static func save(_ names: Set<String>, rollFolder: String) {
        let url = url(rollFolder: rollFolder)
        if names.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Stored(schemaVersion: schemaVersion, names: names.sorted()))
                .write(to: url, options: .atomic)
        } catch {
            DebugLog.warn("Sampled ledger not updated for \(rollFolder): \(error)")
        }
    }
}
