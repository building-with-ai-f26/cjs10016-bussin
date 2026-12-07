import CoreLocation

/// Where each stop is drawn on the map (Dec 7). The feed puts a stop at the curb, a few meters
/// beside the line, so the old dots sat off to one side of the route. Each stop now sits on its
/// line, and on a shared street in the middle of the strands that pass it, so a ribbon of five
/// routes shows one stop, not one on the edge of it.
struct StopPlacement {
    private struct Spot {
        let routeId: String
        let onLine: CLLocationCoordinate2D      // on the route's own line, where gray routes are drawn
        let inLane: CLLocationCoordinate2D      // moved into its lane on a shared street
    }

    /// A route whose line passes further than this from the stop doesn't place it.
    static let maxOffLine = 40.0
    /// Strands further than this from the first one are another street (a stop on a corner).
    static let sameStreet = 30.0

    private let spots: [String: [Spot]]

    /// `laneRouteIds`: the routes drawn in lanes. Others are drawn on their own lines.
    init(stops: [ShuttleStop], geometries: [String: RouteGeometry], lanes: RouteLanes?, laneRouteIds: Set<String>) {
        var out: [String: [Spot]] = [:]
        for stop in stops {
            out[stop.id] = stop.routeIds.compactMap { id in
                guard let g = geometries[id] else { return nil }
                let hit = g.project(stop.coordinate)
                guard hit.offsetMeters <= Self.maxOffLine else { return nil }
                let onLine = g.pointCoordinate(at: hit.distanceAlong)
                let inLane = laneRouteIds.contains(id) ? lanes?.shift([onLine], onRoute: id).first ?? onLine : onLine
                return Spot(routeId: id, onLine: onLine, inLane: inLane)
            }
        }
        spots = out
    }

    /// Where to draw a stop, given which routes are in color right now (those sit in their lanes;
    /// gray ones are drawn on their own lines). Nil if no route passes near it.
    func coordinate(of stopId: String, inColor: (String) -> Bool) -> CLLocationCoordinate2D? {
        guard let all = spots[stopId], let first = all.first else { return nil }
        let colored = all.filter { inColor($0.routeId) }
        guard let anchor = colored.first else { return first.onLine }
        let near = colored.map(\.inLane).filter { Walk.meters($0, anchor.inLane) <= Self.sameStreet }
        return CLLocationCoordinate2D(latitude: near.map(\.latitude).reduce(0, +) / Double(near.count),
                                      longitude: near.map(\.longitude).reduce(0, +) / Double(near.count))
    }
}
