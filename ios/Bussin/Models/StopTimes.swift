import Foundation

/// How long trips really take to reach each stop, learned by the bussin-data collector: the median
/// minutes from a trip leaving its route's first stop to reaching a stop, per route, stop, and time
/// of day. Published as `stop-times.json` in the public bussin-data repo and refreshed weekly.
///
/// A stop with fewer than `minCount` recorded arrivals isn't trusted, and the timetable pace
/// (`TimetableTrips.pace`) stands in for it.
struct StopTimes: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let minutes: Double
        let count: Int
    }

    /// The day the file was made, "2026-12-07". Shown nowhere; handy when debugging.
    var generated: String?
    /// routeId → stopId → period ("morning", "midday", "evening") → entry.
    var routes: [String: [String: [String: Entry]]]

    static let minCount = 10
    static let url = URL(string: "https://raw.githubusercontent.com/schwaigs-cj/bussin-data/main/stop-times.json")!

    /// Morning trips before 11 AM, midday until 4 PM, evening after. Traffic differs enough to matter.
    enum Period: String, CaseIterable {
        case morning, midday, evening

        static func of(_ departure: Date) -> Period {
            let hour = DaySchedule.calendar.component(.hour, from: departure)
            return hour < 11 ? .morning : hour < 16 ? .midday : .evening
        }
    }

    /// Learned minutes from departure to this stop, for a trip leaving at `departure`, if there's
    /// enough data. Falls back to the other periods' data before giving up, since a stop's place in
    /// the loop matters more than the hour.
    func minutes(routeId: String, stopId: String, departure: Date) -> Double? {
        guard let byPeriod = routes[routeId]?[stopId] else { return nil }
        if let e = byPeriod[Period.of(departure).rawValue], e.count >= Self.minCount { return e.minutes }
        let all = byPeriod.values.filter { $0.count > 0 }
        let count = all.reduce(0) { $0 + $1.count }
        guard count >= Self.minCount else { return nil }
        return all.reduce(0) { $0 + $1.minutes * Double($1.count) } / Double(count)
    }

    static func parse(_ data: Data) -> StopTimes? { try? JSONDecoder().decode(StopTimes.self, from: data) }
}
