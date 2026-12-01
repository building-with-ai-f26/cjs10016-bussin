import Foundation
import CoreLocation
import simd

/// Where several routes share a street, they run as one ribbon, strands touching, like the MTA's
/// subway map. Pure: routes and a lane width in, shifted lines out.
///
/// How:
/// 1. Routes are walked in letter order, a sample every 10 m. A sample close to a line already laid
///    down, and running alongside it, snaps onto that line. Otherwise it lays down new line. So every
///    route on Broadway ends up on exactly the same path, and a route's two directions on a two-way
///    street become one strand.
/// 2. At each sample, the routes on that bit of line share it, but only if they share at least 60 m,
///    so a crossing or a clipped corner stays a single line.
/// 3. The routes sharing a spot take lanes in letter order. Left and right come from the way the line
///    was laid down, which turns with the street, so every route agrees on the sides and strands don't
///    swap at corners.
/// 4. Shifts are averaged over about 30 m, so ribbons widen smoothly and bends come out rounded.
struct RouteLanes {
    static let step = 10.0              // meters between samples along a route
    static let snapWithin = 15.0        // a line this close, running alongside, is the same street
    static let parallelWithin = 30.0    // degrees: closer to parallel than this counts as alongside
    static let minShared = 6            // samples (60 m): shorter overlaps don't split into a ribbon
    static let fillGap = 2              // samples (20 m): a gap this short inside a shared run is filled
                                        // (also covers a sample that landed on the next piece over)
    static let ownRecent = 8            // samples (80 m): a route can't snap onto line it just laid
    static let easeSamples = 3          // shifts are averaged over ±3 samples (±30 m)

    /// Each route's line, on the shared path and moved into its lane. Routes that share nothing
    /// come back unchanged.
    let lines: [String: [CLLocationCoordinate2D]]
    /// Per route, the samples and their sideways shift, so other lines on the route can follow the lanes.
    private let samples: [String: [(point: SIMD2<Double>, shift: SIMD2<Double>)]]
    /// Per route, its length as walked here, to turn a distance along it into a sample.
    private let lengths: [String: Double]
    private let plane: Plane

    /// - Parameters:
    ///   - routes: the routes to lay out, in lane order. Routes left out are drawn unshifted by the caller.
    ///   - laneWidth: meters between the middles of neighboring lanes.
    init(routes: [(id: String, coordinates: [CLLocationCoordinate2D])], laneWidth: Double) {
        let plane = Plane(origin: routes.first?.coordinates.first ?? .init(latitude: 40.73, longitude: -73.99))
        self.plane = plane
        let order = Dictionary(routes.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let cosParallel = cos(Self.parallelWithin * .pi / 180)

        // 1. Walk every route, snapping onto line already laid down, or laying down new line.
        var corridor = Corridor()
        var walks: [String: [(p: SIMD2<Double>, seg: Int, snapped: Double)]] = [:]
        var lengths: [String: Double] = [:]
        for r in routes {
            var walk: [(p: SIMD2<Double>, seg: Int, snapped: Double)] = []
            let pts = r.coordinates.map(plane.point)
            lengths[r.id] = zip(pts, pts.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
            for (i, s) in Self.resample(pts).enumerated() {
                if let hit = corridor.snap(s.p, dir: s.dir, within: Self.snapWithin, cosParallel: cosParallel,
                                           route: r.id, walkIndex: i) {
                    walk.append((hit.point, hit.segment, simd_distance(hit.point, s.p)))
                } else if let prev = walk.last, simd_distance(prev.p, s.p) > 0.01 {
                    let id = corridor.add(route: r.id, walkIndex: i, from: prev.p, to: s.p)
                    walk.append((s.p, id, 0))
                } else {
                    walk.append((s.p, walk.last?.seg ?? -1, 0))
                }
            }
            // The first sample has no line behind it yet: it takes the line ahead.
            if let ahead = walk.first(where: { $0.seg >= 0 })?.seg {
                for i in walk.indices where walk[i].seg < 0 { walk[i].seg = ahead }
            }
            walks[r.id] = walk
        }

        // Which routes have a sample on each bit of line.
        var onSegment: [Int: Set<String>] = [:]
        for (id, walk) in walks { for w in walk where w.seg >= 0 { onSegment[w.seg, default: []].insert(id) } }

        // 2–4. Lanes, sides, and easing, per route.
        var samples: [String: [(point: SIMD2<Double>, shift: SIMD2<Double>)]] = [:]
        var out: [String: [CLLocationCoordinate2D]] = [:]
        for r in routes {
            guard let walk = walks[r.id], walk.count >= 2, walk.allSatisfy({ $0.seg >= 0 }) else {
                out[r.id] = r.coordinates; continue
            }
            // Who shares each sample with this route, kept only where they share 60 m or more.
            var with: [String: [Bool]] = [:]
            for (i, w) in walk.enumerated() {
                for q in onSegment[w.seg] ?? [] where q != r.id {
                    with[q, default: Array(repeating: false, count: walk.count)][i] = true
                }
            }
            for q in with.keys { with[q] = Self.debounce(with[q]!) }

            var raw: [SIMD2<Double>] = []
            for (i, w) in walk.enumerated() {
                let sharing = [r.id] + with.compactMap { $0.value[i] ? $0.key : nil }
                let ordered = sharing.sorted { order[$0, default: .max] < order[$1, default: .max] }
                let slot = Double(ordered.firstIndex(of: r.id) ?? 0)
                let offset = (slot - Double(ordered.count - 1) / 2) * laneWidth
                let dir = corridor.segments[w.seg].dir
                raw.append(SIMD2(-dir.y, dir.x) * offset)       // left of the way the line was laid
            }
            let shifts = Self.ease(raw)
            let moved = zip(walk, shifts).map { (point: $0.p, shift: $1) }
            samples[r.id] = moved
            let untouched = shifts.allSatisfy { $0 == .zero } && walk.allSatisfy { $0.snapped < 0.01 }
            out[r.id] = untouched ? r.coordinates : moved.map { plane.coordinate($0.point + $0.shift) }
        }
        self.samples = samples
        self.lengths = lengths
        self.lines = out
    }

    /// The spot a `fraction` of the way along a route (0 at its start, 1 at its end), on its drawn
    /// lane. Constant time, since samples are every 10 m, so a bus marker can ask every frame.
    /// Nil for a route that wasn't laid out.
    func point(onRoute id: String, fraction: Double) -> CLLocationCoordinate2D? {
        guard let s = samples[id], s.count >= 2, let total = lengths[id], total > 0 else { return nil }
        let d = max(0, min(1, fraction)) * total
        let i = min(s.count - 2, Int(d / Self.step))
        let startOfI = Double(i) * Self.step
        let endOfI = i + 1 == s.count - 1 ? total : Double(i + 1) * Self.step
        let t = endOfI > startOfI ? max(0, min(1, (d - startOfI) / (endOfI - startOfI))) : 0
        let a = s[i].point + s[i].shift, b = s[i + 1].point + s[i + 1].shift
        return plane.coordinate(a + (b - a) * t)
    }

    /// Any other line along a route (the stretch you ride, say), moved into that route's lanes.
    func shift(_ coordinates: [CLLocationCoordinate2D], onRoute id: String) -> [CLLocationCoordinate2D] {
        guard let s = samples[id], !s.isEmpty else { return coordinates }
        return coordinates.map { c in
            let p = plane.point(c)
            let nearest = s.min { simd_distance_squared($0.point, p) < simd_distance_squared($1.point, p) }!
            return plane.coordinate(nearest.point + nearest.shift)
        }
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

    /// Fills short gaps inside a shared run, then drops runs too short to be a shared street.
    static func debounce(_ shared: [Bool]) -> [Bool] {
        var s = shared
        func runs(_ value: Bool) -> [Range<Int>] {
            var out: [Range<Int>] = [], i = 0
            while i < s.count {
                guard s[i] == value else { i += 1; continue }
                var j = i
                while j < s.count, s[j] == value { j += 1 }
                out.append(i..<j); i = j
            }
            return out
        }
        for gap in runs(false) where gap.count <= fillGap && gap.lowerBound > 0 && gap.upperBound < s.count {
            for i in gap { s[i] = true }
        }
        for run in runs(true) where run.count < minShared {
            for i in run { s[i] = false }
        }
        return s
    }

    /// A moving average over ±`easeSamples`, so a shift ramps in over ~30 m and corners round off.
    static func ease(_ raw: [SIMD2<Double>]) -> [SIMD2<Double>] {
        guard raw.contains(where: { $0 != .zero }) else { return raw }
        return raw.indices.map { i in
            let lo = max(0, i - easeSamples), hi = min(raw.count - 1, i + easeSamples)
            return raw[lo...hi].reduce(.zero, +) / Double(hi - lo + 1)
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

    /// The line laid down so far, in 10 m pieces, bucketed by 50 m cell so "what's near here" is quick.
    private struct Corridor {
        struct Segment { let route: String; let walkIndex: Int; let a: SIMD2<Double>; let b: SIMD2<Double>; let dir: SIMD2<Double> }
        static let cell = 50.0
        private(set) var segments: [Segment] = []
        private var cells: [SIMD2<Int>: [Int]] = [:]

        mutating func add(route: String, walkIndex: Int, from a: SIMD2<Double>, to b: SIMD2<Double>) -> Int {
            let id = segments.count
            segments.append(Segment(route: route, walkIndex: walkIndex, a: a, b: b, dir: simd_normalize(b - a)))
            let lo = Self.key(simd_min(a, b)), hi = Self.key(simd_max(a, b))
            for x in lo.x...hi.x { for y in lo.y...hi.y { cells[SIMD2(x, y), default: []].append(id) } }
            return id
        }

        static func key(_ p: SIMD2<Double>) -> SIMD2<Int> {
            SIMD2(Int((p.x / cell).rounded(.down)), Int((p.y / cell).rounded(.down)))
        }

        /// The nearest laid-down line within `within` meters running alongside `dir`, skipping the
        /// line this route laid in its last few samples (which is always right behind it).
        func snap(_ p: SIMD2<Double>, dir: SIMD2<Double>, within: Double, cosParallel: Double,
                  route: String, walkIndex: Int) -> (point: SIMD2<Double>, segment: Int)? {
            let k = Self.key(p)
            var best: (point: SIMD2<Double>, segment: Int, d: Double)?
            for x in (k.x - 1)...(k.x + 1) {
                for y in (k.y - 1)...(k.y + 1) {
                    for id in cells[SIMD2(x, y)] ?? [] {
                        let s = segments[id]
                        if s.route == route, s.walkIndex > walkIndex - RouteLanes.ownRecent { continue }
                        guard abs(simd_dot(s.dir, dir)) >= cosParallel else { continue }
                        let ab = s.b - s.a
                        let t = max(0, min(1, simd_dot(p - s.a, ab) / simd_length_squared(ab)))
                        let q = s.a + ab * t, d = simd_distance(p, q)
                        if d <= within, d < (best?.d ?? .infinity) { best = (q, id, d) }
                    }
                }
            }
            return best.map { ($0.point, $0.segment) }
        }

    }
}
