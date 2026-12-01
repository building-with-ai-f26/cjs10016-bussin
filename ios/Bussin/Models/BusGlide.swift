import Foundation

/// Where to draw a bus between feed updates, as meters along its route. Pure: no map, no clock.
///
/// The bus drives along its line at a steady speed: its usual pace (the tracker's speed, smoothed
/// over about two minutes), nudged up or down so it closes the gap to the latest reported spot over
/// a few seconds. A new report only changes the speed, and the speed eases to its new value over
/// one second, so the bus never jumps, never backs up, and never stops and starts with each update.
/// It only jumps when it's far off (a glitch, or a bus that just appeared).
struct BusGlide: Equatable {
    static let catchUp = 6.0        // seconds to close the gap to the reported spot
    static let ramp = 1.0           // seconds for the speed to ease to its new value
    static let maxLead = 6.0        // seconds of driving past the last report before it waits for news
    static let maxBehind = 150.0    // meters: reported this far behind where it's drawn, jump back
    static let maxAhead = 400.0     // meters: reported this far ahead, jump forward
    static let maxSpeed = 25.0      // m/s, about 55 mph: never draw a bus faster than this

    private(set) var from: Double       // meters along, where this stretch of the drive began
    private(set) var fromSpeed: Double  // m/s at the start, easing to `speed`
    private(set) var speed: Double      // m/s once eased
    private(set) var start: Date
    private(set) var limit: Double      // it never passes this many meters past `from`
    let length: Double
    let isLoop: Bool

    init(at distance: Double, now: Date, length: Double, isLoop: Bool) {
        from = distance; fromSpeed = 0; speed = 0; start = now; limit = 0
        self.length = length; self.isLoop = isLoop
    }

    /// Meters along the route to draw the bus at `now`, wrapped onto the loop.
    func distance(at now: Date) -> Double { wrap(from + travelled(at: now)) }

    /// How fast it's drawn moving at `now`, in m/s.
    func currentSpeed(at now: Date) -> Double {
        let t = max(0, now.timeIntervalSince(start))
        guard travelled(at: now) < limit else { return 0 }
        return t < Self.ramp ? fromSpeed + (speed - fromSpeed) * t / Self.ramp : speed
    }

    /// Still moving at `now`. Once it isn't, the map can stop redrawing it.
    func isMoving(at now: Date) -> Bool { currentSpeed(at: now) > 0.01 }

    /// A new report: where the bus is (`reported`, meters along) and its usual pace (`pace`, m/s).
    mutating func retarget(_ reported: Double, pace: Double, now: Date) {
        let here = distance(at: now)
        var gap = reported - here
        if isLoop, length > 0 {
            gap = gap.truncatingRemainder(dividingBy: length)
            if gap > length / 2 { gap -= length }
            if gap < -length / 2 { gap += length }
        }
        let pace = min(Self.maxSpeed, max(0, pace))
        if gap > Self.maxAhead || gap < -Self.maxBehind {
            self = BusGlide(at: reported, now: now, length: length, isLoop: isLoop)
            return
        }
        fromSpeed = currentSpeed(at: now)
        speed = min(Self.maxSpeed, max(0, pace + gap / Self.catchUp))
        from = here
        start = now
        limit = max(0, gap) + pace * Self.maxLead
    }

    /// Meters driven since `start`: the speed eases from `fromSpeed` to `speed` over `ramp`
    /// seconds, then holds, and it stops at `limit`.
    private func travelled(at now: Date) -> Double {
        let t = max(0, now.timeIntervalSince(start))
        let r = Self.ramp
        let d = t < r
            ? fromSpeed * t + (speed - fromSpeed) * t * t / (2 * r)
            : fromSpeed * r + (speed - fromSpeed) * r / 2 + speed * (t - r)
        return min(limit, max(0, d))
    }

    private func wrap(_ d: Double) -> Double {
        guard isLoop, length > 0 else { return max(0, min(length, d)) }
        let r = d.truncatingRemainder(dividingBy: length)
        return r < 0 ? r + length : r
    }
}
