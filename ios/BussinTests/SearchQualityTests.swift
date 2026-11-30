import XCTest
import CoreLocation
@testable import Bussin

/// The fixes from the Build 4 eval, pinned so they stay fixed. No network needed.
final class SearchQualityTests: XCTestCase {
    func testNicknamesAndTyposFindTheNYUBuilding() {
        XCTAssertEqual(NYUPlaces.matches("palladium").first?.name, "Palladium Hall")
        XCTAssertEqual(NYUPlaces.matches("tandn").first?.name, "NYU Tandon School of Engineering")
        XCTAssertEqual(NYUPlaces.matches("NYU Tandon").first?.name, "NYU Tandon School of Engineering")
        XCTAssertEqual(NYUPlaces.matches("6 metrotech").first?.name, "NYU Tandon School of Engineering")
        XCTAssertEqual(NYUPlaces.matches("pall").first?.name, "Palladium Hall", "the start of a name is enough")
        XCTAssertEqual(NYUPlaces.matches("bobst").first?.name, "Bobst Library")
    }

    func testOrdinaryPlacesAndNonsenseMatchNoBuilding() {
        XCTAssertTrue(NYUPlaces.matches("Union Square").isEmpty)
        XCTAssertTrue(NYUPlaces.matches("Barclays Center").isEmpty)
        XCTAssertTrue(NYUPlaces.matches("!!!🚌!!!").isEmpty)
        XCTAssertTrue(NYUPlaces.matches("ab").isEmpty, "too short to guess")
    }

    func testOneEditApart() {
        XCTAssertTrue(NYUPlaces.oneEditApart("tandn", "tandon"))
        XCTAssertTrue(NYUPlaces.oneEditApart("lipten", "lipton"))
        XCTAssertFalse(NYUPlaces.oneEditApart("tndn", "tandon"))
        XCTAssertFalse(NYUPlaces.oneEditApart("tandon", "tandon"))
    }

    func testAnEmptySearchSaysWhatToTryInsteadOfShowingNothing() {
        let msg = SearchView.emptyMessage(query: "!!!🚌!!!", results: 0, failed: false, waiting: false)
        XCTAssertNotNil(msg)
        XCTAssertTrue(msg!.contains("!!!🚌!!!"))
        XCTAssertNil(SearchView.emptyMessage(query: "tan", results: 0, failed: false, waiting: true),
                     "no message while Apple is still answering")
        XCTAssertNil(SearchView.emptyMessage(query: "tandon", results: 2, failed: false, waiting: false))
        XCTAssertEqual(SearchView.emptyMessage(query: "x", results: 0, failed: true, waiting: false),
                       "Search isn't reachable right now. Check your connection and try again.")
    }

    func testAFarTripMayEndWithALongerWalk() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "stops", withExtension: "json"))
        let catalog = ShuttleCatalog.from(payload: try JSONDecoder().decode(PassioStopsPayload.self, from: Data(contentsOf: url)))
        let stops = Dictionary(uniqueKeysWithValues: catalog.stops.map { ($0.id, $0) })
        let gs = Dictionary(uniqueKeysWithValues: catalog.routes.compactMap { r in
            RouteGeometry.build(route: r, stops: stops).map { (r.id, $0) }
        })
        let a = try XCTUnwrap(catalog.routes.first { $0.letter == "A" })
        let g = try XCTUnwrap(gs[a.id])
        let bus = TrackedBus(bus: LiveBus(id: 1, number: "1", routeId: a.id, coordinate: g.pointCoordinate(at: 0),
                                          headingDegrees: nil, ridersAboard: nil, capacity: nil, isStale: false),
                             distanceAlong: 0, speed: 4)
        let planner = TripPlanner(geometries: gs, stops: stops, buses: [bus])
        let origin = try XCTUnwrap(catalog.stops.first { $0.name == "715 Broadway" }).coordinate
        let barclays = CLLocationCoordinate2D(latitude: 40.6826, longitude: -73.9752)

        let plan = planner.plan(from: origin, to: barclays)
        XCTAssertEqual(plan.verdict, .shuttle, "Route A plus a walk beats an 86-minute walk")
        let o = try XCTUnwrap(plan.options.first)
        XCTAssertEqual(o.routeId, a.id)
        XCTAssertGreaterThan(o.walkFromStop, TripPlanner.maxWalkFromStop)
        XCTAssertLessThanOrEqual(o.walkFromStop, TripPlanner.maxWalkFromStopWhenFar)

        // Close to home, the usual 20-minute limit still holds.
        XCTAssertEqual(TripPlanner.walkFromStopLimit(from: origin, to: origin), TripPlanner.maxWalkFromStop)
    }
}
