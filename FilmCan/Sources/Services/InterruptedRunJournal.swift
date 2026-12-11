import Foundation

/// A marker file per running backup, removed when the run ends. A marker still there
/// at the next launch means FilmCan was killed or crashed mid-run: it becomes a
/// failed history entry, so the user learns the backup did not finish
/// (QA 2026-12-10 #15: a killed run left no trace).
struct InterruptedRunJournal {

    struct Marker: Codable {
        var configId: UUID?
        var configName: String
        var startedAt: Date
        var sources: [String]
        var destinations: [String]
        var options: TransferOptionsSnapshot
    }

    static let interruptedMessage =
        "FilmCan quit before this backup finished. Run it again: files already copied are checked and kept."

    let directory: URL

    static let shared = InterruptedRunJournal(directory: defaultDirectory())

    private static func defaultDirectory() -> URL {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent("FilmCanTests-running", isDirectory: true)
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("FilmCan/running", isDirectory: true)
    }

    /// Writes the marker; nil when it could not be written (the run goes on).
    @discardableResult
    func begin(_ marker: Marker) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(UUID().uuidString).json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(marker),
              (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    func end(_ url: URL?) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Turns every marker left by an earlier process into a failed history entry and
    /// removes it. Call once at launch, before any run starts. An unreadable marker
    /// is removed without an entry.
    func takeLeftovers() -> [TransferHistoryEntry] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var entries: [TransferHistoryEntry] = []
        for file in files where file.pathExtension == "json" {
            defer { try? fm.removeItem(at: file) }
            guard let data = try? Data(contentsOf: file),
                  let marker = try? decoder.decode(Marker.self, from: data) else { continue }
            entries.append(Self.entry(for: marker))
        }
        return entries.sorted { $0.startedAt > $1.startedAt }
    }

    static func entry(for marker: Marker) -> TransferHistoryEntry {
        let results = marker.destinations.map { dest in
            TransferResultRecord(
                destination: dest, success: false, errorMessage: interruptedMessage,
                warningMessage: nil, filesTransferred: 0, filesSkipped: 0,
                bytesTransferred: 0, startTime: marker.startedAt, endTime: nil)
        }
        return TransferHistoryEntry(
            configId: marker.configId, configName: marker.configName,
            startedAt: marker.startedAt, endedAt: marker.startedAt, success: false,
            sources: marker.sources, destinations: marker.destinations,
            results: results, options: marker.options, hashListPath: nil)
    }
}
