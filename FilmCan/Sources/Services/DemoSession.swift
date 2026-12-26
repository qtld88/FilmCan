import Foundation

/// "Try with made-up cards": a demo movie whose cards and drives are folders on this
/// Mac. The copy is a real one (same engine, same verification); only the media is
/// made up. Everything the demo creates is tied to the demo movie and is removed by
/// `end`: its files, the movie, its history, its catalog rolls, its roll names.
/// Real movies, and files the demo did not make, are never touched.
enum DemoSession {
    static let defaultsKey = "demoConfigId"
    static let movieName = "Demo"
    static let cameraClipCount = 5
    static let soundClipCount = 3
    /// Large enough for the copy to be watched, small enough to be created at once.
    static let defaultClipBytes = 12 * 1024 * 1024

    struct Layout: Equatable {
        let root: URL
        var cameraCard: URL { root.appendingPathComponent("Demo card A001") }
        var soundCard: URL { root.appendingPathComponent("Demo sound S001") }
        var drives: [URL] {
            [root.appendingPathComponent("Demo drive 1"), root.appendingPathComponent("Demo drive 2")]
        }
    }

    static func defaultRoot() -> URL {
        AppFolders.applicationSupport.appendingPathComponent("FilmCan", isDirectory: true)
            .appendingPathComponent("Demo", isDirectory: true)
    }

    // MARK: - Which movie is the demo

    static func demoConfigId(defaults: UserDefaults = .standard) -> UUID? {
        defaults.string(forKey: defaultsKey).flatMap(UUID.init(uuidString:))
    }

    static func isDemo(_ configId: UUID?, defaults: UserDefaults = .standard) -> Bool {
        guard let configId, let demo = demoConfigId(defaults: defaults) else { return false }
        return configId == demo
    }

    /// The demo movie exists (a demo whose movie was deleted by hand is not running).
    @MainActor
    static func isRunning(storage: ConfigurationStorage, defaults: UserDefaults = .standard) -> Bool {
        guard let id = demoConfigId(defaults: defaults) else { return false }
        return storage.configurations.contains { $0.id == id }
    }

    // MARK: - Made-up media

    /// Two made-up cards (random bytes under camera and sound file names) and two
    /// empty drives. The clips are not playable: they are there to be copied.
    static func createFiles(layout: Layout, clipBytes: Int = defaultClipBytes,
                            fileManager fm: FileManager = .default) throws {
        for folder in [layout.cameraCard, layout.soundCard] + layout.drives {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        for index in 1...cameraClipCount {
            let name = String(format: "A001C%03d_DEMO.mov", index)
            try randomData(count: clipBytes).write(to: layout.cameraCard.appendingPathComponent(name))
        }
        for index in 1...soundClipCount {
            let name = String(format: "S001T%02d_DEMO.wav", index)
            try randomData(count: max(1, clipBytes / 6)).write(to: layout.soundCard.appendingPathComponent(name))
        }
    }

    private static func randomData(count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        var data = Data(count: count)
        data.withUnsafeMutableBytes { raw in
            let words = raw.bindMemory(to: UInt64.self)
            for index in words.indices { words[index] = generator.next() }
        }
        return data
    }

    static func makeConfiguration(layout: Layout) -> BackupConfiguration {
        var config = BackupConfiguration.empty
        config.name = movieName
        config.sourcePaths = [layout.cameraCard.path, layout.soundCard.path]
        config.sourceMediaKinds = [layout.soundCard.path: .sound]
        config.destinationPaths = layout.drives.map(\.path)
        // Paranoid: every file is read back from both sides, as on a real shoot.
        config.engineOptions.verificationMode = .paranoid
        return config
    }

    /// Phone and webhook messages stay off for the demo: nobody else should hear of it.
    static func muted(_ settings: NotificationSettings) -> NotificationSettings {
        var out = settings
        out.ntfyEnabled = false
        out.webhookEnabled = false
        return out
    }

    // MARK: - Start / stop

    enum StartError: LocalizedError {
        case demoCopyRunning
        var errorDescription: String? {
            L("The current demo is still copying. Stop that copy first.")
        }
    }

    /// Creates the made-up media and the demo movie, and returns the movie. A previous
    /// demo left behind is removed first.
    @MainActor
    static func start(storage: ConfigurationStorage, catalog: MediaCatalogStore,
                      rollStore: RollNumberingStore, root: URL = defaultRoot(),
                      clipBytes: Int = defaultClipBytes,
                      defaults: UserDefaults = .standard,
                      isCopying: (UUID) -> Bool = { _ in false }) throws -> BackupConfiguration {
        guard stop(storage: storage, catalog: catalog, rollStore: rollStore, root: root,
                   defaults: defaults, isCopying: isCopying) else {
            throw StartError.demoCopyRunning
        }
        let layout = Layout(root: root)
        do {
            try createFiles(layout: layout, clipBytes: clipBytes)
        } catch {
            removeDemoFiles(under: root, records: [])
            throw error
        }
        let config = makeConfiguration(layout: layout)
        defaults.set(config.id.uuidString, forKey: defaultsKey)
        storage.add(config)
        return config
    }

    /// A movie is only treated as the demo when it still looks like one: the demo's
    /// name, and at least one card or drive inside the demo folder (a drive the user
    /// added by hand does not make it a real movie). Anything else that ends
    /// up under the stored id (an imported movie, restored preferences) is left alone.
    static func looksLikeDemo(_ config: BackupConfiguration, root: URL) -> Bool {
        let prefix = root.standardizedFileURL.path + "/"
        let paths = config.sourcePaths + config.destinationPaths
        return config.name == movieName && paths.contains {
            URL(fileURLWithPath: $0).standardizedFileURL.path.hasPrefix(prefix)
        }
    }

    enum StopOutcome: Equatable {
        /// Everything the demo made is gone.
        case stopped
        /// The demo movie is copying: nothing was touched.
        case copyRunning
        /// The demo is gone; these items of its folders are not from it and were kept.
        case keptFiles([URL])
    }

    /// `end`, for a caller that only asks whether the demo could be stopped.
    @MainActor
    @discardableResult
    static func stop(storage: ConfigurationStorage, catalog: MediaCatalogStore,
                     rollStore: RollNumberingStore, root: URL = defaultRoot(),
                     defaults: UserDefaults = .standard,
                     isCopying: (UUID) -> Bool = { _ in false }) -> Bool {
        end(storage: storage, catalog: catalog, rollStore: rollStore, root: root,
            defaults: defaults, isCopying: isCopying) != .copyRunning
    }

    /// Removes everything the demo made. Safe to call when no demo is running.
    /// Does nothing while the demo movie is copying: its cards and drives are being
    /// read and written.
    @MainActor
    static func end(storage: ConfigurationStorage, catalog: MediaCatalogStore,
                    rollStore: RollNumberingStore, root: URL = defaultRoot(),
                    defaults: UserDefaults = .standard,
                    isCopying: (UUID) -> Bool = { _ in false }) -> StopOutcome {
        var records = Set<String>()
        if let id = demoConfigId(defaults: defaults) {
            if isCopying(id) { return .copyRunning }
            let config = storage.configurations.first(where: { $0.id == id })
            if let config, !looksLikeDemo(config, root: root) {
                // Not the demo any more: forget the pointer, touch nothing of that movie.
                defaults.removeObject(forKey: defaultsKey)
            } else {
                let runs = storage.transferHistory.filter { $0.configId == id }
                records = recordPaths(of: runs)
                if !runs.isEmpty {
                    storage.clearHistory(for: id)
                    // Demo runs do not count as backups made with FilmCan.
                    storage.totalTransferCount = max(0, storage.totalTransferCount - runs.filter(\.success).count)
                }
                catalog.forget(configId: id)
                rollStore.remove(configId: id)
                if let config {
                    storage.delete(config)
                }
                if storage.lastUsedConfigId == id {
                    storage.setLastSelectedConfigId(nil)
                }
                defaults.removeObject(forKey: defaultsKey)
            }
        }
        let kept = removeDemoFiles(under: root, records: records)
        return kept.isEmpty ? .stopped : .keptFiles(kept)
    }

    // MARK: - The demo's own files

    /// Logs and reports of the demo's runs, under whatever name the movie gave them.
    private static func recordPaths(of runs: [TransferHistoryEntry]) -> Set<String> {
        var paths = Set<String>()
        for result in runs.flatMap(\.results) {
            let reports = [result.reportPath, result.logFilePath.map(BackupReportWriter.reportPath(forLog:))]
                .compactMap { $0 }
            let companions = reports.flatMap {
                BackupReportWriter.companionURLs(forPDF: URL(fileURLWithPath: $0)).map(\.path)
            }
            for path in reports + companions + [result.logFilePath].compactMap({ $0 }) {
                paths.insert((path as NSString).standardizingPath)
            }
        }
        return paths
    }

    /// A demo clip (or the temporary file of one), or what FilmCan writes beside a copy.
    private static let ownName = [
        #"^(\.filmcan-[0-9A-Fa-f-]{36}-)?(A001C\d{3}_DEMO\.mov|S001T\d{2}_DEMO\.wav)$"#,
        #"^transfer_\d{8}-\d{6}( \d+)?\.(log|pdf|csv|json)$"#,
        #"^(\.DS_Store|\.filmcan-writeprobe|.*\.mhl)$"#,
    ].joined(separator: "|")

    private static func isList(_ name: String) -> Bool {
        name == "ascmhl" || name == FilmCanPaths.hidden || name.hasSuffix(".mhl")
    }

    /// Never follows a link. What cannot be read is not the demo's.
    private static func holdsOnlyDemoFiles(_ url: URL, records: Set<String>) -> Bool {
        let fm = FileManager.default
        let name = url.lastPathComponent
        switch (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType {
        case .typeRegular:
            return name.range(of: ownName, options: .regularExpression) != nil
                || records.contains((url.path as NSString).standardizingPath)
        case .typeDirectory:
            if name == "ascmhl" || name == FilmCanPaths.hidden { return true }
            guard let children = contents(of: url) else { return false }
            return children.allSatisfy { holdsOnlyDemoFiles($0, records: records) }
        default:
            return false
        }
    }

    private static func contents(of folder: URL) -> [URL]? {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.sorted()
            .map { folder.appendingPathComponent($0) }
    }

    private static func isFolder(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
            == .typeDirectory
    }

    /// Under each demo drive and card, an item holding only the demo's files is removed;
    /// any other one stays whole, in place. Folders go only once empty. Returns what stayed.
    @discardableResult
    private static func removeDemoFiles(under root: URL, records: Set<String>) -> [URL] {
        guard isFolder(root) else { return [] }
        guard let items = contents(of: root) else { return [root] }
        let layout = Layout(root: root)
        let demoFolders = Set(([layout.cameraCard, layout.soundCard] + layout.drives).map(\.lastPathComponent))
        var kept: [URL] = []
        for item in items {
            if demoFolders.contains(item.lastPathComponent), isFolder(item) {
                guard let inside = contents(of: item) else {
                    kept.append(item)
                    continue
                }
                let foreign = inside.filter { !holdsOnlyDemoFiles($0, records: records) }
                for child in inside where !foreign.contains(child) {
                    // A checksum list at the top of a drive may be that of a file kept there.
                    if !foreign.isEmpty, isList(child.lastPathComponent) { continue }
                    try? FileManager.default.removeItem(at: child)
                }
                kept += foreign
                rmdir(item.path)
            } else if holdsOnlyDemoFiles(item, records: records) {
                try? FileManager.default.removeItem(at: item)
            } else {
                kept.append(item)
            }
        }
        rmdir(root.path)
        return kept
    }
}
