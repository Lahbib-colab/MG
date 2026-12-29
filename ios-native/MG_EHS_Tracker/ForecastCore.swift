import Foundation

// Calcul de la prévision de batterie. Foundation uniquement : ce fichier est aussi compilé par les tests (ForecastTests).

/// Jours de la semaine : index 1 = lundi … 7 = dimanche (clé unique), libellés courts tous distincts.
enum WeekDay {
    static let short = ["L", "Ma", "Me", "J", "V", "S", "D"]
    static let names = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
    static func index(_ d: Date, _ cal: Calendar = .current) -> Int { (cal.component(.weekday, from: d) + 5) % 7 + 1 }
    static func short(_ d: Date, _ cal: Calendar = .current) -> String { short[index(d, cal) - 1] }
    static func name(_ d: Date, _ cal: Calendar = .current) -> String { names[index(d, cal) - 1] }
}

/// Un trajet réellement mesuré (odomètre GPS), manuel ou détecté automatiquement.
struct TripSample: Equatable {
    var start: Date
    var end: Date
    var km: Double
    var socUsed: Double = 0
    var socEnd: Double = 100
    var fuelL: Double = 0
}

/// D'où viennent les kilomètres prévus d'une journée.
enum KmSource: String, Equatable {
    case route      // itinéraire enregistré
    case history    // même jour de la semaine, trajets réels
    case rolling    // moyenne glissante des trajets réels (pas assez d'historique pour ce jour)
    case profile    // profil par défaut (aucun historique utilisable)

    var isEstimated: Bool { self == .rolling || self == .profile }
    var label: String {
        switch self {
        case .route: return "itinéraire"
        case .history: return "tes trajets réels"
        case .rolling: return "moyenne récente"
        case .profile: return "profil par défaut"
        }
    }
}

/// Source unique du graphique, de la liste et des alertes.
struct DayForecast: Identifiable, Equatable {
    var id: Int                  // 0 = aujourd'hui … 6
    var date: Date
    var shortLabel: String       // L, Ma, Me, J, V, S, D
    var km: Double               // total de la journée (déjà roulé + prévu)
    var kmLeft: Double           // reste à rouler
    var startPct: Double         // batterie au début (ou maintenant pour aujourd'hui)
    var batteryPct: Double       // batterie en fin de journée, avant la charge de nuit
    var electricKm: Double       // part roulée à l'électrique
    var hasTrip: Bool
    var isChargingNight: Bool    // recharge à 100 % ce soir-là
    var isEstimated: Bool        // km issus d'une moyenne ou du profil par défaut
    var isBelowThreshold: Bool   // seuil d'alerte franchi ce jour-là
    var source: KmSource
}

struct ForecastParams: Equatable {
    var evKm100 = 50.0           // autonomie électrique à 100 % (km)
    var kRange = 1.0             // coefficient d'autonomie appris
    var drainRatio = 1.0         // conso batterie relative au 100 % électrique (appris, ou modèle hybride)
    var elecShare = 1.0          // part de la traction électrique tant que la batterie est utilisable
    var winterPct = 20.0         // perte d'autonomie en hiver (%)
    var safetyPct = 10.0         // marge de sécurité sur la consommation (%)
    var reservePct = 15.0        // tampon BMS : en dessous, hybride simple
    var thresholdPct = 20.0      // seuil d'alerte

    /// Le seuil ne peut pas être sous le tampon : la batterie n'y descend jamais en électrique.
    var threshold: Double { max(reservePct, thresholdPct) }
}

enum BatteryForecast {
    /// Novembre à mars.
    static func isWinter(_ d: Date, _ cal: Calendar = .current) -> Bool {
        let m = cal.component(.month, from: d)
        return m >= 11 || m <= 3
    }

    /// % de batterie par km :
    /// ratio × (1 + marge) ÷ (autonomie100 × kRange × (1 − hiver) ÷ 100)
    static func pctPerKm(_ p: ForecastParams, on d: Date, _ cal: Calendar = .current) -> Double {
        let season = isWinter(d, cal) ? 1 - min(60, max(0, p.winterPct)) / 100 : 1
        let kmPerPct = max(1, p.evKm100 * p.kRange * season) / 100
        return max(0, p.drainRatio) * (1 + max(0, p.safetyPct) / 100) / kmPerPct
    }

    struct DayPlan: Equatable { var km: Double; var kmLeft: Double; var source: KmSource }

    /// Projection sur `plan.count` jours à partir d'aujourd'hui.
    /// Fin de journée = max(tampon, début − km restants × %/km) ; nuit de recharge → 100 % le lendemain.
    static func project(from now: Date, soc: Double, plan: [DayPlan], params p: ForecastParams,
                        chargingTonight: Bool = false, _ cal: Calendar = .current,
                        chargesOn night: (Int) -> Bool) -> [DayForecast] {
        let today = cal.startOfDay(for: now)
        var level = min(100, max(0, soc))
        var out: [DayForecast] = []
        for (i, d) in plan.enumerated() {
            guard let date = cal.date(byAdding: .day, value: i, to: today) else { continue }
            let rate = pctPerKm(p, on: date, cal)
            let start = level
            let raw = start - d.kmLeft * rate
            // Sous le tampon, la voiture roule à l'essence : le niveau ne baisse plus.
            let floor = min(start, p.reservePct)
            let end = max(floor, raw)
            let evKm = rate > 0 ? min(d.kmLeft, max(0, start - p.reservePct) / rate) : d.kmLeft
            let hasTrip = d.km >= 0.5
            let charge = night(WeekDay.index(date, cal)) || (i == 0 && chargingTonight)
            out.append(DayForecast(id: i, date: date, shortLabel: WeekDay.short(date, cal),
                                   km: hasTrip ? d.km : 0, kmLeft: hasTrip ? d.kmLeft : 0,
                                   startPct: start, batteryPct: hasTrip ? end : start,
                                   electricKm: hasTrip ? evKm * p.elecShare : 0,
                                   hasTrip: hasTrip, isChargingNight: charge,
                                   isEstimated: d.source.isEstimated,
                                   isBelowThreshold: hasTrip && (raw < p.threshold),
                                   source: d.source))
            level = charge ? 100 : (hasTrip ? end : start)
        }
        return out
    }

    /// Jour de l'alerte « Batterie insuffisante » : le premier où le seuil est franchi.
    static func alertDay(_ days: [DayForecast]) -> DayForecast? { days.first { $0.isBelowThreshold } }

    // MARK: Kilomètres attendus, sans itinéraire

    /// Un jour sans trajet ne vaut 0 km que si l'app suivait bien la voiture : suivi automatique actif,
    /// ou trajets enregistrés dans les 3 jours avant et après. Sinon le jour est inconnu et ignoré.
    static func isObserved(_ day: Date, kmByDay: [Date: Double], autoSince: Date?, _ cal: Calendar = .current) -> Bool {
        if kmByDay[day] != nil { return true }
        if let s = autoSince, day > s { return true }
        func any(_ r: ClosedRange<Int>) -> Bool {
            r.contains { o in cal.date(byAdding: .day, value: o, to: day).map { kmByDay[$0] != nil } ?? false }
        }
        return any(-3 ... -1) && any(1...3)
    }

    static func kmByDay(_ samples: [TripSample], _ cal: Calendar = .current) -> [Date: Double] {
        samples.reduce(into: [:]) { $0[cal.startOfDay(for: $1.start), default: 0] += $1.km }
    }

    /// Km attendus un jour donné, d'après les 28 derniers jours :
    /// 1. au moins 2 jours observés du même nom → moyenne pondérée (1 ; 0,8 ; 0,64 ; 0,51, le plus récent compte le plus) ;
    /// 2. sinon au moins 3 jours observés du même type (semaine ou week-end) → moyenne glissante ;
    /// 3. sinon profil par défaut.
    static func expectedKm(on date: Date, now: Date, samples: [TripSample], autoSince: Date?,
                           weekdayKm: Double, weekendKm: Double, _ cal: Calendar = .current) -> (km: Double, source: KmSource) {
        let today = cal.startOfDay(for: now)
        let byDay = kmByDay(samples, cal)
        let wd = WeekDay.index(date, cal)
        var same: [Double] = [], kind: [Double] = []
        for back in 1...28 {
            guard let d = cal.date(byAdding: .day, value: -back, to: today),
                  isObserved(d, kmByDay: byDay, autoSince: autoSince, cal) else { continue }
            let km = byDay[d] ?? 0
            let w = WeekDay.index(d, cal)
            if w == wd { same.append(km) }
            if (w >= 6) == (wd >= 6) { kind.append(km) }
        }
        if same.count >= 2 {
            var s = 0.0, sw = 0.0, w = 1.0
            for km in same { s += km * w; sw += w; w *= 0.8 }
            return (s / sw, .history)
        }
        if kind.count >= 3 { return (kind.reduce(0, +) / Double(kind.count), .rolling) }
        return (wd >= 6 ? weekendKm : weekdayKm, .profile)
    }

    /// Plan de 7 jours. Aujourd'hui, les km déjà roulés sont déduits : le niveau actuel en tient déjà compte.
    static func plan(now: Date, days: Int = 7, drivenToday: Double, _ cal: Calendar = .current,
                     expected: (Date) -> (km: Double, source: KmSource)) -> [DayPlan] {
        let today = cal.startOfDay(for: now)
        return (0..<days).compactMap { i in
            guard let d = cal.date(byAdding: .day, value: i, to: today) else { return nil }
            let e = expected(d)
            let km = e.km < 1 ? 0 : e.km
            if i == 0 { return DayPlan(km: max(km, drivenToday), kmLeft: max(0, km - drivenToday), source: drivenToday >= km && drivenToday > 0 ? .history : e.source) }
            return DayPlan(km: km, kmLeft: km, source: e.source)
        }
    }

    /// Consommation batterie observée sur les trajets (relative au modèle de base), ou nil sous 20 km.
    static func observedRatio(_ samples: [TripSample], hybrid: Bool, evKm100: Double, kRange: Double, reservePct: Double) -> Double? {
        let ok = samples.filter { $0.km >= 1 && $0.socUsed > 0 && $0.socEnd > reservePct + 0.5 && ($0.fuelL > 0.05) == hybrid }
        let km = ok.map(\.km).reduce(0, +)
        guard km >= 20 else { return nil }
        let r = ok.map(\.socUsed).reduce(0, +) / km * max(1, evKm100 * kRange) / 100
        return min(2, max(hybrid ? 0.05 : 0.6, r))
    }
}
