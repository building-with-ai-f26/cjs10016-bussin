import SwiftUI

/// The live trip, once you've tapped Go: what to do right now in big type, the three legs with
/// the current one marked, and a way to stop. Going back leaves the trip running; Home links here.
struct GoView: View {
    let store: ShuttleStore
    let go: GoTrip
    @Binding var path: [Place]

    var body: some View {
        if let s = go.session, let status = go.status(store: store) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(status.title).font(.title2.weight(.bold))
                        Text(status.detail).font(.headline).foregroundStyle(Color.secondary)
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                }
                Section("Your trip") {
                    let times = s.legTimes(now: .now, me: go.lastLocation)
                    leg("Walk to \(store.stop(s.option.boardStopId)?.name ?? "the stop")", detail: walkToStopDetail(s, times[0]),
                        icon: "figure.walk", state: legState(0, s), time: times[0])
                    leg(rideText(s), detail: rideDetail(s, times[1]), icon: "bus.fill", state: legState(1, s), time: times[1])
                    leg("Walk to \(go.destination?.name ?? "your destination")", detail: times[2].seconds.map(Fmt.minutes),
                        icon: "figure.walk", state: legState(2, s), time: times[2])
                }
                Section {
                    Button(s.isOver ? "Done" : "End trip", role: s.isOver ? nil : .destructive) {
                        go.end()
                        path = []
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .navigationTitle(go.destination?.name ?? "Trip")
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("No trip running", systemImage: "bus",
                                   description: Text("Plan a trip and tap Go."))
        }
    }

    private enum LegState { case done, now, later }

    /// Leg 0 is the walk to the stop, 1 the ride, 2 the walk after.
    private func legState(_ leg: Int, _ s: TripSession) -> LegState {
        let current = s.isOver ? 3 : s.currentLeg
        return leg < current ? .done : leg == current ? .now : .later
    }

    /// "3 min · bus at 11:53", or "At the stop · bus at 11:53" once you're there.
    private func walkToStopDetail(_ s: TripSession, _ t: TripSession.LegTime) -> String? {
        guard let secs = t.seconds else { return nil }
        let walk = s.step == .atStop ? "At the stop" : Fmt.minutes(secs)
        guard let bus = s.busSecondsAway else { return walk }
        return walk + " · bus at " + Fmt.clock(Date.now.addingTimeInterval(bus))
    }

    /// "6 stops · 9 min", counting only the stops still ahead once you're aboard.
    private func rideDetail(_ s: TripSession, _ t: TripSession.LegTime) -> String? {
        guard let secs = t.seconds else { return nil }
        let stops = s.isAboard ? s.stopsLeft : s.rideStops.count
        return "\(stops) \(stops == 1 ? "stop" : "stops") · \(Fmt.minutes(secs))"
    }

    private func rideText(_ s: TripSession) -> String {
        let route = store.route(for: s.option.routeId)?.name ?? "the shuttle"
        let alight = store.stop(s.option.alightStopId)?.name ?? "your stop"
        return "Ride \(route) to \(alight)"
    }

    /// One step: what to do, how long it takes, and on the right the time it ends ("done 11:49" once it has).
    private func leg(_ text: String, detail: String?, icon: String, state: LegState,
                     time: TripSession.LegTime) -> some View {
        HStack(spacing: RowMetrics.iconGap) {
            Image(systemName: state == .done ? "checkmark.circle.fill" : icon)
                .font(.title3)
                .foregroundStyle(state == .now ? Color.blue : Color.secondary)
                .frame(width: RowMetrics.iconColumn)
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .fontWeight(state == .now ? .semibold : .regular)
                    .foregroundStyle(state == .later ? Color.secondary : Color.primary)
                if let detail, state != .done {
                    Text(detail).font(.footnote).foregroundStyle(Color.secondary)
                }
            }
            Spacer(minLength: 8)
            if let done = time.doneAt {
                Text("done \(Fmt.clock(done))").font(.footnote).foregroundStyle(Color.secondary)
            } else if let end = time.endsAt {
                Text(Fmt.clock(end))
                    .font(.subheadline.weight(state == .now ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(state == .later ? Color.secondary : Color.primary)
            }
        }
        .frame(minHeight: RowMetrics.minHeight)
        .accessibilityElement(children: .combine)
        .accessibilityValue(state == .done ? "Done" : state == .now ? "Now" : "")
    }
}
