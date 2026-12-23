import XCTest
@testable import FilmCan

/// The suite runs inside the real app: nothing it writes may reach the user's data.
final class TestIsolationTests: XCTestCase {
    func test_preferencesAreNotTheUsers() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.filmcan.app.tests")
    }

    @MainActor
    func test_everyDefaultLocationIsTemporary() {
        let real = FileManager.default.homeDirectoryForCurrentUser.path + "/"
        for path in [AppFolders.applicationSupport.path,
                     BackupLogWriter.appSupportLogDirectory(),
                     DemoSession.defaultRoot().path,
                     ReportArchive.defaultBaseURL().path] {
            XCTAssertFalse(path.hasPrefix(real), path)
        }
    }
}
