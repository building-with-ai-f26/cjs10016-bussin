import XCTest
@testable import Bussin

/// Buses slide along their line between feed updates (Dec 1).
final class BusGlideTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    func testItSlidesSmoothlyToTheNewSpot() {
        var g = BusGlide(at: 100, now: t0, length: 2000, isLoop: false)
        g.retarget(146, now: t0)
        XCTAssertEqual(g.distance(at: t0), 100, accuracy: 0.001)
        XCTAssertEqual(g.distance(at: at(BusGlide.duration / 2)), 123, accuracy: 0.001, "halfway there")
        XCTAssertEqual(g.distance(at: at(BusGlide.duration + 5)), 146, accuracy: 0.001, "then waits")
        XCTAssertFalse(g.isMoving(at: at(BusGlide.duration + 5)))
    }

    func testAnEarlyUpdateCarriesOnFromWhereTheBusIsDrawn() {
        var g = BusGlide(at: 100, now: t0, length: 2000, isLoop: false)
        g.retarget(146, now: t0)
        let drawn = g.distance(at: at(2.3))      // partway
        g.retarget(190, now: at(2.3))
        XCTAssertEqual(g.distance(at: at(2.3)), drawn, accuracy: 0.001, "no jump when the update lands")
    }

    func testGPSWobbleBackwardsHoldsStill() {
        var g = BusGlide(at: 500, now: t0, length: 2000, isLoop: false)
        g.retarget(480, now: at(1))
        XCTAssertEqual(g.distance(at: at(3)), 500, accuracy: 0.001, "doesn't back up 20 m")
    }

    func testABigJumpIsTakenAtOnce() {
        var g = BusGlide(at: 100, now: t0, length: 5000, isLoop: false)
        g.retarget(1500, now: at(1))
        XCTAssertEqual(g.distance(at: at(1)), 1500, accuracy: 0.001, "a reroute or glitch: no slow slide across town")
        g.retarget(1300, now: at(2))
        XCTAssertEqual(g.distance(at: at(2)), 1300, accuracy: 0.001, "far behind is a real move, not wobble")
    }

    func testItSlidesThroughTheStartOfALoop() {
        var g = BusGlide(at: 1980, now: t0, length: 2000, isLoop: true)
        g.retarget(30, now: t0)
        XCTAssertEqual(g.distance(at: at(BusGlide.duration / 2)), 5, accuracy: 0.001, "1980 → 2000/0 → 30, not backwards")
        XCTAssertEqual(g.distance(at: at(BusGlide.duration)), 30, accuracy: 0.001)
    }
}
