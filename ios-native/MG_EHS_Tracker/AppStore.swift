import Foundation
import Combine
import CoreLocation

final class AppStore: ObservableObject {
    static let shared = AppStore()

    @Published var data: AppData { didSet { persist() } }
    @Published var trip: TripState? = nil
    /// Compteurs servant de déclencheurs aux retours haptiques.
    @Published var hapticOK = 0
    @Published var hapticWarn = 0
    @Published var parkingInProgress = false

    let location = LocationService()
    private let fileURL: URL
    var storeFileURL: URL { fileURL }
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("mg_ehs_tracker.json")
        data = AppStore.load(from: fileURL)
        seedChargeRefsIfNeeded()
        migrateRange50()
        migrateRange50b()
        // 1.39.1 : les anciens relevés (km saisis avec l'ancienne estimation de l'app) faussaient la courbe → on repart de la base proportionnelle.
        if data.calib.fitSince == nil { data.calib.fitSince = Date() }
        refreshRangeFit()
        DispatchQueue.main.async { [weak self] in self?.syncLiveActivity(); self?.refreshNotifications() }
        location.onLocation = { [weak self] loc, km in self?.handle(loc, deltaKm: km) }
        location.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
        SoundLibrary.install()
        NotificationService.shared.setup()
        NotificationService.shared.status { st in
            if st == .notDetermined { NotificationService.shared.requestAuthorization() }
        }
        location.$lastLocation.compactMap { $0 }
            .debounce(for: .seconds(3), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.autoSelectPlace() }
            .store(in: &bag)
        scheduleRefresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refreshPlace() }
    }
    private var refreshWork: DispatchWorkItem?
    private var fuelBusy = false
    private var fuelRetried = false
    private var lastDetected: PlaceKind? = nil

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

    private var persistQueued = false
    private let writeQueue = DispatchQueue(label: "mg.persist", qos: .utility)

    /// Les modifications d'une même action (relevé, trajet…) sont regroupées : un seul enregistrement, encodage et écriture hors du fil principal.
    private func persist() {
        guard !persistQueued else { return }
        persistQueued = true
        // Léger différé : l'interface réagit d'abord (bouton, animation), la sauvegarde suit.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.flushPersist() }
    }

    private var fitSig = ""

    /// Enregistre immédiatement (export, passage en arrière-plan).
    func flushPersist(wait: Bool = false) {
        persistQueued = false
        // 100 % de batterie = « Autonomie électrique à 100 % » (réglage, 50 km par défaut) : le calibrage ne le modifie plus.
        if data.calib.kRange != 1.0 { data.calib.kRange = 1.0; persistQueued = false }
        let sig = "\(data.readings.count)|\(data.readings.last?.date.timeIntervalSince1970 ?? 0)|\(data.settings.evKm100)|\(data.calib.fitSince?.timeIntervalSince1970 ?? 0)"
        if sig != fitSig { fitSig = sig; refreshRangeFit() }   // courbe apprise : recalculée seulement si les relevés changent
        let snapshot = data, url = fileURL
        let job = {
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            enc.outputFormatting = [.sortedKeys]
            if let raw = try? enc.encode(snapshot) { try? raw.write(to: url, options: .atomic) }
        }
        if wait { writeQueue.sync(execute: job) } else { writeQueue.async(execute: job) }
        scheduleRefresh()
        publishWidget()
        BackupService.shared.dataChanged()
    }

    /// Reprogramme les notifications d'entretien (regroupé : au plus une fois toutes les 2 s).
    /// Recalcule la courbe d'autonomie apprise à partir des relevés.
    func refreshRangeFit() {
        BatteryEstimator.rangeFit = BatteryEstimator.fitRange(data.readings, evKm100: data.settings.evKm100, since: data.calib.fitSince)
    }

    private func scheduleRefresh() {
        refreshWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.refreshNotifications() }
        refreshWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
    }

    func exportURL() -> URL? {
        flushPersist(wait: true)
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
                            efficiency: BatteryEstimator.modelEff, kCharge: smartK(kw: p).k)
    }

    /// Algorithme intelligent : vitesse de charge apprise sur les charges de référence (mesurées, ou annoncées par la voiture).
    /// Une référence sur la même prise (±0,35 kW) prime ; à défaut, les autres sont converties avec un modèle de pertes fixes.
    /// `using` : liste de références à la place de celles enregistrées (aperçu d'une correction).
    func smartK(kw: Double, using: [ChargeRef]? = nil) -> (k: Double, count: Int, exact: Int) {
        let refs = (using ?? data.calib.refs ?? []).sorted { $0.date < $1.date }.suffix(10)
        let usable = data.settings.usableKWh
        var same: [(k: Double, w: Double, kw: Double)] = []
        var other: [(k: Double, w: Double, kw: Double)] = []
        for r in refs where r.minutes > 0 && r.s1 > r.s0 {
            let p = ChargeParams(usableKWh: usable, powerKW: r.kw, efficiency: BatteryEstimator.modelEff, kCharge: 1)
            let m = BatteryEstimator.minutes(from: r.s0, to: r.s1, p)
            if m <= 0 { continue }
            let q = (k: m / r.minutes, w: (r.s1 - r.s0) * (r.source == "voiture" ? 0.5 : 1.0), kw: r.kw)
            if abs(r.kw - kw) <= 0.35 { same.append(q) } else { other.append(q) }
        }
        var pool = same
        var conv = false
        if pool.isEmpty { pool = other; conv = true }
        if pool.isEmpty { return (data.calib.kCharge, 0, 0) }
        var s = 0.0, w = 0.0
        for q in pool {
            let k = q.k * (conv ? BatteryEstimator.lossFactor(kw) / BatteryEstimator.lossFactor(q.kw) : 1)
            s += k * q.w
            w += q.w
        }
        return (w > 0 ? min(3, max(0.4, s / w)) : 1, refs.count, same.count)
    }

    /// Temps de charge de `a` à `b` % pour une puissance donnée (modèle calibré).
    func chargeMinutes(from a: Double, to b: Double, kw: Double? = nil) -> Double {
        BatteryEstimator.minutes(from: a, to: b, chargeParams(kw: kw))
    }

    /// Ajoute une charge de référence (l'algorithme intelligent l'utilise aussitôt).
    func addChargeRef(_ r: ChargeRef) {
        data.calib.refs = merge(r, into: data.calib.refs ?? [])
    }

    /// Un nouveau temps annoncé remplace celui saisi dans les 6 dernières heures sur la même prise
    /// (faute de frappe, ou deuxième lecture pendant la même charge) ; une mesure en double est ignorée.
    private func merge(_ r: ChargeRef, into list: [ChargeRef]) -> [ChargeRef] {
        var refs = list
        if r.source == "voiture" {
            refs.removeAll { $0.source == "voiture" && abs($0.kw - r.kw) < 0.05 && abs($0.date.timeIntervalSince(r.date)) < 6 * 3600 }
        } else if refs.contains(where: { abs($0.date.timeIntervalSince(r.date)) < 120 && abs($0.kw - r.kw) < 0.05 && r.source == $0.source }) { return refs }
        refs.append(r)
        return Array(refs.sorted { $0.date < $1.date }.suffix(16))
    }

    func deleteChargeRef(_ id: UUID) {
        data.calib.refs?.removeAll { $0.id == id }
    }

    /// Premier lancement de l'algorithme intelligent : charges réelles déjà mesurées sur ta MG + temps annoncé par la voiture.
    private func seedChargeRefsIfNeeded() {
        guard data.calib.refs == nil else { return }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        var refs: [ChargeRef] = []
        func add(_ a: String, _ b: String, _ s0: Double, _ s1: Double, _ kw: Double) {
            guard let d0 = f.date(from: a), let d1 = f.date(from: b) else { return }
            refs.append(ChargeRef(date: d0, kw: kw, s0: s0, s1: s1, minutes: d1.timeIntervalSince(d0) / 60, source: "mesure"))
        }
        add("2026-12-02T13:05", "2026-12-02T15:24", 49, 100, 3.7)
        add("2026-12-05T17:44", "2026-12-05T19:32", 67, 100, 2.3)
        // Temps annoncé par la voiture à la maison : 59 % → 100 % en 2 h 45 (prise domestique 10 A).
        let s = data.settings
        let home = s.homePreset
        let homeKW = BatteryEstimator.plugPowerKW(plug: home.plug, amps: home.domesticAmps, greenUp: home.cableGreenUp,
                                                  stationKW: home.stationKW, vehicleMax: s.vehicleAcMaxKW)
        refs.append(ChargeRef(date: Date(), kw: homeKW, s0: 59, s1: 100, minutes: 165, source: "voiture"))
        data.calib.refs = refs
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
                                                kRange: data.calib.kRange,
                                                dynamicFactor: BatteryEstimator.effectiveFactor(trip?.emaFactor ?? 1.0, kDyn: data.calib.kDyn))
    }

    /// Litres restants : dernier relevé carburant ou dernier plein, comme dans la web app.
    var fuelLiters: Double? {
        guard let l = fuelStartLiters else { return nil }
        return max(0, l - data.fuelBurned - (trip?.litersUsed ?? 0))
    }

    /// Consommation thermique mesurée (L/km) sur les trajets suivis ; à défaut, la valeur théorique.
    var fuelRatePerKm: Double {
        let cons = data.settings.fuelConsL100 / 100.0
        let km = data.trips.reduce(0) { $0 + $1.km }
        let l = data.trips.reduce(0) { $0 + ($1.fuelL ?? 0) }
        guard km >= 30 else { return cons }
        return max(0, l / km)
    }

    /// Litres au point de départ (dernier relevé carburant, ou plein moins les km non suivis), avant les trajets suivis.
    var fuelStartLiters: Double? {
        let s = data.settings
        let cons = s.fuelConsL100
        let manual = data.readings.filter { $0.fuelKm != nil }.max(by: { $0.date < $1.date })
        let fill = data.fills.filter { $0.full }.max(by: { $0.odo < $1.odo })
        if let m = manual, fill == nil || m.date >= (fill?.date ?? .distantPast) {
            let km = min(m.fuelKm ?? 0, s.tankL / cons * 100)
            return min(s.tankL, km * cons / 100)
        }
        if let f = fill {
            // km faits depuis le plein : ceux des trajets suivis sont déjà comptés dans fuelBurned,
            // les autres sont estimés avec la consommation réellement mesurée.
            let tracked = data.trips.filter { $0.start >= f.date }.reduce(0) { $0 + $1.km }
            let untracked = max(0, (s.odo - f.odo) - tracked)
            return min(s.tankL, max(0, s.tankL - untracked * fuelRatePerKm))
        }
        return nil
    }

    var fuelKm: Double? {
        guard let l = fuelLiters else { return nil }
        return l / data.settings.fuelConsL100 * 100
    }

    /// Autonomie combinée (électrique + essence) selon le mode de conduite.
    var combinedKm: Double? {
        guard let s = socNow() else { return nil }
        let kmh = trip.map { $0.emaKmh > 0 ? $0.emaKmh : location.speedKmh } ?? 0
        return HybridModel.combinedRangeKm(mode: data.settings.driveMode, soc: s, liters: fuelLiters,
                                           evKm100: data.settings.evKm100, kRange: data.calib.kRange,
                                           kFuel: data.calib.kFuel ?? 1.0, kmh: kmh,
                                           evFactor: trip?.emaFactor ?? 1.0, fuelConsL100: data.settings.fuelConsL100,
                                           kHyb: data.calib.kHyb ?? 1.0, kDyn: data.calib.kDyn)
    }

    var maxFuelKm: Double { data.settings.tankL / data.settings.fuelConsL100 * 100 }

    // MARK: Charge

    /// Branche : choisit d'abord le lieu de charge par GPS (domicile / travail / autre), puis démarre.
    /// Démarrage immédiat. Si la position n'est pas récente, la charge démarre quand même tout de suite
    /// et le lieu est précisé dès que le GPS répond (voir `refineChargePlace`).
    func startCharge() {
        guard data.charge == nil else { return }
        if data.settings.autoPlace, location.isAuthorized, hasSavedPlaces {
            if freshLocation() { autoSelectPlace(force: true) }
            else { pendingPlaceRefine = true; location.requestOnce() }
        }
        beginCharge()
    }

    private var pendingPlaceRefine = false

    /// Lieu précisé en cours de charge : mise à jour du lieu, de la puissance et de la fin de charge prévue.
    private func refineChargePlace(_ kind: PlaceKind) {
        pendingPlaceRefine = false
        guard var c = data.charge, c.place != kind.label else { return }
        selectPlace(kind, manual: false)
        let kw = plugKW
        let cp = chargeParams(kw: kw)
        c.place = kind.label; c.powerKW = kw; c.efficiency = cp.efficiency; c.kCharge = cp.kCharge
        data.charge = c
        scheduleChargeDone(from: socNow() ?? c.soc0, kw: kw)
        syncLiveActivity()
    }

    private func beginCharge() {
        guard data.charge == nil else { return }
        let soc0 = socNow() ?? 0
        let kw = plugKW
        let cp = chargeParams(kw: kw)
        data.charge = ChargeSession(start: Date(), soc0: soc0, powerKW: kw,
                                    efficiency: cp.efficiency, kCharge: cp.kCharge,
                                    place: data.settings.place.label)
        scheduleChargeDone(from: soc0, kw: kw)
        syncLiveActivity()
        hapticOK += 1
    }

    /// Correction unique : 100 % de batterie = 50 km d'autonomie électrique (réglage et coefficient remis à neuf).
    /// 1.24.1 : 100 % = 50 km exactement (le calibrage avait fait dériver l'autonomie à 54 km).
    private func migrateRange50b() {
        let key = "mg_migr_range50b"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        data.settings.evKm100 = 50
        data.calib.kRange = 1.0
        persist()
    }

    private func migrateRange50() {
        let key = "mg_migr_range50"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        data.settings.evKm100 = 50
        data.calib.kRange = 1.0
        persist()
    }

    func setDriveMode(_ m: DriveMode) {
        guard data.settings.driveMode != m else { return }
        data.settings.driveMode = m
        hapticOK += 1
    }

    /// Publie l'état courant pour le widget (écran d'accueil, verrouillé, CarPlay).
    func publishWidget(force: Bool = false) {
        guard let soc = socNow() else { return }
        var end: Date? = nil
        if let c = data.charge {
            let p = ChargeParams(usableKWh: data.settings.usableKWh, powerKW: c.powerKW, efficiency: c.efficiency, kCharge: c.kCharge)
            end = c.start.addingTimeInterval(BatteryEstimator.minutes(from: c.soc0, to: 100, p) * 60)
        }
        // Prochain entretien : le plus urgent (retard, sinon le plus proche en km).
        let sets = data.settings
        let sts = data.maint.map { ($0, Maintenance.status($0, odo: sets.odo, reg: sets.regDate)) }
        let next = sts.filter { $0.1.state != .unknown }.min { a, b in
            (a.1.remKm ?? 1e9) < (b.1.remKm ?? 1e9)
        }
        var mTitle: String? = nil, mDetail: String? = nil, urgent = false
        if let (m, st) = next {
            mTitle = m.name
            urgent = st.state == .overdue || st.state == .soon
            var parts: [String] = []
            if let r = st.remKm { parts.append(r < 0 ? "en retard de \(Int(-r)) km" : "dans \(Int(r)) km") }
            if let d = st.remDays, d < 400 { parts.append(d < 0 ? "échéance dépassée" : "\(d) j") }
            mDetail = parts.joined(separator: " · ")
        }
        WidgetBridge.publish(WidgetSnapshot(soc: soc, evKm: electricKm() ?? 0, fuelKm: fuelKm ?? 0,
                                            charging: data.charge != nil, chargeEnd: end, updated: Date(),
                                            tripActive: trip != nil, fuelLiters: fuelLiters, odo: sets.odo,
                                            parkAddress: data.parking?.address, parkDate: data.parking?.date,
                                            maintTitle: mTitle, maintDetail: mDetail, maintUrgent: urgent), force: force)
    }

    /// Rafraîchit tout à l'ouverture de l'app : fin de charge passée, activités en direct, affichages.
    func refreshNow() {
        tick()
        syncLiveActivity()
        syncDriveActivity(force: true)
        publishWidget(force: true)
    }

    /// Met à jour l'activité en direct (écran verrouillé, Dynamic Island, tableau de bord CarPlay).
    func syncLiveActivity() {
        guard let c = data.charge else { ChargeLive.sync(session: nil, end: nil); return }
        let p = ChargeParams(usableKWh: data.settings.usableKWh, powerKW: c.powerKW, efficiency: c.efficiency, kCharge: c.kCharge)
        let left = BatteryEstimator.minutes(from: c.soc0, to: 100, p)
        ChargeLive.sync(session: c, end: c.start.addingTimeInterval(left * 60), soc: socNow() ?? c.soc0)
    }

    private func scheduleChargeDone(from soc: Double, kw: Double) {
        NotificationService.shared.cancel(ids: ["charge-done"])
        guard data.settings.notifCharge, soc < 99.5 else { return }
        let left = BatteryEstimator.minutes(from: soc, to: 100, chargeParams(kw: kw))
        NotificationService.shared.schedule(id: "charge-done", title: "Recharge terminée",
                                            body: "La batterie de ta MG est pleine (100 %).",
                                            at: Date().addingTimeInterval(left * 60),
                                            sound: data.settings.soundCharge)
    }

    /// Corrige le niveau pendant une charge : la charge continue depuis le niveau réel, et la durée écoulée
    /// devient une référence pour l'algorithme intelligent (temps restant et heure de fin recalculés).
    /// `announced` : minutes annoncées par la voiture jusqu'à 100 %. `measured` : le niveau a vraiment été lu dans la voiture.
    func correctCharge(soc: Double, announced: Double? = nil, measured: Bool = true) {
        guard let c = data.charge else { return }
        let now = Date()
        data.calib.refs = refsAfterCorrection(soc: soc, announced: announced, measured: measured)
        let cp = chargeParams(kw: c.powerKW)
        data.charge = ChargeSession(start: now, soc0: soc, powerKW: c.powerKW, efficiency: cp.efficiency,
                                    kCharge: cp.kCharge, place: c.place)
        scheduleChargeDone(from: soc, kw: c.powerKW)
        syncLiveActivity()
        hapticOK += 1
    }

    /// Références telles qu'elles seront après la correction (sert aussi à l'aperçu).
    private func refsAfterCorrection(soc: Double, announced: Double?, measured: Bool) -> [ChargeRef] {
        var refs = data.calib.refs ?? []
        guard let c = data.charge else { return refs }
        let now = Date()
        let mins = now.timeIntervalSince(c.start) / 60
        if measured && mins >= 10 && mins <= 1440 && soc - c.soc0 >= 8 {
            refs = merge(ChargeRef(date: c.start, kw: c.powerKW, s0: c.soc0, s1: soc, minutes: mins, source: "mesure"), into: refs)
        }
        if let a = announced, a >= 10, soc < 97 {
            refs = merge(ChargeRef(date: now, kw: c.powerKW, s0: soc, s1: 100, minutes: a, source: "voiture"), into: refs)
        }
        return refs
    }

    /// Temps restant jusqu'à 100 % si cette correction était validée.
    func minutesAfterCorrection(soc: Double, announced: Double?, measured: Bool) -> Double {
        let kw = data.charge?.powerKW ?? plugKW
        let k = smartK(kw: kw, using: refsAfterCorrection(soc: soc, announced: announced, measured: measured)).k
        return BatteryEstimator.minutes(from: soc, to: 100, ChargeParams(usableKWh: data.settings.usableKWh, powerKW: kw,
                                                                         efficiency: BatteryEstimator.modelEff, kCharge: k))
    }

    func stopCharge() {
        guard let c = data.charge else { return }
        let end = socNow() ?? c.soc0
        // Si la charge s'est terminée app fermée, on date la fin à l'heure réelle de fin estimée (pas à l'ouverture).
        let pp = ChargeParams(usableKWh: data.settings.usableKWh, powerKW: c.powerKW, efficiency: c.efficiency, kCharge: c.kCharge)
        let estEnd = c.start.addingTimeInterval(BatteryEstimator.minutes(from: c.soc0, to: 100, pp) * 60)
        let endDate = end >= 99.95 ? min(Date(), max(c.start, estEnd)) : Date()
        data.charge = nil
        NotificationService.shared.cancel(ids: ["charge-done"])
        syncLiveActivity()
        if end - c.soc0 >= 1 {
            let p = ChargeParams(usableKWh: data.settings.usableKWh, powerKW: c.powerKW, efficiency: c.efficiency, kCharge: c.kCharge)
            let kwh = BatteryEstimator.gridKWh(from: c.soc0, to: end, p)
            data.chargeLog.append(ChargeLogEntry(start: c.start, end: endDate, soc0: c.soc0, soc1: end, kWh: kwh,
                                                 cost: kwh * data.settings.elecPrice, kw: c.powerKW, place: c.place))
        }
        data.readings.append(SocReading(date: endDate, soc: (end * 10).rounded() / 10, mode: "Recharge",
                                        estimated: true, fromSoc: c.soc0))
        hapticOK += 1
        checkAlerts()
    }

    private func tick() {
        if let s = socNow(), data.charge != nil, s >= 99.95 {
            stopCharge()
        }
        if data.charge != nil, Date().timeIntervalSince(lastLiveSync) >= 60 {
            lastLiveSync = Date()
            syncLiveActivity()   // garde le % affiché sur l'écran verrouillé / Dynamic Island à jour
        }
        publishWidget()
        objectWillChange.send()
    }
    private var lastLiveSync = Date.distantPast

    // MARK: Relevés et calibrage

    /// Enregistre un relevé manuel et ajuste doucement les coefficients personnels.
    func addReading(soc: Double, rangeKm: Double?, fuelKm: Double?, mode: String) {
        var cal = data.calib
        var pendingRef: ChargeRef? = nil
        var learned = false
        // 1. Autonomie constatée au tableau de bord vs estimation (relevés de batterie uniquement).
        if mode == "Relevé", let r = rangeKm, r > 0, soc > 5 {
            let est = BatteryEstimator.electricRangeKm(soc: soc, evKm100: data.settings.evKm100, kRange: cal.kRange)
            if est > 1 {
                cal.addResidual(abs(r / est - 1))
                cal.kRange = BatteryEstimator.adjust(cal.kRange, ratio: r / est, lower: 0.7, upper: 1.3)
                learned = true
            }
        }
        // Correction après un trajet ou une charge estimés (même si une autonomie est aussi saisie).
        if mode == "Relevé", let last = latestReading, last.estimated, let from = last.fromSoc {
            if last.mode == "Trajet" {
                let estDrop = from - last.soc
                let obsDrop = from - soc
                // Correction après s'être garé : on compare la baisse estimée à la baisse réellement constatée.
                if estDrop >= 2 {
                    let obs = max(0.3, obsDrop)
                    cal.addResidual(abs(estDrop / obs - 1))
                    if data.settings.driveMode == .hybrid {
                        cal.kHyb = BatteryEstimator.adjust(cal.kHyb ?? 1.0, ratio: obs / estDrop, lower: 0.4, upper: 2.5)
                    } else {
                        cal.kDrain = BatteryEstimator.adjust(cal.kDrain ?? 1.0, ratio: obs / estDrop, alpha: cal.samples < 3 ? 0.9 : 0.5, lower: 0.4, upper: 2.0)
                    }
                    learned = true
                }
            } else if last.mode == "Recharge" {
                let estGain = last.soc - from
                let obsGain = soc - from
                if estGain >= 10 && obsGain > 1 && soc < 99.5 {
                    cal.addResidual(abs(obsGain / estGain - 1))
                    learned = true
                    // Charge réelle : durée chronométrée + niveau constaté → référence pour l'algorithme intelligent.
                    if let e = data.chargeLog.last(where: { abs($0.soc0 - from) < 0.6 }), obsGain >= 8 {
                        let mins = e.end.timeIntervalSince(e.start) / 60
                        if mins >= 10 && mins <= 1440 {
                            pendingRef = ChargeRef(date: e.start, kw: e.kw, s0: from, s1: soc, minutes: mins, source: "mesure")
                        }
                    }
                }
            }
        }
        // 2. Relevé carburant : compare les litres brûlés estimés et constatés depuis le dernier repère.
        if let fk = fuelKm, let start = fuelStartLiters, let est = fuelLiters {
            let cons = data.settings.fuelConsL100
            let obsL = min(data.settings.tankL, fk * cons / 100)
            let estBurn = start - est
            let obsBurn = start - obsL
            if estBurn >= 3 && obsBurn > 0.3 {
                cal.kFuel = BatteryEstimator.adjust(cal.kFuel ?? 1.0, ratio: obsBurn / estBurn, lower: 0.6, upper: 1.6)
                cal.samples += 1
            }
        }
        // Correction manuelle PENDANT un trajet : on compare au niveau estimé par le modèle (hybride ou EV), on calibre,
        // puis on recale immédiatement le trajet sur la valeur saisie (autonomie, répartition et activité en direct suivent).
        if var t = trip, mode != "Relevé carburant" {
            let base = t.socCal ?? t.socStart
            let estDrop = base - t.socEst, obsDrop = base - soc
            if estDrop >= 2 {
                let obs = max(0.3, obsDrop)
                cal.addResidual(abs(estDrop / obs - 1))
                if data.settings.driveMode == .hybrid && t.socEst > HybridModel.bmsPct {
                    cal.kHyb = BatteryEstimator.adjust(cal.kHyb ?? 1.0, ratio: obs / estDrop, alpha: 0.5, lower: 0.4, upper: 2.5)
                } else {
                    cal.kDrain = BatteryEstimator.adjust(cal.kDrain ?? 1.0, ratio: obs / estDrop, alpha: cal.samples < 3 ? 0.9 : 0.5, lower: 0.4, upper: 2.0)
                }
                learned = true
            }
            // Autonomie lue au tableau de bord en roulant : on en déduit le poids de la vitesse (kDyn).
            if let r = rangeKm, r > 1, soc > HybridModel.bmsPct + 2, t.emaFactor > 1.05 {
                let base = BatteryEstimator.electricRangeKm(soc: soc, evKm100: data.settings.evKm100, kRange: cal.kRange)
                let implied = (base / r - 1.0) / (t.emaFactor - 1.0)
                let prev = cal.kDyn ?? 1.0
                let w = cal.kDyn == nil ? 0.9 : (cal.samples < 3 ? 0.7 : 0.5)
                cal.kDyn = min(1.5, max(0.0, prev * (1 - w) + implied * w))
                learned = true
            }
            t.socEst = soc
            t.socCal = soc
            trip = t
        }
        if fuelKm != nil, var t = trip { t.litersUsed = 0; trip = t }   // nouveau repère carburant : on repart de la valeur saisie
        if learned { cal.samples += 1 }
        data.calib = cal
        if let r = pendingRef { addChargeRef(r); pendingRef = nil }
        data.readings.append(SocReading(date: Date(), soc: soc, mode: mode, rangeKm: rangeKm, fuelKm: fuelKm,
                                        atRest: trip == nil && data.charge == nil))
        if fuelKm != nil { data.fuelBurned = 0 }
        if data.charge != nil {
            data.charge = nil
            NotificationService.shared.cancel(ids: ["charge-done"])
            syncLiveActivity()
        }
        hapticOK += 1
        checkAlerts()
        syncDriveActivity(force: true)   // autonomie, répartition et activité en direct suivent la correction
        publishWidget(force: true)
    }

    func deleteReading(_ id: UUID) { data.readings.removeAll { $0.id == id } }

    /// Remet à zéro tout ce qui concerne le mode électrique (autonomie, charge, charges de référence) ; garde l'apprentissage hybride.
    func resetEVCalibration() {
        var c = Calibration()
        c.kFuel = data.calib.kFuel
        c.kHyb = data.calib.kHyb
        c.fitSince = Date()   // la courbe d'autonomie repart de zéro (les relevés restent dans l'historique)
        data.calib = c
    }
    /// Remet à zéro l'apprentissage hybride / carburant ; garde le calibrage électrique.
    func resetHybridCalibration() {
        data.calib.kFuel = nil
        data.calib.kHyb = nil
    }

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
        hapticOK += 1
        // L'interface se met à jour d'abord ; le GPS et l'activité en direct démarrent juste après.
        DispatchQueue.main.async { [weak self] in
            self?.location.start()
            self?.syncDriveActivity(force: true)
        }
    }

    /// Activité en direct du trajet : autonomie selon la vitesse (verrouillage, Dynamic Island, CarPlay).
    func syncDriveActivity(force: Bool = false) {
        guard let t = trip else { DriveLive.sync(nil); return }
        let ev = data.settings.evKm100, k = data.calib.kRange
        let kmh = location.speedKmh
        let nowFactor = kmh >= 3 ? BatteryEstimator.speedFactor(kmh) : t.emaFactor
        let st = DriveAttributes.ContentState(
            kmh: kmh, soc: t.socEst,
            rangeKm: BatteryEstimator.electricRangeKm(soc: t.socEst, evKm100: ev, kRange: k, dynamicFactor: BatteryEstimator.effectiveFactor(t.emaFactor, kDyn: data.calib.kDyn)),
            rangeNowKm: BatteryEstimator.electricRangeKm(soc: t.socEst, evKm100: ev, kRange: k, dynamicFactor: BatteryEstimator.effectiveFactor(nowFactor, kDyn: data.calib.kDyn)),
            factor: t.emaFactor, km: t.km)
        DriveLive.sync(st, force: force)
    }

    private func handle(_ loc: CLLocation, deltaKm: Double) {
        drive(km: deltaKm, kmh: max(0, loc.speed) * 3.6)
    }

    private func drive(km deltaKm: Double, kmh: Double) {
        guard var t = trip else { return }
        if kmh >= 3 {
            t.emaFactor = BatteryEstimator.ema(previous: t.emaFactor, new: BatteryEstimator.speedFactor(kmh))
            // Lissage EMA de la vitesse : pas d'effet « yoyo » entre les paliers ville / route / autoroute.
            t.emaKmh = t.emaKmh == 0 ? kmh : BatteryEstimator.ema(previous: t.emaKmh, new: kmh, alpha: 0.2)
        }
        t.maxKmh = max(t.maxKmh, kmh)
        if deltaKm > 0 {
            t.km += deltaKm
            t.bins[DriveAnalysis.binIndex(kmh)] += deltaKm
            // Modèle hybride : consommations selon le mode, le niveau de batterie et la vitesse lissée.
            let v = t.emaKmh > 0 ? t.emaKmh : kmh
            let r = HybridModel.rates(mode: data.settings.driveMode, soc: t.socEst, kmh: v, evFactor: t.emaFactor, kHyb: data.calib.kHyb ?? 1.0)
            t.liveKWh100 = r.kWh100; t.liveL100 = r.l100; t.liveElecShare = r.elecShare
            if r.kWh100 > 0 {
                let kmPerPct = data.settings.evKm100 * data.calib.kRange / 100.0
                let kWhPerPct = max(0.001, HybridModel.evRefKWh100 / 100.0 * kmPerPct)
                let pct = r.kWh100 * deltaKm / 100.0 / kWhPerPct * (data.settings.driveMode == .ev ? (data.calib.kDrain ?? 1.0) : 1.0)
                t.socEst = max(HybridModel.bmsPct, t.socEst - pct)
            }
            if r.l100 > 0 {
                t.litersUsed += r.l100 * deltaKm / 100.0 * (data.calib.kFuel ?? 1.0)
            }
        }
        trip = t
        syncDriveActivity()
        if deltaKm > 0 { checkAlerts() }
    }

    func stopTrip() {
        guard trip != nil else { return }
        let last = location.lastLocation
        location.stop()
        closeTrip(end: Date(), auto: AutoTripTracker.shared.driving)
        AutoTripTracker.shared.tripClosed(at: last)
    }

    private func closeTrip(end: Date, auto: Bool) {
        guard let t = trip else { return }
        trip = nil
        location.speedKmh = 0
        DriveLive.sync(nil)
        let hours = max(1.0 / 3600.0, end.timeIntervalSince(t.start) / 3600.0)
        data.trips.append(TripRecord(start: t.start, end: end, km: t.km, socStart: t.socStart, socEnd: t.socEst,
                                     avgKmh: t.km / hours, maxKmh: t.maxKmh, bins: t.bins, fuelL: t.litersUsed, auto: auto ? true : nil))
        if t.km > 0.05 {
            data.settings.odo += (t.km * 10).rounded() / 10
            data.readings.append(SocReading(date: end, soc: (t.socEst * 10).rounded() / 10, mode: "Trajet",
                                            estimated: true, fromSoc: t.socStart))
        }
        data.fuelBurned += t.litersUsed
        hapticOK += 1
        checkAlerts()
        refreshNotifications()      // la prévision des jours suivants change
    }

    // MARK: Trajets détectés automatiquement (AutoTripTracker gère le GPS)

    func beginAutoTrip(start: Date, km: Double) {
        guard trip == nil else { return }
        if data.charge != nil { stopCharge() }      // la voiture roule : elle n'est plus branchée
        let s = socNow() ?? 0
        trip = TripState(start: start, socStart: s, socEst: s)
        if km > 0 { drive(km: km, kmh: 35) }
        syncDriveActivity(force: true)
    }

    func ingestAuto(_ loc: CLLocation, km: Double) {
        location.speedKmh = max(0, loc.speed) * 3.6
        handle(loc, deltaKm: km)
    }

    /// Un déplacement de moins de 300 m (parking, erreur GPS) n'est pas enregistré.
    func finishAutoTrip(end: Date, at loc: CLLocation?) {
        guard let t = trip else { return }
        if t.km < 0.3 { trip = nil; location.speedKmh = 0; DriveLive.sync(nil); return }
        closeTrip(end: max(end, t.start.addingTimeInterval(30)), auto: true)
        if let l = loc {
            data.parking = ParkingSpot(lat: l.coordinate.latitude, lon: l.coordinate.longitude, date: end,
                                       accuracy: l.horizontalAccuracy, address: nil)
        }
    }

    // MARK: Stationnement

    func parkHere() { park() }

    /// Termine le trajet en cours, relève une position GPS fraîche et précise, puis met à jour l'emplacement de la voiture.
    func park() {
        if trip != nil { stopTrip() }
        if parkingInProgress { return }
        parkingInProgress = true
        location.freshFix { [weak self] loc in
            guard let self = self else { return }
            self.parkingInProgress = false
            guard let l = loc else {
                if !self.location.isAuthorized { self.location.requestAuthorization() }
                self.hapticWarn += 1
                return
            }
            let spot = ParkingSpot(lat: l.coordinate.latitude, lon: l.coordinate.longitude, date: Date(),
                                   accuracy: l.horizontalAccuracy >= 0 ? l.horizontalAccuracy : nil, address: nil)
            self.data.parking = spot
            self.hapticOK += 1
            CLGeocoder().reverseGeocodeLocation(l) { marks, _ in
                guard let p = marks?.first else { return }
                let parts = [p.subThoroughfare, p.thoroughfare, p.locality].compactMap { $0 }
                let addr = parts.joined(separator: " ")
                DispatchQueue.main.async {
                    if !addr.isEmpty, self.data.parking?.date == spot.date { self.data.parking?.address = addr }
                }
            }
        }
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

    // MARK: Lieux de charge

    var hasSavedPlaces: Bool {
        let s = data.settings
        return (s.homeLat != nil && s.homeLon != nil) || (s.workLat != nil && s.workLon != nil)
    }

    func savedPlace(_ k: PlaceKind) -> CLLocation? {
        let s = data.settings
        switch k {
        case .home: if let la = s.homeLat, let lo = s.homeLon { return CLLocation(latitude: la, longitude: lo) }
        case .work: if let la = s.workLat, let lo = s.workLon { return CLLocation(latitude: la, longitude: lo) }
        case .other: break
        }
        return nil
    }

    private func freshLocation() -> Bool {
        guard let l = location.lastLocation else { return false }
        return abs(l.timestamp.timeIntervalSinceNow) < 120 && l.horizontalAccuracy >= 0 && l.horizontalAccuracy < 100
    }

    /// Lieu correspondant à une position : domicile ou travail si on est dans le rayon, sinon « Autre ».
    func detectPlace(at loc: CLLocation) -> PlaceKind? {
        guard hasSavedPlaces else { return nil }
        let r = max(data.settings.placeRadius, loc.horizontalAccuracy)
        var best: (PlaceKind, Double)? = nil
        for k in [PlaceKind.home, .work] {
            guard let p = savedPlace(k) else { continue }
            let d = loc.distance(from: p)
            if d <= r, best == nil || d < best!.1 { best = (k, d) }
        }
        return best?.0 ?? .other
    }

    /// Enregistre la position actuelle comme domicile ou travail.
    func saveCurrentPlace(_ k: PlaceKind) {
        guard k != .other else { return }
        guard let l = location.lastLocation, l.horizontalAccuracy >= 0, l.horizontalAccuracy < 100,
              abs(l.timestamp.timeIntervalSinceNow) < 300 else {
            location.requestOnce()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self, let l2 = self.location.lastLocation, l2.horizontalAccuracy >= 0, l2.horizontalAccuracy < 150 else { return }
                self.storePlace(k, l2)
            }
            return
        }
        storePlace(k, l)
    }

    private func storePlace(_ k: PlaceKind, _ l: CLLocation) {
        if k == .home { data.settings.homeLat = l.coordinate.latitude; data.settings.homeLon = l.coordinate.longitude }
        if k == .work { data.settings.workLat = l.coordinate.latitude; data.settings.workLon = l.coordinate.longitude }
        lastDetected = detectPlace(at: l)
        hapticOK += 1
    }

    /// Choisit automatiquement le lieu de charge d'après la position (hors charge en cours).
    /// Sans `force`, ne change que lorsque la zone détectée change, pour respecter un choix manuel.
    func autoSelectPlace(force: Bool = false) {
        if data.charge != nil {
            if pendingPlaceRefine, freshLocation(), let l = location.lastLocation, let kind = detectPlace(at: l) { refineChargePlace(kind) }
            return
        }
        guard data.settings.autoPlace, freshLocation(), let l = location.lastLocation,
              let kind = detectPlace(at: l) else { return }
        defer { lastDetected = kind }
        if !force && kind == lastDetected { return }
        if data.settings.place != kind { selectPlace(kind, manual: false) }
    }

    /// Demande une position et applique la détection (ouverture de l'onglet Batterie, lancement).
    func refreshPlace() {
        guard data.settings.autoPlace, location.isAuthorized, hasSavedPlaces else { return }
        location.requestOnce()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.autoSelectPlace() }
    }

    func selectPlace(_ p: PlaceKind, manual: Bool = true) {
        // Premier choix manuel de Domicile / Travail sur place : on mémorise la position pour la détection automatique.
        if manual, data.settings.autoPlace, p != .other, savedPlace(p) == nil, freshLocation(), let l = location.lastLocation {
            storePlace(p, l)
        }
        data.settings.place = p
        let preset: PlugPreset?
        switch p {
        case .home: preset = data.settings.homePreset
        case .work: preset = data.settings.workPreset
        case .other: preset = nil
        }
        if let pr = preset {
            data.settings.plug = pr.plug
            data.settings.domesticAmps = pr.domesticAmps
            data.settings.cableGreenUp = pr.cableGreenUp
            data.settings.stationKW = pr.stationKW
        }
        hapticOK += 1
    }

    /// Mémorise la source de charge choisie pour le lieu courant (Domicile / Travail).
    func syncPreset() {
        let s = data.settings
        let pr = PlugPreset(plug: s.plug, domesticAmps: s.domesticAmps, cableGreenUp: s.cableGreenUp, stationKW: s.stationKW)
        if s.place == .home { data.settings.homePreset = pr }
        if s.place == .work { data.settings.workPreset = pr }
    }

    // MARK: Prix des carburants

    func setFuelKind(_ k: FuelKind) {
        guard data.settings.fuelKind != k else { return }
        data.settings.fuelKind = k
        data.fuelPrices.stations = []
        data.fuelPrices.median = nil
        data.fuelPrices.cheapest = nil
        data.fuelPrices.error = nil
        refreshFuelPrices(force: true)
    }

    func refreshFuelPrices(force: Bool = false, completion: (() -> Void)? = nil) {
        let s = data.settings
        if !force, let t = data.fuelPrices.updatedAt, Date().timeIntervalSince(t) < 600, !data.fuelPrices.stations.isEmpty {
            completion?()
            return
        }
        guard !fuelBusy else { completion?(); return }
        let coord = location.lastLocation?.coordinate
        let cp = s.fuelByPostcode ? s.fuelPostcode.trimmingCharacters(in: .whitespaces) : nil
        if cp == nil || cp?.isEmpty == true, coord == nil {
            location.requestOnce()
            if !fuelRetried {
                fuelRetried = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    self?.fuelRetried = false
                    self?.refreshFuelPrices(force: force, completion: completion)
                }
            } else {
                data.fuelPrices.error = FuelPriceService.FuelError.noLocation.errorDescription
                completion?()
            }
            return
        }
        fuelBusy = true
        let kind = s.fuelKind
        FuelPriceService.fetch(fuel: kind, coordinate: coord, postcode: cp, radiusKm: s.fuelRadiusKm) { [weak self] result in
            guard let self = self else { return }
            self.fuelBusy = false
            guard self.data.settings.fuelKind == kind else { completion?(); return }
            switch result {
            case .failure(let e):
                self.data.fuelPrices.error = e.errorDescription
            case .success(let list):
                var st = self.data.fuelPrices
                let sorted = list.sorted { ($0.distKm ?? 1e9, $0.price) < ($1.distKm ?? 1e9, $1.price) }
                let cheapest = list.min(by: { $0.price < $1.price })
                var keep = Array(sorted.prefix(30))
                if let c = cheapest, !keep.contains(where: { $0.id == c.id }) { keep.append(c) }
                st.stations = keep
                st.median = FuelPriceService.median(list.map { $0.price })
                st.cheapest = cheapest?.price
                st.updatedAt = Date()
                st.error = nil
                if let m = st.median {
                    let cal = Calendar.current
                    st.history.removeAll { cal.isDateInToday($0.date) && $0.fuel == kind }
                    st.history.append(PricePoint(date: Date(), price: m, fuel: kind))
                    if st.history.count > 400 { st.history.removeFirst(st.history.count - 400) }
                    if kind == .e10 { self.data.settings.fuelPrice = (m * 1000).rounded() / 1000 }
                }
                self.data.fuelPrices = st
            }
            completion?()
        }
    }

    // MARK: Notifications

    /// Envoie (une seule fois) les alertes de batterie basse, de réserve et d'entretien kilométrique.
    func checkAlerts() {
        let s = data.settings
        if s.notifLowSoc, data.charge == nil, let soc = socNow() {
            if soc < Double(s.lowSocAlert) {
                if !data.notified.contains("lowsoc") {
                    data.notified.append("lowsoc")
                    NotificationService.shared.notifyNow(id: "lowsoc", title: "Batterie faible",
                                                         body: "Il reste environ \(f0(soc)) % de batterie.",
                                                         sound: s.soundLowSoc)
                }
            } else if soc > Double(s.lowSocAlert) + 5 {
                data.notified.removeAll { $0 == "lowsoc" }
            }
        }
        if s.notifFuel, let k = fuelKm {
            if k < 80 {
                if !data.notified.contains("fuel") {
                    data.notified.append("fuel")
                    NotificationService.shared.notifyNow(id: "fuel", title: "Réserve de carburant",
                                                         body: "Autonomie carburant d'environ \(f0(k)) km.",
                                                         sound: s.soundFuel)
                }
            } else if k > 120 {
                data.notified.removeAll { $0 == "fuel" }
            }
        }
        if s.notifTyres {
            let ty = data.tyres
            if ty.pressureBad || ty.isStale(days: s.tyreDays) || ty.worst >= .warn {
                if !data.notified.contains("tyres") {
                    data.notified.append("tyres")
                    NotificationService.shared.notifyNow(id: "tyres", title: "Pneus à contrôler",
                                                         body: ty.pressureBad ? "Pression à vérifier sur au moins un pneu." : "Contrôle de la pression et de l’usure conseillé.",
                                                         sound: s.soundTyres)
                }
            } else {
                data.notified.removeAll { $0 == "tyres" }
            }
        }
        if s.notifMaint {
            for m in data.maint {
                let st = Maintenance.status(m, odo: s.odo, reg: s.regDate)
                if let rem = st.remKm, rem >= 0, rem < 500, let nk = st.nextKm {
                    let key = "maintkm-" + m.id + "-" + f0(nk)
                    if !data.notified.contains(key) {
                        data.notified.append(key)
                        NotificationService.shared.notifyNow(id: key, title: "Entretien à prévoir",
                                                             body: m.name + " dans " + f0(rem) + " km.",
                                                             sound: s.soundMaint)
                    }
                }
            }
        }
    }

    /// Reprogramme les rappels d'entretien datés (7 jours avant et le jour J, à 9 h).
    func refreshNotifications() {
        let svc = NotificationService.shared
        refreshChargePlanNotifications()
        svc.cancel(prefix: "maint-")
        guard data.settings.notifMaint else { return }
        let s = data.settings
        let cal = Calendar.current
        for m in data.maint {
            let st = Maintenance.status(m, odo: s.odo, reg: s.regDate)
            guard let due = st.dueDate else { continue }
            func at9(_ d: Date) -> Date { cal.date(bySettingHour: 9, minute: 0, second: 0, of: d) ?? d }
            if let week = cal.date(byAdding: .day, value: -7, to: due) {
                svc.scheduleCalendar(id: "maint-w-" + m.id, title: "Entretien dans 7 jours", body: m.name, at: at9(week), sound: s.soundMaint)
            }
            svc.scheduleCalendar(id: "maint-d-" + m.id, title: "Entretien à faire aujourd'hui", body: m.name, at: at9(due), sound: s.soundMaint)
        }
    }

    // MARK: Export CSV

    func exportCSVFiles() -> [URL] {
        let dir = FileManager.default.temporaryDirectory
        let df = ISO8601DateFormatter()
        func num(_ v: Double) -> String { String(format: "%.2f", v) }
        var out: [URL] = []
        func write(_ name: String, _ header: String, _ rows: [String]) {
            let url = dir.appendingPathComponent(name)
            let text = ([header] + rows).joined(separator: "\n") + "\n"
            if (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil { out.append(url) }
        }
        write("mg_releves.csv", "date,batterie_pct,mode,autonomie_km,carburant_km",
              data.readings.sorted { $0.date < $1.date }.map {
                  [df.string(from: $0.date), num($0.soc), $0.mode, $0.rangeKm.map(num) ?? "", $0.fuelKm.map(num) ?? ""].joined(separator: ",") })
        write("mg_pleins.csv", "date,km,litres,prix_litre,plein_complet",
              data.fills.sorted { $0.date < $1.date }.map {
                  [df.string(from: $0.date), num($0.odo), num($0.liters), String(format: "%.3f", $0.price), $0.full ? "oui" : "non"].joined(separator: ",") })
        write("mg_trajets.csv", "debut,fin,km,batterie_debut,batterie_fin,vitesse_moy,vitesse_max",
              data.trips.sorted { $0.start < $1.start }.map {
                  [df.string(from: $0.start), df.string(from: $0.end), num($0.km), num($0.socStart), num($0.socEnd), num($0.avgKmh), num($0.maxKmh)].joined(separator: ",") })
        write("mg_recharges.csv", "debut,fin,lieu,batterie_debut,batterie_fin,kwh,cout_eur,puissance_kw",
              data.chargeLog.sorted { $0.start < $1.start }.map {
                  [df.string(from: $0.start), df.string(from: $0.end), $0.place, num($0.soc0), num($0.soc1), num($0.kWh), num($0.cost), num($0.kw)].joined(separator: ",") })
        return out
    }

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
