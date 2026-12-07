import XCTest
import CoreLocation
import simd
@testable import Bussin

/// Stops drawn on their line, one per ribbon (Dec 7). Fake routes running north up x = 0, in
/// meters from a corner.
final class StopPlacementTests: XCTestCase {
    private let plane = RouteLanes.Plane(origin: .init(latitude: 40.73, longitude: -73.99))
    private func c(_ x: Double, _ y: Double) -> CLLocationCoordinate2D { plane.coordinate(SIMD2(x, y)) }
    private func p(_ c: CLLocationCoordinate2D) -> SIMD2<Double> { plane.point(c) }

    private func route(_ id: String, _ coords: [CLLocationCoordinate2D]) -> ShuttleRoute {
        ShuttleRoute(id: id, name: "Route \(id)", letter: id, colorHex: "#000000", coordinates: coords, stopIds: [])
    }

    private func geometries(_ routes: [ShuttleRoute]) throws -> [String: RouteGeometry] {
        var out: [String: RouteGeometry] = [:]
        for r in routes { out[r.id] = try XCTUnwrap(RouteGeometry.build(route: r, stops: [:])) }
        return out
    }

    /// A stop at the curb, 8 m east of a route alone on its street.
    func testAStopBesideItsLineIsDrawnOnIt() throws {
        let a = route("A", [c(0, 0), c(0, 400)])
        let stop = ShuttleStop(id: "s", name: "Curb", coordinate: c(8, 200), routeIds: ["A"])
        let placed = StopPlacement(stops: [stop], geometries: try geometries([a]), lanes: nil, laneRouteIds: [])
        let at = p(try XCTUnwrap(placed.coordinate(of: "s", inColor: { _ in true })))
        XCTAssertEqual(at.x, 0, accuracy: 0.5)
        XCTAssertEqual(at.y, 200, accuracy: 0.5)
    }

    /// Two routes share the street as a two-strand ribbon. The stop sits between the strands,
    /// in the middle of the ribbon, not on one edge of it.
    func testAStopOnARibbonSitsInItsMiddle() throws {
        let a = route("A", [c(0, 0), c(0, 400)]), b = route("B", [c(0, 0), c(0, 400)])
        let lanes = RouteLanes(routes: [("A", a.coordinates), ("B", b.coordinates)], laneWidth: 6)
        let stop = ShuttleStop(id: "s", name: "Shared", coordinate: c(8, 200), routeIds: ["A", "B"])
        let placed = StopPlacement(stops: [stop], geometries: try geometries([a, b]), lanes: lanes, laneRouteIds: ["A", "B"])
        let at = p(try XCTUnwrap(placed.coordinate(of: "s", inColor: { _ in true })))
        XCTAssertEqual(at.x, 0, accuracy: 0.5)
    }

    /// With Route A open, B goes gray and is drawn on its own line under A. The stop then sits on
    /// A's strand, the one in color.
    func testWithOneRouteInColorTheStopSitsOnItsStrand() throws {
        let a = route("A", [c(0, 0), c(0, 400)]), b = route("B", [c(0, 0), c(0, 400)])
        let lanes = RouteLanes(routes: [("A", a.coordinates), ("B", b.coordinates)], laneWidth: 6)
        let stop = ShuttleStop(id: "s", name: "Shared", coordinate: c(8, 200), routeIds: ["A", "B"])
        let placed = StopPlacement(stops: [stop], geometries: try geometries([a, b]), lanes: lanes, laneRouteIds: ["A", "B"])
        let at = p(try XCTUnwrap(placed.coordinate(of: "s", inColor: { $0 == "A" })))
        let aStrand = p(lanes.shift([c(0, 200)], onRoute: "A")[0])
        XCTAssertEqual(at.x, aStrand.x, accuracy: 0.5)
        XCTAssertEqual(abs(at.x), 3, accuracy: 0.5, "half a lane off the middle")
    }

    /// A route that only passes a block away doesn't drag the stop onto its street.
    func testARouteOnAnotherStreetDoesNotMoveTheStop() throws {
        let a = route("A", [c(0, 0), c(0, 400)]), far = route("B", [c(80, 0), c(80, 400)])
        let stop = ShuttleStop(id: "s", name: "Curb", coordinate: c(5, 200), routeIds: ["B", "A"])
        let placed = StopPlacement(stops: [stop], geometries: try geometries([a, far]), lanes: nil, laneRouteIds: [])
        let at = p(try XCTUnwrap(placed.coordinate(of: "s", inColor: { _ in true })))
        XCTAssertEqual(at.x, 0, accuracy: 0.5)
    }
}
