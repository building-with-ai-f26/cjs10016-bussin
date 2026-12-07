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
///    swap at corners. A lane is kept as a distance, "this far left of the way I'm going", not as an
///    arrow, because averaging arrows that point two ways at a corner squeezed the strands together.
/// 4. The shared path is rounded, and each strand is set its lane's distance off the rounded path, so
///    strands stay one lane apart all the way through a bend. Lane distances are eased over about
///    30 m, so ribbons widen smoothly. A strand that would still fold over itself on the inside of a
///    sharp turn is cut where it crosses.
struct RouteLanes {
    static let step = 10.0              // meters between samples along a route
    static let snapWithin = 15.0        // a line this close, running alongside, is the same street
    static let parallelWithin = 30.0    // degrees: closer to parallel than this counts as alongside
    static let minShared = 6            // samples (60 m): shorter overlaps don't split into a ribbon
    static let fillGap = 2              // samples (20 m): a gap this short inside a shared run is filled
                                        // (also covers a sample that landed on the next piece over)
    static let ownRecent = 8            // samples (80 m): a route can't snap onto line it just laid
    static let easeSamples = 3          // lane distances are averaged over ±3 samples (±30 m), twice
    static let roundPerSample = 10.0    // the path is rounded over ±1 sample (twice) per 10 m of the widest
                                        // ribbon's half-width, so its inside strand has room to turn
    static let foldWithin = 12          // samples: a strand crossing itself this soon is cut at the crossing

    /// Each route's line, on the rounded shared path and moved into its lane, a point every 10 m.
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
        var walks: [String: [(p: SIMD2<Double>, seg: Int)]] = [:]
        var lengths: [String: Double] = [:]
        for r in routes {
            var walk: [(p: SIMD2<Double>, seg: Int)] = []
            let pts = r.coordinates.map(plane.point)
            lengths[r.id] = zip(pts, pts.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
            for (i, s) in Self.resample(pts).enumerated() {
                if let hit = corridor.snap(s.p, dir: s.dir, within: Self.snapWithin, cosParallel: cosParallel,
                                           route: r.id, walkIndex: i) {
                    walk.append((hit.point, hit.segment))
                } else if let prev = walk.last, simd_distance(prev.p, s.p) > 0.01 {
                    let id = corridor.add(route: r.id, walkIndex: i, from: prev.p, to: s.p)
                    walk.append((s.p, id))
                } else {
                    walk.append((s.p, walk.last?.seg ?? -1))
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

        // 2–3. Each sample's lane, as a distance left of the way this route is heading.
        var offsets: [String: [Double]] = [:]
        for r in routes {
            guard let walk = walks[r.id], walk.count >= 2, walk.allSatisfy({ $0.seg >= 0 }) else { continue }
            // Who shares each sample with this route, kept only where they share 60 m or more.
            var with: [String: [Bool]] = [:]
            for (i, w) in walk.enumerated() {
                for q in onSegment[w.seg] ?? [] where q != r.id {
                    with[q, default: Array(repeating: false, count: walk.count)][i] = true
                }
            }
            for q in with.keys { with[q] = Self.debounce(with[q]!) }

            var raw: [Double] = [], side = 1.0
            for (i, w) in walk.enumerated() {
                let sharing = [r.id] + with.compactMap { $0.value[i] ? $0.key : nil }
                let ordered = sharing.sorted { order[$0, default: .max] < order[$1, default: .max] }
                let slot = Double(ordered.firstIndex(of: r.id) ?? 0)
                let offset = (slot - Double(ordered.count - 1) / 2) * laneWidth    // left of the way the line was laid
                // Turn that into left of the way this route is going: the same, or flipped if it runs
                // the other way. Around a corner the two can be near square, so keep the last clear answer.
                let heading = walk[min(i + 1, walk.count - 1)].p - walk[max(i - 1, 0)].p
                let along = simd_length(heading) > 0 ? simd_dot(simd_normalize(heading), corridor.segments[w.seg].dir) : 0
                if abs(along) > 0.5 { side = along > 0 ? 1 : -1 }
                raw.append(offset * side)
            }
            offsets[r.id] = raw
        }

        // 4. Round the shared path, then set each strand its lane's distance off it. Every route on a
        // street rounds the same path the same way, so strands stay evenly apart through a bend. The
        // rounding grows with the widest ribbon, so even its inside strand has room to turn.
        let widest = offsets.values.flatMap { $0 }.map(abs).max() ?? 0
        let round = max(1, Int((widest / Self.roundPerSample).rounded(.up)))
        var samples: [String: [(point: SIMD2<Double>, shift: SIMD2<Double>)]] = [:]
        var out: [String: [CLLocationCoordinate2D]] = [:]
        for r in routes {
            guard let walk = walks[r.id], let raw = offsets[r.id] else { out[r.id] = r.coordinates; continue }
            let path = Self.smooth(walk.map(\.p), half: round)
            let lane = Self.smooth(raw, half: Self.easeSamples)
            var strand: [SIMD2<Double>] = [], shift = SIMD2<Double>.zero
            for i in path.indices {
                let t = path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)]
                // Where a route turns back on itself the path has no direction for a moment: keep the shift.
                if simd_length(t) > Self.step / 2 { shift = SIMD2(-t.y, t.x) / simd_length(t) * lane[i] }
                strand.append(path[i] + shift)
            }
            Self.unfold(&strand, within: max(Self.foldWithin, 3 * round))
            samples[r.id] = zip(path, strand).map { (point: $0, shift: $1 - $0) }
            out[r.id] = strand.map(plane.coordinate)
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

    /// A moving average over ±`half` samples, run twice so curves come out without kinks. The
    /// window shrinks near the ends, so a line keeps its end points.
    static func smooth(_ v: [SIMD2<Double>], half: Int) -> [SIMD2<Double>] {
        guard v.count > 2, half > 0 else { return v }
        var a = v
        for _ in 0..<2 {
            var sums = [SIMD2<Double>](repeating: .zero, count: a.count + 1)   // running totals: any window in one step
            for i in a.indices { sums[i + 1] = sums[i] + a[i] }
            a = a.indices.map { i in
                let h = min(half, i, a.count - 1 - i)
                return (sums[i + h + 1] - sums[i - h]) / Double(2 * h + 1)
            }
        }
        return a
    }

    static func smooth(_ v: [Double], half: Int) -> [Double] {
        smooth(v.map { SIMD2($0, 0) }, half: half).map(\.x)
    }

    /// On the inside of a turn sharper than its lane can follow, a strand loops back over itself.
    /// Cut the loop at the crossing, keeping one sample per 10 m so bus markers stay in step.
    static func unfold(_ pts: inout [SIMD2<Double>], within: Int = foldWithin) {
        var i = 0
        while i + 3 < pts.count {
            var cut = false
            for j in (i + 2)..<min(pts.count - 1, i + within) {
                if let x = crossing(pts[i], pts[i + 1], pts[j], pts[j + 1]) {
                    for k in (i + 1)...j { pts[k] = x }
                    i = j; cut = true; break
                }
            }
            if !cut { i += 1 }
        }
    }

    /// Where segment ab crosses segment cd, if it does.
    static func crossing(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, _ d: SIMD2<Double>) -> SIMD2<Double>? {
        let r = b - a, s = d - c
        let den = r.x * s.y - r.y * s.x
        guard abs(den) > 1e-9 else { return nil }
        let q = c - a
        let t = (q.x * s.y - q.y * s.x) / den, u = (q.x * r.y - q.y * r.x) / den
        guard t > 0, t < 1, u > 0, u < 1 else { return nil }
        return a + r * t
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
