import CoreLocation
import CoreMotion
import UIKit

/// Suivi automatique des trajets en voiture, sans itinéraire et sans ouvrir l'app.
/// Garé : GPS éteint, seuls les changements de position importants (≈ 500 m, antennes) et CoreMotion réveillent l'app.
/// Réveil : GPS allumé 90 s au plus pour confirmer un trajet en voiture. En route : GPS à 10 m, une mesure tous les 20 m.
final class AutoTripTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = AutoTripTracker()

    /// Étapes d'autorisation : « pendant l'utilisation » d'abord, « toujours » ensuite, chacune après une explication à l'écran.
    enum Access { case off, needWhenInUse, needAlways, openSettings, ready }
    @Published private(set) var access: Access = .off
    @Published private(set) var driving = false

    private let manager = CLLocationManager()
    private let motion = CMMotionActivityManager()
    private var detector = TripDetector()
    private var filter = GPSNoiseFilter()
    private var gpsOn = false
    private var monitoring = false
    private var probeUntil = Date.distantPast
    private var probeStart: GeoFix?
    private var probeKm = 0.0
    private var timer: Timer?
    private var lastFix: CLLocation?
    private var savedKm = 0.0

    private let ud = UserDefaults.standard
    private var store: AppStore { AppStore.shared }
    private var enabled: Bool { store.data.settings.autoTrack }

    private override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 20
        manager.pausesLocationUpdatesAutomatically = true
    }

    // MARK: Réglage et autorisations

    func setEnabled(_ on: Bool) {
        store.data.settings.autoTrack = on
        store.data.settings.autoTrackSince = nil
        if on { resume(); if access == .needWhenInUse { requestNext() } }
        else { shutdown() }
    }

    /// Étape suivante. iOS n'affiche la demande « Toujours » qu'une fois : ensuite, il faut passer par Réglages.
    func requestNext() {
        switch access {
        case .needWhenInUse: manager.requestWhenInUseAuthorization()
        case .needAlways:
            ud.set(true, forKey: "auto.askedAlways")
            manager.requestAlwaysAuthorization()
            refreshAccess()
        case .openSettings:
            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
        case .off, .ready: break
        }
    }

    private func refreshAccess() {
        guard enabled else { access = .off; return }
        switch manager.authorizationStatus {
        case .notDetermined: access = .needWhenInUse
        case .authorizedWhenInUse: access = ud.bool(forKey: "auto.askedAlways") ? .openSettings : .needAlways
        case .authorizedAlways: access = .ready
        default: access = .openSettings
        }
    }

    /// Appelé à chaque lancement, y compris quand iOS relance l'app en arrière-plan.
    func resume() {
        refreshAccess()
        guard access == .ready else { shutdown(); return }
        if store.data.settings.autoTrackSince == nil { store.data.settings.autoTrackSince = Date() }
        guard !monitoring else { return }
        monitoring = true
        manager.startMonitoringSignificantLocationChanges()
        if CMMotionActivityManager.isActivityAvailable() {
            motion.startActivityUpdates(to: .main) { [weak self] a in if let a { self?.handleMotion(a, at: Date()) } }
        }
        recover()
    }

    private func shutdown() {
        if driving { finish(at: detector.lastMoving ?? Date()) }
        stopGPS()
        guard monitoring else { return }
        monitoring = false
        manager.stopMonitoringSignificantLocationChanges()
        motion.stopActivityUpdates()
    }

    // MARK: GPS

    private func startGPS() {
        guard !gpsOn else { return }
        gpsOn = true
        filter.reset(); probeKm = 0; probeStart = nil
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func stopGPS() {
        timer?.invalidate(); timer = nil
        guard gpsOn else { return }
        gpsOn = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
    }

    private func probe() {
        guard !driving, store.trip == nil else { return }
        probeUntil = Date().addingTimeInterval(90)
        startGPS()
    }

    private func tick() {
        let now = Date()
        if driving { apply(detector.tick(at: now)) }
        else if now > probeUntil { detector.reset(); stopGPS() }
    }

    // MARK: Événements

    private func handleMotion(_ a: CMMotionActivity, at t: Date) {
        guard a.confidence != .low else { return }
        let kind: TripDetector.Motion = a.automotive ? .automotive : a.cycling ? .cycling
            : (a.walking || a.running) ? .onFoot : a.stationary ? .stationary : .unknown
        apply(detector.motion(kind, at: t))
        if kind == .automotive && !driving { probe() }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Appelé dès la création du gestionnaire : on laisse AppStore finir de s'initialiser.
        DispatchQueue.main.async { [weak self] in self?.resume() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard monitoring else { return }
        if store.trip != nil && !driving { stopGPS(); return }      // trajet lancé à la main : il a la priorité
        if !gpsOn {
            // Changement de position important : la voiture roule peut-être. On relit aussi l'activité des 10 dernières minutes.
            probe()
            if CMMotionActivityManager.isActivityAvailable() {
                motion.queryActivityStarting(from: Date().addingTimeInterval(-600), to: Date(), to: .main) { [weak self] list, _ in
                    if let a = list?.last(where: { $0.confidence != .low && ($0.automotive || $0.cycling || $0.walking) }) {
                        self?.handleMotion(a, at: Date())      // dernière activité connue, donc toujours en cours
                    }
                }
            }
            return
        }
        for l in locations where l.horizontalAccuracy > 0 && abs(l.timestamp.timeIntervalSinceNow) < 60 {
            let fix = GeoFix(lat: l.coordinate.latitude, lon: l.coordinate.longitude, date: l.timestamp, accuracy: l.horizontalAccuracy)
            let km = filter.add(fix)
            guard l.horizontalAccuracy <= filter.maxAccuracy else { continue }
            lastFix = l
            if driving {
                store.ingestAuto(l, km: km)
                checkpoint()
            } else {
                probeKm += km
                if probeStart == nil { probeStart = fix }
            }
            if l.speed >= 0 { apply(detector.speed(l.speed * 3.6, at: l.timestamp)) }
            if !gpsOn { break }
        }
    }

    func locationManagerDidPauseLocationUpdates(_ manager: CLLocationManager) {
        // iOS juge la voiture arrêtée durablement.
        if driving { finish(at: detector.lastMoving ?? Date()) } else { detector.reset(); stopGPS() }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func apply(_ a: TripDetector.Action) {
        switch a {
        case .none: break
        case .start: begin()
        case .end(let t): finish(at: t)
        }
    }

    // MARK: Trajet

    private func begin() {
        guard !driving, store.trip == nil else { return }
        driving = true
        // Le début du trajet s'est fait GPS éteint : on ajoute la distance depuis le dernier stationnement connu
        // (ligne droite × 1,25), sauf si elle est invraisemblable.
        var gap = 0.0
        if let a = anchor, let s = probeStart {
            let d = a.distance(to: s) / 1000 * 1.25
            if d >= 0.2 && d <= 8 { gap = d }
        }
        let km = gap + probeKm
        savedKm = 0
        store.beginAutoTrip(start: Date().addingTimeInterval(-km / 35 * 3600), km: km)
        checkpoint(force: true)
    }

    private func finish(at end: Date) {
        guard driving else { return }
        driving = false
        detector.reset()
        stopGPS()
        saveAnchor(lastFix)
        ud.removeObject(forKey: "auto.trip")
        store.finishAutoTrip(end: end, at: lastFix)
    }

    /// Trajet terminé à la main (« Je me gare ») ou trajet manuel : on repart d'un état garé.
    func tripClosed(at loc: CLLocation?) {
        driving = false
        detector.reset()
        stopGPS()
        saveAnchor(loc ?? lastFix)
        ud.removeObject(forKey: "auto.trip")
    }

    private var anchor: GeoFix? {
        guard let a = ud.array(forKey: "auto.anchor") as? [Double], a.count == 2 else { return nil }
        return GeoFix(lat: a[0], lon: a[1], date: .distantPast, accuracy: 20)
    }
    private func saveAnchor(_ l: CLLocation?) {
        if let l { ud.set([l.coordinate.latitude, l.coordinate.longitude], forKey: "auto.anchor") }
        else { ud.removeObject(forKey: "auto.anchor") }
    }

    // MARK: Reprise si iOS ferme l'app en route

    private struct Saved: Codable { var trip: TripState; var last: Date }

    private func checkpoint(force: Bool = false) {
        guard let t = store.trip, force || t.km - savedKm >= 0.5 else { return }
        savedKm = t.km
        if let d = try? JSONEncoder().encode(Saved(trip: t, last: Date())) { ud.set(d, forKey: "auto.trip") }
    }

    private func recover() {
        guard let d = ud.data(forKey: "auto.trip"), let s = try? JSONDecoder().decode(Saved.self, from: d) else { return }
        ud.removeObject(forKey: "auto.trip")
        guard store.trip == nil else { return }
        store.trip = s.trip
        if Date().timeIntervalSince(s.last) < 300 {
            driving = true; savedKm = s.trip.km
            detector.resume(lastMoving: s.last)
            startGPS()
            checkpoint(force: true)
        } else {
            store.finishAutoTrip(end: s.last, at: nil)
        }
    }
}
