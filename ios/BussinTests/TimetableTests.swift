import XCTest
import CoreLocation
@testable import Bussin

/// NYU's timetable, from Passio (Dec 1). Fixtures are real `schedule=4` responses for Wed Dec 2
/// and Fri Dec 4, 2026.
final class TimetableTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    /// A time on Wed Dec 2, 2026, New York.
    private func dec2(_ hour: Int, _ minute: Int) -> Date {
        DaySchedule.calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: hour, minute: minute))!
    }

    private var routeF: DaySchedule {
        get throws {
            try XCTUnwrap(DaySchedule.parse(fixture("schedule-route-f-weekday"), routeId: "74772", stopId: "6545", day: dec2(12, 0)))
        }
    }

    // MARK: Reading Passio's schedule

    func testAWeekdayOfRouteF() throws {
        let f = try routeF
        XCTAssertEqual(f.departures.count, 15, "NYU's sheet has 15 trips Monday to Thursday")
        XCTAssertEqual(f.departures.first, dec2(10, 50))
        XCTAssertEqual(f.lastTrip, dec2(21, 10))
        XCTAssertEqual(f.firstTrip, dec2(10, 50), "mostEarly 39000 s is 10:50 AM")
        XCTAssertEqual(f.nextDeparture(after: dec2(13, 14)), dec2(13, 30), "Chris's bus: back at 1:14, leaves at 1:30")
    }

    func testADayWithNoService() throws {
        let fri = DaySchedule.calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12))!
        let f = try XCTUnwrap(DaySchedule.parse(fixture("schedule-route-f-friday"), routeId: "74772", stopId: "6545", day: fri))
        XCTAssertTrue(f.departures.isEmpty)
        XCTAssertFalse(f.hasService, "Route F doesn't run on Fridays")
    }

    func testARouteWithAFirstTripButFewTimes() throws {
        let c = try XCTUnwrap(DaySchedule.parse(fixture("schedule-route-c"), routeId: "74771", stopId: "6556", day: dec2(12, 0)))
        XCTAssertEqual(c.firstTrip, dec2(7, 30), "Passio: Route service starts at 7:30 AM")
        XCTAssertEqual(c.departures.first, dec2(7, 30))
    }

    func testTimesPastMidnightMoveToTheNextDay() throws {
        let json = #"{"routes":[{"routeId":1,"routeStops":[{"stopId":"9","timepoints":{"past":["11:00 PM"],"next":["11:40 PM","12:20 AM"]}}]}]}"#
        let s = try XCTUnwrap(DaySchedule.parse(Data(json.utf8), routeId: "1", stopId: "9", day: dec2(12, 0)))
        XCTAssertEqual(s.departures.last, dec2(23, 40).addingTimeInterval(40 * 60), "12:20 AM is after 11:40 PM")
    }

    func testTheWeekStartsToday() {
        let week = DaySchedule.week(from: dec2(23, 50))
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.first, DaySchedule.startOfDay(dec2(12, 0)), "late Wednesday night is still Wednesday in New York")
        XCTAssertEqual(ScheduleView.weekday(week[2]), "Friday")
    }

    func testGarbageIsNotASchedule() {
        XCTAssertNil(DaySchedule.parse(Data("nope".utf8), routeId: "1", stopId: "9", day: dec2(12, 0)))
    }

    // MARK: Holding buses at the first stop

    /// A 4 km loop whose first stop is at 0, with buses at 5 m/s.
    private let loop: RouteGeometry = {
        let start = CLLocationCoordinate2D(latitude: 40.73, longitude: -73.99)
        let plane = RouteLanes.Plane(origin: start)
        let corners = [SIMD2(0.0, 0), SIMD2(0, 1000), SIMD2(1000, 1000), SIMD2(1000, 0), SIMD2(0, 0)].map(plane.coordinate)
        let route = ShuttleRoute(id: "F", name: "Route F", letter: "F", colorHex: "#3CB371", coordinates: corners,
                                 stopIds: ["hub", "far", "near", "hub"])
        let stops = [
            "hub": ShuttleStop(id: "hub", name: "715 Broadway", coordinate: corners[0], routeIds: ["F"]),
            "far": ShuttleStop(id: "far", name: "Far", coordinate: corners[2], routeIds: ["F"]),
            "near": ShuttleStop(id: "near", name: "Near", coordinate: plane.coordinate(SIMD2(500, 0)), routeIds: ["F"]),
        ]
        return RouteGeometry.build(route: route, stops: stops)!
    }()

    private func bus(_ id: Int, at distance: Double) -> TrackedBus {
        let live = LiveBus(id: id, number: "\(id)", routeId: "F", coordinate: loop.pointCoordinate(at: distance),
                           headingDegrees: nil, ridersAboard: nil, capacity: nil, isStale: false)
        return TrackedBus(bus: live, distanceAlong: distance, speed: 5)
    }

    private func clock(_ buses: [TrackedBus], at now: Date) throws -> BusClock {
        BusClock(geometries: ["F": loop], buses: buses, schedules: ["F": try routeF], now: now)
    }

    func testChrisRideABusWaitingAtTheFirstStopLeavesOnSchedule() throws {
        let waiting = bus(1, at: 10)
        let c = try clock([waiting], at: dec2(13, 14))
        XCTAssertTrue(c.isWaiting(waiting))
        let boardHere = try XCTUnwrap(c.seconds(waiting, ahead: loop.length - 10))
        XCTAssertEqual(boardHere, 16 * 60, accuracy: 1, "leaves 715 Broadway at 1:30, not now")
        let downTheRoad = try XCTUnwrap(c.seconds(waiting, ahead: 1490))
        XCTAssertEqual(downTheRoad, 16 * 60 + 1500 / 5, accuracy: 1, "then drives there: 1:35, not 1:19")
    }

    /// The trip screen works its times out on every redraw. If a waiting bus's countdown moved by a
    /// few milliseconds each time, the screen would see "new" times, save them, redraw, and loop
    /// forever: the app froze on Dec 7. Within one second, the answer must be the same.
    func testAWaitingBusGivesTheSameTimeAllSecondLong() throws {
        let waiting = bus(1, at: 10)
        let early = try clock([waiting], at: dec2(13, 14).addingTimeInterval(0.2))
        let late = try clock([waiting], at: dec2(13, 14).addingTimeInterval(0.7))
        XCTAssertEqual(early.seconds(waiting, ahead: 1490), late.seconds(waiting, ahead: 1490))
    }

    func testALateBusLeavesRightAway() throws {
        let late = bus(1, at: 10)
        let c = try clock([late], at: dec2(13, 38))
        XCTAssertEqual(try XCTUnwrap(c.seconds(late, ahead: 490)), 500 / 5, accuracy: 1, "8 minutes late for the 1:30: goes now")
    }

    func testTwoWaitingBusesTakeConsecutiveTrips() throws {
        let a = bus(1, at: 5), b = bus(2, at: 20)
        let c = try clock([a, b], at: dec2(13, 14))
        let leaves = [c.seconds(a, ahead: loop.length - 5)!, c.seconds(b, ahead: loop.length - 20)!].sorted()
        XCTAssertEqual(leaves[0], 16 * 60, accuracy: 1, "one takes the 1:30")
        XCTAssertEqual(leaves[1], 76 * 60, accuracy: 1, "the other the 2:30")
    }

    func testABusOutOnItsTripHasTakenThatDeparture() throws {
        let out = bus(1, at: 2000), back = bus(2, at: 10)    // `out` left 400 s ago, at about 1:33
        let c = try clock([out, back], at: dec2(13, 40))
        XCTAssertEqual(try XCTUnwrap(c.seconds(back, ahead: loop.length - 10)), 50 * 60, accuracy: 1,
                       "the 1:30 is gone, so the waiting bus takes the 2:30")
    }

    func testADrivingBusWaitsWhenItPassesTheFirstStop() throws {
        let driving = bus(1, at: 3000)                       // 1000 m (200 s) from the first stop
        let c = try clock([driving], at: dec2(13, 20))
        XCTAssertEqual(try XCTUnwrap(c.seconds(driving, ahead: 500)), 100, accuracy: 1, "before the first stop: just driving")
        XCTAssertEqual(try XCTUnwrap(c.seconds(driving, ahead: 1000, boarding: false)), 200, accuracy: 1,
                       "pulling in to the first stop: arrives at 1:23")
        XCTAssertEqual(try XCTUnwrap(c.seconds(driving, ahead: 1000)), 10 * 60, accuracy: 1, "boarding there: leaves at 1:30")
        XCTAssertEqual(try XCTUnwrap(c.seconds(driving, ahead: 1500)), 10 * 60 + 100, accuracy: 1, "past it: after the wait")
    }

    func testNoMoreTripsAfterTheLastDeparture() throws {
        let driving = bus(1, at: 3000)
        let c = try clock([driving], at: dec2(21, 30))
        XCTAssertNotNil(c.seconds(driving, ahead: 500), "it still finishes its trip")
        XCTAssertNil(c.seconds(driving, ahead: 1500), "but doesn't go round again after the 9:10")
    }

    func testARouteWithoutATimetableDrivesStraightThrough() {
        let driving = bus(1, at: 3000)
        let c = BusClock(geometries: ["F": loop], buses: [driving], schedules: [:], now: dec2(13, 20))
        XCTAssertFalse(c.isScheduled(driving))
        XCTAssertEqual(c.seconds(driving, ahead: 1500)!, 300, accuracy: 0.001)
    }

    // MARK: Arrival times and trips use it

    private var loopStops: [String: ShuttleStop] {
        ["hub": ShuttleStop(id: "hub", name: "715 Broadway", coordinate: loop.pointCoordinate(at: 0), routeIds: ["F"]),
         "far": ShuttleStop(id: "far", name: "Far", coordinate: loop.pointCoordinate(at: 2000), routeIds: ["F"]),
         "near": ShuttleStop(id: "near", name: "Near", coordinate: loop.pointCoordinate(at: 3500), routeIds: ["F"])]
    }

    func testTheStopScreenShowsWhenAWaitingBusLeaves() throws {
        let waiting = bus(1, at: 10)
        let now = dec2(13, 14)
        let engine = ETAEngine(geometries: ["F": loop], buses: [waiting], clock: try clock([waiting], at: now))
        XCTAssertEqual(try XCTUnwrap(engine.arrivals(routeId: "F", stopId: "hub").first), 16 * 60, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(engine.arrivals(routeId: "F", stopId: "far").first), 16 * 60 + 2000 / 5, accuracy: 1,
                       "sitting at the stop, it drives the whole 2 km from there")
        XCTAssertEqual(engine.scheduledDeparture(routeId: "F", stopId: "hub", now: now), dec2(13, 30))
        XCTAssertNil(engine.scheduledDeparture(routeId: "F", stopId: "far", now: now), "only at the first stop")
    }

    func testATripCatchesTheWaitingBusAtItsScheduledTime() throws {
        let waiting = bus(1, at: 10)
        let now = dec2(13, 14)
        let planner = TripPlanner(geometries: ["F": loop], stops: loopStops, buses: [waiting],
                                  clock: try clock([waiting], at: now))
        // Five minutes' walk from 715 Broadway, going to the far corner.
        let origin = loop.pointCoordinate(at: 3700)
        let option = try XCTUnwrap(planner.bestOption(routeId: "F", from: origin, to: loopStops["far"]!.coordinate))
        XCTAssertEqual(option.boardStopId, "hub")
        XCTAssertEqual(option.busArrives, 16 * 60, accuracy: 1, "leaves at 1:30, and you can make it")
        XCTAssertEqual(option.ride, 2000 / 5, accuracy: 2)
        XCTAssertFalse(option.busAtStopNow, "no 'may leave without you': the timetable says when it goes")
    }

    func testATripRidingThroughTheFirstStopWaitsThereToo() throws {
        let driving = bus(1, at: 3000)                       // 200 s from the first stop
        let now = dec2(13, 20)
        let planner = TripPlanner(geometries: ["F": loop], stops: loopStops, buses: [driving],
                                  clock: try clock([driving], at: now))
        // Board at Near (3500, 100 s away), ride through 715 Broadway to Far.
        let option = try XCTUnwrap(planner.bestOption(routeId: "F", from: loop.pointCoordinate(at: 3500),
                                                      to: loopStops["far"]!.coordinate))
        XCTAssertEqual(option.boardStopId, "near")
        XCTAssertEqual(option.busArrives, 100, accuracy: 1)
        XCTAssertEqual(option.busArrives + option.ride, 10 * 60 + 2000 / 5, accuracy: 2,
                       "the bus sits at 715 Broadway until 1:30 on the way, then drives 2 km")
    }

    // MARK: One-way routes (Route C)

    func testRouteCRunsOneWayAndRouteEIsTheWayBack() {
        let stuyTown = CLLocationCoordinate2D(latitude: 40.7337, longitude: -73.9772)
        let firstAve = CLLocationCoordinate2D(latitude: 40.7344, longitude: -73.9806)     // about 300 m away
        let broadway = CLLocationCoordinate2D(latitude: 40.7295, longitude: -73.9937)
        let uptown = CLLocationCoordinate2D(latitude: 40.7450, longitude: -73.9750)
        let stops = [
            "loop": ShuttleStop(id: "loop", name: "20th Street At Loop Exit", coordinate: stuyTown, routeIds: ["C"]),
            "1st": ShuttleStop(id: "1st", name: "First Avenue At 17th Street", coordinate: firstAve, routeIds: ["E"]),
            "715": ShuttleStop(id: "715", name: "715 Broadway", coordinate: broadway, routeIds: ["C", "E", "F"]),
            "far": ShuttleStop(id: "far", name: "Far uptown", coordinate: uptown, routeIds: ["F"]),
        ]
        func route(_ id: String, _ stopIds: [String]) -> ShuttleRoute {
            ShuttleRoute(id: id, name: "Route \(id)", letter: id, colorHex: "#000000", coordinates: [], stopIds: stopIds)
        }
        let c = route("C", ["loop", "715"]), e = route("E", ["715", "1st", "715"]), f = route("F", ["715", "far", "715"])
        XCTAssertTrue(c.isOneWay)
        XCTAssertFalse(e.isOneWay, "a loop comes back to where it started")
        XCTAssertEqual(c.wayBack(among: [c, e, f], stops: stops).map(\.id), ["E"], "F stops at 715 but nowhere near Stuy Town")
        XCTAssertTrue(e.wayBack(among: [c, e, f], stops: stops).isEmpty, "only one-way routes need a way back")
    }
}
