import XCTest
@testable import FilmCan

@MainActor
final class TransferProgressTests: XCTestCase {

    // MARK: - overallProgress

    func test_overallProgress_whenFinishedAndNotRunning_returns1() {
        let p = TransferProgress()
        p.isRunning = false
        p.phase = .finished
        p.hasError = false
        p.isCancelled = false
        p.isPaused = false
        XCTAssertEqual(p.overallProgress, 1.0)
    }

    func test_overallProgress_whenRunningWithBytes_returnsFraction() {
        let p = TransferProgress()
        p.isRunning = true
        p.phase = .copying
        p.totalBytes = 1000
        p.cumulativeBytes = 500
        p.filesTotal = 10
        p.filesCompleted = 5
        let result = p.overallProgress
        XCTAssertGreaterThan(result, 0.0)
        XCTAssertLessThan(result, 1.0)
    }

    func test_overallProgress_whenNoTotals_returns0() {
        let p = TransferProgress()
        p.isRunning = true
        p.phase = .copying
        XCTAssertEqual(p.overallProgress, 0.0)
    }

    func test_overallProgress_cancelledDoesNotReturn1WhenFinished() {
        let p = TransferProgress()
        p.isRunning = false
        p.phase = .finished
        p.isCancelled = true
        XCTAssertNotEqual(p.overallProgress, 1.0)
    }

    // MARK: - resetProgress

    func test_resetProgress_clearsAllState() {
        let p = TransferProgress()
        p.isRunning = true
        p.phase = .verifying
        p.verificationHasStarted = true
        p.verificationIsActive = true
        p.verificationBytesCompleted = 999
        p.verificationFilesCompleted = 5
        p.resetProgress()
        XCTAssertFalse(p.isRunning)
        XCTAssertEqual(p.phase, .idle)
        XCTAssertFalse(p.verificationHasStarted)
        XCTAssertFalse(p.verificationIsActive)
        XCTAssertEqual(p.verificationBytesCompleted, 0)
        XCTAssertEqual(p.verificationFilesCompleted, 0)
    }
}
