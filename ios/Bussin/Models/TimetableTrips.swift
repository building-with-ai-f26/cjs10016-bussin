import Foundation
import CoreLocation

/// Trips planned from NYU's timetable instead of live buses: for "arrive by" more than an hour
/// out (tomorrow morning, say), or a route whose buses aren't out yet.
///
/// Each trip leaves its route's first stop at a scheduled time. Passio doesn't say when it reaches
/// the later stops, so that comes from what the bussin-data collector learned (`StopTimes`), or,
/// for a stop without enough data, from the timetable pace: NYU's own sheets have the buses
/// averaging about 2.6 m/s including stops (Route F's 5.1 km loop takes 34 minutes).
/// Pure: geometries, stops, the day's timetables, and a clock in.
struct TimetableTrips {
    static let pace = 2.6
    /// The pace is an average, and early in a trip the bus runs faster: NYU's Route F sheet has it at
    /// 3rd Ave & 14th St 6 minutes out, where 2.6 m/s says 8. So when you're boarding, Bussin assumes
    /// the bus could come this fast, and you'd rather wait a minute than watch it go by. Getting off
    /// still uses the average, so the arrival time errs late.
    static let boardingPace = 3.4
    /// Learned stop times are medians, so half of the buses come sooner: board a minute earlier.
    static let boardingMargin = 60.0

    let geometries: [String: RouteGeometry]
    let stops: [String: ShuttleStop]
    /// Per route, every departure that could matter: the deadline's day and the night before
    /// (a trip after midnight is on the earlier day's timetable).
    let schedules: [String: [Date]]
    var stopTimes: StopTimes? = nil
    /// Counted in whole seconds, like `BusClock`, so redraws within a second plan the same trip.
    let now: Date

    init(geometries: [String: RouteGeometry], stops: [String: ShuttleStop], schedules: [String: [Date]],
         stopTimes: StopTimes? = nil, now: Date) {
        self.geometries = geometries
        self.stops = stops
        self.schedules = schedules
        self.stopTimes = stopTimes
        self.now = now.wholeSecond
    }

    /// Routes with at least one trip still to come.
    var servingRouteIds: [String] {
        schedules.filter { $0.value.contains { $0 > now } && geometries[$0.key] != nil }.keys.sorted()
    }

    /// Combines each route's timetables (any number of days) into one list of departures.
    static func departures(_ days: [DaySchedule]) -> [String: [Date]] {
        Dictionary(grouping: days, by: \.routeId).mapValues { Array(Set($0.flatMap(\.departures))).sorted() }
    }

    /// Seconds after a trip leaves its first stop that it reaches the stop at `distance` meters along
    /// its route. The first stop itself (at either end of a loop) always uses the pace.
    /// `boarding` asks for the earliest the bus might get there rather than the typical time.
    func offset(_ routeId: String, stopId: String, distance: Double, departure: Date, boarding: Bool = false) -> Double {
        if distance > 1, let g = geometries[routeId], distance < g.length - 1,
           let m = stopTimes?.minutes(routeId: routeId, stopId: stopId, departure: departure) {
            return boarding ? max(0, m * 60 - Self.boardingMargin) : m * 60
        }
        return distance / (boarding ? Self.boardingPace : Self.pace)
    }

    /// One trip on this route between two stops: when it reaches the boarding stop and when you get
    /// off, in seconds from now. A ride through the first stop waits there for the next departure.
    /// Nil if the ride needs a departure that doesn't exist.
    func times(_ routeId: String, departure: Date, board b: (stopId: String, distance: Double),
               alight a: (stopId: String, distance: Double), rideMeters: Double, deps: [Date]) -> (board: Double, alight: Double)? {
        guard let g = geometries[routeId] else { return nil }
        let start = departure.timeIntervalSince(now)
        let board = start + offset(routeId, stopId: b.stopId, distance: b.distance, departure: departure, boarding: true)
        var alight: Double
        if b.distance + rideMeters <= g.length + 1 {
            let at = b.distance + rideMeters >= g.length - 1 ? g.length : a.distance
            alight = start + offset(routeId, stopId: a.stopId, distance: at, departure: departure)
        } else {
            // Round past the first stop: the bus waits there for its next departure.
            let back = departure.addingTimeInterval(g.length / Self.pace)
            guard let next = deps.first(where: { $0 >= back }) else { return nil }
            alight = next.timeIntervalSince(now) + offset(routeId, stopId: a.stopId, distance: a.distance, departure: next)
        }
        // Learned times are medians and can disagree a little; never let the ride go backwards.
        alight = max(alight, board + rideMeters / 10)
        return (board, alight)
    }

    /// One route's way there that arrives by `deadline` (seconds from now) and lets you leave the
    /// latest: for each pair of stops within walking limits, the last scheduled trip that makes it.
    func option(routeId: String, from origin: CLLocationCoordinate2D, to dest: CLLocationCoordinate2D,
                deadline: Double, walks: WalkLookup = { _, _ in nil }) -> TripPlanner.Option? {
        guard let g = geometries[routeId], let deps = schedules[routeId], !deps.isEmpty else { return nil }
        let entries = g.isLoop ? Array(g.stopDistances.dropLast()) : g.stopDistances
        var best: TripPlanner.Option?

        for (i, b) in entries.enumerated() {
            guard let boardStop = stops[b.stopId] else { continue }
            let real1 = walks(origin, boardStop.coordinate)
            let w1 = real1?.seconds ?? Walk.seconds(origin, boardStop.coordinate)
            guard w1 <= TripPlanner.maxWalkToStop else { continue }

            for (j, a) in entries.enumerated() where a.stopId != b.stopId {
                if !g.isLoop && j <= i { continue }
                guard let alightStop = stops[a.stopId] else { continue }
                let real2 = walks(alightStop.coordinate, dest)
                let w2 = real2?.seconds ?? Walk.seconds(alightStop.coordinate, dest)
                guard w2 <= TripPlanner.walkFromStopLimit(from: origin, to: dest) else { continue }
                var rideMeters = a.distance - b.distance
                if rideMeters < 0 { rideMeters += g.length }

                // The latest trip you can still walk to in time that gets you there by the deadline.
                var found: (dep: Date, board: Double, alight: Double)?
                for dep in deps.reversed() where dep.timeIntervalSince(now) < deadline {
                    guard let t = times(routeId, departure: dep, board: b, alight: a, rideMeters: rideMeters, deps: deps)
                    else { continue }
                    if t.board < w1 + TripPlanner.boardingBuffer { break }   // earlier trips are gone too
                    if t.alight + w2 <= deadline { found = (dep, t.board, t.alight); break }
                }
                guard let trip = found else { continue }
                let option = TripPlanner.Option(
                    routeId: routeId, boardStopId: b.stopId, alightStopId: a.stopId,
                    walkToStop: w1, busArrives: trip.board, ride: trip.alight - trip.board, walkFromStop: w2,
                    total: trip.alight + w2, stopCount: j > i ? j - i : j - i + entries.count,
                    isEstimate: real1 == nil || real2 == nil, boardDistance: b.distance, rideMeters: rideMeters,
                    departure: trip.dep)
                if best == nil || option.leaveIn > best!.leaveIn + 1
                    || (abs(option.leaveIn - best!.leaveIn) <= 1
                        && (option.total < best!.total - 1
                            || (abs(option.total - best!.total) <= 1 && w1 + w2 < best!.walkToStop + best!.walkFromStop))) {
                    best = option
                }
            }
        }
        return best
    }
}
