import Foundation

/// Modèle hybride rechargeable MG EHS 2021 (batterie 16,6 kWh brute, tampon BMS ≈ 15 %, 122 ch électrique + 1.5 T 162 ch).
/// Donne, selon le mode, le niveau de batterie et la vitesse lissée (EMA) : consommation électrique, consommation essence et part électrique.
enum HybridModel {
    /// Tampon BMS : sous ce niveau, la voiture passe en hybride simple (HEV).
    static let bmsPct = 15.0
    /// Consommation électrique de référence à 70 km/h (plage réelle 18–22 kWh/100 km).
    static let evRefKWh100 = 20.0

    enum Band: String { case city = "Ville", route = "Route", highway = "Autoroute" }

    struct Rates: Equatable {
        var kWh100: Double      // électricité prélevée sur la batterie
        var l100: Double        // essence
        var elecShare: Double   // part de la traction assurée par l'électrique (0…1)
        var band: Band
        var hev: Bool           // batterie au tampon : hybride simple
    }

    static func band(_ kmh: Double) -> Band {
        kmh < 50 ? .city : (kmh <= 90 ? .route : .highway)
    }

    /// Consommations instantanées (avant coefficient d'auto-calibrage).
    static func rates(mode: DriveMode, soc: Double, kmh: Double, evFactor: Double, kHyb: Double = 1.0) -> Rates {
        let b = band(kmh)
        if soc > bmsPct {
            if mode == .ev {
                // EV forcé : 100 % électrique, traînée croissante avec la vitesse (facteur relatif à 70 km/h).
                return Rates(kWh100: evRefKWh100 * min(2.0, max(0.8, evFactor)), l100: 0, elecShare: 1, band: b, hev: false)
            }
            switch b {
            case .city:    return Rates(kWh100: 11.0 * kHyb, l100: 2.5, elecShare: 0.65, band: b, hev: false)
            case .route:   return Rates(kWh100: 3.5 * kHyb,  l100: 5.8, elecShare: 0.20, band: b, hev: false)
            case .highway: return Rates(kWh100: 1.0 * kHyb,  l100: 7.8, elecShare: 0.05, band: b, hev: false)
            }
        }
        // Batterie au tampon : HEV (≈ 98 % essence ; l'électrique vient de la régénération, sans baisse de niveau).
        return Rates(kWh100: 0, l100: b == .highway ? 8.5 : 6.5, elecShare: 0.02, band: b, hev: true)
    }

    /// Énergie utile au-dessus du tampon (kWh) pour un niveau donné.
    static func energyKWh(soc: Double, evKm100: Double, kRange: Double) -> Double {
        max(0, soc - bmsPct) / (100 - bmsPct) * evKm100 * kRange * evRefKWh100 / 100.0
    }

    /// Autonomie combinée (électrique + essence) dans le régime courant.
    /// EV forcé : batterie puis carburant. Hybride auto : phase batterie au rythme courant, puis HEV.
    static func combinedRangeKm(mode: DriveMode, soc: Double, liters: Double?, evKm100: Double, kRange: Double,
                                kFuel: Double, kmh: Double, evFactor: Double, fuelConsL100: Double, kHyb: Double = 1.0, kDyn: Double? = nil) -> Double? {
        guard let lit = liters else { return nil }
        let evKm = BatteryEstimator.electricRangeKm(soc: soc, evKm100: evKm100, kRange: kRange,
                                                   dynamicFactor: BatteryEstimator.effectiveFactor(evFactor, kDyn: kDyn))
        let hevL100 = (band(kmh) == .highway ? 8.5 : 6.5) * kFuel
        if mode == .ev || soc <= bmsPct {
            let thermal = soc <= bmsPct ? hevL100 : max(0.1, fuelConsL100)
            return evKm + lit / thermal * 100
        }
        let r = rates(mode: mode, soc: soc, kmh: kmh, evFactor: evFactor, kHyb: kHyb)
        let e = energyKWh(soc: soc, evKm100: evKm100, kRange: kRange)
        let phaseKm = r.kWh100 > 0 ? e / (r.kWh100 / 100.0) : 0
        let burned = r.l100 * kFuel * phaseKm / 100.0
        if burned >= lit { return lit / max(0.1, r.l100 * kFuel) * 100 }
        return phaseKm + (lit - burned) / hevL100 * 100
    }
}
