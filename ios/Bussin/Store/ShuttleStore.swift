import Foundation
import Observation

@Observable @MainActor
final class ShuttleStore {
    enum FeedState: Equatable {
        case loading
        case live
        case stale(String)
    }

    private(set) var routes: [ShuttleRoute] = []
    private(set) var stops: [ShuttleStop] = []
    private(set) var buses: [LiveBus] = []
    private(set) var excludedRouteIds: Set<String> = []
    private(set) var feedState: FeedState = .loading

    private(set) var trackedBuses: [TrackedBus] = []
    private(set) var geometries: [String: RouteGeometry] = [:]
    /// Today's timetable per route (departures from each route's first stop). Empty until loaded,
    /// and the app works as before without it.
    private(set) var schedules: [String: DaySchedule] = [:]
    private var schedulesLoaded: Date?
    private var loadingSchedules = false

    var staleAfter: TimeInterval = 30
    private var lastBusUpdate: Date?
    private let api: any PassioFetching
    private var routesById: [String: ShuttleRoute] = [:]
    private(set) var stopsById: [String: ShuttleStop] = [:]
    private var tracker = BusTracker()

    init(api: any PassioFetching = PassioAPI()) {
        self.api = api
    }

    func route(for id: String) -> ShuttleRoute? { routesById[id] }
    func stop(_ id: String) -> ShuttleStop? { stopsById[id] }

    /// Bus times that count the timetable: a bus waits at its first stop for its next departure.
    /// Only today's timetable counts: a day-old one would say every trip is over.
    var clock: BusClock {
        let today = DaySchedule.startOfDay(.now)
        return BusClock(geometries: geometries, buses: trackedBuses,
                        schedules: schedules.filter { $0.value.day == today }, now: .now)
    }
    var engine: ETAEngine { ETAEngine(geometries: geometries, buses: trackedBuses, clock: clock) }
    var planner: TripPlanner { TripPlanner(geometries: geometries, stops: stopsById, buses: trackedBuses, clock: clock) }

    func hasBuses(_ routeId: String) -> Bool { trackedBuses.contains { $0.bus.routeId == routeId } }

    /// Routes serving a stop that have buses out right now.
    func runningRouteIds(at stop: ShuttleStop) -> [String] {
        stop.routeIds.filter { routesById[$0] != nil && hasBuses($0) }
    }

    // MARK: - Pure appliers (testable without networking)

    func apply(catalogData: Data) {
        guard let payload = try? JSONDecoder().decode(PassioStopsPayload.self, from: catalogData) else { return }
        let catalog = ShuttleCatalog.from(payload: payload)
        guard !catalog.routes.isEmpty else { return }   // never let garbage wipe a good catalog
        routes = catalog.routes
        stops = catalog.stops
        excludedRouteIds = catalog.excludedRouteIds
        routesById = Dictionary(uniqueKeysWithValues: catalog.routes.map { ($0.id, $0) })
        stopsById = Dictionary(uniqueKeysWithValues: catalog.stops.map { ($0.id, $0) })
        geometries = Dictionary(uniqueKeysWithValues: catalog.routes.compactMap { r in
            RouteGeometry.build(route: r, stops: stopsById).map { (r.id, $0) }
        })
    }

    func apply(busesData data: Data) {
        guard let payload = try? JSONDecoder().decode(PassioBusesPayload.self, from: data) else { return }
        buses = LiveBus.from(payload: payload, allowedRouteIds: Set(routesById.keys))
        trackedBuses = tracker.update(buses: buses, geometries: geometries, at: .now)
        lastBusUpdate = .now
        feedState = .live
    }

    // MARK: - Feed access

    func loadCatalogFromSnapshot() {
        guard routes.isEmpty,
              let url = Bundle.main.url(forResource: "passio-stops", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return }
        apply(catalogData: data)
    }

    func refreshCatalog() async {
        if let data = try? await api.stopsData() { apply(catalogData: data) }
    }

    /// Today's timetable for every route, at its first stop. Reloaded every hour and when the
    /// date changes. A route that fails to load has no timetable, so its buses drive straight
    /// through as before; if nothing loads (offline), the last timetable is kept.
    func refreshSchedules(now: Date = .now) async {
        let today = DaySchedule.startOfDay(now)
        var fresh: [String: DaySchedule] = [:]
        for route in routes {
            guard let first = route.stopIds.first,
                  let data = try? await api.scheduleData(routeId: route.id, stopId: first, day: today),
                  let day = DaySchedule.parse(data, routeId: route.id, stopId: first, day: today) else { continue }
            fresh[route.id] = day
        }
        guard !fresh.isEmpty else { return }      // offline: keep what we had
        schedules = fresh
        schedulesLoaded = now
    }

    private var schedulesAreStale: Bool {
        guard let loaded = schedulesLoaded else { return true }
        return Date.now.timeIntervalSince(loaded) > 3600
            || DaySchedule.startOfDay(loaded) != DaySchedule.startOfDay(.now)
    }

    // MARK: - Planning ahead ("arrive by" tomorrow morning)

    /// The timetables that matter for arriving by `date`: that day's, and the day before's for a
    /// trip after midnight. Never days already over.
    func timetableDays(for date: Date) -> [Date] {
        let day = DaySchedule.startOfDay(date), today = DaySchedule.startOfDay(.now)
        let before = DaySchedule.calendar.date(byAdding: .day, value: -1, to: day) ?? day
        return [before, day].filter { $0 >= today }
    }

    /// One route's timetable on a day, from the week's cache or, for today, the live one.
    private func timetable(_ routeId: String, _ day: Date) -> DaySchedule? {
        self.day(routeId, day) ?? (day == DaySchedule.startOfDay(.now) ? schedule(for: routeId) : nil)
    }

    /// Whether every route's timetable for arriving by `date` is here.
    func hasTimetable(for date: Date) -> Bool {
        timetableDays(for: date).allSatisfy { d in routes.allSatisfy { timetable($0.id, d) != nil } }
    }

    /// Loads what `hasTimetable(for:)` needs, all routes at once.
    func loadTimetable(for date: Date) async {
        let missing = timetableDays(for: date).flatMap { d in
            routes.filter { timetable($0.id, d) == nil }.map { ($0.id, d) }
        }
        await withTaskGroup(of: Void.self) { group in
            for (routeId, day) in missing { group.addTask { await self.loadDay(routeId, day) } }
        }
    }

    /// The trip planner for "arrive by" `date`: live buses within the hour, the timetable past that.
    func planner(arrivingBy date: Date) -> TripPlanner {
        var p = planner
        let days = timetableDays(for: date).flatMap { d in routes.compactMap { timetable($0.id, d) } }
        p.timetable = TimetableTrips(geometries: geometries, stops: stopsById,
                                     schedules: TimetableTrips.departures(days), stopTimes: stopTimes, now: .now)
        return p
    }

    // MARK: - Learned stop times (from bussin-data)

    /// How long trips really take to reach each stop, once the collector has learned it.
    /// Kept on the phone and refreshed once a day; nil until the first download works.
    private(set) var stopTimes: StopTimes? = ShuttleStore.loadSavedStopTimes()
    private var stopTimesLoaded: Date?
    private static let savedStopTimesKey = "stopTimes"

    func refreshStopTimes(now: Date = .now) async {
        if let loaded = stopTimesLoaded, now.timeIntervalSince(loaded) < 86_400 { return }
        stopTimesLoaded = now
        guard let (data, response) = try? await URLSession.shared.data(from: StopTimes.url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let parsed = StopTimes.parse(data) else { return }
        stopTimes = parsed
        UserDefaults.standard.set(data, forKey: Self.savedStopTimesKey)
    }

    private static func loadSavedStopTimes() -> StopTimes? {
        UserDefaults.standard.data(forKey: savedStopTimesKey).flatMap(StopTimes.parse)
    }

    // MARK: - A week of timetables (the Schedule screen)

    /// Days loaded for the Schedule screen, keyed by route and date. Kept on the phone so the
    /// screen opens fast and works offline; anything before today is dropped.
    private(set) var weekDays: [String: DaySchedule] = ShuttleStore.loadSavedDays()
    private static let savedDaysKey = "scheduleDays"

    static func dayKey(_ routeId: String, _ day: Date) -> String {
        "\(routeId)|\(Int(DaySchedule.startOfDay(day).timeIntervalSince1970))"
    }

    /// One route's timetable on one day, if it's been loaded.
    func day(_ routeId: String, _ day: Date) -> DaySchedule? { weekDays[Self.dayKey(routeId, day)] }

    /// Loads one route's timetable for one day, unless it's already here. Today's always reloads.
    func loadDay(_ routeId: String, _ day: Date) async {
        let start = DaySchedule.startOfDay(day)
        let isToday = start == DaySchedule.startOfDay(.now)
        if !isToday, self.day(routeId, start) != nil { return }
        guard let first = route(for: routeId)?.stopIds.first,
              let data = try? await api.scheduleData(routeId: routeId, stopId: first, day: start),
              let parsed = DaySchedule.parse(data, routeId: routeId, stopId: first, day: start) else { return }
        weekDays[Self.dayKey(routeId, start)] = parsed
        saveDays()
    }

    private func saveDays() {
        let today = DaySchedule.startOfDay(.now)
        let kept = weekDays.filter { $0.value.day >= today }
        if let data = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(data, forKey: Self.savedDaysKey) }
    }

    private static func loadSavedDays() -> [String: DaySchedule] {
        guard let data = UserDefaults.standard.data(forKey: savedDaysKey),
              let days = try? JSONDecoder().decode([String: DaySchedule].self, from: data) else { return [:] }
        let today = DaySchedule.startOfDay(.now)
        return days.filter { $0.value.day >= today }
    }

    /// Today's timetable for one route, if loaded.
    func schedule(for routeId: String) -> DaySchedule? {
        guard let s = schedules[routeId], s.day == DaySchedule.startOfDay(.now) else { return nil }
        return s
    }

    /// For a route with no bus out: what the timetable says, in a few words. "First trip 7:30 AM",
    /// "Next trip 2:30 PM", "Done for today", "No service today", or, without a timetable,
    /// "Not running now".
    func idleStatus(for routeId: String, now: Date = .now) -> String {
        guard let s = schedule(for: routeId) else { return "Not running now" }
        guard s.hasService else { return "No service today" }
        if let first = s.firstTrip, first > now { return "First trip \(Fmt.timetable(first))" }
        if let next = s.nextDeparture(after: now) { return "Next trip \(Fmt.timetable(next))" }
        if let last = s.lastTrip, last < now { return "Done for today" }
        return "Not running now"
    }

    func pollOnce() async {
        do {
            apply(busesData: try await api.busesData())
        } catch {
            let age = lastBusUpdate.map { Date.now.timeIntervalSince($0) } ?? .infinity
            if age >= staleAfter {
                feedState = .stale("Live feed unreachable — showing last known buses")
            }
        }
    }

    /// Call from `.task` on the root view; cancels with the view.
    func run() async {
        loadCatalogFromSnapshot()
        await refreshCatalog()
        while !Task.isCancelled {
            // The timetable loads alongside, so the first buses don't wait for it.
            if schedulesAreStale && !loadingSchedules {
                loadingSchedules = true
                Task {
                    await refreshSchedules()
                    loadingSchedules = false
                    await refreshStopTimes()
                }
            }
            await pollOnce()
            try? await Task.sleep(for: .seconds(4))
        }
    }
}
