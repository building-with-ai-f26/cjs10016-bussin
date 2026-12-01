import SwiftUI

/// A week of departure times: pick a route and a day, see every time a bus leaves the route's
/// first stop. From NYU's timetable as Passio publishes it, so Fridays, weekends, and days off
/// show as they really are ("No Route F service on Friday").
struct ScheduleView: View {
    let store: ShuttleStore
    @State private var routeId: String
    @State private var day = DaySchedule.startOfDay(.now)
    @State private var loading = false

    init(store: ShuttleStore, routeId: String) {
        self.store = store
        _routeId = State(initialValue: routeId)
    }

    private var route: ShuttleRoute? { store.route(for: routeId) }
    private var week: [Date] { DaySchedule.week(from: .now) }

    var body: some View {
        List {
            Section {
                routePicker
                dayPicker
            }
            .listRowSeparator(.hidden)

            if let route, route.isOneWay {
                Section { oneWayNote(route) }
            }
            Section {
                times
            } header: {
                if let first = route?.stopIds.first, let stop = store.stop(first) {
                    Text("Leaves from \(stop.name)")
                }
            } footer: {
                Text("NYU's timetable, from Passio. Buses can run a few minutes late, and the map shows where they really are.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .navigationTitle(route.map { "\($0.name) schedule" } ?? "Schedule")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(routeId)|\(day.timeIntervalSince1970)") {
            loading = store.day(routeId, day) == nil
            await store.loadDay(routeId, day)
            loading = false
            Analytics.capture("schedule_viewed", ["route": route?.letter ?? "", "day": Self.weekday(day)])
        }
    }

    // MARK: Pickers

    private var routePicker: some View {
        HStack(spacing: 10) {
            ForEach(store.routes) { r in
                Button { routeId = r.id } label: {
                    RouteBadge(letter: r.letter, colorHex: r.colorHex, size: 34)
                        .opacity(r.id == routeId ? 1 : 0.35)
                        .overlay {
                            if r.id == routeId {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .stroke(Color.primary, lineWidth: 2)
                                    .padding(-3)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(r.name)
                .accessibilityAddTraits(r.id == routeId ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var dayPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(week, id: \.self) { d in
                    let picked = d == day
                    Button { day = d } label: {
                        VStack(spacing: 2) {
                            Text(d == week.first ? "Today" : Self.shortWeekday(d))
                                .font(.caption.weight(.semibold))
                            Text(Self.dayNumber(d)).font(.title3.weight(.semibold).monospacedDigit())
                        }
                        .frame(width: 58, height: 54)
                        .background(picked ? Color.accentColor : Color(.tertiarySystemFill),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(picked ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.weekday(d))
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Times

    @ViewBuilder
    private var times: some View {
        let name = route?.name ?? "This route"
        if let s = store.day(routeId, day) {
            if !s.hasService {
                Label("No \(name) service on \(Self.weekday(day)).", systemImage: "moon.zzz")
                    .foregroundStyle(.secondary)
            } else if s.departures.isEmpty, let first = s.firstTrip {
                Text("Service starts at \(Fmt.timetable(first)). Passio doesn't list the times for \(name).")
                    .foregroundStyle(.secondary)
            } else {
                summary(s)
                grid(s)
            }
        } else if loading {
            HStack { ProgressView(); Text("Loading the timetable…").foregroundStyle(.secondary) }
        } else {
            Text("Couldn't load the timetable. Check your connection and try again.")
                .foregroundStyle(.secondary)
        }
    }

    /// Route C doesn't loop: its trips start in Stuyvesant Town and end at 715 Broadway, so its
    /// times are from its first stop, and the way back is another route.
    private func oneWayNote(_ route: ShuttleRoute) -> some View {
        let from = route.stopIds.first.flatMap { store.stop($0)?.name } ?? "its first stop"
        let to = route.stopIds.last.flatMap { store.stop($0)?.name } ?? "its last stop"
        // Today's timetable rules out a route that isn't running today (Route W on a weekday).
        let back = route.wayBack(among: store.routes, stops: store.stopsById)
            .filter { store.schedule(for: $0.id)?.hasService ?? true }
            .map(\.name)
        return VStack(alignment: .leading, spacing: 6) {
            Label("\(route.name) runs one way", systemImage: "arrow.right")
                .font(.headline)
            Text("Trips start at \(from) and end at \(to). The times below are when each one leaves \(from).")
            if !back.isEmpty {
                Text("Going back? Take \(ListFormatter.localizedString(byJoining: back)).")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .padding(.vertical, 2)
    }

    private func summary(_ s: DaySchedule) -> some View {
        HStack {
            if let first = s.departures.first, let last = s.lastTrip {
                Text("First \(Fmt.timetable(first)) · Last \(Fmt.timetable(last))")
            }
            Spacer()
            Text("\(s.departures.count) trips").foregroundStyle(.secondary)
        }
        .font(.subheadline)
    }

    private func grid(_ s: DaySchedule) -> some View {
        let now = Date.now
        let next = s.nextDeparture(after: now)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
            ForEach(s.departures, id: \.self) { d in
                let isNext = d == next && DaySchedule.startOfDay(now) == s.day
                Text(Fmt.timetable(d))
                    .font(.subheadline.monospacedDigit().weight(isNext ? .bold : .regular))
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .background(isNext ? Color.accentColor.opacity(0.2) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .foregroundStyle(d < now ? Color.secondary.opacity(0.6) : Color.primary)
                    .accessibilityLabel(isNext ? "Next: \(Fmt.timetable(d))" : Fmt.timetable(d))
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: Day names, New York time

    private static func format(_ pattern: String, _ d: Date) -> String {
        let f = DateFormatter()
        f.timeZone = DaySchedule.newYork
        f.dateFormat = pattern
        return f.string(from: d)
    }
    static func weekday(_ d: Date) -> String { format("EEEE", d) }
    static func shortWeekday(_ d: Date) -> String { format("EEE", d) }
    static func dayNumber(_ d: Date) -> String { format("d", d) }
}
