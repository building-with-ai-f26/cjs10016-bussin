import XCTest
@testable import Bussin

/// Buses drive along their line at a steady speed between feed updates (Dec 1).
final class BusGlideTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    /// A bus doing a steady 10 m/s, reported every 4 seconds right where it should be.
    private func steady(updates: Int, jitter: [Double] = []) -> BusGlide {
        var g = BusGlide(at: 100, now: t0, length: 5000, isLoop: false)
        for k in 0..<updates {
            let t = Double(k) * 4
            g.retarget(100 + 10 * t + (k < jitter.count ? jitter[k] : 0), pace: 10, now: at(t))
        }
        return g
    }

    func testASteadyBusMovesAtASteadySpeed() {
        let g = steady(updates: 5)
        // Between the 4th and 5th reports, sampled every quarter second: always 10 m/s, no pauses.
        for k in 0..<16 {
            let t = 16 + Double(k) * 0.25
            XCTAssertEqual(g.currentSpeed(at: at(t)), 10, accuracy: 0.5, "at \(t) s")
        }
        XCTAssertEqual(g.distance(at: at(18)), 280, accuracy: 3, "on schedule")
    }

    func testAReportNeverMakesItJump() {
        var g = steady(updates: 3)
        let before = g.distance(at: at(8.0)), speedBefore = g.currentSpeed(at: at(8.0))
        g.retarget(195, pace: 10, now: at(8.0))      // a wobbly report, 5 m short
        XCTAssertEqual(g.distance(at: at(8.0)), before, accuracy: 0.001, "same spot the moment it lands")
        XCTAssertEqual(g.currentSpeed(at: at(8.0)), speedBefore, accuracy: 0.001, "and the same speed, easing from there")
        XCTAssertEqual(g.distance(at: at(8.05)) - before, speedBefore * 0.05, accuracy: 0.01, "no kink in the first frame")
    }

    func testGPSWobbleChangesTheSpeedALittleNotThePosition() {
        let g = steady(updates: 6, jitter: [0, 8, -8, 8, -8, 8])
        for k in 0..<16 {
            let v = g.currentSpeed(at: at(20 + Double(k) * 0.25))
            XCTAssertGreaterThan(v, 7, "never stops for wobble")
            XCTAssertLessThan(v, 13)
        }
    }

    func testABusThatStopsIsNotDrawnBackingUp() {
        var g = steady(updates: 3)                    // moving at 10 m/s, at 200 m by t = 8
        var last = g.distance(at: at(8))
        for k in 3..<8 { g.retarget(200, pace: 10, now: at(Double(k) * 4)) }    // it's parked at 200
        for k in 0..<80 {
            let d = g.distance(at: at(8 + Double(k) * 0.25))
            XCTAssertGreaterThanOrEqual(d, last - 0.001, "never backwards")
            last = d
        }
        XCTAssertLessThan(g.distance(at: at(30)) - 200, 70, "runs on a little, then waits")
        XCTAssertFalse(g.isMoving(at: at(60)))
    }

    func testItWaitsIfTheFeedGoesQuiet() {
        let g = steady(updates: 3)                    // last report at t = 8, at 180 m
        XCTAssertFalse(g.isMoving(at: at(30)), "no news for 20 s: it stops instead of driving off")
    }

    func testABigJumpIsTakenAtOnce() {
        var g = steady(updates: 2)
        g.retarget(1500, pace: 10, now: at(8))
        XCTAssertEqual(g.distance(at: at(8)), 1500, accuracy: 0.001, "a reroute or glitch: no slow slide across town")
        g.retarget(1200, pace: 10, now: at(9))
        XCTAssertEqual(g.distance(at: at(9)), 1200, accuracy: 0.001, "far behind is a real move, not wobble")
    }

    func testItDrivesThroughTheStartOfALoop() {
        var g = BusGlide(at: 1980, now: t0, length: 2000, isLoop: true)
        g.retarget(1980, pace: 10, now: t0)
        g.retarget(2020 - 2000, pace: 10, now: at(4))   // reported 20 m past the start
        let d = g.distance(at: at(6))
        XCTAssertTrue(d < 100, "wrapped onto the start of the loop, not sent backwards: \(d)")
    }
}
