import XCTest
@testable import FilmCan

final class OpenRequestRoutingTests: XCTestCase {

    // MARK: split

    func test_split_movieFileGoesToMovies_notQuickCopy() {
        let movie = URL(fileURLWithPath: "/tmp/My Film.filmcan-movie")
        let routed = OpenRequestRouting.split([movie])
        XCTAssertEqual(routed.movieFiles, [movie])
        XCTAssertEqual(routed.quickCopyPaths, [])
    }

    func test_split_otherFilesAndFolders_goToQuickCopy() {
        let clip = URL(fileURLWithPath: "/tmp/A001.mov")
        let folder = URL(fileURLWithPath: "/Volumes/CARD", isDirectory: true)
        let routed = OpenRequestRouting.split([clip, folder])
        XCTAssertEqual(routed.movieFiles, [])
        XCTAssertEqual(routed.quickCopyPaths, ["/tmp/A001.mov", "/Volumes/CARD"])
    }

    func test_split_mixed_keepsOrderInEachGroup() {
        let m1 = URL(fileURLWithPath: "/tmp/a.filmcan-movie")
        let clip = URL(fileURLWithPath: "/tmp/b.mov")
        let m2 = URL(fileURLWithPath: "/tmp/c.FILMCAN-MOVIE")
        let routed = OpenRequestRouting.split([m1, clip, m2])
        XCTAssertEqual(routed.movieFiles, [m1, m2])
        XCTAssertEqual(routed.quickCopyPaths, ["/tmp/b.mov"])
    }

    func test_split_jsonFile_isNotAMovieFile() {
        let json = URL(fileURLWithPath: "/tmp/settings.json")
        XCTAssertEqual(OpenRequestRouting.split([json]).quickCopyPaths, ["/tmp/settings.json"])
    }

    func test_split_dropsNonFileURLs() {
        let web = URL(string: "https://example.com/x.filmcan-movie")!
        let routed = OpenRequestRouting.split([web])
        XCTAssertEqual(routed.movieFiles, [])
        XCTAssertEqual(routed.quickCopyPaths, [])
    }

    // MARK: launch-for-Quick-Copy rule

    private let launch = Date(timeIntervalSince1970: 1_000_000)

    func test_launchRule_requestSoonAfterLaunch_counts() {
        XCTAssertTrue(OpenRequestRouting.countsAsQuickCopyLaunch(
            hasSessions: false, alreadyFlagged: false, userClaimedApp: false,
            launchDate: launch, now: launch.addingTimeInterval(3), window: 10))
    }

    func test_launchRule_lateRequest_doesNotCount() {
        XCTAssertFalse(OpenRequestRouting.countsAsQuickCopyLaunch(
            hasSessions: false, alreadyFlagged: false, userClaimedApp: false,
            launchDate: launch, now: launch.addingTimeInterval(11), window: 10))
    }

    func test_launchRule_exactlyAtWindowEnd_doesNotCount() {
        XCTAssertFalse(OpenRequestRouting.countsAsQuickCopyLaunch(
            hasSessions: false, alreadyFlagged: false, userClaimedApp: false,
            launchDate: launch, now: launch.addingTimeInterval(10), window: 10))
    }

    func test_launchRule_noLaunchDate_neverCounts() {
        XCTAssertFalse(OpenRequestRouting.countsAsQuickCopyLaunch(
            hasSessions: false, alreadyFlagged: false, userClaimedApp: false,
            launchDate: nil, now: launch, window: 10))
    }

    func test_launchRule_existingSessionOrFlag_doesNotSetAgain() {
        XCTAssertFalse(OpenRequestRouting.countsAsQuickCopyLaunch(
            hasSessions: true, alreadyFlagged: false, userClaimedApp: false,
            launchDate: launch, now: launch.addingTimeInterval(1), window: 10))
        XCTAssertFalse(OpenRequestRouting.countsAsQuickCopyLaunch(
            hasSessions: false, alreadyFlagged: true, userClaimedApp: false,
            launchDate: launch, now: launch.addingTimeInterval(1), window: 10))
    }

    func test_launchRule_userAlreadyClaimedApp_doesNotCount() {
        XCTAssertFalse(OpenRequestRouting.countsAsQuickCopyLaunch(
            hasSessions: false, alreadyFlagged: false, userClaimedApp: true,
            launchDate: launch, now: launch.addingTimeInterval(1), window: 10))
    }
}
