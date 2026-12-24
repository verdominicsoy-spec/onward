import CoreLocation

@MainActor
final class Locator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var background: CLBackgroundActivitySession?
    private(set) var last: CLLocation?
    var onFix: (() -> Void)?
    var onDenied: (() -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .otherNavigation
        manager.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.startUpdatingLocation()
    }

    /// Precise, and carries on with the screen locked, which is also what keeps the voice alive in your pocket.
    func navigate(_ on: Bool) {
        manager.desiredAccuracy = on ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
        manager.allowsBackgroundLocationUpdates = on
        manager.showsBackgroundLocationIndicator = on
        if on, background == nil { background = CLBackgroundActivitySession() }
        if !on { background?.invalidate(); background = nil }
        manager.startUpdatingLocation()
    }

    /// No need for GPS while the app is closed and no trip is running.
    func rest() { manager.stopUpdatingLocation() }

    var fix: Fix? {
        last.map { Fix(coord: Coord(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude), accuracy: $0.horizontalAccuracy, speed: $0.speed, time: $0.timestamp) }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        guard let new = l.last, new.horizontalAccuracy >= 0 else { return }
        MainActor.assumeIsolated { last = new; onFix?() }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let denied = m.authorizationStatus == .denied || m.authorizationStatus == .restricted
        MainActor.assumeIsolated { if denied { onDenied?() } }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}
