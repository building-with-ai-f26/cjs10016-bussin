import CoreLocation
import Observation

/// Tells SwiftUI when the rider answers (or later changes) the location permission.
/// CLLocationManager's own status isn't observable, so without this Home wouldn't
/// notice "Don't Allow" until the app was reopened.
@Observable @MainActor
final class LocationAccess: NSObject, CLLocationManagerDelegate {
    let manager = CLLocationManager()
    private(set) var status: CLAuthorizationStatus
    /// Which way the phone is facing, for the cone on the blue dot. Nil while the compass is off
    /// or too unsure to trust. The compass runs only while Bussin is on screen.
    private(set) var facing: Facing?
    /// Where you are, for placing that cone. Only moves after 1 m, so GPS jitter doesn't redraw the map.
    private(set) var here: CLLocationCoordinate2D?

    struct Facing: Equatable {
        /// Degrees clockwise from north. Keeps counting past 360 so the cone turns the short way.
        var degrees: Double
        /// How wide to draw the cone, in degrees; wider when the compass is less sure.
        var spread: Double
    }

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    /// True once the rider has said no, or the phone restricts it. Not true before they've been asked.
    var isDenied: Bool { status == .denied || status == .restricted }
    var coordinate: CLLocationCoordinate2D? { manager.location?.coordinate }

    /// True once Home has asked for location (after the welcome card). Location only runs while
    /// this is true and Bussin is on screen, or while a Go trip is running.
    private var wanted = false
    private var onScreen = true

    func start() {
        wanted = true
        manager.requestWhenInUseAuthorization()
        if onScreen { startOnScreen() }
    }

    /// Location and the compass, while Bussin is on screen. The compass reports only after a
    /// 2° turn, which keeps it cheap. It needs no permission beyond location's.
    private func startOnScreen() {
        manager.startUpdatingLocation()
        manager.headingFilter = 2
        manager.startUpdatingHeading()
        #if DEBUG
        startFakeHeading()
        #endif
    }

    /// Bussin left the screen (home screen, another app, or the phone locked). Without a Go trip,
    /// location stops right away, so iOS never shows Bussin using it in the background.
    func appLeftScreen() {
        onScreen = false
        // Nobody sees the cone with the screen off, so the compass stops even during Go.
        manager.stopUpdatingHeading()
        facing = nil
        guard tripSession == nil else { return }
        manager.stopUpdatingLocation()
    }

    /// Bussin is back on screen: pick location and the compass up again if Home had them on.
    func appCameBack() {
        onScreen = true
        if wanted { startOnScreen() }
    }

    /// Go: keep following the rider with the screen off, for this trip only. iOS shows a small
    /// blue location pill while this is on. The permission stays "While Using the App".
    private var tripSession: CLBackgroundActivitySession?

    func beginTripTracking() {
        guard tripSession == nil, status == .authorizedWhenInUse || status == .authorizedAlways else { return }
        tripSession = CLBackgroundActivitySession()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.startUpdatingLocation()
    }

    /// Safe to call more than once. If the trip ends while Bussin is off screen (you arrived with the
    /// phone in your pocket), location stops completely instead of waiting for the app to reopen.
    func endTripTracking() {
        tripSession?.invalidate()
        tripSession = nil
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
        if !onScreen { manager.stopUpdatingLocation() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let reading = FacingCone.reading(trueHeading: newHeading.trueHeading, magneticHeading: newHeading.magneticHeading)
        let accuracy = newHeading.headingAccuracy
        Task { @MainActor in self.compassSaid(reading, accuracy: accuracy) }
    }

    /// One compass reading. Hides the cone when the compass is too unsure (or the screen is off),
    /// and only touches `facing` when the drawing would change, so the cone isn't redrawn for nothing.
    private func compassSaid(_ reading: Double, accuracy: Double) {
        guard onScreen, let spread = FacingCone.spread(accuracy: accuracy) else {
            if facing != nil { facing = nil }
            return
        }
        let new = Facing(degrees: FacingCone.next(shown: facing?.degrees, reading: reading), spread: spread)
        if new != facing { facing = new }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.moved(to: last) }
    }

    private func moved(to new: CLLocation) {
        if let here, CLLocation(latitude: here.latitude, longitude: here.longitude).distance(from: new) < 1 { return }
        here = new.coordinate
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let new = manager.authorizationStatus
        Task { @MainActor in self.status = new }
    }

    #if DEBUG
    /// The simulator has no compass. `-fakeHeading 90` holds a pretend one at 90°; `-fakeHeading spin`
    /// turns it slowly with some wobble. `-fakeHeadingAccuracy 35` makes it less sure (default 10).
    private var faking = false

    private func startFakeHeading() {
        guard !faking, let mode = UserDefaults.standard.string(forKey: "fakeHeading") else { return }
        let accuracy = Double(UserDefaults.standard.string(forKey: "fakeHeadingAccuracy") ?? "") ?? 10
        faking = true
        Task {
            var angle = Double(mode) ?? 0
            while onScreen {
                if mode == "spin" { angle += 12 + Double.random(in: -4...4) }
                compassSaid(angle.truncatingRemainder(dividingBy: 360), accuracy: accuracy)
                try? await Task.sleep(for: .milliseconds(500))
            }
            faking = false
        }
    }
    #endif
}
