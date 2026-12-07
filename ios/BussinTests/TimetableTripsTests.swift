import XCTest
import CoreLocation
@testable import Bussin

/// "Arrive by" tomorrow morning, planned from NYU's timetable (Dec 2).
final class TimetableTripsTests: XCTestCase {
    /// A time on Wed Dec 2 (day 2) or Thu Dec 3 (day 3), 2026, New York.
    private func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        DaySchedule.calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    // A 4 km square loop. The first stop "hub" is at 0, "far" at 2000 m, "near" at 3500 m.
    private let plane = RouteLanes.Plane(origin: CLLocationCoordinate2D(latitude: 40.73, longitude: -73.99))
    private lazy var corners = [SIMD2(0.0, 0), SIMD2(0, 1000), SIMD2(1000, 1000), SIMD2(1000, 0), SIMD2(0, 0)].map(plane.coordinate)
    private lazy var stops: [String: ShuttleStop] = [
        "hub": ShuttleStop(id: "hub", name: "715 Broadway", coordinate: corners[0], routeIds: ["F"]),
        "far": ShuttleStop(id: "far", name: "Far", coordinate: corners[2], routeIds: ["F"]),
        "near": ShuttleStop(id: "near", name: "Near", coordinate: plane.coordinate(SIMD2(500, 0)), routeIds: ["F"]),
    ]
    private lazy var loop: RouteGeometry = {
        let route = ShuttleRoute(id: "F", name: "Route F", letter: "F", colorHex: "#3CB371", coordinates: corners,
                                 stopIds: ["hub", "far", "near", "hub"])
        return RouteGeometry.build(route: route, stops: stops)!
    }()

    private func trips(_ deps: [Date], now: Date, stopTimes: StopTimes? = nil) -> TimetableTrips {
        TimetableTrips(geometries: ["F": loop], stops: stops, schedules: deps.isEmpty ? [:] : ["F": deps],
                       stopTimes: stopTimes, now: now)
    }

    private var tomorrowMorning: [Date] { [at(3, 8, 0), at(3, 8, 30), at(3, 9, 0), at(3, 9, 30)] }

    // MARK: The pace

    func testRouteFAtTheTimetablePaceMatchesNYUsSheet() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "stops", withExtension: "json"))
        let catalog = ShuttleCatalog.from(payload: try JSONDecoder().decode(PassioStopsPayload.self, from: Data(contentsOf: url)))
        let byId = Dictionary(uniqueKeysWithValues: catalog.stops.map { ($0.id, $0) })
        let f = try XCTUnwrap(catalog.routes.first { $0.letter == "F" })
        let g = try XCTUnwrap(RouteGeometry.build(route: f, stops: byId))
        let third = try XCTUnwrap(g.stopDistances.first { $0.stopId == "6574" }, "Third Avenue At 14th Street")
        let t = TimetableTrips(geometries: [f.id: g], stops: byId, schedules: [:], now: at(2, 22, 0))
        // NYU's sheet: leaves 715 Broadway 1:30, at 3rd Ave & 14th St 1:36. Boarding there, Bussin must
        // not say later than that, or you'd miss it. Getting off there, about 8 minutes is fine.
        let board = t.offset(f.id, stopId: "6574", distance: third.distance, departure: at(3, 13, 30), boarding: true) / 60
        let alight = t.offset(f.id, stopId: "6574", distance: third.distance, departure: at(3, 13, 30)) / 60
        XCTAssertEqual(board, 6, accuracy: 0.5)
        XCTAssertLessThanOrEqual(board, 6.25)
        XCTAssertEqual(alight, 8, accuracy: 1)
        XCTAssertEqual(g.length / TimetableTrips.pace / 60, 34, accuracy: 3, "the sheet's loop takes 34 minutes")
    }

    // MARK: Picking the trip

    func testArriveByNineTomorrowTakesTheLatestTripThatMakesIt() throws {
        var t = trips(tomorrowMorning, now: at(2, 22, 0))
        let deadline = at(3, 9, 0).timeIntervalSince(t.now)
        let o = try XCTUnwrap(t.option(routeId: "F", from: corners[0], to: corners[2], deadline: deadline))
        // The 8:30 reaches Far 2000 m / 2.6 m/s = about 12.8 minutes later; the 9:00 would be late.
        XCTAssertEqual(o.departure, at(3, 8, 30))
        XCTAssertEqual(o.boardStopId, "hub")
        XCTAssertEqual(o.alightStopId, "far")
        XCTAssertEqual(o.busArrives, at(3, 8, 30).timeIntervalSince(t.now), accuracy: 1)
        XCTAssertEqual(o.total, at(3, 8, 30).timeIntervalSince(t.now) + 2000 / 2.6, accuracy: 2)
        XCTAssertEqual(o.leaveIn, o.busArrives - TripPlanner.boardingBuffer, accuracy: 1, "you're at the stop already")

        // Ten minutes more and the 9:00 makes it.
        t = trips(tomorrowMorning, now: at(2, 22, 0))
        let later = try XCTUnwrap(t.option(routeId: "F", from: corners[0], to: corners[2], deadline: deadline + 15 * 60))
        XCTAssertEqual(later.departure, at(3, 9, 0))
    }

    /// Planned twice within one second (two redraws of the trip screen), the answer must be identical,
    /// or the screen keeps redrawing itself: the app froze on Dec 7 picking tomorrow.
    func testTheSameTripAllSecondLong() throws {
        let deadline = at(3, 9, 0)
        let a = trips(tomorrowMorning, now: at(2, 22, 0).addingTimeInterval(0.2))
        let b = trips(tomorrowMorning, now: at(2, 22, 0).addingTimeInterval(0.7))
        let first = try XCTUnwrap(a.option(routeId: "F", from: corners[0], to: corners[2],
                                           deadline: deadline.timeIntervalSince(at(2, 22, 0).addingTimeInterval(0.2))))
        let second = try XCTUnwrap(b.option(routeId: "F", from: corners[0], to: corners[2],
                                            deadline: deadline.timeIntervalSince(at(2, 22, 0).addingTimeInterval(0.7))))
        XCTAssertEqual(first, second)
    }

    func testTooEarlyForAnyTripMeansNoShuttle() {
        let t = trips(tomorrowMorning, now: at(2, 22, 0))
        XCTAssertNil(t.option(routeId: "F", from: corners[0], to: corners[2], deadline: at(3, 8, 5).timeIntervalSince(t.now)),
                     "the first trip leaves at 8:00 and gets to Far at about 8:13")
    }

    func testARideRoundThroughTheFirstStopWaitsForTheNextDeparture() throws {
        let t = trips(tomorrowMorning, now: at(2, 22, 0))
        let near = try XCTUnwrap(loop.stopDistances.first { $0.stopId == "near" })
        let far = try XCTUnwrap(loop.stopDistances.first { $0.stopId == "far" })
        let times = try XCTUnwrap(t.times("F", departure: at(3, 8, 0), board: near, alight: far,
                                          rideMeters: 4000 - near.distance + far.distance, deps: tomorrowMorning))
        // Back at 715 Broadway about 8:26, waits for the 8:30, at Far about 8:43.
        XCTAssertEqual(times.board, at(3, 8, 0).timeIntervalSince(t.now) + near.distance / TimetableTrips.boardingPace, accuracy: 2)
        XCTAssertEqual(times.alight, at(3, 8, 30).timeIntervalSince(t.now) + far.distance / 2.6, accuracy: 2)
    }

    func testTheLastTripOfTheNightBeforeCounts() {
        // Wednesday's timetable runs past midnight; arriving by 12:45 AM Thursday uses its 12:20 AM trip.
        let wed = DaySchedule(routeId: "F", stopId: "hub", day: at(2, 0, 0), departures: [at(2, 23, 40), at(3, 0, 20)], firstTrip: nil)
        let thu = DaySchedule(routeId: "F", stopId: "hub", day: at(3, 0, 0), departures: tomorrowMorning, firstTrip: nil)
        let deps = TimetableTrips.departures([thu, wed])["F"]
        XCTAssertEqual(deps?.first, at(2, 23, 40))
        XCTAssertEqual(deps?.count, 6)
        let t = trips(deps ?? [], now: at(2, 23, 50))
        let o = t.option(routeId: "F", from: corners[0], to: corners[2], deadline: at(3, 0, 45).timeIntervalSince(t.now))
        XCTAssertEqual(o?.departure, at(3, 0, 20))
    }

    // MARK: Learned stop times

    func testLearnedStopTimesReplaceThePaceOnceThereAreEnough() {
        let enough = StopTimes(generated: nil, routes: ["F": ["far": ["morning": .init(minutes: 20, count: 12)]]])
        let few = StopTimes(generated: nil, routes: ["F": ["far": ["morning": .init(minutes: 20, count: 4)]]])
        let dep = at(3, 8, 30)
        XCTAssertEqual(trips([], now: at(2, 22, 0), stopTimes: enough).offset("F", stopId: "far", distance: 2000, departure: dep), 1200)
        XCTAssertEqual(trips([], now: at(2, 22, 0), stopTimes: enough).offset("F", stopId: "far", distance: 2000, departure: dep, boarding: true),
                       1140, "boarding, a minute early: half the buses beat the median")
        XCTAssertEqual(trips([], now: at(2, 22, 0), stopTimes: few).offset("F", stopId: "far", distance: 2000, departure: dep),
                       2000 / 2.6, accuracy: 0.01, "4 arrivals isn't enough to trust")
        // An evening trip with only morning data still uses it, since there's enough overall.
        XCTAssertEqual(trips([], now: at(2, 22, 0), stopTimes: enough).offset("F", stopId: "far", distance: 2000, departure: at(3, 18, 0)), 1200)
        // The first stop is always the pace (the loop's end is also its start).
        XCTAssertEqual(trips([], now: at(2, 22, 0), stopTimes: enough).offset("F", stopId: "hub", distance: 0, departure: dep), 0)
    }

    func testStopTimesParseTheCollectorsFile() throws {
        let json = #"{"generated":"2026-12-07","routes":{"74772":{"6574":{"morning":{"minutes":6.5,"count":31},"evening":{"minutes":7.5,"count":12}}}}}"#
        let s = try XCTUnwrap(StopTimes.parse(Data(json.utf8)))
        XCTAssertEqual(s.minutes(routeId: "74772", stopId: "6574", departure: at(3, 8, 0)), 6.5)
        XCTAssertEqual(s.minutes(routeId: "74772", stopId: "6574", departure: at(3, 19, 0)), 7.5)
        XCTAssertNil(s.minutes(routeId: "74772", stopId: "6545", departure: at(3, 8, 0)))
        XCTAssertEqual(StopTimes.Period.of(at(3, 10, 59)), .morning)
        XCTAssertEqual(StopTimes.Period.of(at(3, 16, 0)), .evening)
    }

    // MARK: The planner

    private func bus(at d: Double) -> TrackedBus {
        TrackedBus(bus: LiveBus(id: 7, number: "7", routeId: "F", coordinate: loop.pointCoordinate(at: d), headingDegrees: nil,
                                ridersAboard: nil, capacity: nil, isStale: false),
                   distanceAlong: d, speed: 5)
    }

    func testTheHourAheadUsesLiveBusesAndLaterUsesTheTimetable() throws {
        let now = at(3, 7, 0)
        let deps = [at(3, 7, 30), at(3, 8, 0), at(3, 8, 30), at(3, 9, 0), at(3, 9, 30)]
        var p = TripPlanner(geometries: ["F": loop], stops: stops, buses: [bus(at: 1000)])
        p.timetable = trips(deps, now: now)
        let soon = p.plan(from: corners[0], to: corners[2], arriveBy: 40 * 60)
        let live = try XCTUnwrap(soon.options.first { $0.routeId == "F" })
        XCTAssertNil(live.departure, "within the hour, the live bus")
        XCTAssertEqual(live.busId, 7)

        let tomorrow = p.plan(from: corners[0], to: corners[2], arriveBy: at(3, 9, 50).timeIntervalSince(now))
        let scheduled = try XCTUnwrap(tomorrow.options.first { $0.routeId == "F" })
        XCTAssertEqual(scheduled.departure, at(3, 9, 30))
        XCTAssertNil(scheduled.busId)
    }

    func testARouteWithNoBusOutYetIsPlannedFromTheTimetable() throws {
        // 7 AM, nothing out yet, first trip at 7:30: arriving by 7:50 still gets the shuttle.
        let now = at(3, 7, 0)
        var p = TripPlanner(geometries: ["F": loop], stops: stops, buses: [])
        p.timetable = trips([at(3, 7, 30), at(3, 8, 0)], now: now)
        let plan = p.plan(from: corners[0], to: corners[2], arriveBy: at(3, 7, 50).timeIntervalSince(now))
        XCTAssertEqual(plan.options.first?.departure, at(3, 7, 30))
        XCTAssertTrue(plan.idleRouteIds.isEmpty, "a route with trips that day isn't idle")
    }

    func testNoTripsThatDayMeansNoShuttle() {
        // Route F on a Friday.
        let now = at(3, 22, 0)
        var p = TripPlanner(geometries: ["F": loop], stops: stops, buses: [])
        p.timetable = trips([], now: now)
        let plan = p.plan(from: corners[0], to: corners[2], arriveBy: 11 * 3600)
        XCTAssertTrue(plan.options.isEmpty)
        XCTAssertEqual(plan.verdict, .walk)
        XCTAssertEqual(plan.idleRouteIds, ["F"])
    }
}
