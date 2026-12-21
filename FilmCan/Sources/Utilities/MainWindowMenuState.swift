import SwiftUI

/// What the frontmost main window tells the menu bar, so a menu item is greyed out
/// when it would do nothing there (no movie selected, or that movie is copying).
struct MainWindowMenuState: Equatable {
    var hasMovie: Bool
    var isRunning: Bool

    var canStartBackup: Bool { hasMovie && !isRunning }
    var canAddDrives: Bool { hasMovie && !isRunning }
    var canShowMovieSettings: Bool { hasMovie }
}

private struct MainWindowMenuStateKey: FocusedValueKey {
    typealias Value = MainWindowMenuState
}

extension FocusedValues {
    var mainWindowMenuState: MainWindowMenuState? {
        get { self[MainWindowMenuStateKey.self] }
        set { self[MainWindowMenuStateKey.self] = newValue }
    }
}
