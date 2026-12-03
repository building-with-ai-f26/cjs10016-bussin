import Foundation
import CoreLocation

/// Walking estimates: straight line × 1.25 for the street grid, at 1.3 m/s. Same as the prototype.
enum Walk {
    static let metersPerSecond = 1.3
    static let detour = 1.25

    static func meters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let dx = (a.longitude - b.longitude) * 111_320 * cos(a.latitude * .pi / 180)
        let dy = (a.latitude - b.latitude) * 111_132
        return (dx * dx + dy * dy).squareRoot() * detour
    }

    static func seconds(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        meters(a, b) / metersPerSecond
    }
}

/// One real walk from Apple Maps.
struct WalkLeg: Equatable {
    let seconds: Double
    let meters: Double
}

/// Real walks already fetched from Apple Maps. Returns nil for a leg that isn't known yet.
typealias WalkLookup = (CLLocationCoordinate2D, CLLocationCoordinate2D) -> WalkLeg?

/// Shuttle versus walking. Pure: same inputs as ETAEngine, rebuilt every poll.
struct TripPlanner {
    static let maxWalkToStop = 12 * 60.0      // won't send you further than this to board
    static let maxWalkFromStop = 20 * 60.0    // or further than this after getting off
    /// ...unless walking the whole way is out of the question. A 25-minute walk from MetroTech to
    /// Barclays Center still beats an 86-minute walk from Washington Square.
    static let maxWalkFromStopWhenFar = 30 * 60.0

    /// How far past the last stop a plan may send you, given how long walking the whole way would take.
    static func walkFromStopLimit(from origin: CLLocationCoordinate2D, to dest: CLLocationCoordinate2D) -> Double {
        Walk.seconds(origin, dest) > tooFarToWalk ? maxWalkFromStopWhenFar : maxWalkFromStop
    }
    static let boardingBuffer = 30.0          // be at the stop this long before the bus
    static let mustBeatWalkingBy = 60.0       // to be the recommendation, a shuttle must save at least a minute
    /// A shuttle can still be offered when it's this much slower than walking: people ride to stay
    /// warm or dry, or to skip a long walk with bags. Walking stays the recommendation.
    static let maxSlowerThanWalking = 10 * 60.0
    /// ...but only on walks at least this long. Nobody waits for a bus to skip a 5-minute walk.
    static let slowerShuttleNeedsWalk = 10 * 60.0
    static let tooFarToWalk = 45 * 60.0
    static let nearDestination = 5 * 60.0     // "also stops near here" radius
    static let atStopMeters = 40.0            // a bus this close to the stop marker is "at the stop"
    static let alreadyThere = 60.0            // within a minute's walk, you can board a waiting bus

    let geometries: [String: RouteGeometry]
    let stops: [String: ShuttleStop]
    let buses: [TrackedBus]
    /// The timetable's waits at each route's first stop. Without one, buses drive straight through.
    var clock: BusClock? = nil
    /// Scheduled trips for "arrive by" past the live horizon, or on a route with no bus out yet.
    var timetable: TimetableTrips? = nil

    /// A bus you could catch: when you'd board, how far it drives to get to you, and which bus.
    typealias Catch = (time: Double, ahead: Double, busId: Int)

    struct Option: Identifiable, Equatable {
        let routeId: String
        let boardStopId: String
        let alightStopId: String
        let walkToStop: Double      // seconds
        let busArrives: Double      // seconds from now until the bus reaches the boarding stop
        let ride: Double
        let walkFromStop: Double
        let total: Double           // busArrives + ride + walkFromStop
        let stopCount: Int
        let isEstimate: Bool        // true until both walks are real Apple Maps times
        /// A bus is sitting at the boarding stop right now, but the rider isn't there yet.
        /// We can't know when it will pull out, so the times above are for the next sure bus.
        var busAtStopNow = false
        /// Where on the route you board, in meters from its start, and how far you ride from there.
        /// The map uses these to highlight exactly the stretch you ride; Go mode counts stops with them.
        var boardDistance = 0.0
        var rideMeters = 0.0
        /// The bus this plan counts on catching. Go mode follows it.
        var busId: Int?
        /// Planned from the timetable, not a live bus: when the trip leaves the route's first stop.
        var departure: Date? = nil
        var id: String { routeId }
        /// How long until you'd need to start walking to the stop to make this bus. Zero means now.
        var leaveIn: Double { max(0, busArrives - walkToStop - TripPlanner.boardingBuffer) }
        /// Seconds from now when each step ends: reaching the stop, getting off, arriving.
        /// `leaving` is when you set off (later than now with "arrive by").
        func stepEnds(leaving: Double = 0) -> [Double] { [leaving + walkToStop, busArrives + ride, total] }
    }

    enum Verdict { case shuttle, walk, tooFar }

    struct Plan {
        let options: [Option]           // best per route, fastest first, at most 3
        let walkSeconds: Double
        let walkMeters: Double
        let verdict: Verdict
        let idleRouteIds: [String]      // routes with a stop near the destination but no buses out
        let isEstimate: Bool            // true while any number shown is still a straight-line guess
        /// Seconds from now you need to be there by, when planning "arrive by". Nil means leave now.
        var arriveBy: Double? = nil
        /// Arrive by: how long until you'd have to start walking the whole way. Negative means it's already too late.
        var walkLeaveIn: Double? { arriveBy.map { $0 - walkSeconds } }
    }

    /// How far ahead "arrive by" looks. Beyond this the live feed can't honestly say which bus you'd catch.
    static let arriveByHorizon = 75 * 60.0

    /// The best pair per running route by estimate, before comparing with walking.
    /// These are the legs worth asking Apple about.
    func candidates(from origin: CLLocationCoordinate2D, to dest: CLLocationCoordinate2D) -> [Option] {
        Array(Set(buses.map(\.bus.routeId)).sorted()
            .compactMap { bestOption(routeId: $0, from: origin, to: dest) }
            .sorted { $0.total < $1.total }
            .prefix(4))
    }

    func plan(from origin: CLLocationCoordinate2D, to dest: CLLocationCoordinate2D,
              arriveBy: Double? = nil, walks: WalkLookup = { _, _ in nil }) -> Plan {
        let realWalk = walks(origin, dest)
        let walk = realWalk?.seconds ?? Walk.seconds(origin, dest)
        let running = Set(buses.map(\.bus.routeId))
        if let deadline = arriveBy {
            return arriveByPlan(from: origin, to: dest, deadline: deadline, walk: walk, realWalk: realWalk,
                                running: running, walks: walks)
        }
        let options = running.sorted()
            .compactMap { bestOption(routeId: $0, from: origin, to: dest, walks: walks) }
            // Offer a shuttle that beats walking, any shuttle when the walk is too long to suggest,
            // and on a real walk, one that's at most 10 minutes slower (cold, rain, bags).
            .filter {
                let beatsWalking = $0.total < walk - Self.mustBeatWalkingBy
                let slowButFair = walk >= Self.slowerShuttleNeedsWalk && $0.total <= walk + Self.maxSlowerThanWalking
                return (beatsWalking || slowButFair || walk > Self.tooFarToWalk) && $0.walkFromStop < walk
            }
            .sorted { $0.total < $1.total }
            .prefix(3)

        let idle = idleRoutes(near: dest, running: running)

        // The recommendation: the shuttle only if it really is the better way (or the walk is too long).
        let best = options.first
        let verdict: Verdict
        if let best, best.total < walk - Self.mustBeatWalkingBy || walk > Self.tooFarToWalk { verdict = .shuttle }
        else if best == nil, walk > Self.tooFarToWalk { verdict = .tooFar }
        else { verdict = .walk }
        return Plan(options: Array(options), walkSeconds: walk,
                    walkMeters: realWalk?.meters ?? Walk.meters(origin, dest),
                    verdict: verdict, idleRouteIds: idle,
                    isEstimate: realWalk == nil || options.contains { $0.isEstimate })
    }

    private func idleRoutes(near dest: CLLocationCoordinate2D, running: Set<String>) -> [String] {
        Set(stops.values
            .filter { Walk.seconds($0.coordinate, dest) < Self.nearDestination }
            .flatMap(\.routeIds))
            .filter { geometries[$0] != nil && !running.contains($0) }
            .sorted()
    }

    // MARK: - Arrive by

    /// "Arrive by": every route's way there that makes the deadline while letting you leave the latest.
    /// Walking stays the recommendation unless a shuttle lets you leave later, or walking can't make it.
    private func arriveByPlan(from origin: CLLocationCoordinate2D, to dest: CLLocationCoordinate2D,
                              deadline: Double, walk: Double, realWalk: WalkLeg?,
                              running: Set<String>, walks: WalkLookup) -> Plan {
        let walkLeave = deadline - walk
        // Live buses count only within the hour (arriveByHorizon). The timetable covers the rest:
        // tomorrow morning, or a route whose buses aren't out yet. When both have an answer, the
        // live bus wins unless the timetable lets you leave later: within the hour that's the live
        // bus, and tomorrow it's the timetable.
        let scheduled = Set(timetable?.servingRouteIds ?? [])
        let options = running.union(scheduled).sorted()
            .compactMap { id -> Option? in
                let live = running.contains(id)
                    ? arriveByOption(routeId: id, from: origin, to: dest, deadline: deadline, walks: walks) : nil
                guard let planned = timetable?.option(routeId: id, from: origin, to: dest, deadline: deadline, walks: walks)
                else { return live }
                guard let live else { return planned }
                return planned.leaveIn > max(live.leaveIn, Self.arriveByHorizon) ? planned : live
            }
            .filter {
                let leavesLater = $0.leaveIn > walkLeave + Self.mustBeatWalkingBy
                return (leavesLater || walk >= Self.slowerShuttleNeedsWalk || walkLeave < 0 || walk > Self.tooFarToWalk)
                    && $0.walkFromStop < walk
            }
            .sorted { $0.leaveIn > $1.leaveIn }
            .prefix(3)
        let verdict: Verdict
        if let best = options.first, walkLeave < 0 || walk > Self.tooFarToWalk || best.leaveIn > walkLeave + Self.mustBeatWalkingBy {
            verdict = .shuttle
        } else if options.isEmpty, walk > Self.tooFarToWalk {
            verdict = .tooFar
        } else {
            verdict = .walk
        }
        return Plan(options: Array(options), walkSeconds: walk,
                    walkMeters: realWalk?.meters ?? Walk.meters(origin, dest),
                    verdict: verdict, idleRouteIds: idleRoutes(near: dest, running: running.union(scheduled)),
                    isEstimate: realWalk == nil || options.contains { $0.isEstimate }, arriveBy: deadline)
    }

    /// One route's way there that arrives by `deadline` and lets you leave the latest:
    /// for each pair of stops, the last bus (counting later laps) that still makes it.
    func arriveByOption(routeId: String, from origin: CLLocationCoordinate2D, to dest: CLLocationCoordinate2D,
                        deadline: Double, walks: WalkLookup = { _, _ in nil }) -> Option? {
        guard let g = geometries[routeId] else { return nil }
        let rbuses = buses.filter { $0.bus.routeId == routeId }
        guard !rbuses.isEmpty else { return nil }
        let entries = g.isLoop ? Array(g.stopDistances.dropLast()) : g.stopDistances
        var best: Option?

        for (i, b) in entries.enumerated() {
            guard let boardStop = stops[b.stopId] else { continue }
            let real1 = walks(origin, boardStop.coordinate)
            let w1 = real1?.seconds ?? Walk.seconds(origin, boardStop.coordinate)
            guard w1 <= Self.maxWalkToStop else { continue }
            let arrivals = catchableArrivals(rbuses, at: b.distance, on: g, walk: w1, until: deadline)
            guard !arrivals.isEmpty else { continue }

            for (j, a) in entries.enumerated() where a.stopId != b.stopId {
                if !g.isLoop && j <= i { continue }
                guard let alightStop = stops[a.stopId] else { continue }
                let real2 = walks(alightStop.coordinate, dest)
                let w2 = real2?.seconds ?? Walk.seconds(alightStop.coordinate, dest)
                guard w2 <= Self.walkFromStopLimit(from: origin, to: dest) else { continue }
                var rideMeters = a.distance - b.distance
                if rideMeters < 0 { rideMeters += g.length }
                // The latest bus that still gets you there in time.
                guard let caught = arrivals.reversed().first(where: { c in
                    rideSeconds(c, rideMeters, rbuses).map { c.time + $0 + w2 <= deadline } ?? false }),
                      let ride = rideSeconds(caught, rideMeters, rbuses)
                else { continue }
                let option = Option(routeId: routeId, boardStopId: b.stopId, alightStopId: a.stopId,
                                    walkToStop: w1, busArrives: caught.time, ride: ride, walkFromStop: w2,
                                    total: caught.time + ride + w2, stopCount: j > i ? j - i : j - i + entries.count,
                                    isEstimate: real1 == nil || real2 == nil,
                                    busAtStopNow: busWaiting(rbuses, at: b.distance, on: g, walk: w1),
                                    boardDistance: b.distance, rideMeters: rideMeters, busId: caught.busId)
                // Leave latest; when that ties, get there sooner.
                if best == nil || option.leaveIn > best!.leaveIn + 1
                    || (abs(option.leaveIn - best!.leaveIn) <= 1 && option.total < best!.total) {
                    best = option
                }
            }
        }
        return best
    }

    /// Every pass of this route's buses at `distance` you could still catch before `until`, soonest first.
    /// Same rules as firstCatchable, but counting every later lap instead of only the first.
    private func catchableArrivals(_ rbuses: [TrackedBus], at distance: Double, on g: RouteGeometry,
                                   walk: Double, until: Double) -> [Catch] {
        let notBefore = walk + Self.boardingBuffer
        var out: [Catch] = []
        for bus in rbuses {
            let (gap, atStop) = approach(bus, to: distance, on: g)
            if atStop && walk <= Self.alreadyThere { out.append((walk, 0, bus.id)) }
            if let leaving = scheduledLeaving(bus, at: distance, on: g), leaving.time >= notBefore { out.append(leaving) }
            guard g.isLoop || !atStop else { continue }
            var lap = atStop ? 1 : 0
            while g.isLoop || lap == 0 {
                let ahead = gap + Double(lap) * g.length
                guard let t = busSeconds(bus, ahead: ahead), t <= min(until, Self.arriveByHorizon) else { break }
                if t >= notBefore { out.append((t, ahead, bus.id)) }
                lap += 1
            }
        }
        return out.sorted { $0.time < $1.time }
    }

    /// The fastest board/alight pair on one route, before comparing against walking.
    /// The pair is chosen with estimates; its times are then redone with any real walks known.
    func bestOption(routeId: String, from origin: CLLocationCoordinate2D,
                    to dest: CLLocationCoordinate2D, walks: WalkLookup = { _, _ in nil }) -> Option? {
        guard let g = geometries[routeId] else { return nil }
        let rbuses = buses.filter { $0.bus.routeId == routeId }
        guard !rbuses.isEmpty else { return nil }
        // A loop lists its first stop again at the end; drop the repeat so each entry is one visit.
        let entries = g.isLoop ? Array(g.stopDistances.dropLast()) : g.stopDistances
        var best: Option?
        var bestBoardDistance = 0.0, bestRideMeters = 0.0

        for (i, b) in entries.enumerated() {
            guard let boardStop = stops[b.stopId] else { continue }
            let w1 = Walk.seconds(origin, boardStop.coordinate)
            guard w1 <= Self.maxWalkToStop,
                  let caught = firstCatchable(rbuses, at: b.distance, on: g, walk: w1)
            else { continue }

            for (j, a) in entries.enumerated() where a.stopId != b.stopId {
                if !g.isLoop && j <= i { continue }        // a one-way line never comes back
                guard let alightStop = stops[a.stopId] else { continue }
                let w2 = Walk.seconds(alightStop.coordinate, dest)
                guard w2 <= Self.walkFromStopLimit(from: origin, to: dest) else { continue }
                var rideMeters = a.distance - b.distance
                if rideMeters < 0 { rideMeters += g.length }   // through the start of the loop
                guard let ride = rideSeconds(caught, rideMeters, rbuses) else { continue }
                let total = caught.time + ride + w2
                // Faster wins; when two get you there at the same time (the same bus), walk less.
                if best == nil || total < best!.total - 1
                    || (abs(total - best!.total) <= 1 && w1 + w2 < best!.walkToStop + best!.walkFromStop) {
                    best = Option(routeId: routeId, boardStopId: b.stopId, alightStopId: a.stopId,
                                  walkToStop: w1, busArrives: caught.time, ride: ride, walkFromStop: w2,
                                  total: total, stopCount: j > i ? j - i : j - i + entries.count,
                                  isEstimate: true,
                                  busAtStopNow: busWaiting(rbuses, at: b.distance, on: g, walk: w1),
                                  boardDistance: b.distance, rideMeters: rideMeters, busId: caught.busId)
                    bestBoardDistance = b.distance
                    bestRideMeters = rideMeters
                }
            }
        }

        // Redo the chosen pair's clock with real walks, where Apple has answered.
        guard let pick = best, let boardStop = stops[pick.boardStopId], let alightStop = stops[pick.alightStopId]
        else { return nil }
        let real1 = walks(origin, boardStop.coordinate), real2 = walks(alightStop.coordinate, dest)
        guard real1 != nil || real2 != nil else { return pick }
        let w1 = real1?.seconds ?? pick.walkToStop, w2 = real2?.seconds ?? pick.walkFromStop
        // A longer real walk to the stop can mean the bus you'd planned on is gone.
        guard let caught = firstCatchable(rbuses, at: bestBoardDistance, on: g, walk: w1),
              let ride = rideSeconds(caught, bestRideMeters, rbuses)
        else { return nil }
        return Option(routeId: routeId, boardStopId: pick.boardStopId, alightStopId: pick.alightStopId,
                      walkToStop: w1, busArrives: caught.time, ride: ride, walkFromStop: w2,
                      total: caught.time + ride + w2, stopCount: pick.stopCount,
                      isEstimate: real1 == nil || real2 == nil,
                      busAtStopNow: busWaiting(rbuses, at: bestBoardDistance, on: g, walk: w1),
                      boardDistance: bestBoardDistance, rideMeters: bestRideMeters, busId: caught.busId)
    }

    /// Metres the bus still has to drive to reach `distance`, and whether it is sitting at that stop.
    /// GPS can put a waiting bus a few metres past the stop marker; that is still "at the stop",
    /// not a full lap away.
    private func approach(_ bus: TrackedBus, to distance: Double, on g: RouteGeometry) -> (gap: Double, atStop: Bool) {
        var gap = (distance - bus.distanceAlong).truncatingRemainder(dividingBy: g.length)
        if gap < 0 { gap += g.length }
        let atStop = gap <= Self.atStopMeters || gap >= g.length - Self.atStopMeters
        return (atStop ? 0 : gap, atStop)
    }

    /// True when a bus is at the stop right now but the rider is still walking there, and nobody
    /// knows when it will pull out. (At a route's first stop the timetable says, so it isn't a worry.)
    private func busWaiting(_ rbuses: [TrackedBus], at distance: Double, on g: RouteGeometry, walk: Double) -> Bool {
        walk > Self.alreadyThere && rbuses.contains {
            approach($0, to: distance, on: g).atStop && scheduledLeaving($0, at: distance, on: g) == nil
        }
    }

    /// The first bus the rider can count on catching at `distance`, given their walk there.
    /// A bus that is still driving must arrive after the rider does. A bus already waiting at the
    /// stop can be boarded only if the rider is basically there; nobody knows when it will pull out,
    /// so from further away the promise is that bus's next lap. On a loop, later laps count too.
    private func firstCatchable(_ rbuses: [TrackedBus], at distance: Double, on g: RouteGeometry,
                                walk: Double) -> Catch? {
        let notBefore = walk + Self.boardingBuffer
        var best: Catch?
        for bus in rbuses {
            let (gap, atStop) = approach(bus, to: distance, on: g)
            if atStop && walk <= Self.alreadyThere {
                if best == nil || walk < best!.time { best = (walk, 0, bus.id) }
                continue
            }
            // Waiting at the route's first stop for a scheduled trip: catchable until it leaves.
            if let leaving = scheduledLeaving(bus, at: distance, on: g), leaving.time >= notBefore {
                if best == nil || leaving.time < best!.time { best = leaving }
                continue
            }
            // A waiting bus is gone by the time you arrive, so start from its next lap.
            // A one-way line has no next lap.
            let firstLap = atStop ? 1 : 0, lastLap = g.isLoop ? 3 : 0
            guard firstLap <= lastLap else { continue }
            for lap in firstLap...lastLap {
                let ahead = gap + Double(lap) * g.length
                guard let t = busSeconds(bus, ahead: ahead) else { break }
                if t >= notBefore {
                    if best == nil || t < best!.time { best = (t, ahead, bus.id) }
                    break
                }
            }
        }
        return best
    }

    // MARK: - Bus times

    /// Seconds for a bus to drive `ahead` meters, with the timetable's wait at the first stop if it
    /// passes it. `boarding` counts that wait when the point is the first stop itself.
    /// Nil if it won't get there today.
    private func busSeconds(_ bus: TrackedBus, ahead: Double, boarding: Bool = true) -> Double? {
        guard let clock else { return ahead / bus.speed }
        return clock.seconds(bus, ahead: ahead, boarding: boarding)
    }

    /// How long the ride takes from boarding to getting off, including any wait aboard while the bus
    /// sits at its first stop for its departure. Never less than the drive itself.
    private func rideSeconds(_ caught: Catch, _ rideMeters: Double, _ rbuses: [TrackedBus]) -> Double? {
        guard let bus = rbuses.first(where: { $0.id == caught.busId }),
              let end = busSeconds(bus, ahead: caught.ahead + rideMeters, boarding: false) else { return nil }
        return max(end - caught.time, rideMeters / bus.speed)
    }

    /// A bus sitting at the route's first stop, waiting for its scheduled departure: when it leaves.
    /// The timetable says when, so it can be caught from further than a minute away.
    private func scheduledLeaving(_ bus: TrackedBus, at distance: Double, on g: RouteGeometry) -> Catch? {
        guard let clock, clock.isScheduled(bus), distance < 1 else { return nil }
        var gap = (distance - bus.distanceAlong).truncatingRemainder(dividingBy: g.length)
        if gap < 0 { gap += g.length }
        let pullingIn = gap <= Self.atStopMeters
        guard clock.isWaiting(bus) || pullingIn,
              let t = clock.seconds(bus, ahead: gap) else { return nil }
        return (t, gap, bus.id)
    }
}
