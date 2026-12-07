import Foundation

/// The rules for the cone on your blue dot that shows which way the phone is facing.
/// Pure math, no UI, so it can be tested without a compass.
enum FacingCone {
    /// Cone width, in degrees, when the compass is good.
    static let narrowSpread = 45.0
    /// Past this many degrees of possible error, the cone hides rather than point somewhere wrong.
    static let worstAccuracy = 50.0
    /// Turns smaller than this are compass wobble, not you turning.
    static let wobble = 3.0

    /// Which way the phone faces: true north when iOS knows it (it needs a location fix),
    /// otherwise magnetic north, which is a few degrees off in New York.
    static func reading(trueHeading: Double, magneticHeading: Double) -> Double {
        trueHeading >= 0 ? trueHeading : magneticHeading
    }

    /// How wide to draw the cone for iOS's heading accuracy, or nil to hide it.
    /// iOS gives the accuracy as how many degrees the reading might be off either way,
    /// so an unsure compass gets a cone twice that wide. Widths move in 10° steps so the
    /// cone isn't redrawn for every small change. Negative means the compass needs calibrating.
    static func spread(accuracy: Double) -> Double? {
        guard accuracy >= 0, accuracy <= worstAccuracy else { return nil }
        return max(narrowSpread, (accuracy * 2 / 10).rounded(.down) * 10)
    }

    /// The angle to draw the cone at after a new reading. The angle keeps counting past 360
    /// (and below 0) so the cone's animation always turns the short way round north.
    /// The cone follows a real turn all the way; the easing itself is the view's animation.
    static func next(shown: Double?, reading: Double) -> Double {
        guard let shown else { return reading }
        let t = turn(from: shown, to: reading)
        return abs(t) < wobble ? shown : shown + t
    }

    /// The shortest turn from one direction to another, in degrees: positive is clockwise.
    static func turn(from: Double, to: Double) -> Double {
        var d = (to - from).truncatingRemainder(dividingBy: 360)
        if d >= 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }
}
