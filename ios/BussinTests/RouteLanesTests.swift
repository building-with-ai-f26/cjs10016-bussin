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
        XCTAssertTrue(lanes.lines["A"]!.map(p).allSatisfy { abs($0.x) < 0.01 })
    }

    // MARK: Ribbons (Dec 1)

    func testRoutesAFewMetersApartBecomeOneExactRibbon() {
        // Passio draws B 4 m east of A on the same street. B snaps onto A's line, then they split evenly.
        let lanes = RouteLanes(routes: [("A", [c(0, 0), c(0, 400)]), ("B", [c(4, 0), c(4, 400)])], laneWidth: 6)
        for y in [100.0, 200, 300] {
            let ax = xNear(lanes.lines["A"]!, y: y), bx = xNear(lanes.lines["B"]!, y: y)
            XCTAssertEqual(ax, -bx, accuracy: 0.01, "centered on one path at y = \(y)")
            XCTAssertEqual(abs(ax - bx), 6, accuracy: 0.01, "exactly one lane apart at y = \(y)")
        }
    }

    func testABriefOverlapStaysOneLine() {
        // B comes in from the west, runs 40 m up A's street, and leaves east: too short to split.
        let a = [c(0, 0), c(0, 400)]
        let b = [c(-300, 100), c(0, 100), c(0, 140), c(300, 140)]
        let lanes = RouteLanes(routes: [("A", a), ("B", b)], laneWidth: 6)
        XCTAssertEqual(lanes.lines["A"]!.map(p), a.map(p), "A doesn't move")
        XCTAssertEqual(lanes.lines["B"]!.map(p), b.map(p), "B rides A's line, unshifted")
    }

    func testStrandsDontSwapSidesAtACorner() {
        // Both go north, then turn right (east). Whoever is on the right going north stays on the
        // right going east, so the strands don't cross at the corner.
        let route = [c(0, 0), c(0, 300), c(300, 300)]
        let lanes = RouteLanes(routes: [("A", route), ("B", route)], laneWidth: 6)
        let a = lanes.lines["A"]!.map(p), b = lanes.lines["B"]!.map(p)
        func yNear(_ line: [SIMD2<Double>], x: Double) -> Double { line.min { abs($0.x - x) < abs($1.x - x) }!.y }
        let aRightGoingNorth = xNear(lanes.lines["A"]!, y: 150) > xNear(lanes.lines["B"]!, y: 150)
        let aRightGoingEast = yNear(a, x: 150) < yNear(b, x: 150)
        XCTAssertEqual(aRightGoingNorth, aRightGoingEast)
    }

    func testATwoWayRouteAndAnotherMakeTwoStrands() {
        // A goes up the street and back down (Passio has the return 3 m over); B goes up.
        // A's two directions are one strand, B is the other: two strands, one lane apart.
        let a = [c(0, 0), c(0, 400), c(3, 400), c(3, 0)]
        let lanes = RouteLanes(routes: [("A", a), ("B", [c(0, 0), c(0, 400)])], laneWidth: 6)
        let near200 = lanes.lines["A"]!.map(p).filter { abs($0.y - 200) < 5 }.map(\.x)
        XCTAssertGreaterThanOrEqual(near200.count, 2, "both of A's passes")
        XCTAssertEqual(near200.max()! - near200.min()!, 0, accuracy: 0.01, "on top of each other")
        XCTAssertEqual(abs(near200[0] - xNear(lanes.lines["B"]!, y: 200)), 6, accuracy: 0.01)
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

    func testAPointPartWayAlongSitsOnTheDrawnLane() {
        let up = [c(0, 0), c(0, 400)]
        let lanes = RouteLanes(routes: [("A", up), ("B", up)], laneWidth: 6)
        let mid = p(lanes.point(onRoute: "A", fraction: 0.5)!)
        XCTAssertEqual(mid.y, 200, accuracy: 0.5)
        XCTAssertEqual(mid.x, xNear(lanes.lines["A"]!, y: 200), accuracy: 0.01, "in A's lane, not the middle of the street")
        let between = p(lanes.point(onRoute: "A", fraction: 0.5125)!)       // 205 m: between two samples
        XCTAssertEqual(between.y, 205, accuracy: 0.5)
        XCTAssertNil(lanes.point(onRoute: "Z", fraction: 0.5))
    }

    // MARK: The real routes

    private func realRoutes() throws -> [ShuttleRoute] {
        let url = try XCTUnwrap(Bundle(for: MapScreenProbe.self).url(forResource: "passio-stops", withExtension: "json")
            ?? Bundle.main.url(forResource: "passio-stops", withExtension: "json"))
        let payload = try JSONDecoder().decode(PassioStopsPayload.self, from: Data(contentsOf: url))
        return ShuttleCatalog.from(payload: payload).routes
    }

    func testTheRealRoutesLayOutQuicklyAndStayOnTheirStreets() throws {
        let routes = try realRoutes()
        XCTAssertGreaterThanOrEqual(routes.count, 6)
        for laneWidth in [3.0, 20.0] {       // street level, and the whole network on screen
            let start = Date()
            let lanes = RouteLanes(routes: routes.map { ($0.id, $0.coordinates) }, laneWidth: laneWidth)
            let took = Date().timeIntervalSince(start)
            XCTAssertLessThan(took, 0.5, "lanes are rebuilt on the main thread after a zoom")
            // No strand strays farther than the snap distance plus three and a half lanes.
            let limit = RouteLanes.snapWithin + 3.5 * laneWidth
            for r in routes {
                let g = try XCTUnwrap(RouteGeometry.build(route: r, stops: [:]))
                let worst = lanes.lines[r.id]!.map { abs(g.project($0).offsetMeters) }.max() ?? 0
                XCTAssertLessThanOrEqual(worst, limit, "Route \(r.letter) at lane width \(laneWidth)")
            }
        }
    }
}

private final class MapScreenProbe {}
