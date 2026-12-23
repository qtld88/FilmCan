import XCTest
@testable import FilmCan

@MainActor
final class ReportJobsTests: XCTestCase {
    func test_reportHoldsItsDestinationAndCallsIdleAtTheEnd() {
        let jobs = ReportJobs()
        var idle = 0
        jobs.onIdle = { idle += 1 }
        let drive = "/Volumes/ReportJobsTest-\(UUID().uuidString)"
        let a = jobs.begin(destinations: [drive + "/Day01"])
        let b = jobs.begin(destinations: [drive])
        XCTAssertEqual(jobs.running, 2)
        XCTAssertTrue(VolumesInUse.shared.isBusy(path: drive + "/A001/clip.mov"))
        jobs.end(a)
        XCTAssertEqual(idle, 0)
        XCTAssertTrue(VolumesInUse.shared.isBusy(path: drive))
        jobs.end(b)
        XCTAssertEqual(jobs.running, 0)
        XCTAssertEqual(idle, 1)
        XCTAssertFalse(VolumesInUse.shared.isBusy(path: drive))
        jobs.end(b)
        XCTAssertEqual(jobs.running, 0, "ending twice changes nothing")
        XCTAssertEqual(idle, 1)
    }

    func test_quickCopyQuitWaitsForReports() {
        XCTAssertTrue(QuickCopyCoordinator.shouldQuit(launchedForQuickCopy: true, hasSessions: false,
                                                      transfersActive: false, reportsRunning: 0))
        XCTAssertFalse(QuickCopyCoordinator.shouldQuit(launchedForQuickCopy: true, hasSessions: false,
                                                       transfersActive: false, reportsRunning: 1))
        XCTAssertFalse(QuickCopyCoordinator.shouldQuit(launchedForQuickCopy: false, hasSessions: false,
                                                       transfersActive: false, reportsRunning: 0))
        XCTAssertFalse(QuickCopyCoordinator.shouldQuit(launchedForQuickCopy: true, hasSessions: true,
                                                       transfersActive: false, reportsRunning: 0))
        XCTAssertFalse(QuickCopyCoordinator.shouldQuit(launchedForQuickCopy: true, hasSessions: false,
                                                       transfersActive: true, reportsRunning: 0))
    }
}
