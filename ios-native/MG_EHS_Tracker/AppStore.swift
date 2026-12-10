import Foundation
import Combine
import CoreLocation

final class AppStore: ObservableObject {
    @Published var data: AppData { didSet { persist() } }
    @Published var trip: TripState? = nil
    /// Compteurs servant de déclencheurs aux retours haptiques.
    @Published var hapticOK = 0
    @Published var hapticWarn = 0

    let location = LocationService()
    private let fileURL: URL
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("mg_ehs_tracker.json")
        data = AppStore.load(from: fileURL)
        location.onLocation = { [weak self] loc, km in self?.handle(loc, deltaKm: km) }
        location.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
    }

    // MARK: Persistance

    private static func load(from url: URL) -> AppData {
        guard let raw = try? Data(contentsOf: url) else { return AppData() }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let d = try? dec.decode(AppData.self, from: raw) { return d }
        let backup = url.deletingLastPathComponent().appendingPathComponent("mg_ehs_tracker.corrupt.json")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: url, to: backup)
        return AppData()
    }

    private func persist() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let raw = try? enc.encode(data) {
            try? raw.write(to: fileURL, options: .atomic)
        }
    }

    func exportURL() -> URL? {
        persist()
        return fileURL
    }

    // MARK: Accès rapides

    var settings: VehicleSettings {
        get { data.settings }
        set { data.settings = newValue }
    }

    var plugKW: Double { BatteryEstimator.plugPowerKW(data.settings) }

    func chargeParams(kw: Double? = nil) -> ChargeParams {
        let p = kw ?? plugKW
        return ChargeParams(usableKWh: data.settings.usableKWh, powerKW: p,
                            efficiency: BatteryEstimator.efficiency(forKW: p), kCharge: data.calib.kCharge)
    }

    var latestReading: SocReading? { data.readings.max(by: { $0.date < $1.date }) }
    var isCharging: Bool { data.charge != nil }

    /// Pourcentage de batterie estimé à l'instant `now` (charge, trajet ou dernier relevé).
    func socNow(_ now: Date = Date()) -> Double? {
        if let c = data.charge {
            let p = ChargeParams(usableKWh: data.settings.usableKWh, powerKW: c.powerKW, efficiency: c.efficiency, kCharge: c.kCharge)
            return BatteryEstimator.soc(after: now.timeIntervalSince(c.start) / 60.0, from: c.soc0, p)
        }
        if let t = trip { return t.socEst }
        return latestReading?.soc
    }

    func electricKm(_ now: Date = Date()) -> Double? {
        guard let s = socNow(now) else { return nil }
        return BatteryEstimator.electricRangeKm(soc: s, evKm100: data.settings.evKm100,
                                                kRange: data.calib.kRange, dynamicFactor: trip?.emaFactor ?? 1.0)
    }

    /// Litres restants : dernier relevé carburant ou dernier plein, comme dans la web app.
    var fuelLiters: Double? {
        let s = data.settings
        let cons = s.fuelConsL100
        let manual = data.readings.filter { $0.fuelKm != nil }.max(by: { $0.date < $1.date })
        let fill = data.fills.filter { $0.full }.max(by: { $0.odo < $1.odo })
        var liters: Double? = nil
        if let m = manual, fill == nil || m.date >= (fill?.date ?? .distantPast) {
            let km = min(m.fuelKm ?? 0, s.tankL / cons * 100)
            liters = min(s.tankL, km * cons / 100)
        } else if let f = fill {
            liters = min(s.tankL, max(0, s.tankL - (s.odo - f.odo) * cons / 100))
        }
        guard let l = liters else { return nil }
        return max(0, l - data.fuelBurned - (trip?.litersUsed ?? 0))
    }

    var fuelKm: Double? {
        guard let l = fuelLiters else { return nil }
        return l / data.settings.fuelConsL100 * 100
    }

    var maxFuelKm: Double { data.settings.tankL / data.settings.fuelConsL100 * 100 }

    // MARK: Charge

    func startCharge() {
        guard data.charge == nil else { return }
        let soc0 = socNow() ?? 0
        let kw = plugKW
        data.charge = ChargeSession(start: Date(), soc0: soc0, powerKW: kw,
                                    efficiency: BatteryEstimator.efficiency(forKW: kw), kCharge: data.calib.kCharge,
                                    place: data.settings.plug.label)
        hapticOK += 1
    }

    func stopCharge() {
        guard let c = data.charge else { return }
        let end = socNow() ?? c.soc0
        data.charge = nil
        data.readings.append(SocReading(date: Date(), soc: (end * 10).rounded() / 10, mode: "Recharge",
                                        estimated: true, fromSoc: c.soc0))
        hapticOK += 1
    }

    private func tick() {
        if let s = socNow(), data.charge != nil, s >= 99.95 {
            stopCharge()
        }
        objectWillChange.send()
    }

    // MARK: Relevés et calibrage

    /// Enregistre un relevé manuel et ajuste doucement les coefficients personnels.
    func addReading(soc: Double, rangeKm: Double?, fuelKm: Double?, mode: String) {
        var cal = data.calib
        var learned = false
        // 1. Autonomie constatée au tableau de bord vs estimation (relevés de batterie uniquement).
        if mode != "Relevé" {
            // pas d'apprentissage pour un relevé carburant
        } else if let r = rangeKm, r > 0, soc > 5 {
            let est = BatteryEstimator.electricRangeKm(soc: soc, evKm100: data.settings.evKm100, kRange: cal.kRange)
            if est > 1 {
                cal.kRange = BatteryEstimator.adjust(cal.kRange, ratio: r / est, lower: 0.7, upper: 1.3)
                learned = true
            }
        } else if let last = latestReading, last.estimated, let from = last.fromSoc {
            if last.mode == "Trajet" {
                let estDrop = from - last.soc
                let obsDrop = from - soc
                if estDrop >= 5 && obsDrop > 0.5 {
                    cal.kRange = BatteryEstimator.adjust(cal.kRange, ratio: estDrop / obsDrop, lower: 0.7, upper: 1.3)
                    learned = true
                }
            } else if last.mode == "Recharge" {
                let estGain = last.soc - from
                let obsGain = soc - from
                if estGain >= 10 && obsGain > 1 && soc < 99.5 {
                    cal.kCharge = BatteryEstimator.adjust(cal.kCharge, ratio: obsGain / estGain, lower: 0.8, upper: 1.25)
                    learned = true
                }
            }
        }
        if learned { cal.samples += 1 }
        data.calib = cal
        data.readings.append(SocReading(date: Date(), soc: soc, mode: mode, rangeKm: rangeKm, fuelKm: fuelKm))
        if fuelKm != nil { data.fuelBurned = 0 }
        if data.charge != nil { data.charge = nil }
        hapticOK += 1
    }

    func deleteReading(_ id: UUID) { data.readings.removeAll { $0.id == id } }

    func resetCalibration() { data.calib = Calibration() }

    // MARK: Pleins

    func addFill(_ f: FuelFill) {
        data.fills.append(f)
        if f.odo > data.settings.odo { data.settings.odo = f.odo }
        if f.full { data.fuelBurned = 0 }
        hapticOK += 1
    }

    func deleteFill(_ id: UUID) { data.fills.removeAll { $0.id == id } }

    struct ConsRow: Identifiable {
        var id: UUID
        var date: Date
        var odo: Double
        var km: Double
        var cons: Double
        var cost100: Double
    }

    /// Consommation calculée entre deux pleins complets (même algorithme que la web app).
    func consumption() -> (rows: [ConsRow], avg: Double?, cost100: Double?) {
        let sorted = data.fills.sorted { $0.odo < $1.odo }
        var rows: [ConsRow] = []
        var lastFull: Double? = nil
        var lit = 0.0, cost = 0.0, totL = 0.0, totKm = 0.0, totC = 0.0
        for e in sorted {
            lit += e.liters
            cost += e.liters * e.price
            if e.full {
                if let lf = lastFull, e.odo > lf {
                    let km = e.odo - lf
                    rows.append(ConsRow(id: e.id, date: e.date, odo: e.odo, km: km, cons: lit / km * 100, cost100: cost / km * 100))
                    totL += lit; totKm += km; totC += cost
                }
                lastFull = e.odo
                lit = 0; cost = 0
            }
        }
        return (rows, totKm > 0 ? totL / totKm * 100 : nil, totKm > 0 ? totC / totKm * 100 : nil)
    }

    // MARK: Trajets GPS

    func startTrip() {
        guard trip == nil else { return }
        let s = socNow() ?? 0
        trip = TripState(start: Date(), socStart: s, socEst: s)
        location.start()
        hapticOK += 1
    }

    private func handle(_ loc: CLLocation, deltaKm: Double) {
        guard var t = trip else { return }
        let kmh = max(0, loc.speed) * 3.6
        if kmh >= 3 {
            t.emaFactor = BatteryEstimator.ema(previous: t.emaFactor, new: BatteryEstimator.speedFactor(kmh))
        }
        t.maxKmh = max(t.maxKmh, kmh)
        if deltaKm > 0 {
            t.km += deltaKm
            if t.socEst > 0.5 {
                let per100 = data.settings.evKm100 * data.calib.kRange
                let pct = deltaKm * t.emaFactor / per100 * 100.0
                t.socEst = max(0, t.socEst - pct)
            } else {
                t.litersUsed += deltaKm * data.settings.fuelConsL100 / 100.0
            }
        }
        trip = t
    }

    func stopTrip() {
        guard let t = trip else { return }
        location.stop()
        trip = nil
        let end = Date()
        let hours = max(1.0 / 3600.0, end.timeIntervalSince(t.start) / 3600.0)
        data.trips.append(TripRecord(start: t.start, end: end, km: t.km, socStart: t.socStart, socEnd: t.socEst,
                                     avgKmh: t.km / hours, maxKmh: t.maxKmh))
        if t.km > 0.05 {
            data.settings.odo += (t.km * 10).rounded() / 10
            data.readings.append(SocReading(date: end, soc: (t.socEst * 10).rounded() / 10, mode: "Trajet",
                                            estimated: true, fromSoc: t.socStart))
        }
        data.fuelBurned += t.litersUsed
        hapticOK += 1
    }

    // MARK: Stationnement

    func parkHere() {
        guard let l = location.lastLocation else {
            location.requestOnce()
            hapticWarn += 1
            return
        }
        data.parking = ParkingSpot(lat: l.coordinate.latitude, lon: l.coordinate.longitude, date: Date())
        hapticOK += 1
    }

    // MARK: Entretien

    func markMaintDone(_ id: String, date: Date, km: Double) {
        guard let i = data.maint.firstIndex(where: { $0.id == id }) else { return }
        data.maint[i].done = true
        data.maint[i].lastDate = date
        data.maint[i].lastKm = km
        if km > data.settings.odo { data.settings.odo = km }
        hapticOK += 1
    }

    func resetMaint(_ id: String) {
        guard let i = data.maint.firstIndex(where: { $0.id == id }) else { return }
        data.maint[i].done = false
        data.maint[i].lastDate = nil
        data.maint[i].lastKm = 0
    }

    func addMaint(_ m: MaintItem) { data.maint.append(m); hapticOK += 1 }
    func deleteMaint(_ id: String) { data.maint.removeAll { $0.id == id } }

    // MARK: Alertes

    var alerts: [String] {
        var a: [String] = []
        if let s = socNow(), data.charge == nil, s < Double(data.settings.lowSocAlert) {
            a.append("Batterie basse : \(f0(s)) %")
        }
        if let k = fuelKm, k < 80 {
            a.append("Réserve carburant : ≈ \(f0(k)) km")
        }
        let over = data.maint.filter {
            Maintenance.status($0, odo: data.settings.odo, reg: data.settings.regDate).state == .overdue
        }
        if !over.isEmpty { a.append("\(over.count) entretien(s) en retard") }
        return a
    }
}
