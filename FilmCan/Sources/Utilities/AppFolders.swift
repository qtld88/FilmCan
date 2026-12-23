import Foundation

/// Where the app keeps its own data. Under XCTest every location moves to a
/// temporary folder: the test host launches the real app, and without this the
/// suite rewrites the user's movies, history, roll counters and reports.
/// (Preferences are isolated by the bundle id of the `Testing` configuration.)
enum AppFolders {
    static let isRunningTests =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    static let home: URL = {
        guard isRunningTests else { return FileManager.default.homeDirectoryForCurrentUser }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FilmCanTestHome-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// `~/Library/Application Support`
    static let applicationSupport: URL = {
        if !isRunningTests,
           let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            return url
        }
        let dir = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
}
