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

/// The buses, drawn in their own layer on top of the map rather than as map annotations.
///
/// MapKit repositions an annotation on its own schedule, often a frame apart from SwiftUI, so a
/// marker that moves every frame vibrates. Here each bus is placed at its exact screen point every
/// frame (from `MapProxy`), so it slides smoothly and stays on its line while the map pans, zooms,
/// turns, or tilts. Redraws stop when no bus is moving and the map is still.
struct BusLayer<Marker: View>: View {
    let buses: [TrackedBus]
    let proxy: MapProxy
    let camera: CameraClock
    let glides: BusGlides
    /// Where a bus is drawn at a moment, and two points on its line just behind and just ahead,
    /// which set its arrow (nil for a bus that might be going either way).
    let place: (TrackedBus, Date) -> (coordinate: CLLocationCoordinate2D, behind: CLLocationCoordinate2D?, ahead: CLLocationCoordinate2D?)
    /// A bus's marker, given its arrow's angle on screen (degrees clockwise from straight up).
    @ViewBuilder let marker: (TrackedBus, Double?) -> Marker

    var body: some View {
        let now = Date.now
        let busy = now.timeIntervalSince(camera.lastMove) < 0.6
            || buses.contains { glides.glides[$0.id]?.isMoving(at: now) ?? false }
        TimelineView(.animation(paused: !busy)) { context in
            ZStack(alignment: .topLeading) {
                ForEach(buses) { bus in
                    let spot = place(bus, context.date)
                    if let point = proxy.convert(spot.coordinate, to: .local) {
                        marker(bus, angle(from: spot.behind, to: spot.ahead))
                            .position(point)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The direction of travel on screen, measured over 30 m of road so it doesn't wobble.
    private func angle(from behind: CLLocationCoordinate2D?, to ahead: CLLocationCoordinate2D?) -> Double? {
        guard let behind, let ahead,
              let a = proxy.convert(behind, to: .local), let b = proxy.convert(ahead, to: .local) else { return nil }
        let dx = b.x - a.x, dy = b.y - a.y
        guard hypot(dx, dy) > 0.5 else { return nil }
        return atan2(dx, -dy) * 180 / .pi
    }
}
