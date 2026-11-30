import Foundation
import CoreLocation
import simd

/// Where several routes share a street, each gets its own lane, side by side like a subway map,
/// instead of the last one drawn hiding the rest. Pure: routes and a lane width in, shifted lines out.
///
/// How: each route is walked in 10 m steps. At each step, any other route whose line runs alongside
/// (within 12 m and roughly parallel, either direction) shares the spot. The routes sharing a spot
/// are put in letter order, so a route keeps the same lane all the way down a street, and each moves
/// sideways into its lane. Where routes join or split, the shift eases in over about 30 m.
struct RouteLanes {
    static let step = 10.0              // meters between samples along a route
    static let sharedWithin = 12.0      // another route this close, running alongside, shares the street
    static let parallelWithin = 30.0    // degrees: closer to parallel than this counts as alongside
    static let easeSamples = 3          // shifts are averaged over ±3 samples (±30 m)

    /// Each route's line, moved into its lanes. Routes that share nothing come back unchanged.
    let lines: [String: [CLLocationCoordinate2D]]
    /// Per route, the samples and their sideways shift, so other lines on the route can follow the lanes.
    private let samples: [String: [(point: SIMD2<Double>, shift: SIMD2<Double>)]]
    private let plane: Plane

    /// - Parameters:
    ///   - routes: the routes to lay out, in lane order (left to right, as seen with the shared
    ///     direction below). Routes left out are drawn unshifted by the caller.
    ///   - laneWidth: meters between the middles of neighboring lanes.
    init(routes: [(id: String, coordinates: [CLLocationCoordinate2D])], laneWidth: Double) {
        let plane = Plane(origin: routes.first?.coordinates.first ?? .init(latitude: 40.73, longitude: -73.99))
        self.plane = plane
        let order = Dictionary(uniqueKeysWithValues: routes.enumerated().map { ($1.id, $0) })

        // 1. Every route as points every 10 m, with the way it runs at each point.
        var walked: [String: [(p: SIMD2<Double>, dir: SIMD2<Double>)]] = [:]
        var lines: [(id: String, pts: [SIMD2<Double>])] = []
        for r in routes {
            let pts = r.coordinates.map(plane.point)
            lines.append((r.id, pts))
            walked[r.id] = Self.resample(pts)
        }
        let grid = SegmentGrid(lines: lines, cell: 50)

        // 2. At each sample: which routes share the spot, and this route's slot among them.
        var samples: [String: [(point: SIMD2<Double>, shift: SIMD2<Double>)]] = [:]
        var out: [String: [CLLocationCoordinate2D]] = [:]
        let cosParallel = cos(Self.parallelWithin * .pi / 180)
        for r in routes {
            guard let walk = walked[r.id], walk.count >= 2 else { out[r.id] = r.coordinates; continue }
            var raw: [Double] = []
            var normals: [SIMD2<Double>] = []
            for s in walk {
                var sharing: Set<String> = [r.id]
                for (other, segDir, dist) in grid.near(s.p, within: Self.sharedWithin) where other != r.id {
                    if dist <= Self.sharedWithin, abs(simd_dot(segDir, s.dir)) >= cosParallel { sharing.insert(other) }
                }
                let ordered = sharing.sorted { order[$0, default: 0] < order[$1, default: 0] }
                let slot = Double(ordered.firstIndex(of: r.id) ?? 0)
                raw.append((slot - Double(ordered.count - 1) / 2) * laneWidth)
                normals.append(Self.sharedNormal(s.dir))
            }
            // 3. Ease the shift in and out where routes join or split.
            let shifts = Self.ease(raw)
            let moved = zip(walk, zip(shifts, normals)).map { s, sn in (point: s.p, shift: sn.1 * sn.0) }
            samples[r.id] = moved
            out[r.id] = shifts.allSatisfy({ $0 == 0 }) ? r.coordinates : moved.map { plane.coordinate($0.point + $0.shift) }
        }
        self.samples = samples
        self.lines = out
    }

    /// Any other line along a route (the stretch you ride, say), moved into that route's lanes.
    func shift(_ coordinates: [CLLocationCoordinate2D], onRoute id: String) -> [CLLocationCoordinate2D] {
        guard let s = samples[id], !s.isEmpty, s.contains(where: { $0.shift != .zero }) else { return coordinates }
        return coordinates.map { c in
            let p = plane.point(c)
            let nearest = s.min { simd_distance_squared($0.point, p) < simd_distance_squared($1.point, p) }!
            return plane.coordinate(p + nearest.shift)
        }
    }

    /// The side every route on a street agrees is "right", whichever way each one runs. A fixed
    /// reference decides. The choice can only flip on a street running along bearing 74° (or 254°),
    /// which sits between Manhattan's avenues (29°) and streets (119°), so it holds steady down a
    /// straight street.
    static func sharedNormal(_ dir: SIMD2<Double>) -> SIMD2<Double> {
        let n = SIMD2(dir.y, -dir.x)                         // 90° clockwise from the way it runs
        let reference = SIMD2(sin(74 * Double.pi / 180), cos(74 * Double.pi / 180))   // x east, y north
        return simd_dot(n, reference) >= 0 ? n : -n
    }

    /// Points every `step` meters along a polyline, each with the unit direction of travel there.
    static func resample(_ pts: [SIMD2<Double>]) -> [(p: SIMD2<Double>, dir: SIMD2<Double>)] {
        guard pts.count >= 2 else { return [] }
        var out: [(p: SIMD2<Double>, dir: SIMD2<Double>)] = []
        var carry = 0.0
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let len = simd_distance(a, b)
            guard len > 0 else { continue }
            let dir = (b - a) / len
            var t = carry
            while t < len {
                out.append((a + dir * t, dir))
                t += step
            }
            carry = t - len
        }
        out.append((pts[pts.count - 1], out.last?.dir ?? SIMD2(1, 0)))
        return out
    }

    /// A moving average over ±`easeSamples`, so a lane shift ramps in over ~30 m instead of jumping.
    static func ease(_ raw: [Double]) -> [Double] {
        guard raw.contains(where: { $0 != 0 }) else { return raw }
        return raw.indices.map { i in
            let lo = max(0, i - easeSamples), hi = min(raw.count - 1, i + easeSamples)
            return raw[lo...hi].reduce(0, +) / Double(hi - lo + 1)
        }
    }

    /// A flat local map in meters, good across a few kilometers.
    struct Plane {
        let origin: CLLocationCoordinate2D
        let mLon: Double
        init(origin: CLLocationCoordinate2D) {
            self.origin = origin
            mLon = 111_320 * cos(origin.latitude * .pi / 180)
        }
        func point(_ c: CLLocationCoordinate2D) -> SIMD2<Double> {
            SIMD2((c.longitude - origin.longitude) * mLon, (c.latitude - origin.latitude) * RouteGeometry.mPerDegLat)
        }
        func coordinate(_ p: SIMD2<Double>) -> CLLocationCoordinate2D {
            .init(latitude: origin.latitude + p.y / RouteGeometry.mPerDegLat, longitude: origin.longitude + p.x / mLon)
        }
    }

    /// Every route segment, bucketed by 50 m cell, so "which lines are near this point" is quick.
    private struct SegmentGrid {
        struct Segment { let route: String; let a: SIMD2<Double>; let b: SIMD2<Double> }
        let cell: Double
        var cells: [SIMD2<Int>: [Segment]] = [:]

        init(lines: [(id: String, pts: [SIMD2<Double>])], cell: Double) {
            self.cell = cell
            for line in lines where line.pts.count >= 2 {
                for i in 1..<line.pts.count {
                    let a = line.pts[i - 1], b = line.pts[i]
                    guard a != b else { continue }
                    let seg = Segment(route: line.id, a: a, b: b)
                    let lo = key(simd_min(a, b)), hi = key(simd_max(a, b))
                    for x in lo.x...hi.x { for y in lo.y...hi.y { cells[SIMD2(x, y), default: []].append(seg) } }
                }
            }
        }

        func key(_ p: SIMD2<Double>) -> SIMD2<Int> { SIMD2(Int((p.x / cell).rounded(.down)), Int((p.y / cell).rounded(.down))) }

        /// Routes with a segment within `within` meters of `p`: the closest segment of each, its direction and distance.
        func near(_ p: SIMD2<Double>, within: Double) -> [(String, SIMD2<Double>, Double)] {
            let k = key(p)
            var best: [String: (SIMD2<Double>, Double)] = [:]
            for x in (k.x - 1)...(k.x + 1) {
                for y in (k.y - 1)...(k.y + 1) {
                    for s in cells[SIMD2(x, y)] ?? [] {
                        let ab = s.b - s.a
                        let t = max(0, min(1, simd_dot(p - s.a, ab) / simd_length_squared(ab)))
                        let d = simd_distance(p, s.a + ab * t)
                        if d <= within, d < (best[s.route]?.1 ?? .infinity) { best[s.route] = (simd_normalize(ab), d) }
                    }
                }
            }
            return best.map { ($0.key, $0.value.0, $0.value.1) }
        }
    }
}
