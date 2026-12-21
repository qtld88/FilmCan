import SwiftUI

/// What the frontmost main window tells the menu bar, so a menu item is greyed out
/// when it would do nothing there (no movie selected, or that movie is copying).
struct MainWindowMenuState: Equatable {
    var hasMovie: Bool
    var isRunning: Bool
    var movieCount: Int

    var canStartBackup: Bool { hasMovie && !isRunning }
    var canAddDrives: Bool { hasMovie && !isRunning }
    var canStepMovie: Bool { movieCount > (hasMovie ? 1 : 0) }
    var canShowMovieSettings: Bool { hasMovie }
}

enum MovieTabStep {
    /// The tab `delta` away from the selected one, wrapping around at both ends.
    static func target(from selected: UUID?, in ids: [UUID], by delta: Int) -> UUID? {
        guard !ids.isEmpty else { return nil }
        guard let selected, let index = ids.firstIndex(of: selected) else {
            return delta > 0 ? ids.first : ids.last
        }
        return ids[((index + delta) % ids.count + ids.count) % ids.count]
    }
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
