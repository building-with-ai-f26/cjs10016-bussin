import Foundation

/// One route's trips on one day: the times its buses leave the route's first stop (715 Broadway for
/// every route but C), as published by Passio. NYU runs the shuttles to these times: a bus that gets
/// back early waits at the first stop for its next departure. Pure, Codable so a day can be kept.
struct DaySchedule: Codable, Equatable {
    let routeId: String
    let stopId: String          // the stop the times are for: the route's first stop
    let day: Date               // midnight, New York time
    let departures: [Date]      // in order
    let firstTrip: Date?        // when service starts, even for a route with no listed times (Route C)

    /// Any trips at all that day.
    var hasService: Bool { !departures.isEmpty || firstTrip != nil }

    /// The first departure at or after `date`.
    func nextDeparture(after date: Date) -> Date? { departures.first { $0 >= date } }

    /// The last departure of the day.
    var lastTrip: Date? { departures.last }

    static let newYork = TimeZone(identifier: "America/New_York")!

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = newYork
        return c
    }

    /// Midnight in New York on the day containing `date`.
    static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    /// Seven days starting today, as midnights in New York.
    static func week(from now: Date) -> [Date] {
        let today = startOfDay(now)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    /// Reads Passio's `schedule=4` response for one route at one stop on `day`.
    ///
    /// The shape varies: `routes` is a list or a keyed object (an empty list on a day with no
    /// service), stops can be empty lists, and `mostEarly` (seconds after midnight of the first
    /// trip) can be a string or a number. Times come as "6:30 PM", today's in `past` and `next`.
    /// A time earlier than the one before it is after midnight, so it moves to the next day.
    static func parse(_ data: Data, routeId: String, stopId: String, day: Date) -> DaySchedule? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let midnight = startOfDay(day)
        let empty = DaySchedule(routeId: routeId, stopId: stopId, day: midnight, departures: [], firstTrip: nil)
        let routes: [[String: Any]]
        if let list = root["routes"] as? [Any] {
            routes = list.compactMap { $0 as? [String: Any] }
        } else if let keyed = root["routes"] as? [String: Any] {
            routes = keyed.values.compactMap { $0 as? [String: Any] }
        } else {
            return root["routes"] == nil ? nil : empty
        }
        guard let route = routes.first(where: { "\($0["routeId"] ?? "")" == routeId }) ?? routes.first
        else { return empty }

        var firstTrip: Date?
        if let s = route["mostEarly"].flatMap({ Double("\($0)") }), s > 0 {
            firstTrip = midnight.addingTimeInterval(s)
        }

        let stops = (route["routeStops"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        let stop = stops.first { "\($0["stopId"] ?? "")" == stopId } ?? stops.first
        let points = stop?["timepoints"] as? [String: Any]
        let texts = ((points?["past"] as? [String]) ?? []) + ((points?["next"] as? [String]) ?? [])

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = newYork
        formatter.dateFormat = "h:mm a"
        var departures: [Date] = []
        var dayOffset = 0
        for text in texts {
            guard let clock = formatter.date(from: text.trimmingCharacters(in: .whitespaces)) else { continue }
            let parts = calendar.dateComponents([.hour, .minute], from: clock)
            let seconds = Double((parts.hour ?? 0) * 3600 + (parts.minute ?? 0) * 60)
            var when = midnight.addingTimeInterval(seconds + Double(dayOffset) * 86_400)
            if let last = departures.last, when < last {
                dayOffset += 1
                when = when.addingTimeInterval(86_400)
            }
            departures.append(when)
        }
        if firstTrip == nil { firstTrip = departures.first }
        return DaySchedule(routeId: routeId, stopId: stopId, day: midnight, departures: departures, firstTrip: firstTrip)
    }
}
