import Foundation
import CoreLocation

/// Go mode. Follows one planned shuttle trip step by step, from the walk to the stop to the
/// destination. Pure logic with no UI: every few seconds the app hands it your location and the
/// live buses, and it says which step you're on and when something deserves a buzz.
struct TripSession {
    enum Step: Equatable { case toStop, atStop, riding, getOffNext, toDestination, arrived, timedOut }
    enum Event: Equatable { case switchedBus(from: Int, to: Int), getOffNext, gotOff, arrived, timedOut }

    /// A stop the ride passes, measured in meters past the boarding point. The last one is yours.
    struct RideStop: Equatable {
        let stopId: String
        let offset: Double
    }

    static let besideBus = 50.0      // you and the bus are both GPS fixes, each a little off
    static let pulledAway = 25.0     // the bus must leave the stop by this much with you still beside it
    static let atStopRadius = 40.0
    static let arrivedWithin = 50.0
    static let passedBy = 10.0       // a stop counts as passed once the bus is this far beyond it
    static let busWentBy = 200.0     // the bus you were waiting for jumped this far away: it went past
    static let onRoute = 60.0        // your own location can stand in for a missing bus this close to the line
    static let maxDuration: TimeInterval = 2 * 3600
    /// A trip someone forgot about shouldn't keep location on for two hours. These end it sooner:
    /// still not aboard 45 minutes after Go, or still walking 30 minutes after getting off.
    static let maxWaitToBoard: TimeInterval = 45 * 60
    static let maxWalkAfterRide: TimeInterval = 30 * 60

    /// Why a trip timed out, so the screen can say so.
    enum Timeout: Equatable { case neverBoarded, longWalkAfterRide, tooLong }

    let option: TripPlanner.Option
    let destination: CLLocationCoordinate2D
    let boardStop: CLLocationCoordinate2D
    let alightStop: CLLocationCoordinate2D
    let rideStops: [RideStop]
    let startedAt: Date
    private let g: RouteGeometry

    private(set) var step: Step = .toStop
    /// The bus the trip is counting on. It changes if that bus leaves without you.
    private(set) var busId: Int?
    /// Until you board: how long until that bus reaches your stop.
    private(set) var busSecondsAway: Double?
    /// Once aboard: meters ridden past the boarding point, and the time left until your stop.
    private(set) var progress = 0.0
    private(set) var rideSecondsLeft: Double?

    /// When you got off the bus, for the walk-after-the-ride limit.
    private(set) var offBusAt: Date?
    private(set) var timedOutBecause: Timeout?
    /// When each of the three legs (walk, ride, walk) finished. Nil until it has.
    private(set) var legDoneAt: [Date?] = [nil, nil, nil]

    private var besideBusId: Int?
    private var besideCount = 0
    private var lastGap: Double?
    /// The timetable for this update, if loaded: a bus waiting at its first stop leaves on schedule.
    private var clock: BusClock?

    init?(option: TripPlanner.Option, destination: CLLocationCoordinate2D,
          geometry g: RouteGeometry, stops: [String: ShuttleStop], now: Date) {
        guard g.routeId == option.routeId,
              let board = stops[option.boardStopId], let alight = stops[option.alightStopId] else { return nil }
        self.option = option
        self.destination = destination
        self.boardStop = board.coordinate
        self.alightStop = alight.coordinate
        self.startedAt = now
        self.g = g
        self.busId = option.busId

        // Every stop between boarding and getting off, in riding order. A loop lists its first
        // stop again at the end, so drop the repeat; a ride through the loop's start wraps around.
        let entries = g.isLoop ? Array(g.stopDistances.dropLast()) : g.stopDistances
        var passes: [RideStop] = []
        for e in entries {
            var offset = e.distance - option.boardDistance
            if offset < 0 {
                guard g.isLoop else { continue }
                offset += g.length
            }
            if offset > 1 && offset <= option.rideMeters + 1 { passes.append(RideStop(stopId: e.stopId, offset: offset)) }
        }
        passes.sort { $0.offset < $1.offset }
        if passes.last?.stopId != option.alightStopId {
            passes.append(RideStop(stopId: option.alightStopId, offset: option.rideMeters))
        }
        rideStops = passes
    }

    var isOver: Bool { step == .arrived || step == .timedOut }
    var isAboard: Bool { step == .riding || step == .getOffNext }
    var stopsLeft: Int { rideStops.filter { $0.offset > progress + Self.passedBy }.count }
    var nextStopId: String? { rideStops.first { $0.offset > progress + Self.passedBy }?.stopId }

    /// Feed in the latest location and buses. Returns what just happened, if anything.
    /// `clock` adds the timetable: a bus waiting at its first stop leaves at its scheduled time.
    mutating func update(me: CLLocationCoordinate2D?, buses: [TrackedBus], now: Date, clock: BusClock? = nil) -> [Event] {
        self.clock = clock
        guard !isOver else { return [] }
        if now.timeIntervalSince(startedAt) > Self.maxDuration { return timeOut(.tooLong) }
        if step == .toStop || step == .atStop, now.timeIntervalSince(startedAt) > Self.maxWaitToBoard {
            return timeOut(.neverBoarded)
        }
        if step == .toDestination, let off = offBusAt, now.timeIntervalSince(off) > Self.maxWalkAfterRide {
            return timeOut(.longWalkAfterRide)
        }
        let mine = buses.filter { $0.bus.routeId == option.routeId }
        let events: [Event]
        switch step {
        case .toStop, .atStop:
            events = beforeBoarding(me: me, buses: mine)
        case .riding, .getOffNext:
            events = whileRiding(me: me, buses: mine)
        case .toDestination:
            if let me, Self.meters(me, destination) <= Self.arrivedWithin {
                step = .arrived
                events = [.arrived]
            } else {
                events = []
            }
        case .arrived, .timedOut:
            events = []
        }
        if step == .toDestination, offBusAt == nil { offBusAt = now }
        for leg in 0..<min(currentLeg, 3) where legDoneAt[leg] == nil { legDoneAt[leg] = now }
        return events
    }

    /// 0 walking to the stop, 1 riding, 2 walking after, 3 there. A timed-out trip stays on its leg.
    var currentLeg: Int {
        switch step {
        case .toStop, .atStop: 0
        case .riding, .getOffNext: 1
        case .toDestination: 2
        case .arrived: 3
        case .timedOut: legDoneAt.firstIndex { $0 == nil } ?? 3
        }
    }

    /// One leg's timing for the Go screen.
    struct LegTime: Equatable {
        /// How long the leg takes from now (or in all, if it hasn't started). Nil once it's done.
        let seconds: Double?
        /// The clock time it should end. Nil once it's done.
        let endsAt: Date?
        /// When it finished, for a leg that's done.
        let doneAt: Date?
    }

    /// The walk, the ride, and the walk after, each with how long it takes and when it ends,
    /// counted from where you are now. Later legs start when the one before ends: the ride starts
    /// when you've reached the stop and the bus has come, whichever is later.
    func legTimes(now: Date, me: CLLocationCoordinate2D?) -> [LegTime] {
        let leg = currentLeg
        var times: [LegTime] = []
        var clock = now

        // Walk to the stop.
        if leg > 0 {
            times.append(LegTime(seconds: nil, endsAt: nil, doneAt: legDoneAt[0]))
        } else {
            let walk = step == .atStop ? 0 : (me.map { Walk.seconds($0, boardStop) } ?? option.walkToStop)
            clock = now.addingTimeInterval(walk)
            times.append(LegTime(seconds: walk, endsAt: clock, doneAt: nil))
            // You can't leave before the bus comes.
            let bus = busSecondsAway ?? max(0, option.busArrives - now.timeIntervalSince(startedAt))
            clock = max(clock, now.addingTimeInterval(bus))
        }

        // The ride.
        if leg > 1 {
            times.append(LegTime(seconds: nil, endsAt: nil, doneAt: legDoneAt[1]))
        } else {
            let ride = leg == 1 ? (rideSecondsLeft ?? option.ride) : option.ride
            clock = clock.addingTimeInterval(ride)
            times.append(LegTime(seconds: ride, endsAt: clock, doneAt: nil))
        }

        // Walk to the destination.
        if leg > 2 {
            times.append(LegTime(seconds: nil, endsAt: nil, doneAt: legDoneAt[2]))
        } else {
            let walk = leg == 2 ? (me.map { Walk.seconds($0, destination) } ?? option.walkFromStop) : option.walkFromStop
            clock = clock.addingTimeInterval(walk)
            times.append(LegTime(seconds: walk, endsAt: clock, doneAt: nil))
        }
        return times
    }

    private mutating func timeOut(_ why: Timeout) -> [Event] {
        step = .timedOut
        timedOutBecause = why
        return [.timedOut]
    }

    // MARK: - Before boarding

    private mutating func beforeBoarding(me: CLLocationCoordinate2D?, buses: [TrackedBus]) -> [Event] {
        var events: [Event] = []

        // Aboard? You've been beside one of this route's buses for two updates in a row, and it
        // has since pulled away from the stop. Standing next to a bus you don't get on doesn't count:
        // when it leaves, you're no longer beside it.
        if let me, let near = buses.filter({ Self.meters(me, $0.bus.coordinate) <= Self.besideBus })
            .min(by: { Self.meters(me, $0.bus.coordinate) < Self.meters(me, $1.bus.coordinate) }) {
            besideCount = near.id == besideBusId ? besideCount + 1 : 1
            besideBusId = near.id
            let ridden = riddenMeters(to: near.distanceAlong)
            if besideCount >= 2, ridden >= Self.pulledAway, ridden < option.rideMeters {
                if let old = busId, old != near.id { events.append(.switchedBus(from: old, to: near.id)) }
                busId = near.id
                busSecondsAway = nil
                step = .riding
                return events + whileRiding(me: me, buses: buses)
            }
        } else {
            besideBusId = nil
            besideCount = 0
        }

        // Still waiting. Keep counting on the same bus unless it went by or vanished from the feed.
        var current = buses.first { $0.id == busId }
        var currentGap = current.flatMap(gapToBoard)
        if current != nil, currentGap == nil { current = nil }       // a one-way line's bus already passed
        if let gap = currentGap, let last = lastGap, gap > last + Self.busWentBy {
            current = nil
            currentGap = nil
        }
        if current == nil {
            // The closest bus still coming. That can be the one that just left: on a loop with a
            // single bus out, its next lap is the bus to catch.
            let next = buses
                .compactMap { b in gapToBoard(b).map { (bus: b, gap: $0) } }
                .min { $0.gap < $1.gap }
            if let next {
                if let old = busId, old != next.bus.id { events.append(.switchedBus(from: old, to: next.bus.id)) }
                busId = next.bus.id
                current = next.bus
                currentGap = next.gap
            }
        }
        lastGap = currentGap
        if let current, let gap = currentGap {
            busSecondsAway = clock?.seconds(current, ahead: gap) ?? gap / max(current.speed, 1)
        } else {
            busSecondsAway = nil
        }

        if let me, Self.meters(me, boardStop) <= Self.atStopRadius { step = .atStop } else { step = .toStop }
        return events
    }

    /// Meters the bus still has to drive to reach your boarding stop. Zero when it's at the stop.
    /// Nil on a one-way line once it has gone past.
    private func gapToBoard(_ b: TrackedBus) -> Double? {
        var gap = option.boardDistance - b.distanceAlong
        if g.isLoop {
            gap = gap.truncatingRemainder(dividingBy: g.length)
            if gap < 0 { gap += g.length }
            if gap >= g.length - Self.atStopRadius { return 0 }
        } else if gap < -Self.atStopRadius {
            return nil
        }
        return gap <= Self.atStopRadius ? 0 : gap
    }

    // MARK: - Riding

    private mutating func whileRiding(me: CLLocationCoordinate2D?, buses: [TrackedBus]) -> [Event] {
        var events: [Event] = []

        // How far along the ride you are: from your bus, or from your own location if the bus
        // dropped off the feed. Never backwards, and never a jump to some far part of the route.
        func accept(_ ridden: Double) {
            if ridden >= progress - 50, ridden <= option.rideMeters + Self.busWentBy { progress = max(progress, ridden) }
        }
        if let b = buses.first(where: { $0.id == busId }) {
            accept(riddenMeters(to: b.distanceAlong))
            let left = max(0, option.rideMeters - progress)
            rideSecondsLeft = clock?.seconds(b, ahead: left, boarding: false) ?? left / max(b.speed, 1)
        } else if let me {
            let p = g.project(me)
            if p.offsetMeters <= Self.onRoute { accept(riddenMeters(to: p.distanceAlong)) }
            rideSecondsLeft = nil
        }

        // Buzz once, as the bus passes the stop before yours (right away if yours is the first).
        let beforeYours = rideStops.dropLast().last?.offset ?? 0
        if step == .riding, progress > beforeYours + Self.passedBy {
            step = .getOffNext
            events.append(.getOffNext)
        }
        if progress >= option.rideMeters - Self.pulledAway {
            step = .toDestination
            rideSecondsLeft = nil
            events.append(.gotOff)
        }
        return events
    }

    /// Meters along the route from the boarding point to `distance`, wrapping on a loop.
    private func riddenMeters(to distance: Double) -> Double {
        var r = distance - option.boardDistance
        if r < 0 { r = g.isLoop ? r + g.length : -1 }
        return r
    }

    /// Straight-line meters. Walk.meters adds a street detour, which is wrong here.
    static func meters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        Walk.meters(a, b) / Walk.detour
    }
}
