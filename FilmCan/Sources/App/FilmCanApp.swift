import SwiftUI
import AppKit

@main
struct FilmCanApp: App {
    @StateObject private var appState = AppState.shared
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    
    var body: some Scene {
        WindowGroup(id: MainWindowTarget.sceneId) {
            MainView()
                .frame(minHeight: 500)
                .modifier(InitialWindowSizer())
                .environmentObject(appState)
                .environmentObject(appState.storage)
        }
        .handlesExternalEvents(matching: [])
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("Quit FilmCan") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button("New Movie…") {
                    NotificationCenter.default.post(name: .filmCanNewMovie, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)

                NewWindowMenuItems()
            }
            
            CommandGroup(after: .newItem) {
                BackupMenuItems()
            }

            CommandGroup(after: .windowArrangement) {
                SidePaneMenuItems()

                Button("Catalog") {
                    NotificationCenter.default.post(name: .filmCanShowCatalogPane, object: nil)
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Button("Open Catalog in Window") {
                    CatalogWindowController.shared.show()
                }
            }

            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    UpdaterService.shared.checkForUpdates()
                }
            }

            CommandGroup(replacing: .help) {
                Button("FilmCan Help") {
                    if let url = URL(string: "https://www.filmcan.eu/docs") {
                        NSWorkspace.shared.open(url)
                    }
                }
                
                Button("Guided Tour") {
                    NotificationCenter.default.post(name: .filmCanRestartTour, object: nil)
                }
            }
        }
        
        Settings {
            SettingsView()
                .environmentObject(appState)
        }
    }
}

/// File › Start Backup, Add Source…, Add Destination…, Refresh Drives: greyed out
/// when the frontmost main window has no movie or that movie is copying.
private struct BackupMenuItems: View {
    @FocusedValue(\.mainWindowMenuState) private var state

    var body: some View {
        Button("Run Now") {
            NotificationCenter.default.post(name: .filmCanHotkeyRunNow, object: nil)
        }
        .keyboardShortcut("b", modifiers: .command)
        .disabled(!(state?.canStartBackup ?? false))

        Button("Add Source…") {
            NotificationCenter.default.post(name: .filmCanHotkeyAddSource, object: nil)
        }
        .keyboardShortcut("o", modifiers: [.command, .shift])
        .disabled(!(state?.canAddDrives ?? false))

        Button("Add Destination…") {
            NotificationCenter.default.post(name: .filmCanHotkeyAddDestination, object: nil)
        }
        .keyboardShortcut("o", modifiers: [.command, .option])
        .disabled(!(state?.canAddDrives ?? false))

        Button("Refresh Drives") {
            NotificationCenter.default.post(name: .filmCanHotkeyRefreshDrives, object: nil)
        }
        .keyboardShortcut("r", modifiers: .command)
        .disabled(state == nil)
    }
}

/// Window › Movie Settings / History: the same panels as the buttons at the top right.
private struct SidePaneMenuItems: View {
    @FocusedValue(\.mainWindowMenuState) private var state

    var body: some View {
        Divider()
        Button("Show Previous Movie") {
            NotificationCenter.default.post(name: .filmCanStepMovie, object: -1)
        }
        .keyboardShortcut("[", modifiers: [.command, .shift])
        .disabled(!(state?.canStepMovie ?? false))

        Button("Show Next Movie") {
            NotificationCenter.default.post(name: .filmCanStepMovie, object: 1)
        }
        .keyboardShortcut("]", modifiers: [.command, .shift])
        .disabled(!(state?.canStepMovie ?? false))

        Button("Movie Settings") {
            NotificationCenter.default.post(name: .filmCanToggleMovieSettings, object: nil)
        }
        .keyboardShortcut("m", modifiers: [.command, .shift])
        .disabled(!(state?.canShowMovieSettings ?? false))

        Button("History") {
            NotificationCenter.default.post(name: .filmCanToggleHistory, object: nil)
        }
        .keyboardShortcut("y", modifiers: .command)
        .disabled(state == nil)
    }
}

/// File › New Window / New Quick Copy Window.
private struct NewWindowMenuItems: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let _ = MainWindowTarget.openNew = { openWindow(id: MainWindowTarget.sceneId) }
        Divider()
        Button("New Window") {
            QuickCopyCoordinator.shared.userOpenedMainWindow()
            openWindow(id: MainWindowTarget.sceneId)
        }
        .keyboardShortcut("n", modifiers: [.command, .option])

        Button("New Quick Copy Window") {
            QuickCopyCoordinator.shared.openEmpty()
        }
        .keyboardShortcut("n", modifiers: [.command, .shift])
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // FilmCan is always dark. Without this, a Mac in light mode gives the settings
        // pages a white background under the app's own near-white text.
        NSApp.appearance = NSAppearance(named: .darkAqua)
        // Finder → Services → FilmCan Copy. Refresh the registry at every launch so
        // the entry appears without a logout.
        NSApp.servicesProvider = QuickCopyServiceProvider.shared
        NSUpdateDynamicServices()
        _ = QuickCopyCoordinator.shared   // instantiate early so its window-key observer is registered
    }

    private var didFinishLaunching = false

    /// Finder double-click of a `.filmcan-movie` → new movie in the main window;
    /// any other file/folder (Dock drop) → Quick Copy.
    func application(_ application: NSApplication, open urls: [URL]) {
        let routed = OpenRequestRouting.split(urls)
        let coordinator = QuickCopyCoordinator.shared
        if !routed.quickCopyPaths.isEmpty { coordinator.open(paths: routed.quickCopyPaths) }
        guard !routed.movieFiles.isEmpty else { return }
        // After any Quick Copy open: clears its launch flag, so the main window
        // is neither hidden nor auto-quit. At launch the WindowGroup opens it itself.
        coordinator.userOpenedMainWindow()
        if didFinishLaunching { coordinator.showMainWindow() }
        for url in routed.movieFiles {
            NewMovieChoice.importSettingsFile(at: url, appState: AppState.shared)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, QuickCopyCoordinator.shared.revealHiddenMainWindowIfNeeded() { return false }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        didFinishLaunching = true
        NSApp.servicesProvider = QuickCopyServiceProvider.shared
        FinderEjectGuard.start()
        #if DEBUG
        DemoMode.launch()
        #endif
        // Ensure app is properly registered as a regular app (in dock)
        NSApp.setActivationPolicy(.regular)
        
        // Disable window tabbing menu items (not used in FilmCan)
        NSWindow.allowsAutomaticWindowTabbing = false
        
        // Activate the app (bring to front)
        NSApp.activate(ignoringOtherApps: true)
        
        // Before anything reads a secret: rescue any left in UserDefaults by a build
        // older than the Keychain switch, and erase the plaintext copy.
        SecretsMigration.run()

        // A backup the previous process never finished (killed, crashed) goes to history.
        // Not in the test host: it shares the real history.json.
        if !AppFolders.isRunningTests {
            let historyLimit = UserDefaults.standard.object(forKey: "historyRetentionLimit") as? Int ?? 200
            for entry in InterruptedRunJournal.shared.takeLeftovers().reversed() {
                ConfigurationStorage.shared.appendHistory(entry, retentionLimit: historyLimit)
            }
        }

        // Initialize notification service
        let notificationService = NotificationService.shared

        // Request authorization
        notificationService.ensureAuthorized()

        // Starts Sparkle's background update scheduler (skipped under XCTest —
        // the test host launches the real app, and tests shouldn't depend on
        // network reachability to the production update feed)
        if !AppFolders.isRunningTests {
            _ = UpdaterService.shared
        }

        #if DEBUG
        // Skip under XCTest — the background timer firing into the test host's
        // launch/teardown intermittently crashed the runner at bootstrap.
        if !AppFolders.isRunningTests {
            MainThreadWatchdog.shared.start()
        }
        #endif
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        NotificationService.shared.clearBadge()
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false  // Keep app running in background
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        #if DEBUG
        if DemoSettings.isActive { return .terminateNow }
        #endif
        let transferViewModel = TransferViewModel.shared
        let quickCopy = QuickCopyCoordinator.shared
        let progress = transferViewModel.progress
        let isBusy = transferViewModel.hasActiveTransfers()
            || quickCopy.hasRunningQuickCopy
            || ReportJobs.shared.running > 0
            || DriveWork.shared.running > 0
            || progress.isRunning
            || progress.verificationPhase == .verifying
            || progress.verificationPhase == .generatingHashList
            || progress.sourceHashingActive

        // The messages of the last copy leave first.
        func quit() -> NSApplication.TerminateReply {
            PendingMessages.leaveBeforeQuitting { sender.reply(toApplicationShouldTerminate: true) } ? .terminateLater : .terminateNow
        }
        guard isBusy else { return quit() }

        let alert = NSAlert()
        alert.messageText = L("Quit FilmCan?")
        let onlyReports = isBusy && ReportJobs.shared.running > 0 && !transferViewModel.hasActiveTransfers()
            && !quickCopy.hasRunningQuickCopy && !progress.isRunning && progress.verificationPhase != .verifying
            && progress.verificationPhase != .generatingHashList && !progress.sourceHashingActive
        let copying = transferViewModel.hasActiveTransfers() || quickCopy.hasRunningQuickCopy
        alert.informativeText = !copying && DriveWork.shared.running > 0
            ? L("A data check, a repair or a report is still running. Quitting now stops it.")
            : onlyReports
            ? L("A backup report is still being written. Quitting now stops it; the backup itself is complete.")
            : L("A copy or verification is in progress. Quitting now stops it. Running the backup again picks up where it stopped.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("Keep Copying"))
        alert.addButton(withTitle: L("Stop and Quit"))

        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            transferViewModel.cancelAll()
            quickCopy.cancelAllRunning()
            return quit()
        }
        return .terminateCancel
    }
    
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }
}

private struct InitialWindowSizer: ViewModifier {
    @AppStorage("mainWindowFrame") private var savedFrame: String = ""
    @State private var didApply = false
    @State private var observers: [NSObjectProtocol] = []

    func body(content: Content) -> some View {
        content
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    applyInitialSize()
                    registerWindowObservers()
                }
            }
    }

    /// Quick Copy windows can be key on a service launch; never size or track them.
    private static func mainWindow() -> NSWindow? {
        func isQuickCopy(_ w: NSWindow) -> Bool { w.delegate is QuickCopyCoordinator }
        if let key = NSApp.keyWindow, !isQuickCopy(key) { return key }
        return NSApp.windows.first { $0.isVisible && !isQuickCopy($0) }
    }

    private func applyInitialSize() {
        guard !didApply else { return }
        guard let window = Self.mainWindow() else { return }
        window.tabbingMode = .disallowed
        // File › New Window: offset from the existing window instead of covering it.
        if let other = MainWindowTarget.otherVisibleWindow(than: window) {
            window.setFrame(other.frame, display: false)
            window.setFrameTopLeftPoint(NSPoint(x: other.frame.minX + 28, y: other.frame.maxY - 28))
            didApply = true
            return
        }
        if !savedFrame.isEmpty {
            let restored = NSRectFromString(savedFrame).standardized
            if restored.width > 100, restored.height > 100 {
                window.setFrame(restored, display: true)
                didApply = true
                return
            }
        }
        let screen = window.screen ?? NSScreen.main
        guard let visibleFrame = screen?.visibleFrame else { return }
        let width = visibleFrame.width * 0.92
        let height = visibleFrame.height * 0.92
        let origin = NSPoint(
            x: visibleFrame.midX - width / 2,
            y: visibleFrame.midY - height / 2
        )
        let targetFrame = NSRect(origin: origin, size: NSSize(width: width, height: height))
        window.setFrame(targetFrame, display: true)
        didApply = true
    }

    private func registerWindowObservers() {
        guard observers.isEmpty else { return }
        guard let window = Self.mainWindow() else { return }
        let center = NotificationCenter.default
        let save: (Notification) -> Void = { _ in
            savedFrame = NSStringFromRect(window.frame)
        }
        observers.append(center.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main, using: save))
        observers.append(center.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: window, queue: .main, using: save))
        observers.append(center.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main, using: save))
    }
}
