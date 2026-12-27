import Foundation

/// Keeps a copy of every backup report on this Mac, so it can be read with the
/// drives unplugged: `<base>/<film>/<day>/<drive>/` holding the PDF (with its CSV
/// and JSON) and the checksum list of each roll. Local file copies only; no network.
///
/// App-wide preference, on by default. It only acts when a film writes a PDF report.
enum ReportArchive {
    enum DefaultsKey {
        static let enabled = "reportArchiveEnabled"
        /// Empty or absent = `defaultBaseURL()`.
        static let folder = "reportArchiveFolder"
        /// What went wrong with the reports of the last run, with its date. Empty = nothing.
        static let lastProblem = "reportLastProblem"
    }

    static let defaultFolderName = "FilmCan Reports"

    // MARK: - Preferences

    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: DefaultsKey.enabled) as? Bool ?? true
    }

    static func defaultBaseURL(home: URL = AppFolders.home) -> URL {
        home.appendingPathComponent("Documents").appendingPathComponent(defaultFolderName)
    }

    static func baseURL(defaults: UserDefaults = .standard,
                        home: URL = AppFolders.home) -> URL {
        let custom = (defaults.string(forKey: DefaultsKey.folder) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? defaultBaseURL(home: home) : URL(fileURLWithPath: custom)
    }

    // MARK: - Layout (pure)

    /// A single folder name: no path separators, no leading dot, never empty.
    static func safeName(_ raw: String, fallback: String) -> String {
        var name = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? fallback : name
    }

    /// The film's shoot day when it has one, else the run's calendar date (`2026-11-11`).
    static func dayFolderName(day: String, date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let dated = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return safeName(day, fallback: dated)
    }

    static func folder(base: URL, film: String, day: String, date: Date, drive: String,
                       calendar: Calendar = .current) -> URL {
        base.appendingPathComponent(safeName(film, fallback: "Untitled"))
            .appendingPathComponent(dayFolderName(day: day, date: date, calendar: calendar))
            .appendingPathComponent(safeName(drive, fallback: "Drive"))
    }

    /// Checksum-list copies are prefixed with the roll, unless the name already carries it.
    static func hashListFileName(roll: String, original: String) -> String {
        let safeRoll = safeName(roll, fallback: "roll")
        return original.contains(safeRoll) ? original : "\(safeRoll)_\(original)"
    }

    // MARK: - What to copy

    /// The checksum list of each roll this destination result wrote: the latest ASC MHL
    /// generation on disk, else the simple hidden list. Sorted by roll name.
    /// `style` is the film's current style: it decides which list is looked for first, so an
    /// old list of the other style left in the roll is not picked over the current one.
    static func hashLists(for result: TransferResult,
                          style: HashListStyle = .ascMHL) -> [(roll: String, url: URL)] {
        guard let dest = result.destinationResults.first else { return [] }
        var out: [(roll: String, url: URL)] = []
        for (rootPath, rollFolder) in dest.plannedRollFolders.merging(dest.rollFolders, uniquingKeysWith: { $1 }) {
            // A shared folder ("contents only") does not carry the card's name.
            let roll = ((dest.flatRollFiles[rootPath] == nil ? rollFolder : rootPath) as NSString).lastPathComponent
            if let url = hashList(rollName: roll, rollFolder: rollFolder,
                                  destinationPath: dest.destinationPath, style: style) {
                out.append((roll, url))
            }
        }
        return out.sorted { $0.roll < $1.roll }
    }

    /// The checksum list of one roll: see `hashLists(for:style:)`. Nil when there is none.
    static func hashList(rollName: String, rollFolder: String, destinationPath: String,
                         style: HashListStyle) -> URL? {
        let ascDir = FanOutCopier.ascMHLDir(rollFolder: rollFolder)
        let asc = ASCMHLChain.latestManifestFileName(ascmhlDir: ascDir)
            .map { ascDir.appendingPathComponent($0) }
        let simple = [rollFolder, destinationPath]
            .map { SimpleMHLWriter.listURL(destRoot: destinationPath, rollFolder: $0, rollName: rollName) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
        return style == .ascMHL ? (asc ?? simple) : (simple ?? asc)
    }

    static func driveName(for result: TransferResult) -> String {
        let path = result.destinationResults.first?.destinationPath ?? result.destination
        let volume = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeNameKey]).volumeName
        if let volume, !volume.isEmpty, FileManager.default.fileExists(atPath: path) { return volume }
        return (path as NSString).lastPathComponent
    }

    // MARK: - Copy

    struct Outcome {
        var written: [URL] = []
        /// What to tell the user when something was not copied.
        var problem: String?
    }

    private static let lock = NSLock()

    /// Copies the PDF and the checksum lists into `folder`. Another report or list of the same
    /// name stays: the new one gets a number, the same one for the PDF, its CSV and its JSON.
    /// Never throws: a file that cannot be copied is skipped, logged and named in `problem`.
    @discardableResult
    static func copy(pdfPath: String?, hashLists: [(roll: String, url: URL)], into folder: URL,
                     fileManager fm: FileManager = .default) -> Outcome {
        func isFree(_ source: URL, _ name: String) -> Bool {
            let target = folder.appendingPathComponent(name).path
            return !fm.fileExists(atPath: target) || fm.contentsEqual(atPath: target, andPath: source.path)
        }
        /// "A001.pdf", then "A001 2.pdf", …
        func numbered(_ sources: [(source: URL, name: String)]) -> [(source: URL, name: String)] {
            let choices = (1...999).lazy.map { n in
                sources.map { item -> (source: URL, name: String) in
                    let name = item.name as NSString
                    return n == 1 ? item : (item.source, "\(name.deletingPathExtension) \(n).\(name.pathExtension)")
                }
            }
            return choices.first { $0.allSatisfy { isFree($0.source, $0.name) } } ?? sources
        }
        var items: [(source: URL, name: String)] = []
        if let pdfPath, fm.fileExists(atPath: pdfPath) {
            let url = URL(fileURLWithPath: pdfPath)
            items.append((url, url.lastPathComponent))
            // The CSV and JSON written next to it, when they are there.
            for companion in BackupReportWriter.companionURLs(forPDF: url) where fm.fileExists(atPath: companion.path) {
                items.append((companion, companion.lastPathComponent))
            }
            items = numbered(items)
        }
        for list in hashLists where fm.fileExists(atPath: list.url.path) {
            items += numbered([(list.url, hashListFileName(roll: list.roll, original: list.url.lastPathComponent))])
        }
        var out = Outcome()
        guard !items.isEmpty else { return out }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            DebugLog.warn("Report copy: cannot create \(folder.path): \(error.localizedDescription)")
            out.problem = LF("No copy of the report on this Mac: %@ cannot be written.", String(describing: folder.path))
            return out
        }
        for item in items {
            let target = folder.appendingPathComponent(item.name)
            let temp = folder.appendingPathComponent(".\(item.name).\(UUID().uuidString).tmp")
            do {
                try fm.copyItem(at: item.source, to: temp)
                if fm.fileExists(atPath: target.path) {
                    _ = try fm.replaceItemAt(target, withItemAt: temp)
                } else {
                    try fm.moveItem(at: temp, to: target)
                }
                out.written.append(target)
            } catch {
                try? fm.removeItem(at: temp)
                DebugLog.warn("Report copy: \(item.name) not copied: \(error.localizedDescription)")
                out.problem = LF("The copy of the report on this Mac is not complete: %@ could not be written in %@.", String(describing: item.name), String(describing: folder.path))
            }
        }
        return out
    }

    // MARK: - One folder per destination

    private static let ownerAttribute = "com.filmcan.report-destination"

    /// Who a drive folder belongs to: the volume (by id) and the place on it, so a drive
    /// mounted under another name finds its folder again.
    static func destinationID(_ path: String) -> String {
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeUUIDStringKey, .volumeURLKey])
        guard let id = values?.volumeUUIDString, let root = values?.volume?.path else { return path }
        let place = path.hasPrefix(root) ? String(path.dropFirst(root.count)) : path
        return id + ":" + place.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    /// `folder`, or the first of "<drive> (<subfolder>)", "<drive> 2", … that is free or
    /// already belongs to `destination`: two destinations on one drive, or two drives of
    /// the same name, never replace each other's report.
    static func claim(_ folder: URL, for destination: String, fileManager fm: FileManager = .default) throws -> URL {
        let id = destinationID(destination), parent = folder.deletingLastPathComponent()
        let drive = folder.lastPathComponent
        let sub = safeName((destination as NSString).lastPathComponent, fallback: drive)
        var names = [drive] + (sub == drive ? [] : ["\(drive) (\(sub))"])
        names += (2...99).map { "\(drive) \($0)" }
        for name in names {
            let candidate = parent.appendingPathComponent(name)
            if let owner = owner(of: candidate) {
                if owner == id { return candidate }
                continue
            }
            try fm.createDirectory(at: candidate, withIntermediateDirectories: true)
            // A volume without extended attributes: the folder is used as before.
            _ = Array(id.utf8).withUnsafeBytes { setxattr(candidate.path, ownerAttribute, $0.baseAddress, $0.count, 0, 0) }
            return candidate
        }
        return folder
    }

    private static func owner(of folder: URL) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let n = getxattr(folder.path, ownerAttribute, &buffer, buffer.count, 0, 0)
        return n > 0 ? String(decoding: buffer.prefix(n), as: UTF8.self) : nil
    }

    // MARK: - Problems

    /// The folder the user chose is not there (its drive is unplugged, or it was moved).
    /// Nil for the default folder, made on first use.
    static func folderProblem(defaults: UserDefaults = .standard, home: URL = AppFolders.home) -> String? {
        let base = baseURL(defaults: defaults, home: home)
        guard base.path != defaultBaseURL(home: home).path,
              !FileManager.default.fileExists(atPath: base.path) else { return nil }
        return L("Folder not found: reports are not copied to this Mac until it is back.")
    }

    static func setLastProblem(_ problem: String?, now: Date = Date(), defaults: UserDefaults = .standard) {
        let dated = problem.map { "\(DateFormatter.localizedString(from: now, dateStyle: .medium, timeStyle: .short)): \($0)" }
        defaults.set(dated ?? "", forKey: DefaultsKey.lastProblem)
    }

    /// Called after a report was written for one destination result.
    @discardableResult
    static func archive(pdfPath: String?, result: TransferResult, config: BackupConfiguration,
                        defaults: UserDefaults = .standard) -> Outcome {
        guard isEnabled(defaults: defaults) else { return Outcome() }
        let base = baseURL(defaults: defaults)
        let target = folder(base: base, film: config.name, day: config.day,
                            date: result.startTime, drive: driveName(for: result))
        // Two reports written at once never take the same folder or name.
        lock.lock(); defer { lock.unlock() }
        do {
            let own = try claim(target, for: result.destinationResults.first?.destinationPath ?? result.destination)
            return copy(pdfPath: pdfPath, hashLists: hashLists(for: result, style: config.hashListStyle), into: own)
        } catch {
            DebugLog.warn("Report copy: cannot create \(target.path): \(error.localizedDescription)")
            return Outcome(problem: LF("No copy of the report on this Mac: %@ cannot be written.", String(describing: base.path)))
        }
    }
}
