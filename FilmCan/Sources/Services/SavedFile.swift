import Foundation

/// Reads one of FilmCan's own files, or the save before it (`.bak`) when it is damaged.
enum SavedFile {
    struct Reading<Value> {
        var value: Value?
        /// What to tell the user; nil when the file was fine or there was none.
        var notice: String?
    }

    /// The damaged file is kept beside, under another name. `what`: the file for the user.
    static func read<Value: Decodable>(_ type: Value.Type, at url: URL, what: String,
                                       decoder: JSONDecoder) -> Reading<Value> {
        let fm = FileManager.default
        func decoded(_ url: URL) -> Value? {
            (try? Data(contentsOf: url)).flatMap { try? decoder.decode(type, from: $0) }
        }
        let damaged = fm.fileExists(atPath: url.path)
        if damaged, let value = decoded(url) { return Reading(value: value) }
        let earlier = decoded(url.appendingPathExtension("bak"))
        guard damaged else { return Reading(value: earlier) }
        let aside = setAside(url)
        DebugLog.warn("\(url.lastPathComponent) unreadable, kept as \(aside); previous save \(earlier == nil ? "missing" : "used")")
        return Reading(value: earlier, notice: earlier == nil
            ? LF("%@ could not be read and will start again empty. The damaged file is kept as %@ in ~/Library/Application Support/FilmCan.", what, aside)
            : restoredNotice(what))
    }

    static func restoredNotice(_ what: String) -> String {
        LF("%@ could not be read. FilmCan went back to the save before: the last change may be missing.", what)
    }

    static func notSavedNotice(_ what: String, _ error: Error) -> String {
        LF("%@ could not be saved: %@", what, error.localizedDescription)
    }

    /// Another name than `ConfigurationStorage`'s own quarantine when the previous save is good.
    @discardableResult
    static func setAside(_ url: URL, as word: String = "corrupt") -> String {
        let base = url.lastPathComponent + ".\(word)-\(Int(Date().timeIntervalSince1970))"
        let folder = url.deletingLastPathComponent()
        var name = base
        var n = 2
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) {
            name = "\(base)-\(n)"
            n += 1
        }
        try? FileManager.default.moveItem(at: url, to: folder.appendingPathComponent(name))
        return name
    }

    /// The file as it was stays beside as `.bak`.
    static func write(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: url.path) {
            let bak = url.appendingPathExtension("bak")
            try? fm.removeItem(at: bak)
            try? fm.copyItem(at: url, to: bak)
        }
        try data.write(to: url, options: .atomic)
    }
}
