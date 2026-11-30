import XCTest
import MapKit
@testable import Bussin

/// Build 4 eval (Track A): what a rider gets for ten typed searches, start to finish.
/// Each query goes through the app's own PlaceSearch (Apple Maps, the same as the search
/// screen), the top suggestion is opened, and the trip planner answers from 715 Broadway,
/// the app's starting point when location is off.
///
/// Buses are fixed so before and after are comparable: one bus on each weekday route (A, B, C,
/// E, F, G), parked at the start of its route, moving 4 m/s. Walks are the straight-line
/// estimate, not Apple Maps walking routes.
///
/// It needs the network, so it only runs when asked:
///   TEST_RUNNER_BUSSIN_EVAL_OUT=/path/to/results.json xcodebuild test ... -only-testing:BussinTests/SearchEvalTests
/// `tools/eval/score.py` scores the results against `tools/eval/cases.json`.
@MainActor
final class SearchEvalTests: XCTestCase {
    static let queries = [
        "NYU Tandon", "NYU Langone Health", "Union Square", "Washington Square Park", "Barclays Center",
        "tandn", "palladium", "6 metrotech",
        "Boston Logan Airport", "!!!🚌!!!",
    ]

    func testRunEval() async throws {
        guard let out = ProcessInfo.processInfo.environment["BUSSIN_EVAL_OUT"] else {
            throw XCTSkip("Eval runs only with BUSSIN_EVAL_OUT set; it needs the network.")
        }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "stops", withExtension: "json"))
        let catalog = ShuttleCatalog.from(payload: try JSONDecoder().decode(PassioStopsPayload.self, from: Data(contentsOf: url)))
        let stops = Dictionary(uniqueKeysWithValues: catalog.stops.map { ($0.id, $0) })
        let gs = Dictionary(uniqueKeysWithValues: catalog.routes.compactMap { r in
            RouteGeometry.build(route: r, stops: stops).map { (r.id, $0) }
        })
        let weekday = catalog.routes.filter { ["A", "B", "C", "E", "F", "G"].contains($0.letter) }
        let buses: [TrackedBus] = weekday.enumerated().compactMap { i, r in
            guard let g = gs[r.id] else { return nil }
            return TrackedBus(bus: LiveBus(id: 9000 + i, number: "\(9000 + i)", routeId: r.id,
                                           coordinate: g.pointCoordinate(at: 0), headingDegrees: nil,
                                           ridersAboard: nil, capacity: nil, isStale: false),
                              distanceAlong: 0, speed: 4)
        }
        let planner = TripPlanner(geometries: gs, stops: stops, buses: buses)
        let origin = try XCTUnwrap(catalog.stops.first { $0.name == "715 Broadway" }).coordinate
        func letter(_ routeId: String) -> String { catalog.routes.first { $0.id == routeId }?.letter ?? routeId }

        var rows: [[String: Any]] = []
        for q in Self.queries {
            let search = PlaceSearch()
            search.query = q
            // Give Apple up to 6 s to answer, the way a rider would wait.
            for _ in 0..<60 where search.waiting {
                try await Task.sleep(for: .milliseconds(100))
            }
            var row: [String: Any] = [
                "query": q,
                "suggestions": search.results.prefix(3).map { $0.title + ($0.subtitle.isEmpty ? "" : " | " + $0.subtitle) },
                "suggestionCount": search.results.count,
                "searchFailed": search.failed,
                "emptyMessage": SearchView.emptyMessage(query: q, results: search.results.count,
                                                        failed: search.failed, waiting: search.waiting) ?? NSNull(),
            ]
            if let first = search.results.first, let d = await search.resolve(first) {
                let plan = planner.plan(from: origin, to: d.coordinate)
                row["place"] = ["name": d.name, "subtitle": d.subtitle, "lat": d.latitude, "lon": d.longitude]
                row["verdict"] = "\(plan.verdict)"
                row["walkMinutes"] = Int((plan.walkSeconds / 60).rounded())
                row["walkKm"] = (plan.walkMeters / 100).rounded() / 10
                row["options"] = plan.options.map { o in [
                    "route": letter(o.routeId),
                    "board": stops[o.boardStopId]?.name ?? "?",
                    "alight": stops[o.alightStopId]?.name ?? "?",
                    "busInMinutes": Int((o.busArrives / 60).rounded()),
                    "totalMinutes": Int((o.total / 60).rounded()),
                ] as [String: Any] }
                row["idleRoutes"] = plan.idleRouteIds.map(letter)
                row["answer"] = Self.answer(plan, routeName: { id in catalog.routes.first { $0.id == id }?.name ?? id },
                                            stopName: { stops[$0]?.name ?? "?" })
            }
            rows.append(row)
        }
        let json = try JSONSerialization.data(withJSONObject: ["ranAt": ISO8601DateFormatter().string(from: .now),
                                                               "results": rows],
                                              options: [.prettyPrinted, .sortedKeys])
        try json.write(to: URL(fileURLWithPath: out))
    }

    /// The trip screen's answer in one line, built from the same plan and in the screen's words.
    static func answer(_ plan: TripPlanner.Plan, routeName: (String) -> String, stopName: (String) -> String) -> String {
        let walk = "walking takes \(Fmt.minutes(plan.walkSeconds))"
        switch plan.verdict {
        case .tooFar:
            return plan.idleRouteIds.isEmpty ? "The shuttles don't go near there" : "No shuttle is running there right now"
        case .walk:
            guard let o = plan.options.first else { return "Walk: \(walk)" }
            return "Walk: \(walk). Or \(routeName(o.routeId)) from \(stopName(o.boardStopId)), \(Fmt.minutes(o.total))"
        case .shuttle:
            let o = plan.options[0]
            return "Take \(routeName(o.routeId)): board at \(stopName(o.boardStopId)), bus in \(Fmt.eta(o.busArrives).lowercased()), "
                + "get off at \(stopName(o.alightStopId)), \(Fmt.minutes(o.total)) in all (\(walk))"
        }
    }
}
