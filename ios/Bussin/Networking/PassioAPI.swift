import Foundation

protocol PassioFetching: Sendable {
    func stopsData() async throws -> Data
    func busesData() async throws -> Data
    /// One route's timetable for one day at one stop (its first stop): Passio's `schedule=4`.
    func scheduleData(routeId: String, stopId: String, day: Date) async throws -> Data
}

extension PassioFetching {
    func scheduleData(routeId: String, stopId: String, day: Date) async throws -> Data {
        throw URLError(.unsupportedURL)
    }
}

/// Thin client for passio3.com. No auth; the payload rides in a form-encoded `json` field.
struct PassioAPI: PassioFetching {
    static func url(query: String) -> URL {
        URL(string: "https://passio3.com/www/mapGetData.php?" + query)!
    }

    static func formBody(json: String) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = json.addingPercentEncoding(withAllowedCharacters: allowed) ?? json
        return Data("json=\(encoded)".utf8)
    }

    private func post(query: String, json: String) async throws -> Data {
        var req = URLRequest(url: Self.url(query: query))
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.formBody(json: json)
        req.timeoutInterval = 10
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    func stopsData() async throws -> Data {
        try await post(query: "getStops=2", json: #"{"s0":"1007","sA":1}"#)
    }

    func busesData() async throws -> Data {
        try await post(query: "getBuses=2", json: #"{"s0":"1007","sA":1}"#)
    }

    /// The URL for one route's timetable on one day. Passio's map asks for a date with its
    /// "timeline" setting; noon New York time picks the day. No device ID or account needed,
    /// and the answer holds no personal data.
    static func scheduleURL(routeId: String, stopId: String, day: Date) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = DaySchedule.newYork
        f.dateFormat = "yyyy-MM-dd"
        let when = "\(f.string(from: day)) 12:00".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return url(query: "schedule=4&routeId=\(routeId)&stopId=\(stopId)&timelineIsActive=1&timelineDatetime=\(when)")
    }

    func scheduleData(routeId: String, stopId: String, day: Date) async throws -> Data {
        var req = URLRequest(url: Self.scheduleURL(routeId: routeId, stopId: stopId, day: day))
        req.timeoutInterval = 10
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
