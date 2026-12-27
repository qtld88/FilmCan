import Foundation

/// Reads the drive facts the speed advice needs. Best effort: anything macOS does not
/// report stays unknown, and unknown facts never produce advice.
enum SpeedAdviceProbe {
    static func drive(path: String, role: SpeedDrive.Role) -> SpeedDrive {
        let info = DriveSpeedClassifier.info(for: path)
        let capacity = DriveUtilities.capacity(for: path)
        let name = DriveUtilities.summary(for: path).name
        let hardware = info.isNetwork ? DriveHardware() : DriveHardware.read(path)
        return SpeedDrive(path: path, name: name, role: role, info: info,
                          hubID: hardware.hubID, usbDeviceID: hardware.usbDeviceID,
                          capacityBytes: capacity.total, availableBytes: capacity.available,
                          isRotational: info.isRotational)
    }
}

/// Advice the user dismissed: quiet for the same drives for a month.
struct SpeedAdviceDismissals {
    static let defaultsKey = "speedAdvice.dismissedUntil"
    static let quietDays: TimeInterval = 30
    var defaults: UserDefaults = .standard

    var keys: Set<String> { keys(now: Date()) }

    func keys(now: Date) -> Set<String> { Set(stored(now: now).keys) }

    func dismiss(_ advice: SpeedAdvice, now: Date = Date()) {
        var all = stored(now: now)
        all[advice.dismissKey] = now.timeIntervalSince1970 + Self.quietDays * 86400
        defaults.set(all, forKey: Self.defaultsKey)
    }

    private func stored(now: Date) -> [String: Double] {
        (defaults.dictionary(forKey: Self.defaultsKey) as? [String: Double] ?? [:])
            .filter { $0.value > now.timeIntervalSince1970 }
    }
}

/// The after-copy sentence per movie, until that movie's next run.
@MainActor
final class SpeedNoteStore: ObservableObject {
    static let shared = SpeedNoteStore()
    @Published private(set) var notes: [UUID: String] = [:]

    func set(_ note: String?, for configId: UUID) {
        notes[configId] = note
    }
}
