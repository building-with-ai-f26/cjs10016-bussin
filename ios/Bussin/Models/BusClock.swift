import Foundation

/// How long until a bus reaches a point on its route, counting the timetable.
///
/// NYU's shuttles leave their first stop at set times, and a bus that gets back early waits there.
/// So the time to reach a stop is the drive there, plus, if the bus passes its first stop on the
/// way, the wait for its next departure. Pure: geometries, buses, today's timetable, and a clock in.
///
/// Each time a bus reaches its first stop it takes the next departure nobody else has taken: two
/// buses waiting there leave on consecutive trips. A bus up to 15 minutes late still counts as that
/// trip and leaves right away. After the day's last departure it doesn't go round again. A route
/// with no times today (Route C, or no timetable loaded) drives straight through, as before.
struct BusClock {
    static let lateAllowance = 15 * 60.0   // a bus this late for a departure still runs that trip
    static let atStartWithin = 80.0        // a bus this close past its first stop is waiting there
    static let horizon = 4 * 3600.0        // plan departures this far ahead

    let geometries: [String: RouteGeometry]
    let schedules: [String: DaySchedule]
    /// "Now", counted in whole seconds. The trip screen works its times out on every redraw; if a
    /// waiting bus's countdown moved by milliseconds each time, the screen would see new times,
    /// save them, redraw, and never stop (the freeze of Dec 7). Within a second, nothing moves.
    let now: Date
    /// Per bus: the seconds from now it leaves its first stop, one entry per time round, in order.
    private var leaves: [Int: [Double]] = [:]
    /// Buses sitting at their first stop right now.
    private var waiting: Set<Int> = []

    init(geometries: [String: RouteGeometry], buses: [TrackedBus], schedules: [String: DaySchedule], now: Date) {
        self.geometries = geometries
        self.schedules = schedules
        self.now = now.wholeSecond
        for (routeId, rbuses) in Dictionary(grouping: buses, by: { $0.bus.routeId }) {
            guard let g = geometries[routeId], g.isLoop, g.length > 0,
                  let deps = schedules[routeId]?.departures, !deps.isEmpty else { continue }
            plan(rbuses, on: g, departures: deps.map { $0.timeIntervalSince(self.now) })
        }
    }

    /// Whether this bus's times follow the timetable.
    func isScheduled(_ bus: TrackedBus) -> Bool { leaves[bus.id] != nil }

    /// Whether this bus is sitting at its route's first stop waiting for a departure.
    func isWaiting(_ bus: TrackedBus) -> Bool { waiting.contains(bus.id) }

    /// Seconds until `bus` reaches the point `meters` ahead of it along its route (more than one lap
    /// is fine). `boarding` means "when can you get on there": at the first stop that's when it
    /// leaves, not when it pulls in. Nil if it won't get there today (the last trip is over).
    func seconds(_ bus: TrackedBus, ahead meters: Double, boarding: Bool = true) -> Double? {
        let v = max(bus.speed, 1)
        guard let leaves = leaves[bus.id], let g = geometries[bus.bus.routeId] else { return meters / v }
        let length = g.length
        var x: Double                       // meters past the first-stop crossing where `leaves[k]` applies
        var k = 0
        if waiting.contains(bus.id) {
            x = bus.distanceAlong + meters
            if x >= length - 1 { x -= length }  // the first stop itself, where it's waiting, is "here"
        } else {
            let toStart = length - bus.distanceAlong
            if meters < toStart - 1 { return meters / v }
            if !boarding && meters <= toStart + 1 { return meters / v }   // pulling in, not leaving
            x = max(0, meters - toStart)
        }
        while true {
            guard k < leaves.count else { return nil }
            if x < length - 1 || (x <= length + 1 && !boarding) { return leaves[k] + x / v }
            x -= length
            k += 1
        }
    }

    /// Hands out departures to this route's buses in the order they reach the first stop.
    private mutating func plan(_ rbuses: [TrackedBus], on g: RouteGeometry, departures deps: [Double]) {
        var used = Set<Int>()
        var arrivals: [(time: Double, bus: TrackedBus)] = []
        for b in rbuses {
            let v = max(b.speed, 1)
            leaves[b.id] = []
            if b.distanceAlong < Self.atStartWithin {
                waiting.insert(b.id)
                arrivals.append((0, b))
            } else {
                // Already out on its trip: that trip's departure is taken.
                let left = -b.distanceAlong / v
                if let i = deps.indices.filter({ !used.contains($0) && abs(deps[$0] - left) <= 10 * 60 })
                    .min(by: { abs(deps[$0] - left) < abs(deps[$1] - left) }) {
                    used.insert(i)
                }
                arrivals.append(((g.length - b.distanceAlong) / v, b))
            }
        }
        while let next = arrivals.indices.min(by: { arrivals[$0].time < arrivals[$1].time }) {
            let (time, bus) = arrivals.remove(at: next)
            guard let i = deps.indices.first(where: { !used.contains($0) && deps[$0] >= time - Self.lateAllowance })
            else { continue }                       // no trips left today: it stays put
            used.insert(i)
            let leave = max(time, deps[i])
            leaves[bus.id, default: []].append(leave)
            let back = leave + g.length / max(bus.speed, 1)
            if back < Self.horizon { arrivals.append((back, bus)) }
        }
    }
}

extension Date {
    /// This moment with the fraction of a second dropped: 1:14:05.7 becomes 1:14:05.
    var wholeSecond: Date { Date(timeIntervalSinceReferenceDate: timeIntervalSinceReferenceDate.rounded(.down)) }
}
