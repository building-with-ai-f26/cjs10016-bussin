import XCTest
import CoreLocation
import simd
@testable import Bussin

/// Shared streets side by side (Nov 30). Fake routes on a small grid, in meters from a corner.
final class RouteLanesTests: XCTestCase {
    private let plane = RouteLanes.Plane(origin: .init(latitude: 40.73, longitude: -73.99))
    private func c(_ x: Double, _ y: Double) -> CLLocationCoordinate2D { plane.coordinate(SIMD2(x, y)) }
    private func p(_ c: CLLocationCoordinate2D) -> SIMD2<Double> { plane.point(c) }

    /// How far a shifted line sits from x = 0, at height y (for lines running north).
    private func xNear(_ line: [CLLocationCoordinate2D], y: Double) -> Double {
        line.map(p).min { abs($0.y - y) < abs($1.y - y) }!.x
    }

    func testTwoRoutesOnOneStreetSplitIntoTwoLanes() {
        // Both run north up x = 0 for 400 m.
        let a = [c(0, 0), c(0, 400)], b = [c(0, 0), c(0, 400)]
        let lanes = RouteLanes(routes: [("A", a), ("B", b)], laneWidth: 6)
        let ax = xNear(lanes.lines["A"]!, y: 200), bx = xNear(lanes.lines["B"]!, y: 200)
        XCTAssertEqual(ax, -bx, accuracy: 0.01, "equal and opposite")
        XCTAssertEqual(abs(ax - bx), 6, accuracy: 0.01, "one lane width apart")
    }

    func testTheOrderHoldsEvenWhenRoutesRunOppositeWays() {
        // A runs north, B runs south on the same street: they must still sit on opposite sides,
        // and in the same order they'd have running the same way.
        let same = RouteLanes(routes: [("A", [c(0, 0), c(0, 400)]), ("B", [c(0, 0), c(0, 400)])], laneWidth: 6)
        let opposite = RouteLanes(routes: [("A", [c(0, 0), c(0, 400)]), ("B", [c(0, 400), c(0, 0)])], laneWidth: 6)
        XCTAssertEqual(xNear(same.lines["A"]!, y: 200), xNear(opposite.lines["A"]!, y: 200), accuracy: 0.01)
        XCTAssertEqual(xNear(same.lines["B"]!, y: 200), xNear(opposite.lines["B"]!, y: 200), accuracy: 0.01)
        XCTAssertNotEqual(xNear(opposite.lines["A"]!, y: 200).sign, xNear(opposite.lines["B"]!, y: 200).sign)
    }

    func testThreeRoutesTakeThreeLanesInLetterOrder() {
        let up = [c(0, 0), c(0, 400)]
        let lanes = RouteLanes(routes: [("A", up), ("E", up), ("W", up)], laneWidth: 5)
        let xs = ["A", "E", "W"].map { xNear(lanes.lines[$0]!, y: 200) }
        XCTAssertEqual(xs[1], 0, accuracy: 0.01, "the middle route stays in the middle")
        XCTAssertEqual(abs(xs[0] - xs[2]), 10, accuracy: 0.01)
        XCTAssertEqual(Set(xs.map { $0.sign }).count, 2, "the outer two sit on opposite sides")
    }

    func testARouteAloneIsNotMoved() {
        let a = [c(0, 0), c(0, 400)], far = [c(300, 0), c(300, 400)]
        let lanes = RouteLanes(routes: [("A", a), ("B", far)], laneWidth: 6)
        XCTAssertEqual(lanes.lines["A"]!.map(p), a.map(p), "200+ m apart: nothing shared, line unchanged")
    }

    func testACrossingStreetIsNotShared() {
        // B crosses A at right angles: only the crossing point is near, and it isn't parallel.
        let a = [c(0, 0), c(0, 400)], b = [c(-200, 200), c(200, 200)]
        let lanes = RouteLanes(routes: [("A", a), ("B", b)], laneWidth: 6)
        XCTAssertEqual(lanes.lines["A"]!.map(p), a.map(p))
    }

    func testTheShiftEasesInWhereARouteJoins() {
        // B joins A's street at y = 200 and runs with it to y = 400.
        let a = [c(0, 0), c(0, 400)], b = [c(-300, 200), c(0, 200), c(0, 400)]
        let lanes = RouteLanes(routes: [("A", a), ("B", b)], laneWidth: 6)
        let line = lanes.lines["A"]!
        XCTAssertEqual(xNear(line, y: 100), 0, accuracy: 0.01, "alone before the join")
        XCTAssertEqual(abs(xNear(line, y: 320)), 3, accuracy: 0.01, "half a lane once shared")
        let mid = abs(xNear(line, y: 200))
        XCTAssertGreaterThan(mid, 0, "partway through the ramp, not a jump")
        XCTAssertLessThan(mid, 3)
    }

    func testARouteDoublingBackOnItselfIsNotSplit() {
        // Up the street and back down on the same line: only other routes count, so no shift.
        let a = [c(0, 0), c(0, 400), c(0, 0)]
        let lanes = RouteLanes(routes: [("A", a)], laneWidth: 6)
        XCTAssertEqual(lanes.lines["A"]!.map(p), a.map(p))
    }

    func testAStretchOfARouteFollowsItsLane() {
        let up = [c(0, 0), c(0, 400)]
        let lanes = RouteLanes(routes: [("A", up), ("B", up)], laneWidth: 6)
        let ride = lanes.shift([c(0, 150), c(0, 250)], onRoute: "A")
        XCTAssertEqual(p(ride[0]).x, xNear(lanes.lines["A"]!, y: 150), accuracy: 0.01)
        let unknown = p(lanes.shift([c(0, 150)], onRoute: "Z")[0])
        XCTAssertEqual(unknown.x, 0, accuracy: 1e-6, "unknown route: unchanged")
        XCTAssertEqual(unknown.y, 150, accuracy: 1e-6)
    }
}
