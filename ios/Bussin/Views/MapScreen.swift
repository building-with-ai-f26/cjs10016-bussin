import SwiftUI
import MapKit
import CoreLocation

struct MapScreen: View {
    @State private var store = ShuttleStore()
    @State private var location = LocationAccess()
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [Place] = []
    @AppStorage("hasSeenWelcome") private var hasSeenWelcome = false
    @AppStorage(MyRoutes.storageKey) private var routesOff = ""
    @State private var sheetShown = false       // opens once the welcome card is done
    @State private var demoBuses: [TrackedBus] = []     // debug only; always empty in release
    @State private var saved = SavedPlaces()
    @State private var walks = WalkTimes()
    @State private var tripSelection: TripPlanner.Option?
    @State private var tripFrom: Destination?
    @State private var camera: MapCameraPosition = .region(MapScreen.nyu)
    @State private var detent: PresentationDetent = SheetHost.medium
    @State private var go = GoTrip()
    @State private var mapHeading = 0.0     // degrees the map is turned; the facing beam turns with it
    /// Shared streets drawn side by side. Rebuilt when you finish zooming, or when routes start or stop.
    @State private var lanes: RouteLanes?
    @State private var zoomStep = 2        // meters per screen point, in 25% steps (2 is about 1.6 m)
    @State private var laneCache: [String: RouteLanes] = [:]
    /// Each bus's slide along its line between feed updates.
    @State private var glides = BusGlides()
    @State private var cameraClock = CameraClock()
    /// Each stop placed on its line, in its lanes. Rebuilt with the lanes.
    @State private var stopPlacement: StopPlacement?
    /// Where each stop is drawn right now, and whether it's a pill. Redone when the lanes are
    /// rebuilt or routes change color.
    @State private var placedStops: [String: StopPlacement.Placed] = [:]

    /// Where every shuttle route runs: the Manhattan stretch of all seven, from the Village and
    /// Tribeca up the East Side to Langone. Route A's tail to MetroTech in Brooklyn is left out on
    /// purpose, so the opening view isn't pulled south. Opening Route A still frames the whole line.
    private static let routeArea = [
        CLLocationCoordinate2D(latitude: 40.7152, longitude: -74.0086),
        CLLocationCoordinate2D(latitude: 40.7457, longitude: -73.9740),
    ]

    /// The opening view, and the one Home returns to: all the routes, sitting above the panel.
    private static let nyu = region(fitting: routeArea)

    /// What the sheet is showing right now; the map highlights the same thing.
    private var focus: Place? { path.last }

    private var focusedRouteIds: Set<String>? {
        switch focus {
        case .route(let id), .schedule(let id): return [id]
        case .stop(let id): return Set(store.stop(id)?.routeIds ?? [])
        case .bus(let id): return store.trackedBuses.first { $0.id == id }.map { [$0.bus.routeId] }
        case .trip: return tripSelection.map { [$0.routeId] } ?? []   // walking: every route dims
        case .go: return go.session.map { [$0.option.routeId] } ?? []
        case .search, nil: return nil
        }
    }

    var body: some View {
        MapReader { proxy in
        Map(position: $camera) {
            // Paint order = z-order: routes, then stops, then buses, then you on top.
            // Gray routes first, so the ones in color sit on top.
            ForEach(store.routes.sorted { isGray($0.id) && !isGray($1.id) }) { route in
                MapPolyline(coordinates: isGray(route.id) ? route.coordinates : lanes?.lines[route.id] ?? route.coordinates)
                    .stroke(routeColor(route),
                            style: StrokeStyle(lineWidth: isGray(route.id) ? 2 : strandPoints, lineCap: .round, lineJoin: .round))
            }

            // On a trip, the stretch you'd actually ride, bold over its faded route.
            if let ride = rideStretch {
                MapPolyline(coordinates: lanes?.shift(ride.coordinates, onRoute: ride.routeId) ?? ride.coordinates)
                    .stroke(Color(hex: ride.colorHex),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            }

            ForEach(store.stops) { stop in
                Annotation(stop.name, coordinate: stopCoordinate(stop), anchor: .center) {
                    Button { path = [.stop(stop.id)] } label: {
                        stopMarker(stop, big: focus == .stop(stop.id))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(stop.name)
                    .opacity(stop.routeIds.contains { !isDimmed(route: $0) } ? 1 : 0.25)
                }
                .annotationTitles(.hidden)
            }

            // Buses are drawn in their own layer over the map (BusLayer, below), not here, so they
            // slide smoothly instead of vibrating.

            if case .trip(let d) = focus {
                ForEach(Array(walkLegs(to: d).enumerated()), id: \.offset) { _, leg in
                    MapPolyline(coordinates: leg)
                        .stroke(Color.primary, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.1, 8]))
                }
                Marker(d.name, coordinate: d.coordinate).tint(.red)
            }
            if case .go = focus, let d = go.destination {
                // The walks still ahead of you, dotted like on the trip screen.
                ForEach(Array(goWalkLegs.enumerated()), id: \.offset) { _, leg in
                    MapPolyline(coordinates: leg)
                        .stroke(Color.primary, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.1, 8]))
                }
                Marker(d.name, coordinate: d.coordinate).tint(.red)
            }

            // Which way you're facing, as a cone under your blue dot. Apple's own cone only shows when
            // the map turns with you, and Bussin's map stays north up, so Bussin draws its own.
            if let me = location.here {
                Annotation("", coordinate: me, anchor: .center) {
                    FacingConeView(location: location, mapHeading: mapHeading)
                }
                .annotationTitles(.hidden)
            }

            UserAnnotation()
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .onMapCameraChange(frequency: .continuous) { context in
            cameraClock.lastMove = .now     // only the bus markers redraw while the map moves
        }
        .onMapCameraChange { mapHeading = $0.camera.heading }
        .onMapCameraChange(frequency: .onEnd) { context in
            zoomStep = Self.zoomStep(at: context.region.center, proxy: proxy) ?? zoomStep
        }
        .onChange(of: laneKey, initial: true) { rebuildLanes() }
        .onChange(of: stopKey) { placeStops() }
        .onChange(of: (store.trackedBuses + demoBuses).map { "\($0.id):\($0.distanceAlong)" }, initial: true) {
            glides.update(store.trackedBuses + demoBuses, geometries: store.geometries)
        }
        // Tapping the map itself shrinks the panel out of the way. A tap on a stop or bus opens it
        // instead: the map hears that tap too, so skip anything on or right next to a marker.
        .onTapGesture { point in
            guard !isOnMarker(point, proxy: proxy) else { return }
            withAnimation { detent = SheetHost.peek }
        }
        .overlay {
            BusLayer(buses: store.trackedBuses + demoBuses, proxy: proxy, camera: cameraClock, glides: glides,
                     place: { busPlace($0, at: $1) }) { tracked, heading in
                let bus = tracked.bus
                Button { path = [.bus(bus.id)] } label: {
                    BusMarker(letter: store.route(for: bus.routeId)?.letter ?? "?",
                              colorHex: store.route(for: bus.routeId)?.colorHex ?? "#8E8E93",
                              // The way its route runs (Passio's own course is unreliable),
                              // measured on screen, so it follows the road when the map turns.
                              heading: heading,
                              isStale: bus.isStale,
                              isSelected: focus == .bus(bus.id))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Route \(store.route(for: bus.routeId)?.letter ?? "") bus \(bus.number)")
                .opacity(busDimmed(bus) ? 0.2 : tracked.isOffRoute ? 0.45 : 1)
            }
        }
        }
        .overlay(alignment: .top) {
            if case .stale(let message) = store.feedState {
                Text(message)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .modifier(GlassCapsule())
                    .padding(.top, 8)
            }
        }
        .sheet(isPresented: $sheetShown) {
            SheetHost(store: store, path: $path, userCoordinate: location.coordinate,
                      locationDenied: location.isDenied,
                      saved: saved, walks: walks, tripSelection: $tripSelection, tripFrom: $tripFrom, go: go, detent: $detent)
        }
        .onChange(of: path) { old, new in
            withAnimation(.easeInOut(duration: 0.5)) { camera = cameraForFocus() }
            // A different trip, or none, starts from the rider's own location again. Going into Go keeps it.
            if Self.trip(in: new) != Self.trip(in: old), new.last != .go { tripFrom = nil }
            // A saved place opened from Home. (Search results report themselves in SearchView.)
            if case .trip(let d)? = new.last, old.isEmpty {
                Analytics.capture("place_selected", ["source": saved.source(of: d).rawValue])
            }
            // Count forward navigation only, not going back.
            if new.count >= old.count, let place = new.last { Analytics.viewed(place, store: store) }
        }
        .onChange(of: tripFrom) { _, _ in
            guard case .trip = focus else { return }
            withAnimation(.easeInOut(duration: 0.5)) { camera = cameraForFocus() }
        }
        .onChange(of: tripSelection?.id) { _, _ in
            // Re-frame when the rider picks another option.
            guard case .trip = focus else { return }
            withAnimation(.easeInOut(duration: 0.5)) { camera = cameraForFocus() }
        }
        .onChange(of: followedBusPosition) { _, _ in
            // Follow the open bus as it moves, like the prototype's follow mode. Once the rider
            // pinches or drags the map, stop: re-centering every 4 seconds undid their zoom.
            // Opening the bus again starts following again.
            guard case .bus = focus, !camera.positionedByUser else { return }
            withAnimation(.easeInOut(duration: 1)) { camera = cameraForFocus() }
        }
        .task { await store.run() }
        .task { await go.run(store: store, location: location) }        .onChange(of: go.lastLocationKey) { _, _ in
            // Go follows you like a navigation app, until you move the map yourself.
            guard case .go = focus, !camera.positionedByUser else { return }
            withAnimation(.easeInOut(duration: 1)) { camera = cameraForFocus() }
        }
        #if DEBUG
        .task { await openDebugLaunchPlace() }
        .task { await runDemoBus() }
        #endif
        .fullScreenCover(isPresented: .constant(!hasSeenWelcome)) {
            WelcomeView {
                Analytics.capture("onboarding_completed")
                hasSeenWelcome = true
                startLocation()
                sheetShown = true
            }
        }
        .onChange(of: store.feedState) { old, new in
            // PRD risk test: how often do riders see "Can't reach live bus data"?
            if ServiceStatus.feedJustWentDown(from: old, to: new) { Analytics.capture("feed_unreachable") }
        }
        .onChange(of: location.status, initial: true) { _, status in Analytics.locationPermission(status) }
        .onChange(of: scenePhase) { _, phase in
            // Location runs only while Bussin is on screen, or during a Go trip.
            switch phase {
            case .background: location.appLeftScreen()
            case .active: location.appCameBack()
            default: break      // .inactive: Control Center or a call banner, the app is still showing
            }
        }
        .onAppear {
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "resetWelcome") { hasSeenWelcome = false; return }
            #endif
            guard hasSeenWelcome else { return }
            startLocation()
            sheetShown = true
        }
    }

    private func startLocation() { location.start() }

    #if DEBUG
    /// `-demoBus YES` adds a pretend bus that drives Route A about 45 m per update, with the
    /// feed's real quirks: updates 3.5 to 4.5 seconds apart and GPS that wobbles ±12 m, sometimes
    /// backwards. So the slide along the line can be checked without waiting for a real bus.
    private func runDemoBus() async {
        guard UserDefaults.standard.bool(forKey: "demoBus") else { return }
        var along = 0.0
        while !Task.isCancelled {
            if let route = store.routes.first(where: { $0.letter == "A" }), let g = store.geometries[route.id] {
                let reported = max(0, along + Double.random(in: -12...12))
                let bus = LiveBus(id: -1, number: "DEMO", routeId: route.id,
                                  coordinate: g.pointCoordinate(at: reported), headingDegrees: 0,
                                  ridersAboard: nil, capacity: nil, isStale: false)
                demoBuses = [TrackedBus(bus: bus, distanceAlong: reported, speed: 11,
                                        heading: g.direction(at: reported))]
                along = (along + 45).truncatingRemainder(dividingBy: g.length)
            }
            try? await Task.sleep(for: .seconds(Double.random(in: 3.5...4.5)))
        }
    }

    /// Test shortcut, like the prototype's ?view= links:
    /// `xcrun simctl launch booted com.schwaigs.bussin -place route:74769` (or stop:6545, bus:first).
    /// `-mapAt 40.7290,-73.9915,0.005` opens the map at a spot (latitude, longitude, span in degrees),
    /// so screenshots before and after a map change line up.
    /// `-peek YES` lowers the panel once the map has settled, for screenshots of the map.
    private func openDebugLaunchPlace() async {
        if UserDefaults.standard.bool(forKey: "peek") {
            Task { try? await Task.sleep(for: .seconds(6)); withAnimation { detent = SheetHost.peek } }
        }
        if let at = UserDefaults.standard.string(forKey: "mapAt")?.split(separator: ",").compactMap({ Double($0) }),
           at.count == 3 {
            try? await Task.sleep(for: .seconds(2))
            camera = .region(MKCoordinateRegion(center: .init(latitude: at[0], longitude: at[1]),
                                                span: .init(latitudeDelta: at[2], longitudeDelta: at[2])))
        }
        guard let raw = UserDefaults.standard.string(forKey: "place") else { return }
        try? await Task.sleep(for: .seconds(4))   // let the catalog and first bus poll land
        if raw == "search" { path = [.search]; return }
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        switch parts[0] {
        case "route": path = [.route(parts[1])]
        case "stop": path = [.stop(parts[1])]
        case "bus":
            let id = parts[1] == "first" ? store.trackedBuses.first?.id : Int(parts[1])
            if let id { path = [.bus(id)] }
        case "trip":    // -place trip:40.6943,-73.9865  (Tandon)
            let ll = parts[1].split(separator: ",").compactMap { Double($0) }
            if ll.count == 2 {
                path = [.trip(Destination(name: "Test destination", subtitle: "", latitude: ll[0], longitude: ll[1]))]
            }
        default: break
        }
    }
    #endif

    private static func trip(in path: [Place]) -> Destination? {
        for p in path { if case .trip(let d) = p { return d } }
        return nil
    }

    private var tripOrigin: CLLocationCoordinate2D { tripFrom?.coordinate ?? location.coordinate ?? TripView.hub }

    /// Dotted walking lines: to the stop and from the stop, or straight there if walking.
    /// Each follows real streets once Apple Maps has answered, and is a straight line until then.
    private func walkLegs(to d: Destination) -> [[CLLocationCoordinate2D]] {
        var ends = [(tripOrigin, d.coordinate)]
        if let o = tripSelection, let board = store.stop(o.boardStopId), let alight = store.stop(o.alightStopId) {
            ends = [(tripOrigin, board.coordinate), (alight.coordinate, d.coordinate)]
        }
        return ends.map { walks.path($0.0, $0.1) ?? [$0.0, $0.1] }
    }

    /// During Go: the walk to the stop until you're aboard, then the walk from your stop to the place.
    private var goWalkLegs: [[CLLocationCoordinate2D]] {
        guard let s = go.session, !s.isOver else { return [] }
        var ends: [(CLLocationCoordinate2D, CLLocationCoordinate2D)] = []
        if s.step == .toStop || s.step == .atStop, let start = go.startLocation { ends.append((start, s.boardStop)) }
        ends.append((s.alightStop, s.destination))
        return ends.map { walks.path($0.0, $0.1) ?? [$0.0, $0.1] }
    }

    /// Changes whenever the open bus reports a new position.
    private var followedBusPosition: String {
        guard case .bus(let id) = focus,
              let b = store.trackedBuses.first(where: { $0.id == id }) else { return "" }
        return "\(b.bus.coordinate.latitude),\(b.bus.coordinate.longitude)"
    }

    /// Is this screen point on a stop or bus? Stops are 32 pt targets. Buses sit in their own
    /// layer above the map, which takes taps on them first; this is a margin around where each is drawn.
    private func isOnMarker(_ point: CGPoint, proxy: MapProxy) -> Bool {
        func near(_ c: CLLocationCoordinate2D, within r: CGFloat) -> Bool {
            guard let s = proxy.convert(c, to: .local) else { return false }
            return hypot(s.x - point.x, s.y - point.y) <= r
        }
        return store.stops.contains { near(stopCoordinate($0), within: 22) }
            || (store.trackedBuses + demoBuses).contains { near(busPlace($0, at: .now).coordinate, within: 26) }
    }

    /// The shuttle option picked on the trip screen, if one is showing.
    private var tripRide: TripPlanner.Option? {
        switch focus {
        case .trip: return tripSelection
        case .go: return go.session?.option
        default: return nil
        }
    }

    /// Where you'd get on and off, ringed in the route's color on the map.
    private var tripStopIds: Set<String> {
        guard let o = tripRide else { return [] }
        return [o.boardStopId, o.alightStopId]
    }

    private var rideColor: Color {
        Color(hex: tripRide.flatMap { store.route(for: $0.routeId)?.colorHex } ?? "#8E8E93")
    }

    private var rideStretch: (coordinates: [CLLocationCoordinate2D], colorHex: String, routeId: String)? {
        guard let o = tripRide, let g = store.geometries[o.routeId], let r = store.route(for: o.routeId)
        else { return nil }
        return (g.coordinates(from: o.boardDistance, along: o.rideMeters), r.colorHex, o.routeId)
    }

    // MARK: - Shared streets, side by side

    /// Meters per screen point, rounded to 25% steps, so lanes are rebuilt only when the zoom
    /// really changes. Nil if the map can't say.
    private static func zoomStep(at center: CLLocationCoordinate2D, proxy: MapProxy) -> Int? {
        let north = CLLocationCoordinate2D(latitude: center.latitude + 100 / RouteGeometry.mPerDegLat, longitude: center.longitude)
        guard let a = proxy.convert(center, to: .local), let b = proxy.convert(north, to: .local) else { return nil }
        let points = hypot(a.x - b.x, a.y - b.y)
        guard points > 0 else { return nil }
        let metersPerPoint = min(30, max(0.2, 100 / Double(points)))
        return Int((log(metersPerPoint) / log(1.25)).rounded())
    }

    /// How wide each strand of a ribbon is: 4 points close in, 3 when the whole network is on screen.
    /// (The MTA map's 3 and 2 read too thin on Bussin's dark map, Dec 7.) Lanes are exactly this wide,
    /// so strands touch with no gap.
    private var strandPoints: CGFloat { pow(1.25, Double(zoomStep)) < 4 ? 4 : 3 }

    /// The routes that get lanes: every route drawn in color, in letter order. Gray ones are drawn
    /// thin underneath on their own lines, so they don't push the others aside.
    private var laneRoutes: [ShuttleRoute] { store.routes.filter { !isIdle($0.id) && !isTurnedOff($0.id) } }
    private var laneKey: String { "\(zoomStep)|" + laneRoutes.map(\.id).joined(separator: ",") }

    private func rebuildLanes() {
        let laneWidth = Double(strandPoints) * pow(1.25, Double(zoomStep))
        let built = laneCache[laneKey] ?? RouteLanes(routes: laneRoutes.map { ($0.id, $0.coordinates) }, laneWidth: laneWidth)
        laneCache[laneKey] = built
        lanes = built
        let placement = StopPlacement(
            stops: store.stops, geometries: store.geometries,
            lines: Dictionary(uniqueKeysWithValues: store.routes.map { ($0.id, built.lines[$0.id] ?? $0.coordinates) }),
            laneWidth: laneWidth)
        stopPlacement = placement
        placeStops(placement)
    }

    /// Gray for a route you're not looking at (another one is open) or with no bus out, like the MTA
    /// app's "other lines in gray". A route in color stays in its lane even when others go gray.
    private func isGray(_ id: String) -> Bool {
        isIdle(id) || isDimmed(route: id) || (isTurnedOff(id) && !(focusedRouteIds?.contains(id) ?? false))
    }

    /// A route you turned off under My routes on Home.
    private func isTurnedOff(_ id: String) -> Bool {
        guard let letter = store.route(for: id)?.letter else { return false }
        return MyRoutes.off(routesOff).contains(letter)
    }

    private func routeColor(_ route: ShuttleRoute) -> Color {
        if isGray(route.id) { return Color(.systemGray).opacity(0.45) }
        if tripRide?.routeId == route.id { return Color(hex: route.colorHex).opacity(0.3) }   // under the bold ride stretch
        if store.trackedBuses.isEmpty { return Color(hex: route.colorHex).opacity(0.8) }       // nothing running at all
        return Color(hex: route.colorHex)
    }

    // MARK: - Stops

    /// Meters per screen point right now.
    private var metersPerPoint: Double { pow(1.25, Double(zoomStep)) }

    /// Stops grow as you zoom in: small enough not to clutter the whole network, big enough
    /// to read and tap on a block.
    private var stopSize: CGFloat {
        let mpp = metersPerPoint
        return mpp < 1 ? 17 : mpp < 2 ? 14 : mpp < 4 ? 11 : 8
    }

    /// A stop on one route in color is a dot ringed in that color; one where several routes in color
    /// run side by side is a pill across their strands. The open stop, and where you'd get on and
    /// off, are bigger. A trip stop is a dot in the color of the route you'd ride.
    private func stopMarker(_ stop: ShuttleStop, big: Bool) -> StopMarker {
        let size = big || tripStopIds.contains(stop.id) ? stopSize + 8 : stopSize
        if tripStopIds.contains(stop.id) { return StopMarker(color: rideColor, size: size) }
        let placed = placedStops[stop.id]
        let ids = placed?.routeIds ?? []
        if ids.count >= 2, let placed {
            return StopMarker(color: .white, size: size,
                              pillLength: CGFloat(placed.spanMeters / metersPerPoint) + size,
                              angle: placed.bearing - mapHeading)
        }
        let color = ids.first.flatMap { store.route(for: $0)?.colorHex }.map { Color(hex: $0) } ?? Color(.systemGray)
        return StopMarker(color: color, size: size)
    }

    /// Where a stop is drawn: on its line, centered across the strands in color that pass it.
    private func stopCoordinate(_ stop: ShuttleStop) -> CLLocationCoordinate2D {
        placedStops[stop.id]?.coordinate ?? stop.coordinate
    }

    /// The routes in color, at this zoom: when they change, the stops are placed again.
    private var stopKey: String { laneKey + "|" + store.routes.filter { !isGray($0.id) }.map(\.id).joined(separator: ",") }

    private func placeStops(_ placement: StopPlacement? = nil) {
        guard let stopPlacement = placement ?? stopPlacement else { return }
        var out: [String: StopPlacement.Placed] = [:]
        for stop in store.stops { out[stop.id] = stopPlacement.place(stop.id, inColor: { !isGray($0) }) }
        placedStops = out
    }

    // MARK: - Buses on their line

    /// A spot `distance` meters along a bus's route, moved into its lane on a shared street. A bus
    /// off its route is drawn where it really is.
    private func busSpot(_ tracked: TrackedBus, distance: Double) -> CLLocationCoordinate2D {
        let routeId = tracked.bus.routeId
        guard let g = store.geometries[routeId], !tracked.isOffRoute else { return tracked.bus.coordinate }
        guard !isGray(routeId), let onLane = lanes?.point(onRoute: routeId, fraction: distance / g.length)
        else { return g.pointCoordinate(at: distance) }
        return onLane
    }

    /// Where a bus is drawn at a moment while it slides, plus points 15 m behind and ahead on its
    /// line, which set the arrow. An unsure bus (one that might be on either side of a two-way
    /// street) or one off its route gets no arrow.
    private func busPlace(_ tracked: TrackedBus, at date: Date)
        -> (coordinate: CLLocationCoordinate2D, behind: CLLocationCoordinate2D?, ahead: CLLocationCoordinate2D?) {
        guard let glide = glides.glides[tracked.id], let g = store.geometries[tracked.bus.routeId], !tracked.isOffRoute
        else { return (busSpot(tracked, distance: tracked.distanceAlong), nil, nil) }
        let d = glide.distance(at: date)
        let here = busSpot(tracked, distance: d)
        guard tracked.heading != nil else { return (here, nil, nil) }
        func along(_ x: Double) -> Double {
            guard g.isLoop else { return max(0, min(g.length, x)) }
            let r = x.truncatingRemainder(dividingBy: g.length)
            return r < 0 ? r + g.length : r
        }
        return (here, busSpot(tracked, distance: along(d - 15)), busSpot(tracked, distance: along(d + 15)))
    }

    /// No bus out on this route right now (Route W on a weekday), so it shouldn't cover the routes
    /// you can ride. Not when you've opened that route, and not when no buses are out at all.
    private func isIdle(_ id: String) -> Bool {
        guard !store.trackedBuses.isEmpty, !store.hasBuses(id) else { return false }
        return !(focusedRouteIds?.contains(id) ?? false)
    }

    private func busDimmed(_ bus: LiveBus) -> Bool {
        if case .bus(let id) = focus { return bus.id != id }   // a single bus: only it stays bright
        if isTurnedOff(bus.routeId), !(focusedRouteIds?.contains(bus.routeId) ?? false) { return true }
        return isDimmed(route: bus.routeId)
    }

    private func isDimmed(route id: String) -> Bool {
        guard let focused = focusedRouteIds else { return false }
        return !focused.contains(id)
    }

    // MARK: - Camera

    private func cameraForFocus() -> MapCameraPosition {
        switch focus {
        case .route(let id), .schedule(let id):
            guard let r = store.route(for: id) else { return .region(Self.nyu) }
            return .region(regionAbovePanel(fitting: r.coordinates))
        case .stop(let id):
            guard let s = store.stop(id) else { return .region(Self.nyu) }
            return .region(regionAbovePanel(fitting: [s.coordinate], minSpan: 0.008))
        case .bus(let id):
            guard let b = store.trackedBuses.first(where: { $0.id == id }) else { return .region(Self.nyu) }
            return .region(regionAbovePanel(fitting: [b.bus.coordinate], minSpan: 0.01))
        case .trip(let d):
            var pts = [tripOrigin, d.coordinate]
            if let o = tripSelection {
                pts += [o.boardStopId, o.alightStopId].compactMap { store.stop($0)?.coordinate }
            }
            return .region(regionAbovePanel(fitting: pts))
        case .go:
            // You and the next place you're heading (your stop, then the place), above the panel,
            // so the dotted walk ahead stays in view. Without a location yet, show the whole trip.
            if let me = go.lastLocation, let s = go.session {
                let next = s.step == .toStop || s.step == .atStop ? s.boardStop
                         : s.isAboard ? s.alightStop : s.destination
                return .region(regionAbovePanel(fitting: [me, next], minSpan: 0.006))
            }
            let pts = go.session.map { [$0.boardStop, $0.alightStop, $0.destination] } ?? []
            return .region(regionAbovePanel(fitting: pts))
        case .search, nil:
            return .region(Self.nyu)
        }
    }

    /// A region that shows `coords` in the top half of the screen, above the panel.
    private func regionAbovePanel(fitting coords: [CLLocationCoordinate2D], minSpan: Double = 0.005) -> MKCoordinateRegion {
        Self.region(fitting: coords, minSpan: minSpan)
    }

    private static func region(fitting coords: [CLLocationCoordinate2D], minSpan: Double = 0.005) -> MKCoordinateRegion {
        let lats = coords.map(\.latitude), lons = coords.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else {
            return MKCoordinateRegion(center: .init(latitude: 40.7295, longitude: -73.9965),
                                      span: .init(latitudeDelta: 0.045, longitudeDelta: 0.035))
        }
        // The visible area above a medium panel is about half the screen; pad 30%.
        let latSpan = max(minSpan, (maxLat - minLat) * 1.3) / 0.5
        let lonSpan = max(minSpan, (maxLon - minLon) * 1.3)
        let span = MKCoordinateSpan(latitudeDelta: latSpan, longitudeDelta: max(lonSpan, latSpan * 0.6))
        // Shift the map center south so the fitted area sits in the top half.
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2 - latSpan / 4,
                                            longitude: (minLon + maxLon) / 2)
        return MKCoordinateRegion(center: center, span: span)
    }
}

/// A soft blue cone from your dot toward where the phone is facing, like Apple Maps draws.
/// It reads the compass itself, so a new reading redraws only the cone, not the whole map.
/// Hidden while the compass is off or too unsure (`LocationAccess.facing` is nil).
private struct FacingConeView: View {
    let location: LocationAccess
    let mapHeading: Double      // degrees the map is turned; the cone turns back by that much

    var body: some View {
        if let facing = location.facing {
            Wedge(spread: facing.spread)
                .fill(RadialGradient(colors: [Color.blue.opacity(0.6), Color.blue.opacity(0)],
                                     center: .center, startRadius: 8, endRadius: 52))
                .frame(width: 104, height: 104)
                .rotationEffect(.degrees(facing.degrees - mapHeading))
                // The easing: each reading turns (or widens) the cone smoothly instead of snapping.
                .animation(.easeOut(duration: 0.4), value: facing)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct Wedge: Shape {
    var spread: Double      // degrees
    var animatableData: Double {
        get { spread }
        set { spread = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.move(to: c)
        p.addArc(center: c, radius: rect.width / 2,
                 startAngle: .degrees(-90 - spread / 2), endAngle: .degrees(-90 + spread / 2), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// A floating capsule over the map: Liquid Glass on iOS 26 and later, frosted before that.
private struct GlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(.ultraThinMaterial, in: Capsule())
        }
    }
}

#Preview { MapScreen() }
