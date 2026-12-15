import Foundation

struct ChargeParams {
    var usableKWh: Double
    var powerKW: Double
    var efficiency: Double
    var kCharge: Double
}

struct CurvePoint: Identifiable {
    var id: Int
    var minute: Double
    var soc: Double
}

/// Moteur de calcul 100 % local — MG EHS 2021 (batterie 16,6 kWh, chargeur 3,7 kW).
enum BatteryEstimator {
    static let taperStart = 85.0
    static let taperFloor = 0.6
    static let step = 0.25

    // MARK: Puissance et rendement

    static func plugPowerKW(_ s: VehicleSettings) -> Double {
        plugPowerKW(plug: s.plug, amps: s.domesticAmps, greenUp: s.cableGreenUp, stationKW: s.stationKW, vehicleMax: s.vehicleAcMaxKW)
    }

    static func plugPowerKW(plug: PlugType, amps: Int, greenUp: Bool, stationKW: Double, vehicleMax: Double) -> Double {
        var kw: Double
        switch plug {
        case .domestic:
            kw = Double(amps) * 230.0 / 1000.0
        case .reinforced:
            kw = greenUp ? 3.7 : 2.3
        case .station:
            kw = stationKW
        }
        kw = min(kw, vehicleMax)
        return (kw * 100).rounded() / 100
    }

    /// ≈ 86 % sur prise domestique (2,3 kW), ≈ 91 % à 3,7 kW, interpolé entre les deux.
    static func efficiency(forKW kw: Double) -> Double {
        let e = 0.86 + (kw - 2.3) / (3.7 - 2.3) * 0.05
        return min(0.92, max(0.80, e))
    }

    /// Baisse progressive de la puissance au-delà de 85 % (équilibrage des cellules).
    static func taper(at soc: Double) -> Double {
        if soc <= taperStart { return 1.0 }
        let t = min(1.0, (soc - taperStart) / (100.0 - taperStart))
        return 1.0 - t * (1.0 - taperFloor)
    }

    // MARK: Modèle de charge en deux phases (comme la web app)
    // Courant constant jusqu'à 97 %, puis phase de fin à 75 % de la vitesse. Rendement fixe de 85 % :
    // la vitesse réelle est calibrée par le coefficient `kCharge` appris sur des charges de référence.

    static let modelEff = 0.85
    static let ccTo = 97.0
    static let cvFactor = 0.75

    /// Perte fixe (électronique, pompe, refroidissement) pour convertir une charge d'une puissance à une autre.
    static func lossFactor(_ kw: Double) -> Double { max(0.5, (kw - 0.25) / kw) }

    static func minutes(from a: Double, to b: Double, _ p: ChargeParams) -> Double {
        let from = max(0, a), to = min(100, b)
        if from >= to { return 0 }
        let pw = max(0.05, p.powerKW * p.efficiency * p.kCharge)
        var m = 0.0
        let cc = min(to, ccTo)
        if from < cc { m += (cc - from) / 100.0 * p.usableKWh / pw * 60.0 }
        if to > ccTo && from < 100 {
            let s = max(from, ccTo)
            m += (to - s) / 100.0 * p.usableKWh / (pw * cvFactor) * 60.0
        }
        return m
    }

    static func soc(after minutes: Double, from s0: Double, _ p: ChargeParams) -> Double {
        var s = min(100, max(0, s0))
        var t = max(0, minutes)
        let pw = max(0.05, p.powerKW * p.efficiency * p.kCharge)
        let r1 = pw / p.usableKWh * 100.0 / 60.0
        if s < ccTo {
            let t1 = (ccTo - s) / r1
            if t <= t1 { return min(100, s + r1 * t) }
            s = ccTo
            t -= t1
        }
        return min(100, s + r1 * cvFactor * t)
    }

    /// Énergie tirée du réseau (kWh), pertes comprises.
    static func gridKWh(from a: Double, to b: Double, _ p: ChargeParams) -> Double {
        max(0, (b - a) / 100.0 * p.usableKWh / p.efficiency)
    }

    static func curve(from a: Double, to b: Double, _ p: ChargeParams) -> [CurvePoint] {
        var pts: [CurvePoint] = []
        var s = max(0, a)
        let end = min(100, b)
        var t = 0.0
        var i = 0
        pts.append(CurvePoint(id: i, minute: 0, soc: s))
        while s < end - 1e-9 {
            let d = min(1.0, end - s)
            t += minutes(from: s, to: s + d, p)
            s += d
            i += 1
            pts.append(CurvePoint(id: i, minute: t, soc: s))
        }
        return pts
    }

    // MARK: Autonomie dynamique (vitesse)

    /// Facteur de consommation relatif à 70 km/h (traînée ∝ v²).
    static func speedFactor(_ kmh: Double) -> Double {
        let r = kmh / 70.0
        return min(2.6, max(0.85, 0.55 + 0.45 * r * r))
    }

    /// Moyenne mobile exponentielle.
    static func ema(previous: Double, new: Double, alpha: Double = 0.12) -> Double {
        previous + alpha * (new - previous)
    }

    /// Facteur de vitesse effectif : l'effet de la vitesse (>1) est pondéré par le coefficient appris kDyn.
    static func effectiveFactor(_ f: Double, kDyn: Double?) -> Double {
        1.0 + max(0, f - 1.0) * (kDyn ?? 1.0)
    }

    static func electricRangeKm(soc: Double, evKm100: Double, kRange: Double, dynamicFactor: Double = 1.0) -> Double {
        // L'autonomie électrique s'étend du tampon BMS (15 %) à 100 % ; evKm100 = autonomie à 100 %.
        max(0, soc - HybridModel.bmsPct) / (100.0 - HybridModel.bmsPct) * evKm100 * kRange / max(1.0, dynamicFactor)   // jamais plus optimiste que la base (la voiture ne gonfle pas l'autonomie à basse vitesse)
    }

    // MARK: Auto-calibrage

    /// Ajuste doucement un coefficient (lissage multiplicatif, borné).
    static func adjust(_ k: Double, ratio: Double, alpha: Double = 0.3, lower: Double, upper: Double) -> Double {
        let r = min(2.0, max(0.5, ratio))
        let nk = k * pow(r, alpha)
        return min(upper, max(lower, nk))
    }
}
