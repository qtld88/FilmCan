import Foundation

/// Where files handed to FilmCan (Finder double-click, Dock drop) go:
/// `.filmcan-movie` files become new movies, everything else is a Quick Copy.
enum OpenRequestRouting {
    struct Routed: Equatable {
        var movieFiles: [URL]
        var quickCopyPaths: [String]
    }

    static func split(_ urls: [URL]) -> Routed {
        var routed = Routed(movieFiles: [], quickCopyPaths: [])
        for url in urls where url.isFileURL {
            if url.pathExtension.lowercased() == MovieSettingsFile.fileExtension {
                routed.movieFiles.append(url)
            } else {
                routed.quickCopyPaths.append(url.path)
            }
        }
        return routed
    }

    /// A Quick Copy request this soon after process start means FilmCan was
    /// launched BY it: hide the main window and auto-quit at the end.
    /// No launch date → never launch-triggered.
    static func countsAsQuickCopyLaunch(hasSessions: Bool, alreadyFlagged: Bool, userClaimedApp: Bool,
                                        launchDate: Date?, now: Date,
                                        window: TimeInterval) -> Bool {
        guard !hasSessions, !alreadyFlagged, !userClaimedApp, let launchDate else { return false }
        return now.timeIntervalSince(launchDate) < window
    }
}
