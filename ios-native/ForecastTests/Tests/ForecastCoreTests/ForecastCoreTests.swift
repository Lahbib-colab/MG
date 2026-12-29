import XCTest
@testable import ForecastCore

final class ForecastCoreTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        return c
    }()

    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }
    private func plan(_ km: [Double], _ s: KmSource = .history) -> [BatteryForecast.DayPlan] {
        km.map { .init(km: $0, kmLeft: $0, source: s) }
    }
    /// Sans marge : 50 km = 100 % en été, 40 km = 100 % en hiver.
    private var p0: ForecastParams { var p = ForecastParams(); p.safetyPct = 0; return p }
    private func never(_: Int) -> Bool { false }
    private func trip(_ d: Date, _ km: Double) -> TripSample { TripSample(start: d.addingTimeInterval(8 * 3600), end: d.addingTimeInterval(9 * 3600), km: km) }

    // MARK: Jours

    func testLibellesDesJoursTousDistincts() {
        XCTAssertEqual(WeekDay.short, ["L", "Ma", "Me", "J", "V", "S", "D"])
        XCTAssertEqual(Set(WeekDay.short).count, 7)
    }

    func testDatesEtLibellesAlignesDuMardi29AuLundi4() {
        let fc = BatteryForecast.project(from: day(2026, 12, 29, 12), soc: 100, plan: plan([10, 10, 10, 10, 0, 0, 10]), params: p0, cal, chargesOn: never)
        XCTAssertEqual(fc.map(\.shortLabel), ["Ma", "Me", "J", "V", "S", "D", "L"])
        XCTAssertEqual(fc.map { cal.component(.day, from: $0.date) }, [29, 30, 31, 1, 2, 3, 4])
        XCTAssertEqual(Set(fc.map(\.id)).count, 7)
    }

    func testDatesUniquesAuChangementDHeure() {
        let fc = BatteryForecast.project(from: day(2026, 10, 23, 12), soc: 100, plan: plan(Array(repeating: 5, count: 7)), params: p0, cal, chargesOn: never)
        XCTAssertEqual(fc.map { cal.component(.day, from: $0.date) }, [23, 24, 25, 26, 27, 28, 29])
    }

    // MARK: Projection

    func testJourSansTrajet() {
        let fc = BatteryForecast.project(from: day(2026, 6, 6), soc: 60, plan: plan([0, 0, 10]), params: p0, cal, chargesOn: never)
        XCTAssertFalse(fc[0].hasTrip); XCTAssertFalse(fc[1].hasTrip)
        XCTAssertEqual(fc[1].km, 0)
        XCTAssertEqual(fc[1].batteryPct, 60, accuracy: 0.001)
        XCTAssertFalse(fc[1].isBelowThreshold)
        XCTAssertEqual(fc[2].batteryPct, 40, accuracy: 0.001)
    }

    func testJourSansTrajetJamaisEnAlerteMemeBatterieBasse() {
        let fc = BatteryForecast.project(from: day(2026, 6, 6), soc: 12, plan: plan([0, 10]), params: p0, cal, chargesOn: never)
        XCTAssertFalse(fc[0].isBelowThreshold)
        XCTAssertEqual(BatteryForecast.alertDay(fc)?.id, 1)
        XCTAssertEqual(fc[1].batteryPct, 12, accuracy: 0.001, "sous le tampon, la voiture roule à l'essence")
    }

    func testNuitDeRecharge() {
        // Lundi 1er juin 2026 : recharge le lundi soir uniquement.
        let fc = BatteryForecast.project(from: day(2026, 6, 1), soc: 80, plan: plan([20, 20, 20]), params: p0, cal) { $0 == 1 }
        XCTAssertEqual(fc.map(\.isChargingNight), [true, false, false])
        XCTAssertEqual(fc[0].batteryPct, 40, accuracy: 0.001)
        XCTAssertEqual(fc[1].startPct, 100, accuracy: 0.001)
        XCTAssertEqual(fc[1].batteryPct, 60, accuracy: 0.001)
        XCTAssertEqual(fc[2].batteryPct, 20, accuracy: 0.001)
    }

    func testChargeEnCoursCompteePourCetteNuit() {
        let fc = BatteryForecast.project(from: day(2026, 6, 1), soc: 40, plan: plan([0, 10]), params: p0, chargingTonight: true, cal, chargesOn: never)
        XCTAssertTrue(fc[0].isChargingNight)
        XCTAssertEqual(fc[1].startPct, 100, accuracy: 0.001)
    }

    func testHiverMoins20Pourcent() {
        let ete = BatteryForecast.project(from: day(2026, 6, 1), soc: 100, plan: plan([20]), params: p0, cal, chargesOn: never)[0]
        let hiver = BatteryForecast.project(from: day(2026, 12, 29), soc: 100, plan: plan([20]), params: p0, cal, chargesOn: never)[0]
        XCTAssertEqual(ete.batteryPct, 60, accuracy: 0.001)     // 20 km sur 50
        XCTAssertEqual(hiver.batteryPct, 50, accuracy: 0.001)   // 20 km sur 40
    }

    func testHiverAppliqueJourParJour() {
        let fc = BatteryForecast.project(from: day(2026, 3, 31), soc: 100, plan: plan([10, 10]), params: p0, cal, chargesOn: never)
        XCTAssertEqual(fc[0].batteryPct, 75, accuracy: 0.001)   // 31 mars : hiver
        XCTAssertEqual(fc[1].batteryPct, 55, accuracy: 0.001)   // 1er avril : plus d'hiver
    }

    func testMargeDeSecurite() {
        var p = p0; p.safetyPct = 10
        let fc = BatteryForecast.project(from: day(2026, 6, 1), soc: 100, plan: plan([20]), params: p, cal, chargesOn: never)
        XCTAssertEqual(fc[0].batteryPct, 56, accuracy: 0.001)
    }

    func testAlerteLePremierJourSousLeSeuil() {
        // 100 → 70 → 40 → 10 : le seuil de 20 % est franchi le troisième jour.
        let fc = BatteryForecast.project(from: day(2026, 6, 1), soc: 100, plan: plan([15, 15, 15, 0, 15]), params: p0, cal, chargesOn: never)
        XCTAssertEqual(fc.map(\.isBelowThreshold), [false, false, true, false, true])
        XCTAssertEqual(BatteryForecast.alertDay(fc)?.shortLabel, "Me")
        XCTAssertEqual(fc[2].batteryPct, 15, accuracy: 0.001, "bornée au tampon BMS")
    }

    func testRechargeLaVeilleSupprimeLAlerte() {
        let fc = BatteryForecast.project(from: day(2026, 6, 1), soc: 100, plan: plan([15, 15, 15]), params: p0, cal) { $0 == 2 }
        XCTAssertNil(BatteryForecast.alertDay(fc))
    }

    func testPartElectriqueEtHybride() {
        let ev = BatteryForecast.project(from: day(2026, 6, 1), soc: 100, plan: plan([60]), params: p0, cal, chargesOn: never)[0]
        XCTAssertEqual(ev.electricKm, 42.5, accuracy: 0.001)    // 85 % utilisables à 2 %/km
        var h = p0; h.drainRatio = 0.25; h.elecShare = 0.4
        let hy = BatteryForecast.project(from: day(2026, 6, 1), soc: 100, plan: plan([60]), params: h, cal, chargesOn: never)[0]
        XCTAssertEqual(hy.batteryPct, 70, accuracy: 0.001)
        XCTAssertEqual(hy.electricKm, 24, accuracy: 0.001)
    }

    // MARK: Km attendus

    private func expected(_ target: Date, now: Date, _ s: [TripSample], auto: Date? = nil) -> (km: Double, source: KmSource) {
        BatteryForecast.expectedKm(on: target, now: now, samples: s, autoSince: auto, weekdayKm: 25, weekendKm: 15, cal)
    }

    func testSansHistoriqueProfilParDefaut() {
        let e = expected(day(2026, 6, 2), now: day(2026, 6, 1), [])
        XCTAssertEqual(e.km, 25); XCTAssertEqual(e.source, .profile); XCTAssertTrue(e.source.isEstimated)
        XCTAssertEqual(expected(day(2026, 6, 6), now: day(2026, 6, 1), []).km, 15)
    }

    func testMoyenneGlissanteSiPeuDeDonnees() {
        let s = [trip(day(2026, 6, 1), 20), trip(day(2026, 6, 2), 30), trip(day(2026, 6, 3), 40)]
        let e = expected(day(2026, 6, 5), now: day(2026, 6, 4), s)
        XCTAssertEqual(e.km, 30, accuracy: 0.001); XCTAssertEqual(e.source, .rolling); XCTAssertTrue(e.source.isEstimated)
    }

    func testHistoriqueDuMemeJourPondere() {
        // Mardis 9 et 2 juin : 40 km (poids 1) et 20 km (poids 0,8).
        let e = expected(day(2026, 6, 16), now: day(2026, 6, 15), [trip(day(2026, 6, 9), 40), trip(day(2026, 6, 2), 20)])
        XCTAssertEqual(e.km, 56 / 1.8, accuracy: 0.001); XCTAssertEqual(e.source, .history); XCTAssertFalse(e.source.isEstimated)
    }

    func testJourVideCompteZeroSeulementSiSuivi() {
        let now = day(2026, 6, 15)
        // Suivi automatique actif : les samedis vides valent vraiment 0 km.
        let a = expected(day(2026, 6, 20), now: now, [], auto: day(2026, 5, 20))
        XCTAssertEqual(a.km, 0); XCTAssertEqual(a.source, .history)
        // Sans suivi ni trajet autour : jours inconnus, donc profil.
        XCTAssertEqual(expected(day(2026, 6, 20), now: now, []).source, .profile)
    }

    func testKmDejaRoulesDeduitsAujourdhui() {
        let p = BatteryForecast.plan(now: day(2026, 6, 1, 14), days: 2, drivenToday: 12, cal) { _ in (30, .history) }
        XCTAssertEqual(p[0].km, 30); XCTAssertEqual(p[0].kmLeft, 18); XCTAssertEqual(p[1].kmLeft, 30)
        let q = BatteryForecast.plan(now: day(2026, 6, 1, 14), days: 1, drivenToday: 45, cal) { _ in (30, .profile) }
        XCTAssertEqual(q[0].km, 45); XCTAssertEqual(q[0].kmLeft, 0); XCTAssertEqual(q[0].source, .history)
    }

    func testConsommationObservee() {
        // 30 km pour 75 % : 25 % de plus que le modèle (60 %).
        let s = [TripSample(start: day(2026, 6, 1), end: day(2026, 6, 1, 1), km: 30, socUsed: 75, socEnd: 20)]
        XCTAssertEqual(BatteryForecast.observedRatio(s, hybrid: false, evKm100: 50, kRange: 1, reservePct: 15)!, 1.25, accuracy: 0.001)
        XCTAssertNil(BatteryForecast.observedRatio(s, hybrid: true, evKm100: 50, kRange: 1, reservePct: 15))
    }
}

final class TripDetectionTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
    /// 1e-5 degré de latitude ≈ 1,11 m.
    private func fix(_ m: Double, _ s: Double, acc: Double = 8) -> GeoFix { GeoFix(lat: 48.8 + m / 111_195, lon: 2.0, date: at(s), accuracy: acc) }

    func testFiltreIgnoreBruitALArret() {
        var f = GPSNoiseFilter(); var km = 0.0
        for i in 0..<60 { km += f.add(fix(i % 2 == 0 ? 0 : 6, Double(i))) }
        XCTAssertEqual(km, 0)
    }

    func testFiltreCumuleLesPetitsDeplacements() {
        var f = GPSNoiseFilter(); var km = 0.0
        for i in 0...200 { km += f.add(fix(Double(i) * 5, Double(i))) }     // 1 km à 18 km/h, par pas de 5 m
        XCTAssertEqual(km, 1, accuracy: 0.02)
    }

    func testFiltreRejetteSautEtPointImprecis() {
        var f = GPSNoiseFilter()
        XCTAssertEqual(f.add(fix(0, 0)), 0)
        XCTAssertEqual(f.add(fix(5000, 1)), 0)                 // 5 km en 1 s
        XCTAssertEqual(f.add(fix(100, 5, acc: 80)), 0)         // précision 80 m
        XCTAssertEqual(f.add(fix(200, 15)), 0.2, accuracy: 0.001)
    }

    func testTrajetVoitureDetectePuisTermineALaMarche() {
        var d = TripDetector()
        XCTAssertEqual(d.motion(.automotive, at: at(0)), .none)
        XCTAssertEqual(d.speed(30, at: at(5)), .start)
        XCTAssertEqual(d.speed(50, at: at(600)), .none)
        XCTAssertEqual(d.motion(.onFoot, at: at(640)), .none)
        XCTAssertEqual(d.tick(at: at(690)), .end(at(600)))
        XCTAssertFalse(d.driving)
    }

    func testFeuRougeNeTerminePasLeTrajet() {
        var d = TripDetector()
        _ = d.motion(.automotive, at: at(0)); _ = d.speed(30, at: at(1))
        XCTAssertEqual(d.tick(at: at(180)), .none)
        XCTAssertEqual(d.tick(at: at(301)), .end(at(1)))
    }

    func testVeloEtMarcheIgnores() {
        var d = TripDetector()
        _ = d.motion(.cycling, at: at(0))
        for i in 1...10 { XCTAssertEqual(d.speed(28, at: at(Double(i))), .none) }
        var w = TripDetector()
        for i in 1...10 { XCTAssertEqual(w.speed(6, at: at(Double(i))), .none) }
    }

    func testSansCoreMotionTroisMesuresRapides() {
        var d = TripDetector()
        XCTAssertEqual(d.speed(40, at: at(1)), .none)
        XCTAssertEqual(d.speed(40, at: at(2)), .none)
        XCTAssertEqual(d.speed(40, at: at(3)), .start)
    }
}
