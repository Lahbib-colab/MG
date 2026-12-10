import Foundation
import CoreLocation

/// Vitesse et distance réelles via CoreLocation.
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var authorization: CLAuthorizationStatus = .notDetermined
    @Published var speedKmh: Double = 0
    @Published var lastLocation: CLLocation? = nil

    /// Appelé à chaque position exploitable : (position, distance parcourue en km depuis la précédente).
    var onLocation: ((CLLocation, Double) -> Void)?

    private let manager = CLLocationManager()
    private var previous: CLLocation?
    private(set) var tracking = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .automotiveNavigation
        manager.distanceFilter = 5
        manager.pausesLocationUpdatesAutomatically = false
        authorization = manager.authorizationStatus
    }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    func requestAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    func start() {
        if authorization == .notDetermined { manager.requestWhenInUseAuthorization() }
        previous = nil
        tracking = true
        if Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") != nil {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        }
        manager.startUpdatingLocation()
    }

    func stop() {
        tracking = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        previous = nil
        speedKmh = 0
    }

    func requestOnce() {
        if authorization == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.requestLocation()
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if authorization == .authorizedWhenInUse && tracking {
            manager.requestAlwaysAuthorization()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for loc in locations {
            lastLocation = loc
            guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy < 50 else { continue }
            speedKmh = max(0, loc.speed) * 3.6
            guard tracking else { continue }
            var deltaKm = 0.0
            if let p = previous {
                let d = loc.distance(from: p)
                if d >= 3 && d < 2000 { deltaKm = d / 1000.0 }
            }
            if deltaKm > 0 || previous == nil { previous = loc }
            onLocation?(loc, deltaKm)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Erreur transitoire : on conserve la dernière position connue.
    }
}
