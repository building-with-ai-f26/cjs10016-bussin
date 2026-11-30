import XCTest
import CoreLocation
@testable import Bussin

/// Go mode, replayed. The route is a 4 km square loop with a stop at each corner:
/// s1 at 0 m, s2 at 1000 m, s3 at 2000 m, s4 at 3000 m, then back to s1.
/// The trip boards at s1 and gets off at s3, two stops later.
final class TripSessionTests: XCTestCase {
    private var g: RouteGeometry!
    private var stops: [String: ShuttleStop] = [:]
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        let lat0 = 40.73, lon0 = -74.0
        let dLat = 1000.0 / 111_132.0
        let dLon = 1000.0 / (111_320.0 * cos(lat0 * .pi / 180))
        let c = { (la: Double, lo: Double) in CLLocationCoordinate2D(latitude: la, longitude: lo) }
        let corners = [c(lat0, lon0), c(lat0 + dLat, lon0), c(lat0 + dLat, lon0 + dLon), c(lat0, lon0 + dLon)]
        let route = ShuttleRoute(id: "T", name: "Route T", letter: "T", colorHex: "#000000",
                                 coordinates: corners + [corners[0]], stopIds: ["s1", "s2", "s3", "s4", "s1"])
        for (i, corner) in corners.enumerated() {
            stops["s\(i + 1)"] = ShuttleStop(id: "s\(i + 1)", name: "Stop \(i + 1)", coordinate: corner, routeIds: ["T"])
        }
        g = try XCTUnwrap(RouteGeometry.build(route: route, stops: stops))
    }

    private func option(busId: Int = 1) -> TripPlanner.Option {
        TripPlanner.Option(routeId: "T", boardStopId: "s1", alightStopId: "s3", walkToStop: 120, busArrives: 200,
                           ride: 400, walkFromStop: 60, total: 660, stopCount: 2, isEstimate: false,
                           boardDistance: 0, rideMeters: 2000, busId: busId)
    }

    /// 100 m past the get-off stop, out along the next leg: the trip's destination.
    private var destination: CLLocationCoordinate2D { g.pointCoordinate(at: 2100) }

    private func session(busId: Int = 1) throws -> TripSession {
        try XCTUnwrap(TripSession(option: option(busId: busId), destination: destination,
                                  geometry: g, stops: stops, now: start))
    }

    private func bus(_ id: Int, at d: Double, speed: Double = 5) -> TrackedBus {
        let along = (d.truncatingRemainder(dividingBy: g.length) + g.length).truncatingRemainder(dividingBy: g.length)
        return TrackedBus(bus: LiveBus(id: id, number: "\(id)", routeId: "T", coordinate: g.pointCoordinate(at: along),
                                       headingDegrees: nil, ridersAboard: nil, capacity: nil, isStale: false),
                          distanceAlong: along, speed: speed)
    }

    /// A point `meters` due west of the route at distance `d` (off to the side, like a sidewalk).
    private func beside(_ d: Double, meters: Double) -> CLLocationCoordinate2D {
        let p = g.pointCoordinate(at: d)
        return CLLocationCoordinate2D(latitude: p.latitude,
                                      longitude: p.longitude - meters / (111_320.0 * cos(p.latitude * .pi / 180)))
    }

    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    func testTheRideKnowsEveryStopItPasses() throws {
        let s = try session()
        XCTAssertEqual(s.rideStops.map(\.stopId), ["s2", "s3"])
        XCTAssertEqual(s.stopsLeft, 2)
    }

    func testWalkingToTheStopCountsDownTheBus() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 300), buses: [bus(1, at: 3000)], now: at(4))
        XCTAssertEqual(s.step, .toStop)
        XCTAssertEqual(s.busId, 1)
        XCTAssertEqual(try XCTUnwrap(s.busSecondsAway), 200, accuracy: 1, "1000 m away at 5 m/s")
    }

    func testStandingAtTheStopIsWaiting() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 10), buses: [bus(1, at: 3500)], now: at(4))
        XCTAssertEqual(s.step, .atStop)
    }

    func testBoardingNeedsTheBusToPullAwayWithYouOnIt() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 0)], now: at(4))
        XCTAssertEqual(s.step, .atStop, "a bus at the stop with you beside it: not aboard yet")
        _ = s.update(me: g.pointCoordinate(at: 60), buses: [bus(1, at: 60)], now: at(8))
        XCTAssertEqual(s.step, .riding)
        XCTAssertEqual(s.stopsLeft, 2)
        XCTAssertEqual(s.nextStopId, "s2")
    }

    func testTheGetOffAlertFiresOnceWhenTheBusPassesTheStopBeforeYours() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 0)], now: at(4))
        _ = s.update(me: g.pointCoordinate(at: 60), buses: [bus(1, at: 60)], now: at(8))
        XCTAssertEqual(s.update(me: g.pointCoordinate(at: 900), buses: [bus(1, at: 900)], now: at(12)), [])
        XCTAssertEqual(s.update(me: g.pointCoordinate(at: 1050), buses: [bus(1, at: 1050)], now: at(16)), [.getOffNext])
        XCTAssertEqual(s.step, .getOffNext)
        XCTAssertEqual(s.stopsLeft, 1)
        XCTAssertEqual(s.update(me: g.pointCoordinate(at: 1300), buses: [bus(1, at: 1300)], now: at(20)), [],
                       "no second buzz")
    }

    func testGettingOffThenWalkingToTheDestinationEndsTheTrip() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 0)], now: at(4))
        _ = s.update(me: g.pointCoordinate(at: 60), buses: [bus(1, at: 60)], now: at(8))
        _ = s.update(me: g.pointCoordinate(at: 1050), buses: [bus(1, at: 1050)], now: at(12))
        XCTAssertEqual(s.update(me: g.pointCoordinate(at: 1995), buses: [bus(1, at: 1995)], now: at(16)), [.gotOff])
        XCTAssertEqual(s.step, .toDestination)
        XCTAssertEqual(s.update(me: g.pointCoordinate(at: 2060), buses: [bus(1, at: 2400)], now: at(40)), [.arrived])
        XCTAssertEqual(s.step, .arrived)
        XCTAssertTrue(s.isOver)
    }

    func testMissingYourBusSwitchesToTheNextOne() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 400), buses: [bus(1, at: 3900), bus(2, at: 1500)], now: at(4))
        XCTAssertEqual(s.busId, 1)
        // Bus 1 goes by while you're still 400 m away.
        let events = s.update(me: beside(0, meters: 350), buses: [bus(1, at: 80), bus(2, at: 1600)], now: at(8))
        XCTAssertEqual(events, [.switchedBus(from: 1, to: 2)])
        XCTAssertEqual(s.busId, 2)
        XCTAssertEqual(try XCTUnwrap(s.busSecondsAway), 480, accuracy: 1, "2400 m away at 5 m/s")
        XCTAssertEqual(s.step, .toStop)
    }

    func testWhenTheOnlyBusLeavesWithoutYouItsNextLapIsTheOneToCatch() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 400), buses: [bus(1, at: 3990)], now: at(4))
        XCTAssertEqual(try XCTUnwrap(s.busSecondsAway), 0, accuracy: 1, "it's at the stop")
        let events = s.update(me: beside(0, meters: 350), buses: [bus(1, at: 100)], now: at(8))
        XCTAssertEqual(events, [], "same bus, so nothing switched")
        XCTAssertEqual(s.busId, 1)
        XCTAssertEqual(try XCTUnwrap(s.busSecondsAway), 780, accuracy: 1, "3900 m round the loop at 5 m/s")
    }

    func testStandingBesideABusYouDontBoardIsNotRiding() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 0), bus(2, at: 2000)], now: at(4))
        _ = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 5), bus(2, at: 2020)], now: at(8))
        let events = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 150), bus(2, at: 2040)], now: at(12))
        XCTAssertNotEqual(s.step, .riding, "the bus left and you stayed at the stop")
        XCTAssertEqual(events, [.switchedBus(from: 1, to: 2)])
    }

    func testIfYourBusDropsOffTheFeedMidRideYourOwnLocationKeepsCount() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 0)], now: at(4))
        _ = s.update(me: g.pointCoordinate(at: 60), buses: [bus(1, at: 60)], now: at(8))
        XCTAssertEqual(s.update(me: g.pointCoordinate(at: 1100), buses: [], now: at(12)), [.getOffNext])
        XCTAssertEqual(s.step, .getOffNext)
    }

    @MainActor
    func testTheLockScreenCardShowsWhatMattersAtEachStep() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 300), buses: [bus(1, at: 3000)], now: at(4))
        var card = GoTrip.liveState(s, nil)
        XCTAssertEqual(card.leg, 0)
        XCTAssertEqual(card.minutes, 3, "200 s until the bus, rounded")
        XCTAssertNil(card.stopsLeft)
        XCTAssertFalse(card.getOffNext)

        _ = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 0)], now: at(8))
        _ = s.update(me: g.pointCoordinate(at: 60), buses: [bus(1, at: 60)], now: at(12))
        card = GoTrip.liveState(s, nil)
        XCTAssertEqual(card.leg, 1)
        XCTAssertEqual(card.stopsLeft, 2)
        XCTAssertEqual(card.minutes, 6, "1940 m left at 5 m/s")

        _ = s.update(me: g.pointCoordinate(at: 1050), buses: [bus(1, at: 1050)], now: at(16))
        card = GoTrip.liveState(s, nil)
        XCTAssertTrue(card.getOffNext)
        XCTAssertEqual(card.stopsLeft, 1)
    }

    func testATripEndsByItselfAfterTwoHours() throws {
        var s = try session()
        XCTAssertEqual(s.update(me: beside(0, meters: 300), buses: [bus(1, at: 3000)], now: at(2 * 3600 + 1)),
                       [.timedOut])
        XCTAssertTrue(s.isOver)
    }

    func testAForgottenTripEndsIfYouNeverBoard() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 300), buses: [bus(1, at: 3000)], now: at(60))
        XCTAssertEqual(s.update(me: beside(0, meters: 300), buses: [bus(1, at: 3000)], now: at(44 * 60)), [],
                       "still waiting at 44 minutes")
        XCTAssertEqual(s.update(me: beside(0, meters: 300), buses: [bus(1, at: 3000)], now: at(45 * 60 + 1)),
                       [.timedOut])
        XCTAssertEqual(s.timedOutBecause, .neverBoarded)
        XCTAssertTrue(s.isOver)
    }

    func testAForgottenTripEndsHalfAnHourAfterYouGetOff() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 0)], now: at(4))
        _ = s.update(me: g.pointCoordinate(at: 60), buses: [bus(1, at: 60)], now: at(8))
        _ = s.update(me: g.pointCoordinate(at: 1050), buses: [bus(1, at: 1050)], now: at(12))
        XCTAssertEqual(s.update(me: g.pointCoordinate(at: 1995), buses: [bus(1, at: 1995)], now: at(16)), [.gotOff])
        XCTAssertEqual(s.offBusAt, at(16))
        // Never quite reaches the destination (say, GPS inside a building).
        XCTAssertEqual(s.update(me: g.pointCoordinate(at: 2000), buses: [], now: at(16 + 29 * 60)), [])
        XCTAssertEqual(s.update(me: g.pointCoordinate(at: 2000), buses: [], now: at(16 + 30 * 60 + 1)), [.timedOut])
        XCTAssertEqual(s.timedOutBecause, .longWalkAfterRide)
    }
    // MARK: - A time on every step (Nov 30)

    func testBeforeBoardingEachStepStartsWhenTheOneBeforeEnds() throws {
        var s = try session()
        let me = beside(0, meters: 100)                                    // about a 96 s walk
        _ = s.update(me: me, buses: [bus(1, at: 3000)], now: at(4))      // bus 1000 m out at 5 m/s: 200 s
        let t = s.legTimes(now: at(4), me: me)
        let walk = Walk.seconds(me, g.pointCoordinate(at: 0))
        XCTAssertEqual(try XCTUnwrap(t[0].seconds), walk, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(t[0].endsAt).timeIntervalSince(at(4)), walk, accuracy: 0.1)
        // The ride starts when the bus comes (200 s, later than the walk), then takes the planned 400 s.
        XCTAssertEqual(try XCTUnwrap(t[1].endsAt).timeIntervalSince(at(4)), 200 + 400, accuracy: 1)
        // Then the planned 60 s walk.
        XCTAssertEqual(try XCTUnwrap(t[2].endsAt).timeIntervalSince(at(4)), 200 + 400 + 60, accuracy: 1)
        XCTAssertTrue(t.allSatisfy { $0.doneAt == nil })

        // From farther away the walk outlasts the bus, so the ride starts when you get there.
        let far = beside(0, meters: 300)
        let late = s.legTimes(now: at(4), me: far)
        XCTAssertEqual(try XCTUnwrap(late[1].endsAt).timeIntervalSince(at(4)), Walk.seconds(far, g.pointCoordinate(at: 0)) + 400, accuracy: 1)
    }

    func testOnceAboardTheRideUsesTheLiveTimeAndTheWalkIsDone() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 0)], now: at(4))
        _ = s.update(me: g.pointCoordinate(at: 60), buses: [bus(1, at: 60)], now: at(8))
        _ = s.update(me: g.pointCoordinate(at: 1050), buses: [bus(1, at: 1050)], now: at(12))
        XCTAssertTrue(s.isAboard)
        let t = s.legTimes(now: at(12), me: g.pointCoordinate(at: 1050))
        XCTAssertNil(t[0].endsAt)
        XCTAssertNotNil(t[0].doneAt, "the walk to the stop finished when you boarded")
        XCTAssertEqual(try XCTUnwrap(t[1].seconds), try XCTUnwrap(s.rideSecondsLeft), accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(t[2].endsAt).timeIntervalSince(try XCTUnwrap(t[1].endsAt)), 60, accuracy: 0.1)
    }

    func testOnceThereEveryStepIsDoneWithItsTime() throws {
        var s = try session()
        _ = s.update(me: beside(0, meters: 5), buses: [bus(1, at: 0)], now: at(4))
        _ = s.update(me: g.pointCoordinate(at: 60), buses: [bus(1, at: 60)], now: at(8))
        _ = s.update(me: g.pointCoordinate(at: 1050), buses: [bus(1, at: 1050)], now: at(12))
        _ = s.update(me: g.pointCoordinate(at: 1995), buses: [bus(1, at: 1995)], now: at(16))
        XCTAssertEqual(s.update(me: destination, buses: [], now: at(90)), [.arrived])
        let t = s.legTimes(now: at(100), me: destination)
        XCTAssertEqual(t.map(\.doneAt), [at(8), at(16), at(90)])
        XCTAssertTrue(t.allSatisfy { $0.endsAt == nil && $0.seconds == nil })
    }

    func testThePlannedStepsEndInOrder() {
        let o = option()
        XCTAssertEqual(o.stepEnds(), [120, 600, 660])
        XCTAssertEqual(o.stepEnds(leaving: 30), [150, 600, 660], "arrive by: you set off later")
    }
}
