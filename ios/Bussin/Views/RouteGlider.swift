import SwiftUI
import MapKit

/// Every bus's slide along its line, kept between feed updates. Observable, so only the bus
/// markers redraw while they move, not the whole map.
@Observable
final class BusGlides {
    private(set) var glides: [Int: BusGlide] = [:]

    /// The feed moved the buses: each one slides on from where it's drawn now.
    func update(_ buses: [TrackedBus], geometries: [String: RouteGeometry], now: Date = .now) {
        var next: [Int: BusGlide] = [:]
        for b in buses {
            guard let g = geometries[b.bus.routeId] else { continue }
            if var glide = glides[b.id], glide.length == g.length {
                glide.retarget(b.distanceAlong, pace: b.speed, now: now)
                next[b.id] = glide
            } else {
                var glide = BusGlide(at: b.distanceAlong, now: now, length: g.length, isLoop: g.isLoop)
                glide.retarget(b.distanceAlong, pace: b.speed, now: now)
                next[b.id] = glide
            }
        }
        glides = next
    }
}

/// When the map last moved (pan, zoom, rotate, tilt). Bus markers read it so they redraw while
/// the camera moves, without the whole map redrawing.
@Observable
final class CameraClock {
    var lastMove = Date.distantPast
}

/// Draws a map marker where its bus is right now on its line, redrawn every frame while it slides
/// or while the map moves.
///
/// MapKit can't move an annotation smoothly, so the annotation sits at the bus's latest reported
/// spot (the `anchor`), and this view shifts its content on screen to the in-between spot along
/// the line. The arrow's angle is measured on screen, from the bus to a point just ahead of it on
/// its line, so it follows the road however the map is turned or tilted.
struct RouteGlider<Content: View>: View {
    let anchor: CLLocationCoordinate2D
    let proxy: MapProxy
    let camera: CameraClock
    let isMoving: (Date) -> Bool
    /// Where the bus is drawn at a moment, and a point a little ahead of it on its line
    /// (nil for a bus that might be going either way).
    let place: (Date) -> (coordinate: CLLocationCoordinate2D, ahead: CLLocationCoordinate2D?)
    /// The marker, given its arrow's angle on screen (degrees clockwise from straight up).
    @ViewBuilder let content: (Double?) -> Content

    var body: some View {
        let cameraMoving = Date.now.timeIntervalSince(camera.lastMove) < 0.6
        TimelineView(.animation(paused: !isMoving(.now) && !cameraMoving)) { context in
            let spot = place(context.date)
            let here = proxy.convert(spot.coordinate, to: .local)
            content(screenAngle(from: here, to: spot.ahead)).offset(offset(to: here))
        }
    }

    private func offset(to here: CGPoint?) -> CGSize {
        guard let here, let a = proxy.convert(anchor, to: .local) else { return .zero }
        return CGSize(width: here.x - a.x, height: here.y - a.y)
    }

    private func screenAngle(from here: CGPoint?, to ahead: CLLocationCoordinate2D?) -> Double? {
        guard let here, let ahead, let next = proxy.convert(ahead, to: .local) else { return nil }
        let dx = next.x - here.x, dy = next.y - here.y
        guard hypot(dx, dy) > 0.5 else { return nil }
        return atan2(dx, -dy) * 180 / .pi
    }
}
