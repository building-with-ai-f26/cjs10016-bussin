import CoreLocation
import simd

/// Where each stop is drawn on the map (Dec 7). The feed puts a stop at the curb, a few meters
/// beside the line, so the old dots sat off to one side of the route. Each stop now sits on its
/// line. Where several routes in color pass it side by side, it's centered across their strands
/// and says how wide they are, so the map can draw one pill across the ribbon, like the Transit app.
struct StopPlacement {
    /// A stop as drawn right now.
    struct Placed {
        let coordinate: CLLocationCoordinate2D
        /// Meters between the outermost strands in color at this stop; 0 for one route.
        let spanMeters: Double
        /// Which way the line runs here, degrees clockwise from north.
        let bearing: Double
        /// The routes in color whose strands pass the stop side by side.
        let routeIds: [String]
    }

    private struct Spot {
        let routeId: String
        let onLine: CLLocationCoordinate2D      // on the route's own line
        let bearing: Double
    }

    /// A route whose line passes further than this from the stop doesn't place it.
    static let maxOffLine = 40.0

    private let spots: [String: [Spot]]
    private let lines: [String: [CLLocationCoordinate2D]]
    private let laneWidth: Double

    /// `lines`: each route's line as drawn, in its lanes on a shared street. `laneWidth`: meters
    /// between strands at this zoom.
    init(stops: [ShuttleStop], geometries: [String: RouteGeometry],
         lines: [String: [CLLocationCoordinate2D]], laneWidth: Double) {
        var out: [String: [Spot]] = [:]
        for stop in stops {
            out[stop.id] = stop.routeIds.compactMap { id in
                guard let g = geometries[id] else { return nil }
                let hit = g.project(stop.coordinate)
                guard hit.offsetMeters <= Self.maxOffLine else { return nil }
                return Spot(routeId: id, onLine: g.pointCoordinate(at: hit.distanceAlong),
                            bearing: g.direction(at: hit.distanceAlong))
            }
        }
        spots = out
        self.lines = lines
        self.laneWidth = laneWidth
    }

    /// Where to draw a stop, given which routes are in color right now. Nil if no route passes near it.
    func place(_ stopId: String, inColor: (String) -> Bool) -> Placed? {
        guard let all = spots[stopId], let first = all.first else { return nil }
        let colored = all.filter { inColor($0.routeId) }
        guard let anchor = colored.first else {
            return Placed(coordinate: first.onLine, spanMeters: 0, bearing: first.bearing, routeIds: [])
        }
        // Where the first route's strand is drawn, then a cut straight across the street there:
        // where each other route's strand crosses it, if it's in the ribbon at all.
        let plane = RouteLanes.Plane(origin: anchor.onLine)
        let here = nearest(on: anchor.routeId, to: .zero, plane: plane) ?? .zero
        let θ = anchor.bearing * .pi / 180
        let ahead = SIMD2(sin(θ), cos(θ))           // east, north: the way the line runs
        let across = SIMD2(cos(θ), -sin(θ))         // to the right of it
        let widest = laneWidth * 8 + 4              // a ribbon of every route, with room to spare

        var strands: [(id: String, offset: Double)] = [(anchor.routeId, 0)]
        for s in colored.dropFirst() {
            guard let p = nearest(on: s.routeId, to: here, plane: plane) else { continue }
            let d = p - here
            guard abs(simd_dot(d, across)) <= widest, abs(simd_dot(d, ahead)) <= laneWidth + 2 else { continue }
            strands.append((s.routeId, simd_dot(d, across)))
        }
        let lo = strands.map(\.offset).min() ?? 0, hi = strands.map(\.offset).max() ?? 0
        return Placed(coordinate: plane.coordinate(here + across * ((lo + hi) / 2)),
                      spanMeters: hi - lo, bearing: anchor.bearing, routeIds: strands.map(\.id))
    }

    /// The nearest point to `p` on a route's drawn line, in the plane's meters.
    private func nearest(on routeId: String, to p: SIMD2<Double>, plane: RouteLanes.Plane) -> SIMD2<Double>? {
        guard let line = lines[routeId], line.count >= 2 else { return nil }
        var best: SIMD2<Double>?, bestD = Double.greatestFiniteMagnitude
        var a = plane.point(line[0])
        for c in line.dropFirst() {
            let b = plane.point(c)
            let ab = b - a, len2 = simd_length_squared(ab)
            let t = len2 > 0 ? max(0, min(1, simd_dot(p - a, ab) / len2)) : 0
            let q = a + ab * t
            let d = simd_distance_squared(p, q)
            if d < bestD { bestD = d; best = q }
            a = b
        }
        return best
    }
}
