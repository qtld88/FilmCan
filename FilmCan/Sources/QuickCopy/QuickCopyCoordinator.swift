import AppKit
import SwiftUI

/// Owns the Quick Copy windows. One window per request; each has its own
/// `QuickCopySession` (and so its own background `TransferViewModel`).
@MainActor
final class QuickCopyCoordinator: NSObject, NSWindowDelegate {
    static let shared = QuickCopyCoordinator()

    /// A request arriving this soon after process start means FilmCan was
    /// launched BY the quick copy (Services/Dock), not opened by the user.
    private static let launchWindow: TimeInterval = 10

    private var sessions: [UUID: QuickCopySession] = [:]
    /// Main-app windows this coordinator ordered out; when one becomes key the
    /// user has taken the app over, so auto-quit is cancelled.
    private var hiddenWindows: Set<ObjectIdentifier> = []
    private var nextCascadePoint: NSPoint?

    private override init() {
        super.init()
        // The quit check that a still-running report deferred runs when the last one ends.
        ReportJobs.shared.onIdle = { [weak self] in self?.quitIfIdle() }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let window = note.object as AnyObject? else { return }
            let id = ObjectIdentifier(window)
            Task { @MainActor [weak self] in self?.hiddenWindowBecameKey(id) }
        }
        // The window that kept FilmCan open was perhaps the last one.
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.quitIfIdle() }
        }
    }

    private func hiddenWindowBecameKey(_ id: ObjectIdentifier) {
        guard hiddenWindows.remove(id) != nil else { return }
        userClaimedApp = true
        launchedForQuickCopy = false
    }

    /// True when FilmCan was started for a quick copy → auto-quit at the end.
    private(set) var launchedForQuickCopy = false
    /// The user took the real app over (New Window, a movie file, Dock reopen):
    /// a later request is never a launch-for-quick-copy.
    private var userClaimedApp = false

    /// `phase`, not `isRunning`: once the results are on screen, the seal, the log, the
    /// history and the catalog are still being written.
    var hasRunningQuickCopy: Bool { sessions.values.contains { $0.phase == .running } }

    func cancelAllRunning() {
        sessions.values.forEach { $0.stop() }
    }

    // MARK: Requests

    /// Entry point for both the Services menu and Dock drops.
    func open(paths: [String]) {
        let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
        guard !existing.isEmpty else { return }

        if OpenRequestRouting.countsAsQuickCopyLaunch(
            hasSessions: !sessions.isEmpty, alreadyFlagged: launchedForQuickCopy,
            userClaimedApp: userClaimedApp,
            launchDate: NSRunningApplication.current.launchDate, now: Date(),
            window: Self.launchWindow) {
            launchedForQuickCopy = true
        }
        if launchedForQuickCopy { scheduleMainWindowHiding() }

        let session = QuickCopySession(paths: existing)
        session.onFinished = { [weak self] in self?.reap() }
        sessions[session.id] = session
        session.startFollowingDrives()
        present(session)
    }

    /// File › New Window or a `.filmcan-movie` open: the user wants the real app,
    /// so never auto-quit under it.
    func userOpenedMainWindow() {
        userClaimedApp = true
        launchedForQuickCopy = false
    }

    /// File › New Quick Copy Window: an empty form. A user menu action, so it never
    /// counts as a launch-for-quick-copy (no main-window hiding, no auto-quit).
    func openEmpty() {
        let session = QuickCopySession(paths: [])
        session.onFinished = { [weak self] in self?.reap() }
        sessions[session.id] = session
        session.startFollowingDrives()
        present(session)
    }

    // MARK: Windows

    private func present(_ session: QuickCopySession) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.title = L("FilmCan Copy")
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = NSSize(width: 820, height: 560)
        window.delegate = self
        window.contentView = NSHostingView(rootView: QuickCopyWindowView(session: session))
        if let point = nextCascadePoint, sessions.count > 1 {
            nextCascadePoint = window.cascadeTopLeft(from: point)
        } else {
            window.center()
            nextCascadePoint = window.cascadeTopLeft(
                from: NSPoint(x: window.frame.minX, y: window.frame.maxY))
        }
        session.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func session(for window: NSWindow) -> QuickCopySession? {
        sessions.values.first { $0.window === window }
    }

    private func isQuickCopyWindow(_ window: NSWindow) -> Bool {
        sessions.values.contains { $0.window === window }
    }

    // MARK: NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let session = session(for: sender), session.isRunning else { return true }
        let alert = NSAlert()
        alert.messageText = L("Stop the copy?")
        alert.informativeText = L("Closing this window stops the copy. Run Quick Copy again to resume — only what is missing is copied.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("Continue"))
        alert.addButton(withTitle: L("Stop"))
        if alert.runModal() == .alertSecondButtonReturn {
            session.stop()
            return true
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let session = session(for: window) else { return }
        session.windowClosed = true
        session.stopFollowingDrives()
        reap()
    }

    // MARK: Lifecycle

    /// Forget sessions whose window is gone AND whose run has ended, then quit if
    /// FilmCan only exists for the quick copy and nothing else runs.
    private func reap() {
        // `phase`, not `isRunning`: results can be on screen while history and
        // notifications are still being written; quitting then would lose them.
        for (id, session) in sessions where session.windowClosed && session.phase != .running {
            sessions.removeValue(forKey: id)
        }
        quitIfIdle()
    }

    private var canQuit: Bool {
        Self.shouldQuit(launchedForQuickCopy: launchedForQuickCopy, hasSessions: !sessions.isEmpty,
                        transfersActive: TransferViewModel.shared.hasActiveTransfers(),
                        reportsRunning: ReportJobs.shared.running, otherWindowOpen: otherWindowOpen)
    }

    /// The Catalog, the settings or a main window: the user is looking at it.
    private var otherWindowOpen: Bool {
        NSApp.windows.contains {
            ($0.isVisible || $0.isMiniaturized) && $0.styleMask.contains(.titled) && !($0 is NSPanel)
                && $0.delegate !== self && !hiddenWindows.contains(ObjectIdentifier($0))
        }
    }

    /// Phone and webhook messages of the last copy leave first, for 15 s at most.
    private func quitIfIdle() {
        guard canQuit else { return }
        PendingMessages.whenSent(timeout: 15) { [weak self] in
            MainActor.assumeIsolated {
                guard self?.canQuit == true else { return }
                NSApp.terminate(nil)
            }
        }
    }

    /// A quick-copy launch quits once its windows are gone, nothing copies and no report is
    /// still being written (the last report's end asks again).
    nonisolated static func shouldQuit(launchedForQuickCopy: Bool, hasSessions: Bool,
                                       transfersActive: Bool, reportsRunning: Int, otherWindowOpen: Bool = false) -> Bool {
        launchedForQuickCopy && !hasSessions && !transfersActive && reportsRunning == 0 && !otherWindowOpen
    }

    // MARK: Main window

    /// SwiftUI's `WindowGroup` opens the main window at launch; hide it when the
    /// launch was for a quick copy. The window can be created slightly after the
    /// request, so retry a few times (fallback agreed in the spec: brief flash).
    private func scheduleMainWindowHiding() {
        for delay in [0.0, 0.25, 0.75, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.hideMainWindows()
            }
        }
    }

    private func hideMainWindows() {
        guard launchedForQuickCopy else { return }
        for window in NSApp.windows
        where window.isVisible && window.styleMask.contains(.titled)
            && !(window is NSPanel) && !isQuickCopyWindow(window) {
            hiddenWindows.insert(ObjectIdentifier(window))
            window.orderOut(nil)
        }
    }

    /// A window THIS coordinator hid at launch is still waiting: bring it back.
    /// Returns false (and does nothing) when it hid none, so the caller keeps the
    /// system's normal reopen behaviour.
    func revealHiddenMainWindowIfNeeded() -> Bool {
        guard let window = NSApp.windows.first(where: {
            hiddenWindows.contains(ObjectIdentifier($0)) && !$0.isVisible
        }) else { return false }
        hiddenWindows.remove(ObjectIdentifier(window))
        userClaimedApp = true
        launchedForQuickCopy = false
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        return true
    }

    /// The user wants the real app (Dock click with no window, "Edit in FilmCan…"):
    /// stop auto-quitting and bring the main window back. `film`: the movie to show there.
    func showMainWindow(film: UUID? = nil) {
        if let film, AppState.shared.storage.configurations.contains(where: { $0.id == film }) {
            AppState.shared.selectedConfigId = film
        }
        userClaimedApp = true
        launchedForQuickCopy = false
        NSApp.activate(ignoringOtherApps: true)
        if NSApp.isHidden { NSApp.unhide(nil) }
        if revealHiddenMainWindowIfNeeded() { return }
        if let window = MainWindowTarget.open {
            window.makeKeyAndOrderFront(nil)
        } else {
            MainWindowTarget.openNew?()
        }
    }
}

#if DEBUG
extension QuickCopyCoordinator {
    func openDemo(_ settings: DemoSettings) {
        let paths = settings.quickCopySources.filter { FileManager.default.fileExists(atPath: $0) }
        let session = QuickCopySession(paths: paths)
        session.applyDemo(settings)
        sessions[session.id] = session
        present(session)
    }
}
#endif
