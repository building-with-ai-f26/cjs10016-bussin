import Foundation

/// Where to draw a bus between feed updates, as meters along its route. Pure: no map, no clock.
///
/// The feed reports each bus every 4 seconds. The bus slides along its route line from where it's
/// drawn right now to the latest reported spot, so it never cuts across a corner, never jumps when
/// an update comes in early, and never backs up because the GPS wobbled.
struct BusGlide: Equatable {
    static let duration = 4.6       // seconds: a bit over the 4 s feed, so a late update doesn't leave it parked
    static let maxBackUp = 60.0     // meters: the feed putting a bus this far behind is GPS wobble, so hold still
    static let maxSlide = 800.0     // meters: farther than this is a glitch or a reroute, so jump

    private(set) var from: Double
    private(set) var to: Double
    private(set) var start: Date
    let length: Double
    let isLoop: Bool

    init(at distance: Double, now: Date, length: Double, isLoop: Bool) {
        from = distance; to = distance; start = now
        self.length = length; self.isLoop = isLoop
    }

    /// Meters along the route to draw the bus at `now`, wrapped onto the loop.
    func distance(at now: Date) -> Double {
        let t = min(1, max(0, now.timeIntervalSince(start) / Self.duration))
        return wrap(from + (to - from) * t)
    }

    /// Still sliding at `now`. Once it isn't, the map can stop redrawing it.
    func isMoving(at now: Date) -> Bool { from != to && now.timeIntervalSince(start) < Self.duration }

    /// A new reported spot: slide there from wherever the bus is drawn now.
    mutating func retarget(_ target: Double, now: Date) {
        let here = distance(at: now)
        var ahead = target - here
        if isLoop, length > 0 {
            ahead = ahead.truncatingRemainder(dividingBy: length)
            if ahead > length / 2 { ahead -= length }
            if ahead < -length / 2 { ahead += length }
        }
        if abs(ahead) > Self.maxSlide || ahead < -Self.maxBackUp {
            self = BusGlide(at: target, now: now, length: length, isLoop: isLoop)
            return
        }
        from = here
        to = here + max(0, ahead)       // a little behind: hold still rather than back up
        start = now
    }

    private func wrap(_ d: Double) -> Double {
        guard isLoop, length > 0 else { return max(0, min(length, d)) }
        let r = d.truncatingRemainder(dividingBy: length)
        return r < 0 ? r + length : r
    }
}
