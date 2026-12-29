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
        manager.distanceFilter = kCLDistanceFilterNone   // mises à jour continues : vitesse et autonomie sans retard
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

    // MARK: Position précise ponctuelle

    private var fixWaiters: [(CLLocation?) -> Void] = []
    private var fixBest: CLLocation?
    private var fixing = false
    private var fixToken = 0

    /// Demande une position fraîche et précise (GPS actif jusqu'à ±target m ou timeout), puis rend la main.
    func freshFix(timeout: TimeInterval = 10, target: CLLocationAccuracy = 15, _ done: @escaping (CLLocation?) -> Void) {
        if authorization == .notDetermined { manager.requestWhenInUseAuthorization() }
        if authorization == .denied || authorization == .restricted { done(nil); return }
        fixWaiters.append(done)
        if fixing { return }
        fixing = true
        fixBest = nil
        fixToken += 1
        let token = fixToken
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.startUpdatingLocation()
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self = self, self.fixing, self.fixToken == token else { return }
            self.finishFix()
        }
    }

    private func finishFix() {
        fixing = false
        if !tracking { manager.stopUpdatingLocation() }
        var result = fixBest
        if result == nil, let l = lastLocation, abs(l.timestamp.timeIntervalSinceNow) < 60, l.horizontalAccuracy >= 0 { result = l }
        let waiters = fixWaiters
        fixWaiters = []
        for w in waiters { w(result) }
    }

    func requestOnce() {
        if authorization == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.requestLocation()
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // « Toujours » n'est demandé que par le suivi automatique, après explication : le suivi manuel
        // continue écran verrouillé avec « Pendant l'utilisation », car il démarre app ouverte.
        authorization = manager.authorizationStatus
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for loc in locations {
            lastLocation = loc
            if fixing, loc.horizontalAccuracy >= 0, abs(loc.timestamp.timeIntervalSinceNow) < 15 {
                if fixBest == nil || loc.horizontalAccuracy < (fixBest?.horizontalAccuracy ?? .greatestFiniteMagnitude) { fixBest = loc }
                if loc.horizontalAccuracy <= 15 { finishFix() }
            }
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
