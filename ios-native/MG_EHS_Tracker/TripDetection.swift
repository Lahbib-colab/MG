import Foundation

// Détection des trajets et filtrage du GPS. Foundation uniquement : aussi compilé par les tests (ForecastTests).

struct GeoFix: Equatable {
    var lat: Double
    var lon: Double
    var date: Date
    var accuracy: Double         // m, négatif = invalide

    func distance(to o: GeoFix) -> Double {
        let r = 6_371_000.0, k = Double.pi / 180
        let dLat = (o.lat - lat) * k, dLon = (o.lon - lon) * k
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat * k) * cos(o.lat * k) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }
}

/// Transforme des positions bruitées en distance : rejette les points imprécis, les tremblements à l'arrêt et les sauts.
struct GPSNoiseFilter {
    var maxAccuracy = 40.0
    var maxKmh = 200.0
    private(set) var ref: GeoFix?
    private var jumps = 0

    /// Distance gagnée (km). Un petit déplacement n'est pas perdu : il s'ajoute au suivant.
    mutating func add(_ f: GeoFix) -> Double {
        guard f.accuracy > 0, f.accuracy <= maxAccuracy else { return 0 }
        guard let r = ref else { ref = f; return 0 }
        let dt = f.date.timeIntervalSince(r.date)
        guard dt > 0 else { return 0 }
        let d = r.distance(to: f)
        guard d >= max(10, (r.accuracy + f.accuracy) / 2) else { return 0 }
        if d / dt * 3.6 > maxKmh {
            // Saut isolé ignoré ; s'il se confirme, on repart de la nouvelle position sans compter le saut.
            jumps += 1
            if jumps >= 3 { ref = f; jumps = 0 }
            return 0
        }
        jumps = 0
        ref = f
        return d / 1000
    }

    mutating func reset() { ref = nil; jumps = 0 }
}

/// Décide du début et de la fin d'un trajet à partir de l'activité physique (CoreMotion) et de la vitesse GPS.
struct TripDetector {
    enum Motion: Equatable { case automotive, onFoot, cycling, stationary, unknown }
    enum Action: Equatable { case none, start, end(Date) }

    var stopAfter: TimeInterval = 300      // immobile 5 min : garé
    var footAfter: TimeInterval = 45       // marche confirmée : garé

    private(set) var driving = false
    private(set) var lastMoving: Date?
    private var motionKind = Motion.unknown
    private var motionAt = Date.distantPast
    private var footSince: Date?
    private var fast = 0

    mutating func motion(_ m: Motion, at t: Date) -> Action {
        motionKind = m; motionAt = t
        switch m {
        case .onFoot: if footSince == nil { footSince = t }
        case .automotive: footSince = nil
        default: break
        }
        return tick(at: t)
    }

    mutating func speed(_ kmh: Double, at t: Date) -> Action {
        if driving {
            if kmh >= 7 { lastMoving = t; if kmh >= 15 { footSince = nil } }
            return tick(at: t)
        }
        let age = t.timeIntervalSince(motionAt)
        if motionKind == .cycling && age < 180 { fast = 0; return .none }
        if motionKind == .automotive && age < 600 && kmh >= 10 { return begin(t) }
        // CoreMotion absent ou refusé : trois mesures à plus de 25 km/h.
        fast = kmh >= 25 ? fast + 1 : 0
        return fast >= 3 ? begin(t) : .none
    }

    mutating func tick(at t: Date) -> Action {
        guard driving, let m = lastMoving else { return .none }
        let idle = t.timeIntervalSince(m)
        let foot = footSince.map { t.timeIntervalSince($0) >= footAfter } ?? false
        guard idle >= stopAfter || (foot && idle >= 30) else { return .none }
        reset()
        return .end(m)
    }

    mutating func resume(lastMoving t: Date) { driving = true; lastMoving = t; footSince = nil }
    mutating func reset() { driving = false; lastMoving = nil; footSince = nil; fast = 0; motionKind = .unknown; motionAt = .distantPast }

    private mutating func begin(_ t: Date) -> Action { driving = true; lastMoving = t; footSince = nil; fast = 0; return .start }
}
