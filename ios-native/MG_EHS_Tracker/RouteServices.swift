import SwiftUI
import MapKit
import CoreLocation

// MARK: - Étape d'un itinéraire

struct RouteWaypoint: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Adresse ou lieu affiché dans le champ.
    var text: String = ""
    var lat: Double? = nil
    var lon: Double? = nil

    var coordinate: CLLocationCoordinate2D? {
        guard let a = lat, let o = lon else { return nil }
        return CLLocationCoordinate2D(latitude: a, longitude: o)
    }
    var shortName: String {
        let s = text.split(separator: ",").first.map(String.init) ?? text
        return s.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Recherche d'adresses (Apple Plans / MapKit)

@MainActor
final class LocationSearchService: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest, .query]
    }

    /// Priorise les résultats autour de la position donnée (≈ 60 km).
    func setCenter(_ c: CLLocationCoordinate2D?) {
        guard let c = c else { return }
        completer.region = MKCoordinateRegion(center: c, latitudinalMeters: 60_000, longitudinalMeters: 60_000)
    }

    func update(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        if t.count < 2 {
            results = []
            completer.cancel()
        } else {
            completer.queryFragment = t
        }
    }

    func clear() { results = []; completer.cancel() }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let r = Array(completer.results.prefix(6))
        Task { @MainActor in self.results = r }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}

    /// Résout les coordonnées exactes et l'adresse formatée d'une suggestion.
    func resolve(_ c: MKLocalSearchCompletion) async -> RouteWaypoint? {
        let req = MKLocalSearch.Request(completion: c)
        guard let resp = try? await MKLocalSearch(request: req).start(), let item = resp.mapItems.first else { return nil }
        let title = c.subtitle.isEmpty ? c.title : c.title + ", " + c.subtitle
        let coord = item.placemark.coordinate
        return RouteWaypoint(text: title, lat: coord.latitude, lon: coord.longitude)
    }
}

// MARK: - Calcul d'itinéraire tronçon par tronçon (MKDirections)

struct RouteLeg: Identifiable {
    let id = UUID()
    var from: String
    var to: String
    var km: Double
    var seconds: Double
    var polyline: MKPolyline?
    var avgKmh: Double { seconds > 0 ? km / (seconds / 3600) : 50 }
}

struct RoutePlan {
    var waypoints: [RouteWaypoint]
    var legs: [RouteLeg]
    var direct: RouteLeg?       // retour direct dernier → premier point
    var goKm: Double { legs.reduce(0) { $0 + $1.km } }
    var goSeconds: Double { legs.reduce(0) { $0 + $1.seconds } }
    var polylines: [MKPolyline] { legs.compactMap { $0.polyline } }
}

enum RouteCalculatorService {
    /// Retrouve les coordonnées d'une étape saisie à la main (ou issue d'une ancienne version).
    static func resolve(_ w: RouteWaypoint) async -> RouteWaypoint? {
        if w.coordinate != nil { return w }
        let q = w.text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return nil }
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = q
        guard let resp = try? await MKLocalSearch(request: r).start(), let item = resp.mapItems.first else { return nil }
        var out = w
        out.lat = item.placemark.coordinate.latitude
        out.lon = item.placemark.coordinate.longitude
        return out
    }

    static func leg(_ a: RouteWaypoint, _ b: RouteWaypoint) async -> RouteLeg? {
        guard let ca = a.coordinate, let cb = b.coordinate else { return nil }
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: ca))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: cb))
        req.transportType = .automobile
        guard let resp = try? await MKDirections(request: req).calculate(), let r = resp.routes.first else { return nil }
        return RouteLeg(from: a.shortName, to: b.shortName, km: r.distance / 1000, seconds: r.expectedTravelTime, polyline: r.polyline)
    }

    /// Calcule chaque tronçon A → B, B → C… et, si demandé, le retour direct.
    static func plan(_ wps: [RouteWaypoint], wantDirect: Bool) async -> (RoutePlan?, String?) {
        var resolved: [RouteWaypoint] = []
        for w in wps {
            guard let r = await resolve(w) else { return (nil, "Adresse introuvable : « \(w.text.isEmpty ? "étape vide" : w.text) ». Choisis une suggestion.") }
            resolved.append(r)
        }
        var legs: [RouteLeg] = []
        for i in 0..<(resolved.count - 1) {
            guard let l = await leg(resolved[i], resolved[i + 1]) else {
                return (nil, "Aucun itinéraire routier entre « \(resolved[i].shortName) » et « \(resolved[i + 1].shortName) ».")
            }
            legs.append(l)
        }
        var direct: RouteLeg? = nil
        if wantDirect, resolved.count > 2, let f = resolved.first, let l = resolved.last {
            direct = await leg(l, f)
        }
        return (RoutePlan(waypoints: resolved, legs: legs, direct: direct), nil)
    }

    /// Cadrage de la carte sur l'ensemble du trajet.
    static func rect(polylines: [MKPolyline], coords: [CLLocationCoordinate2D]) -> MKMapRect? {
        var r = MKMapRect.null
        for p in polylines { r = r.union(p.boundingMapRect) }
        for c in coords {
            let p = MKMapPoint(c)
            r = r.union(MKMapRect(x: p.x, y: p.y, width: 0, height: 0))
        }
        guard !r.isNull else { return nil }
        let padX = max(r.size.width * 0.25, 1500)
        let padY = max(r.size.height * 0.25, 1500)
        return r.insetBy(dx: -padX, dy: -padY)
    }
}

// MARK: - Estimation énergétique (MG EHS 2021)

struct RouteEnergy {
    var km: Double = 0
    var pctNeeded: Double = 0     // % de batterie nécessaires en électrique pur
    var pctUsed: Double = 0       // % réellement pris sur la batterie
    var kWh: Double = 0
    var fuelKm: Double = 0
    var liters: Double = 0
    var evOnly: Bool { fuelKm < 0.05 }

    /// Estimation en mode électrique d'abord, puis appoint essence (HEV) quand la batterie atteint le tampon BMS.
    static func estimate(legs: [RouteLeg], startSoc: Double, evKm100: Double, kRange: Double, kFuel: Double) -> RouteEnergy {
        var e = RouteEnergy()
        let winter = RoutePlanner.isWinter() ? 1 - AppStore.shared.data.settings.winterPct / 100 : 1.0
        let usable = 100.0   // proportionnel au % affiché
        var kWh = 0.0, pct = 0.0, wSpeed = 0.0
        for l in legs {
            let factor = min(2.0, max(0.8, BatteryEstimator.speedFactor(l.avgKmh)))
            e.km += l.km
            kWh += l.km * HybridModel.evRefKWh100 / 100.0 * factor / winter
            pct += l.km * factor / max(1, evKm100 * kRange * winter) * usable
            wSpeed += l.km * l.avgKmh
        }
        e.pctNeeded = pct
        let avail = max(0, startSoc - HybridModel.bmsPct)
        if pct <= avail || pct <= 0 {
            e.pctUsed = pct; e.kWh = kWh
        } else {
            let share = avail / pct
            e.pctUsed = avail; e.kWh = kWh * share
            e.fuelKm = e.km * (1 - share)
            let avg = e.km > 0 ? wSpeed / e.km : 50
            let l100 = (avg > 90 ? 8.5 : 6.5) * kFuel
            e.liters = e.fuelKm * l100 / 100.0
        }
        return e
    }
}
