import XCTest
@testable import FilmCan

final class UIWordingRulesTests: XCTestCase {
    func test_movieTabStep_wrapsAndHandlesNoSelection() {
        let ids = [UUID(), UUID(), UUID()]
        XCTAssertEqual(MovieTabStep.target(from: ids[0], in: ids, by: 1), ids[1])
        XCTAssertEqual(MovieTabStep.target(from: ids[2], in: ids, by: 1), ids[0])
        XCTAssertEqual(MovieTabStep.target(from: ids[0], in: ids, by: -1), ids[2])
        XCTAssertEqual(MovieTabStep.target(from: nil, in: ids, by: 1), ids[0])
        XCTAssertNil(MovieTabStep.target(from: nil, in: [], by: 1))
    }

    func test_menuState_greysOutWhatWouldDoNothing() {
        let idle = MainWindowMenuState(hasMovie: true, isRunning: false, movieCount: 1)
        XCTAssertTrue(idle.canStartBackup && idle.canAddDrives && !idle.canStepMovie)
        let running = MainWindowMenuState(hasMovie: true, isRunning: true, movieCount: 2)
        XCTAssertTrue(!running.canStartBackup && !running.canAddDrives && running.canStepMovie)
        let empty = MainWindowMenuState(hasMovie: false, isRunning: false, movieCount: 0)
        XCTAssertTrue(!empty.canStartBackup && !empty.canShowMovieSettings && !empty.canStepMovie)
    }

    func test_unmountedDrive_keepsItsName() {
        XCTAssertEqual(DriveUtilities.unmountedVolumeName(for: "/Volumes/BACKUP 1/a/b"), "BACKUP 1")
        XCTAssertEqual(DriveUtilities.unmountedVolumeName(for: "/Volumes/BACKUP"), "BACKUP")
        XCTAssertNil(DriveUtilities.unmountedVolumeName(for: "/Users/me/x"))
        XCTAssertEqual(DriveUtilities.summary(for: "/Volumes/FilmCanNoSuchDrive/x").name, "FilmCanNoSuchDrive")
    }
}
