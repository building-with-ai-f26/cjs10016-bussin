import Foundation

/// Pure arrival math over geometries + tracked buses. Rebuilt cheaply every poll.
struct ETAEngine {
    let geometries: [String: RouteGeometry]
    let buses: [TrackedBus]
    /// The timetable's waits at each route's first stop. Without one, buses drive straight through.
    var clock: BusClock? = nil

    struct Departure: Identifiable {
        let routeId: String
        let next: Double?           // seconds to the next bus, nil if none coming
        let then: Double?           // seconds to the one after
        var id: String { routeId }
    }

    struct UpcomingStop: Identifiable {
        let stopId: String
        let secondsAway: Double
        var id: String { stopId }
    }

    private func forwardGap(from: Double, to: Double, length: Double) -> Double {
        let d = (to - from).truncatingRemainder(dividingBy: length)
        return d < 0 ? d + length : d
    }

    /// Seconds until the next `count` buses of one route reach one stop, ready to board. At a
    /// route's first stop that's when a bus leaves on its next scheduled trip, not when it pulls in.
    func arrivals(routeId: String, stopId: String, count: Int = 2) -> [Double] {
        guard let g = geometries[routeId] else { return [] }
        let rbuses = buses.filter { $0.bus.routeId == routeId }
        guard !rbuses.isEmpty else { return [] }
        // A loop lists its first stop twice (start and end): use the first entry.
        guard let sd = g.stopDistances.first(where: { $0.stopId == stopId }) else { return [] }
        var times: [Double] = []
        // Later laps follow one full loop apart, with any scheduled wait at the first stop.
        for lap in 0...(g.isLoop ? 3 : 0) {
            times += rbuses.compactMap { seconds($0, ahead: forwardGap(from: $0.distanceAlong, to: sd.distance, length: g.length)
                                                    + Double(lap) * g.length) }
            if times.count >= count { break }
        }
        return Array(times.sorted().prefix(count))
    }

    /// The next bus at a route's first stop will wait there for its scheduled departure: when it
    /// leaves. Nil anywhere else, when the next bus just drives through, or within a minute.
    func scheduledDeparture(routeId: String, stopId: String, now: Date = .now) -> Date? {
        guard let clock, let g = geometries[routeId], g.isLoop, g.stopDistances.first?.stopId == stopId else { return nil }
        var soonest: (leaves: Double, drive: Double)?
        for b in buses where b.bus.routeId == routeId && clock.isScheduled(b) {
            let toStart = clock.isWaiting(b) ? 0 : g.length - b.distanceAlong
            guard let t = clock.seconds(b, ahead: clock.isWaiting(b) ? g.length - b.distanceAlong : toStart) else { continue }
            if soonest == nil || t < soonest!.leaves { soonest = (t, toStart / max(b.speed, 1)) }
        }
        guard let soonest, soonest.leaves > 60, soonest.leaves - soonest.drive > 60 else { return nil }
        return now.addingTimeInterval(soonest.leaves)
    }

    /// Seconds for one bus to cover `meters`, with the timetable if there is one.
    private func seconds(_ bus: TrackedBus, ahead meters: Double) -> Double? {
        clock.map { $0.seconds(bus, ahead: meters) } ?? meters / bus.speed
    }

    /// One row per route serving a stop, soonest first. Routes with no buses get next == nil.
    /// One bus reaching a stop: how soon, which bus, and whether it's that bus's next time round (lap 1+).
    struct Arrival: Identifiable {
        let seconds: Double
        let busId: Int
        let lap: Int
        var id: String { "\(busId)-\(lap)" }
    }

    /// Every bus on a route due at a stop within `within` seconds, soonest first,
    /// counting buses coming round again on a loop.
    func upcoming(routeId: String, stopId: String, within: Double) -> [Arrival] {
        guard let g = geometries[routeId],
              let sd = g.stopDistances.first(where: { $0.stopId == stopId }) else { return [] }
        var out: [Arrival] = []
        for b in buses where b.bus.routeId == routeId {
            let first = forwardGap(from: b.distanceAlong, to: sd.distance, length: g.length)
            var lap = 0
            while true {
                guard let t = seconds(b, ahead: first + Double(lap) * g.length), t <= within else { break }
                out.append(Arrival(seconds: t, busId: b.id, lap: lap))
                if !g.isLoop { break }
                lap += 1
            }
        }
        return out.sorted { $0.seconds < $1.seconds }
    }

    func departures(stopId: String, routeIds: [String]) -> [Departure] {
        routeIds.map { rid in
            let t = arrivals(routeId: rid, stopId: stopId, count: 2)
            return Departure(routeId: rid, next: t.first, then: t.count > 1 ? t[1] : nil)
        }
        .sorted { ($0.next ?? .infinity) < ($1.next ?? .infinity) }
    }

    /// Every distinct stop ahead of one bus, in the order it will reach them.
    func upcomingStops(busId: Int) -> [UpcomingStop] {
        guard let b = buses.first(where: { $0.id == busId }),
              let g = geometries[b.bus.routeId] else { return [] }
        let list = g.isLoop ? Array(g.stopDistances.dropLast()) : g.stopDistances
        var seen = Set<String>()
        return list.compactMap { sd -> UpcomingStop? in
            guard seen.insert(sd.stopId).inserted,
                  let t = seconds(b, ahead: forwardGap(from: b.distanceAlong, to: sd.distance, length: g.length))
            else { return nil }
            return UpcomingStop(stopId: sd.stopId, secondsAway: t)
        }
        .sorted { $0.secondsAway < $1.secondsAway }
    }
}
