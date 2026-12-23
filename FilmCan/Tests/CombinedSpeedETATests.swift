import XCTest
@testable import FilmCan

/// Unit tests for the combined-throughput speed/ETA math (FanOutCopier).
/// `throughput` is the measured combined (copy+verify) bytes/sec from the
/// sliding window; these test the pure conversion to displayed speed and ETA.
final class CombinedSpeedETATests: XCTestCase {

    private let GB: Int64 = 1_000_000_000

    /// Paranoid: combinedTotal is 2x data, so the ETA counts the verify pass —
    /// never the optimistic copy-only estimate — and the speed is the effective
    /// copy rate (throughput ÷ 2), not the measured throughput.
    func test_paranoid_speedHalvedAndEtaCountsVerify() {
        let copyTotal = 459 * GB
        // 300 MB/s combined throughput, 48 GB combined done.
        let r = FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 48 * GB, combinedTotal: 2 * copyTotal,
            copyTotal: copyTotal, throughput: 300_000_000)

        // Effective copy rate = 300 / 2 = 150 MB/s.
        XCTAssertEqual(r.speed, 150_000_000, accuracy: 1_000_000)
        // ETA = remaining combined (918-48=870 GB) / 300 MB/s = 2900s.
        XCTAssertEqual(try XCTUnwrap(r.eta), 2900, accuracy: 1)
        // ~2x the naive copy-only ETA (remaining copy / throughput).
        let copyOnly = Double(copyTotal - 48 * GB) / 300_000_000
        XCTAssertGreaterThan(try XCTUnwrap(r.eta), copyOnly * 1.8)
    }

    func test_verifyOff_factorOne() {
        let copyTotal = 100 * GB
        let r = FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 50 * GB, combinedTotal: copyTotal,
            copyTotal: copyTotal, throughput: 500_000_000)
        XCTAssertEqual(r.speed, 500_000_000, accuracy: 1_000_000)
        XCTAssertEqual(try XCTUnwrap(r.eta), 100, accuracy: 1) // 50GB / 500MB/s
    }

    /// At a steady throughput the ETA decreases as combined work advances.
    func test_etaDecreasesAsWorkAdvances() {
        let copyTotal = 100 * GB
        let total = 2 * copyTotal
        let a = FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 10 * GB, combinedTotal: total, copyTotal: copyTotal, throughput: 1_000_000_000)
        let b = FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 80 * GB, combinedTotal: total, copyTotal: copyTotal, throughput: 1_000_000_000)
        let c = FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 180 * GB, combinedTotal: total, copyTotal: copyTotal, throughput: 1_000_000_000)
        XCTAssertGreaterThan(try XCTUnwrap(a.eta), try XCTUnwrap(b.eta))
        XCTAssertGreaterThan(try XCTUnwrap(b.eta), try XCTUnwrap(c.eta))
    }

    /// The ETA depends only on remaining work and throughput, not on how the
    /// done work splits between copy and verify — so it is stable across the
    /// verify swing (same combinedDone + throughput → same ETA).
    func test_etaStableRegardlessOfCopyVerifySplit() {
        let copyTotal = 100 * GB
        let total = 2 * copyTotal
        let a = FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 90 * GB, combinedTotal: total, copyTotal: copyTotal, throughput: 3_000_000_000)
        let b = FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 90 * GB, combinedTotal: total, copyTotal: copyTotal, throughput: 3_000_000_000)
        XCTAssertEqual(try XCTUnwrap(a.eta), try XCTUnwrap(b.eta), accuracy: 0.001)
    }

    func test_verifyTail_fast_showsRawReadSpeed() {
        let r = FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 150 * GB, combinedTotal: 200 * GB, copyTotal: 100 * GB,
            throughput: 200_000_000, verifyTailReadPasses: 1)
        XCTAssertEqual(r.speed, 200_000_000, accuracy: 1_000_000)
        XCTAssertEqual(try XCTUnwrap(r.eta), 250, accuracy: 1)
    }

    func test_verifyTail_paranoid_showsRawReadSpeed() {
        let r = FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 150 * GB, combinedTotal: 200 * GB, copyTotal: 100 * GB,
            throughput: 200_000_000, verifyTailReadPasses: 2)
        XCTAssertEqual(r.speed, 400_000_000, accuracy: 1_000_000)
    }

    func test_guards_returnNoneOnZeroThroughput() {
        XCTAssertNil(FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 10, combinedTotal: 100, copyTotal: 100, throughput: 0).eta)
        XCTAssertNil(FanOutCopier.computeCombinedSpeedETA(
            combinedDone: 0, combinedTotal: 100, copyTotal: 100, throughput: 100).eta)
    }

    func test_combinedWork_fastMode_includesVerifyBoth() {
        // Fast re-reads every destination too: the verify pass is real work, so
        // the ETA must count it (it used to drop to "Estimating…" at copy end).
        let w = FanOutCopier.combinedWork(
            copyDone: 50, copyTotal: 100, verifyDone: 30, verifyMode: .fast)
        XCTAssertEqual(w.done, 80)
        XCTAssertEqual(w.total, 200)
    }

    func test_combinedWork_paranoid_includesVerifyBoth() {
        let w = FanOutCopier.combinedWork(
            copyDone: 50, copyTotal: 100, verifyDone: 30, verifyMode: .paranoid)
        XCTAssertEqual(w.done, 80, "paranoid: done = copy + verify")
        XCTAssertEqual(w.total, 200, "paranoid: total = copy + verify total")
    }

    func test_combinedWork_off_isCopyOnly() {
        let w = FanOutCopier.combinedWork(
            copyDone: 50, copyTotal: 100, verifyDone: 30, verifyMode: .off)
        XCTAssertEqual(w.done, 50)
        XCTAssertEqual(w.total, 100)
    }

    func test_fastMode_verifyOnlyTail_hasETA() {
        // Copy done, half the verify pass left: an estimate must exist.
        let w = FanOutCopier.combinedWork(
            copyDone: 100, copyTotal: 100, verifyDone: 50, verifyMode: .fast)
        let r = FanOutCopier.computeCombinedSpeedETA(
            combinedDone: w.done, combinedTotal: w.total, copyTotal: 100, throughput: 10)
        XCTAssertEqual(r.eta ?? 0, 5, accuracy: 0.001)
    }

    func test_paranoidVerifyInFlight_sourcePassFillsFirstHalf() {
        XCTAssertEqual(FanOutCopier.paranoidVerifyInFlight(
            pass: .sourceReread, bytesRead: 0, fileSize: 100), 0)
        XCTAssertEqual(FanOutCopier.paranoidVerifyInFlight(
            pass: .sourceReread, bytesRead: 100, fileSize: 100), 50)
    }

    func test_paranoidVerifyInFlight_destPassFillsSecondHalf() {
        XCTAssertEqual(FanOutCopier.paranoidVerifyInFlight(
            pass: .destReread, bytesRead: 0, fileSize: 100), 50)
        XCTAssertEqual(FanOutCopier.paranoidVerifyInFlight(
            pass: .destReread, bytesRead: 100, fileSize: 100), 100)
    }

    func test_paranoidVerifyInFlight_oddSize_reachesFileSize() {
        XCTAssertEqual(FanOutCopier.paranoidVerifyInFlight(
            pass: .destReread, bytesRead: 101, fileSize: 101), 101)
    }

    func test_emaThroughput_seedsWithFirstSample() {
        XCTAssertEqual(
            FanOutCopier.emaThroughput(previous: nil, raw: 300, alphaUp: 0.1, alphaDown: 0.4),
            300, accuracy: 0.001)
    }

    func test_emaThroughput_risingRate_blendsSlowly() {
        // raw > previous → alphaUp: 100 + 0.1*(200-100) = 110
        XCTAssertEqual(
            FanOutCopier.emaThroughput(previous: 100, raw: 200, alphaUp: 0.1, alphaDown: 0.4),
            110, accuracy: 0.001)
    }

    func test_emaThroughput_fallingRate_blendsFast() {
        // raw < previous → alphaDown: 200 + 0.4*(100-200) = 160
        XCTAssertEqual(
            FanOutCopier.emaThroughput(previous: 200, raw: 100, alphaUp: 0.1, alphaDown: 0.4),
            160, accuracy: 0.001)
    }

    func test_emaThroughput_reactsFasterToSlowdownThanSpeedup() {
        // Same ±100 step: falling moves the average more than rising (conservative).
        let rose = FanOutCopier.emaThroughput(previous: 100, raw: 200, alphaUp: 0.1, alphaDown: 0.4)
        let fell = FanOutCopier.emaThroughput(previous: 200, raw: 100, alphaUp: 0.1, alphaDown: 0.4)
        XCTAssertLessThan(abs(rose - 100), abs(fell - 200), "slowdowns must track faster than speedups")
    }
}

/// QA 2026-12-10 G2/#4: the readout showed about half the real copy rate.
final class DisplayedSpeedTests: XCTestCase {
    func test_copying_showsMeasuredCopyRate_notHalfCombined() {
        let t0 = Date(timeIntervalSince1970: 1000)
        let samples: [(t: Date, done: Int64)] = [(t0, 0), (t0.addingTimeInterval(5), 110_000_000)]
        let rate = FanOutCopier.windowedRate(samples, now: t0.addingTimeInterval(5))
        XCTAssertEqual(try XCTUnwrap(rate), 22_000_000, accuracy: 1)
        // Verify not started on a big clip: combined 22 MB/s ÷ 2 = 11 MB/s shown before.
        XCTAssertEqual(FanOutCopier.displayedSpeed(combinedSpeed: 11_000_000, copyRate: rate),
                       22_000_000, accuracy: 1)
    }

    func test_verifyTailOrNoCopyMovement_keepsCombinedSpeed() {
        XCTAssertEqual(FanOutCopier.displayedSpeed(combinedSpeed: 30, copyRate: nil), 30)
        XCTAssertEqual(FanOutCopier.displayedSpeed(combinedSpeed: 30, copyRate: 0), 30)
    }

    func test_windowedRate_needsHalfASecond() {
        let t0 = Date(timeIntervalSince1970: 1000)
        XCTAssertNil(FanOutCopier.windowedRate([(t0, 0)], now: t0.addingTimeInterval(0.2)))
        XCTAssertNil(FanOutCopier.windowedRate([], now: t0))
    }
}
