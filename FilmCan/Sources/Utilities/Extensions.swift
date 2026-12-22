import Foundation

extension String {
    var lastPathComponent: String {
        (self as NSString).lastPathComponent
    }
    
    var deletingLastPathComponent: String {
        (self as NSString).deletingLastPathComponent
    }
    
    var expandingTildeInPath: String {
        (self as NSString).expandingTildeInPath
    }
}

extension Date {
    var iso8601String: String {
        ISO8601DateFormatter().string(from: self)
    }
}

extension Data {
    var prettyPrintedJSON: String? {
        guard let object = try? JSONSerialization.jsonObject(with: self, options: []),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]),
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }

    var hexString: String {
        map { String(format: "%02hhx", $0) }.joined()
    }
}

enum FilmCanFormatters {
    static func bytes(_ bytes: Int64, style: ByteCountFormatter.CountStyle = .decimal) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: style)
    }

    static func speed(_ bytesPerSecond: Double, style: ByteCountFormatter.CountStyle = .decimal) -> String {
        guard bytesPerSecond > 0 else { return "--" }
        let formatted = bytes(Int64(bytesPerSecond), style: style)
        return "\(formatted)/s"
    }

    static func durationCompact(_ duration: TimeInterval) -> String {
        let total = max(0, Int(duration))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 { return String(format: L("%dh %dm %ds"), hours, minutes, seconds) }
        if minutes > 0 { return String(format: L("%dm %ds"), minutes, seconds) }
        return String(format: "%ds", seconds)
    }

    static func durationClock(_ duration: TimeInterval) -> String {
        let total = max(0, Int(duration))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, seconds) }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    static func durationApprox(_ duration: TimeInterval) -> String {
        let total = max(0, Int(duration.rounded()))
        if total < 45 { return L("Less than 1 min") }
        if total < 90 { return L("About 1 min") }
        if total < 45 * 60 {
            let mins = Int((Double(total) / 60.0).rounded())
            return LF("About %@ min", String(describing: max(1, mins)))
        }
        if total < 90 * 60 { return L("About 1 hour") }
        let hours = Int((Double(total) / 3600.0).rounded())
        return LF("About %@ hours", String(describing: max(1, hours)))
    }
}

enum FilmCanPaths {
    static let hidden = ".filmcan"
    static let partial = "\(hidden)/partial"
    static let hashLists = "\(hidden)/hashlists"

    static func hashListPath(for basePath: String) -> String {
        (basePath as NSString).appendingPathComponent(hashLists)
    }

    static func isHidden(_ path: String) -> Bool {
        path.contains("/\(hidden)/")
    }
}

extension FileHandle {
    func readUpToLength(_ length: Int) throws -> Data? {
        if #available(macOS 10.15.4, *) {
            return try self.read(upToCount: length)
        } else {
            let data = self.readData(ofLength: length)
            return data.isEmpty ? nil : data
        }
    }
}

extension Notification.Name {
    static let filmCanRestartTour = Notification.Name("FilmCanRestartTour")
    static let filmCanTourNameConfirmed = Notification.Name("FilmCanTourNameConfirmed")
    static let filmCanTourNameSubmitted = Notification.Name("FilmCanTourNameSubmitted")
    static let filmCanNewMovie = Notification.Name("FilmCanNewMovie")
    static let filmCanHotkeyRunNow = Notification.Name("FilmCanHotkeyRunNow")
    static let filmCanHotkeyAddSource = Notification.Name("FilmCanHotkeyAddSource")
    static let filmCanHotkeyAddDestination = Notification.Name("FilmCanHotkeyAddDestination")
    static let filmCanHotkeyRefreshDrives = Notification.Name("FilmCanHotkeyRefreshDrives")
    /// A card's backup seal was written, or refused by a locked card.
    static let filmCanCardSealChanged = Notification.Name("FilmCanCardSealChanged")
    /// `object`: the path of the volume that was just mounted.
    static let filmCanVolumeMounted = Notification.Name("FilmCanVolumeMounted")
    static let filmCanDriveListChanged = Notification.Name("FilmCanDriveListChanged")
}

// MARK: - TransferProgress + fan-out

extension TransferProgress {
    func syncFromPerDest() {
        bytesCompleted = aggregateBytesCompleted
        totalBytes = perDestProgress.map { $0.bytesTotal }.max() ?? totalBytes
        filesCompleted = perDestProgress.map { $0.filesCompleted }.max() ?? filesCompleted
        filesTotal = perDestProgress.map { $0.filesTotal }.max() ?? filesTotal
        let active = perDestProgress.first { if case .active = $0.status { return true } else { return false } }
        let failed = perDestProgress.first { if case .failed = $0.status { return true } else { return false } }
        if let f = failed {
            currentTask = "⚠ \(f.displayName)"
        } else if let a = active {
            currentTask = a.displayName
        }
    }
}

// MARK: - DestProgress + DestResult extensions

extension DestProgress {
    var isActive: Bool {
        if case .active = status { return true }
        return false
    }

    var isComplete: Bool {
        if case .complete = status { return true }
        return false
    }

    var isFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    var progressFraction: Double {
        guard bytesTotal > 0 else { return 0 }
        return min(Double(bytesCompleted) / Double(bytesTotal), 1.0)
    }

    var speedFormatted: String {
        if speedBytesPerSecond >= 1_000_000_000 {
            return String(format: "%.1f GB/s", speedBytesPerSecond / 1_000_000_000)
        } else if speedBytesPerSecond >= 1_000_000 {
            return String(format: "%.1f MB/s", speedBytesPerSecond / 1_000_000)
        } else if speedBytesPerSecond >= 1_000 {
            return String(format: "%.1f KB/s", speedBytesPerSecond / 1_000)
        } else {
            return "\(Int(speedBytesPerSecond)) B/s"
        }
    }
}

extension DestResult {
    var isError: Bool { !success }
    var errorMessage: String { failureReason?.displayMessage ?? "OK" }
    var summaryLine: String {
        let status = success ? "✓" : "✗"
        let bytes = ByteCountFormatter.string(fromByteCount: bytesTransferred, countStyle: .file)
        return "\(status) \(displayName): \(bytes) in \(String(format: "%.1f", durationSec))s"
    }
}
