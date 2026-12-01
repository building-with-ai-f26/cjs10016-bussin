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
                glide.retarget(b.distanceAlong, now: now)
                next[b.id] = glide
            } else {
                next[b.id] = BusGlide(at: b.distanceAlong, now: now, length: g.length, isLoop: g.isLoop)
            }
        }
        glides = next
    }
}

/// Draws a map marker where its bus is right now on its line, redrawn every frame while it slides.
///
/// MapKit can't move an annotation smoothly, so the annotation sits at the bus's latest reported
/// spot (the `anchor`), and this view shifts its content on screen to the in-between spot along
/// the line. The shift is worked out fresh each frame, so it stays right while you pan or zoom.
struct RouteGlider<Content: View>: View {
    let anchor: CLLocationCoordinate2D
    let proxy: MapProxy
    let isMoving: (Date) -> Bool
    /// Where the bus is drawn at a moment, and which way its route runs there.
    let place: (Date) -> (coordinate: CLLocationCoordinate2D, heading: Double?)
    @ViewBuilder let content: (Double?) -> Content

    var body: some View {
        TimelineView(.animation(paused: !isMoving(.now))) { context in
            let spot = place(context.date)
            content(spot.heading).offset(offset(to: spot.coordinate))
        }
    }

    private func offset(to c: CLLocationCoordinate2D) -> CGSize {
        guard let a = proxy.convert(anchor, to: .local), let b = proxy.convert(c, to: .local) else { return .zero }
        return CGSize(width: b.x - a.x, height: b.y - a.y)
    }
}
