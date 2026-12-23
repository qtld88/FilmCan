import AppKit

/// One app-wide source of `.filmCanDriveListChanged`: a periodic tick plus volume
/// mount / unmount / rename. Each main window attaches on appear and detaches on
/// disappear; the timer and the workspace observers exist once, however many
/// windows are open (they used to be one set per window, each posting the same
/// global notification to every window).
@MainActor
final class DriveListTicker {
    static let shared = DriveListTicker()

    private let interval: TimeInterval
    private let center: NotificationCenter
    private var timer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private(set) var attachedCount = 0

    init(interval: TimeInterval = 6, center: NotificationCenter = .default) {
        self.interval = interval
        self.center = center
    }

    var isRunning: Bool { timer != nil }
    var workspaceObserverCount: Int { workspaceObservers.count }

    func attach() {
        attachedCount += 1
        guard attachedCount == 1 else { return }
        let center = self.center
        let post: @Sendable () -> Void = {
            center.post(name: .filmCanDriveListChanged, object: nil)
        }
        let t = Timer(timeInterval: interval, repeats: true) { _ in post() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                     NSWorkspace.didRenameVolumeNotification] {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { note in
                if name == NSWorkspace.didMountNotification,
                   let volume = (note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL)?.path {
                    PreviewCalculator.forget(volume: volume)
                    center.post(name: .filmCanVolumeMounted, object: volume)
                }
                post()
            })
        }
    }

    func detach() {
        guard attachedCount > 0 else { return }
        attachedCount -= 1
        guard attachedCount == 0 else { return }
        timer?.invalidate()
        timer = nil
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { workspace.removeObserver($0) }
        workspaceObservers.removeAll()
    }
}

/// When a drive-list tick must re-run auto-detection. Detection reads the folders of
/// every mounted volume (camera-card signatures, rule sub-paths, sound day folders),
/// which blocked the main thread 0.2–3.6 s on every 6 s tick (QA G7). Its result only
/// changes when a volume is mounted, unmounted or renamed, so a tick scans again only
/// then, or after `maxAge` (day folders roll over at midnight).
struct DriveScanGate {
    static let maxAge: TimeInterval = 60
    private var lastSignature: [String]?
    private var lastScan = Date.distantPast

    mutating func shouldScan(signature: [String], now: Date, force: Bool) -> Bool {
        guard force || signature != lastSignature || now.timeIntervalSince(lastScan) >= Self.maxAge else {
            return false
        }
        lastSignature = signature
        lastScan = now
        return true
    }

    /// Device + mount point of every mounted file system, from the kernel's mount
    /// table (`getmntinfo`, MNT_NOWAIT): no I/O to any volume. A card swapped under
    /// the same name gets a new device node, so it still reads as a change.
    static func mountSignature() -> [String] {
        var mounts: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&mounts, MNT_NOWAIT)
        guard count > 0, let mounts else { return [] }
        return (0..<Int(count)).map { i -> String in
            var entry = mounts[i]
            let from = withUnsafeBytes(of: &entry.f_mntfromname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            let on = withUnsafeBytes(of: &entry.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            return from + "|" + on
        }.sorted()
    }
}
