import Foundation

// CSV and JSON written next to every PDF report, for spreadsheets and scripts. The
// layout and the formula guard on CSV cells follow AlphaReplica (GPL-3.0, like
// FilmCan): `ReplicaReports/Certificate.swift` and `TextSafety.csvCell`.
extension BackupReportWriter {

    /// `<name>.csv` and `<name>.json` for `<name>.pdf`.
    static func companionURLs(forPDF pdf: URL) -> [URL] {
        let stem = pdf.deletingPathExtension()
        return [stem.appendingPathExtension("csv"), stem.appendingPathExtension("json")]
    }

    // MARK: - CSV

    /// Also the keys of each JSON `files` entry, which adds `camera`.
    static let csvHeader = ["roll", "path", "size", "status", "xxh128", "destination", "note"]

    /// RFC 4180: a cell holding a comma, a quote, CR or LF is quoted, quotes doubled.
    /// File names come from cards: a cell a spreadsheet would run as a formula
    /// (starts with = + - @ tab or CR) gets a leading apostrophe.
    static func csvCell(_ raw: String) -> String {
        var v = raw
        if let first = v.unicodeScalars.first, ["=", "+", "-", "@", "\t", "\r"].contains(first) { v = "'" + v }
        guard v.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" || $0 == "\r\n" })
        else { return v }
        return "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// One row per file. The checksum cell is filled only when the PDF shows one:
    /// the same proof rule, applied once when the report was built.
    static func csvText(_ report: BackupReport) -> String {
        var lines = [csvHeader.joined(separator: ",")]
        for row in rows(report) {
            lines.append([row.roll, row.path, String(row.size), row.status ?? "", row.xxh128 ?? "",
                          row.destination, row.note ?? ""].map(csvCell).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    // MARK: - JSON

    // Every optional is written as an explicit null: keys never disappear.

    struct ExportFile: Encodable {
        var roll: String
        var path: String
        var size: Int64
        var status: String?
        var xxh128: String?
        var destination: String
        var note: String?
        var camera: Camera?

        private enum CodingKeys: String, CodingKey { case roll, path, size, status, xxh128, destination, note, camera }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(roll, forKey: .roll)
            try c.encode(path, forKey: .path)
            try c.encode(size, forKey: .size)
            try c.encode(status, forKey: .status)
            try c.encode(xxh128, forKey: .xxh128)
            try c.encode(destination, forKey: .destination)
            try c.encode(note, forKey: .note)
            try c.encode(camera, forKey: .camera)
        }
    }

    /// Sony clip XML values; every key written, null when the XML does not give it.
    struct Camera: Encodable {
        var metadata: SonyClipXML.Metadata

        private struct Key: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        func encode(to encoder: Encoder) throws {
            let m = metadata
            let values: [String: String?] = [
                "timecode": m.timecode, "codec": m.codec, "resolution": m.resolution, "fps": m.fps,
                "model": m.camera, "serial": m.serial, "iso": m.iso, "whiteBalance": m.whiteBalance,
                "tint": m.tint, "lens": m.lens, "focalLength": m.focalLength, "shutter": m.shutter,
                "iris": m.iris, "nd": m.nd, "sensorFps": m.sensorFps, "gamma": m.gamma,
            ]
            var c = encoder.container(keyedBy: Key.self)
            for key in SonyClipXML.Metadata.jsonKeys {
                try c.encode(values[key] ?? nil, forKey: Key(stringValue: key))
            }
        }
    }

    private static func rows(_ report: BackupReport) -> [ExportFile] {
        report.rolls.flatMap { roll in
            roll.clips.map { clip in
                ExportFile(roll: roll.name, path: clip.relPath, size: clip.size, status: clip.status?.exportText,
                           xxh128: clip.checksumAlgorithm == "xxh128" ? clip.checksum : nil,
                           destination: report.destinationPath, note: clip.note,
                           camera: clip.camera.map(Camera.init))
            }
        }
    }

    private struct ExportReport: Encodable {
        struct Destination: Encodable { var path: String; var volumeName: String }
        struct ChecksumList: Encodable { var file: String; var sha256: String }
        struct Roll: Encodable {
            var name: String
            var mediaKind: String
            var folder: String
            var files: Int
            var bytes: Int64
            var checksumList: ChecksumList?
            var outcome: String?

            private enum CodingKeys: String, CodingKey { case name, mediaKind, folder, files, bytes, checksumList, outcome }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(name, forKey: .name)
                try c.encode(mediaKind, forKey: .mediaKind)
                try c.encode(folder, forKey: .folder)
                try c.encode(files, forKey: .files)
                try c.encode(bytes, forKey: .bytes)
                try c.encode(checksumList, forKey: .checksumList)
                try c.encode(outcome, forKey: .outcome)
            }
        }
        struct Card: Encodable {
            var source: String
            var verdict: String
            var retriedReads: Int
            var slowReads: Int
            var failedReads: Int
            var spotMismatches: Int
            var filesReadDifferently: Int
            var disconnected: Bool
            var files: [String]
            var moreFiles: Bool
        }
        struct Health: Encodable { var verdict: String; var cards: [Card] }
        struct Notice: Encodable { var title: String; var card: String; var sentence: String; var files: [String] }
        struct Recreated: Encodable {
            var createdAt: Date
            var hasChecksumList: Bool
            var missingFiles: [String]
            var rechecked: Bool
            var neverChecked: Int
            var lacking: [String]
            var originalUnproven: Bool
        }

        var schemaVersion = 1
        var generator: String
        var film: String
        var episode: String
        var day: String
        var unit: String
        var startedAt: Date
        var endedAt: Date
        var verifyMode: String?
        var success: Bool
        var verified: Bool
        var status: String
        var warning: String?
        var alert: String?
        var recreated: Recreated?
        var repairedAt: Date?
        var sources: [String]
        var destinations: [Destination]
        var sourceHealth: Health?
        var notices: [Notice]
        var leftOut: [String]
        var missingFiles: [String]
        var rolls: [Roll]
        var files: [ExportFile]

        private enum CodingKeys: String, CodingKey {
            case schemaVersion, generator, film, episode, day, unit, startedAt, endedAt, verifyMode
            case success, verified, status, warning, alert, recreated, repairedAt, sources, destinations, sourceHealth
            case notices, leftOut, missingFiles, rolls, files
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(schemaVersion, forKey: .schemaVersion)
            try c.encode(generator, forKey: .generator)
            try c.encode(film, forKey: .film)
            try c.encode(episode, forKey: .episode)
            try c.encode(day, forKey: .day)
            try c.encode(unit, forKey: .unit)
            try c.encode(startedAt, forKey: .startedAt)
            try c.encode(endedAt, forKey: .endedAt)
            try c.encode(verifyMode, forKey: .verifyMode)
            try c.encode(success, forKey: .success)
            try c.encode(verified, forKey: .verified)
            try c.encode(status, forKey: .status)
            try c.encode(warning, forKey: .warning)
            try c.encode(alert, forKey: .alert)
            try c.encode(recreated, forKey: .recreated)
            try c.encode(repairedAt, forKey: .repairedAt)
            try c.encode(sources, forKey: .sources)
            try c.encode(destinations, forKey: .destinations)
            try c.encode(sourceHealth, forKey: .sourceHealth)
            try c.encode(notices, forKey: .notices)
            try c.encode(leftOut, forKey: .leftOut)
            try c.encode(missingFiles, forKey: .missingFiles)
            try c.encode(rolls, forKey: .rolls)
            try c.encode(files, forKey: .files)
        }
    }

    static func jsonData(_ report: BackupReport) throws -> Data {
        let health: ExportReport.Health? = report.sourceHealth.isEmpty ? nil : ExportReport.Health(
            verdict: SourceHealthNotice.label(for: report.sourceHealth),
            cards: report.sourceHealth.sorted { $0.key < $1.key }.map { root, h in
                ExportReport.Card(source: root, verdict: h.verdict.rawValue, retriedReads: h.retriedReads,
                                  slowReads: h.slowReads, failedReads: h.failedReads,
                                  spotMismatches: h.spotMismatches, filesReadDifferently: h.filesReadDifferently,
                                  disconnected: h.disconnected, files: h.files, moreFiles: h.moreFiles)
            })
        let export = ExportReport(
            generator: "FilmCan \(report.appVersion)",
            film: report.projectName, episode: report.episode, day: report.day, unit: report.unit,
            startedAt: report.startedAt, endedAt: report.endedAt,
            verifyMode: report.verifyMode?.rawValue,
            success: report.success, verified: report.verified,
            status: report.recreated?.statusText ?? report.statusLine,
            warning: report.warning,
            alert: report.alert,
            recreated: report.recreated.map {
                ExportReport.Recreated(createdAt: $0.createdAt, hasChecksumList: $0.hasChecksumList,
                                       missingFiles: $0.missingFiles, rechecked: $0.recheck != nil,
                                       neverChecked: $0.neverChecked, lacking: $0.lacking,
                                       originalUnproven: $0.originalUnproven)
            },
            repairedAt: report.repairedAt,
            sources: report.sources,
            destinations: [.init(path: report.destinationPath, volumeName: report.destinationVolumeName)],
            sourceHealth: health,
            notices: report.sourceHealthNotices.map {
                .init(title: $0.title, card: $0.card, sentence: $0.sentence, files: $0.files)
            },
            leftOut: report.leftOut,
            missingFiles: report.missingFiles,
            rolls: report.rolls.map { roll in
                ExportReport.Roll(name: roll.name, mediaKind: roll.mediaKind.rawValue, folder: roll.folderPath,
                                  files: roll.clips.count, bytes: roll.totalBytes,
                                  checksumList: roll.checksumList.map { .init(file: $0.fileName, sha256: $0.sha256) },
                                  outcome: roll.outcome)
            },
            files: rows(report))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(export)
    }

    // MARK: - Writing

    /// Best effort, like the PDF: a file that cannot be written is logged and skipped.
    /// The previous CSV/JSON is removed first, so a failed write never leaves an old one
    /// next to a new PDF.
    static func writeCompanions(_ report: BackupReport, pdfPath: String,
                                write: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }) {
        let urls = companionURLs(forPDF: URL(fileURLWithPath: pdfPath))
        let contents: [(URL, () throws -> Data)] = [
            // Excel reads accents only behind this mark.
            (urls[0], { Data("\u{FEFF}".utf8) + Data(csvText(report).utf8) }),
            (urls[1], { try jsonData(report) }),
        ]
        for (url, make) in contents {
            try? FileManager.default.removeItem(at: url)
            do {
                try write(make(), url)
            } catch {
                DebugLog.warn("Backup report: \(url.lastPathComponent) not written: \(error.localizedDescription)")
            }
        }
    }
}
