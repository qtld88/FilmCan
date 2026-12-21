import XCTest
@testable import FilmCan

final class DestinationCardWordingTests: XCTestCase {
    private func row(_ status: DestStatus, skipped: Int = 3, total: Int = 6) -> DestProgress {
        DestProgress(id: "/d", displayName: "d", status: status,
                     bytesTotal: 100, filesTotal: total, filesSkipped: skipped)
    }

    func test_holdsBackup_onlyWhenCompleteAndSameSize() {
        XCTAssertTrue(row(.complete).holdsBackup(of: 100))
        XCTAssertFalse(row(.complete).holdsBackup(of: 150), "a card was added since")
        XCTAssertFalse(row(.active).holdsBackup(of: 100))
        XCTAssertFalse(row(.failed(.full)).holdsBackup(of: 100))
        XCTAssertFalse(DestProgress(id: "/d", displayName: "d", status: .complete).holdsBackup(of: 0))
    }

    func test_skipText_doesNotSayCopyingOnceEnded() {
        for status in [DestStatus.complete, .failed(.ioError("x"))] {
            XCTAssertEqual(InlineFanOutProgress.skipText(for: row(status), multiDestination: true),
                           "3 files already here before this run")
        }
        XCTAssertEqual(InlineFanOutProgress.skipText(for: row(.failed(.full), skipped: 1), multiDestination: false),
                       "1 file already here before this run")
    }

    func test_skipText_whileRunning_andUpToDate() {
        XCTAssertTrue(InlineFanOutProgress.skipText(for: row(.active), multiDestination: false).hasPrefix("Resuming"))
        XCTAssertEqual(InlineFanOutProgress.skipText(for: row(.complete, skipped: 6), multiDestination: true),
                       "Already backed up — 6 files here, nothing to copy")
    }
}
