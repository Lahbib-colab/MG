import SwiftUI

/// Prévision de la semaine et hypothèses utilisées.
struct WeekForecast {
    var days: [DayForecast]
    var fromRoutes: Bool
    var params: ForecastParams
    var alert: DayForecast? { BatteryForecast.alertDay(days) }
    /// Au moins un jour repose sur une moyenne ou sur le profil par défaut.
    var estimated: Bool { days.contains { $0.hasTrip && $0.isEstimated } }
    var sourceLabel: String { fromRoutes ? "itinéraires" : (estimated ? "estimation" : "tes trajets") }
}

extension AppStore {
    /// Nuits de recharge selon le réglage : 1 = lundi … 7 = dimanche.
    static func chargingNights(_ scenario: RechargeScenario) -> Set<Int> {
        switch scenario {
        case .nightly: return Set(1...7)
        case .weekend: return [6, 7]
        case .custom: return ChargeDays.parse(UserDefaults.standard.string(forKey: ChargeDays.key) ?? "1,2,3,4,5")
        }
    }

    /// Prévision sur 7 jours : itinéraires enregistrés, ou estimation naturelle d'après les trajets réels.
    func weekForecast(scenario: RechargeScenario, now: Date = Date()) -> WeekForecast {
        let s = data.settings
        let cal = Calendar.current
        let samples = data.trips.filter { now.timeIntervalSince($0.start) < 30 * 86400 && $0.km > 0 }
            .map { TripSample(start: $0.start, end: $0.end, km: $0.km, socUsed: max(0, $0.socStart - $0.socEnd), socEnd: $0.socEnd, fuelL: $0.fuelL ?? 0) }
        let driven = samples.filter { cal.isDate($0.start, inSameDayAs: now) }.map(\.km).reduce(0, +) + (trip?.km ?? 0)

        let fromRoutes = !s.forecastNatural && !data.routes.isEmpty
        let plan = BatteryForecast.plan(now: now, drivenToday: driven, cal) { d in
            if fromRoutes {
                let wd = WeekDay.index(d, cal)
                return (self.data.routes.filter { $0.days.contains(wd) }.reduce(0.0) { $0 + $1.goKm + $1.backKm }, .route)
            }
            return BatteryForecast.expectedKm(on: d, now: now, samples: samples, autoSince: s.autoTrackSince,
                                              weekdayKm: s.profileWeekKm, weekendKm: s.profileWeekendKm, cal)
        }

        // Consommation : celle observée sur tes trajets si possible, sinon le modèle (électrique, ou mélange ville / route / autoroute en hybride).
        let hybrid = s.driveMode == .hybrid
        var ratio = data.calib.kDrain ?? 1.0
        var share = 1.0
        if hybrid {
            var b = [Double](repeating: 0, count: 5)
            for t in data.trips where now.timeIntervalSince(t.start) < 30 * 86400 { for (i, v) in (t.bins ?? []).prefix(5).enumerated() { b[i] += v } }
            if b.reduce(0, +) < 20 { b = [20, 30, 25, 15, 10] }
            let total = b.reduce(0, +)
            let mix: [(kmh: Double, w: Double)] = zip(DriveAnalysis.mids, b).map { ($0, $1 / total) }
            func avg(_ f: (HybridModel.Rates) -> Double) -> Double {
                mix.reduce(0) { $0 + $1.w * f(HybridModel.rates(mode: .hybrid, soc: 80, kmh: $1.kmh, evFactor: 1, kHyb: data.calib.kHyb ?? 1)) }
            }
            ratio = avg { $0.kWh100 } / HybridModel.evRefKWh100
            share = avg { $0.elecShare }
        }
        if let r = BatteryForecast.observedRatio(samples, hybrid: hybrid, evKm100: s.evKm100, kRange: data.calib.kRange, reservePct: HybridModel.bmsPct) { ratio = r }

        let p = ForecastParams(evKm100: s.evKm100, kRange: data.calib.kRange, drainRatio: ratio, elecShare: share,
                               winterPct: s.winterPct, safetyPct: s.safetyPct, reservePct: HybridModel.bmsPct, thresholdPct: Double(s.lowSocAlert))
        let nights = Self.chargingNights(scenario)
        let days = BatteryForecast.project(from: now, soc: socNow(now) ?? 0, plan: plan, params: p,
                                           chargingTonight: data.charge != nil, cal) { nights.contains($0) }
        return WeekForecast(days: days, fromRoutes: fromRoutes, params: p)
    }
}

extension AppStore {
    /// Rappels « Brancher ce soir » : un par jour de recharge choisi dont la prévision de batterie justifie une recharge.
    func refreshChargePlanNotifications() {
        let svc = NotificationService.shared
        svc.cancel(prefix: "plan-")
        let s = data.settings
        guard s.notifPlan, socNow() != nil else { return }
        let ud = UserDefaults.standard
        let scenario = RechargeScenario(rawValue: ud.string(forKey: "rt_scenario") ?? "") ?? .nightly
        let cal = Calendar.current
        let fc = weekForecast(scenario: scenario)
        // Alerte sur le bon jour : la veille au soir du premier jour où le seuil est franchi (le matin même si c'est aujourd'hui).
        if let a = fc.alert {
            let eve = a.id == 0 ? nil : cal.date(byAdding: .day, value: -1, to: a.date)
                .flatMap { cal.date(bySettingHour: s.planEveningMin / 60, minute: s.planEveningMin % 60, second: 0, of: $0) }
            let morning = cal.date(bySettingHour: s.planMorningMin / 60, minute: s.planMorningMin % 60, second: 0, of: a.date)
            if let at = (eve.flatMap { $0 > Date() ? $0 : nil }) ?? morning {
                svc.scheduleCalendar(id: "plan-alerte", title: "Batterie insuffisante \(a.dateLabel)",
                                     body: "Prévision : \(a.isEstimated ? "environ " : "")\(f0(a.km)) km, batterie sous \(f0(fc.params.threshold)) % en fin de journée. " +
                                        (a.startPct >= 99 ? "Même pleine, elle ne suffira pas : prévois une recharge en route ou du carburant." : "Branche la voiture avant."),
                                     at: at, sound: s.soundPlan)
            }
        }
        for d in fc.days {
            guard d.isChargingNight, d.batteryPct <= 90 else { continue }
            let day = Int(d.date.timeIntervalSince1970)
            let kmText = d.km > 0 ? " après \(f0(d.km)) km" : ""
            if s.planWhen != "morning" {
                let m = s.planEveningMin
                if let at = cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: d.date) {
                    let body = "Batterie prévue ≈ \(f0(d.batteryPct)) % ce soir" + kmText + (d.isBelowThreshold ? " : recharge nécessaire." : ". Pense à brancher la voiture.")
                    let title = d.isBelowThreshold ? "Recharge nécessaire ce soir" : "Pense à brancher ce soir"
                    svc.scheduleCalendar(id: "plan-\(day)-soir", title: title, body: body, at: at, sound: s.soundPlan)
                }
            }
            if s.planWhen != "evening" {
                let m = s.planMorningMin
                if let at = cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: d.date) {
                    let body = "Batterie prévue ≈ \(f0(d.batteryPct)) % ce soir" + kmText + (d.isBelowThreshold ? " : prévois une recharge dès ce soir." : " : une recharge est prévue ce soir.")
                    let title = d.isBelowThreshold ? "Recharge nécessaire aujourd’hui" : "Recharge prévue ce soir"
                    svc.scheduleCalendar(id: "plan-\(day)-matin", title: title, body: body, at: at, sound: s.soundPlan)
                }
            }
        }
    }
}

extension WeekForecastCard {
    fileprivate var planReminderText: String {
        let s = store.data.settings
        func t(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
        switch s.planWhen {
        case "morning": return "Rappel à \(t(s.planMorningMin)) les jours de recharge prévus."
        case "both": return "Rappels à \(t(s.planMorningMin)) et \(t(s.planEveningMin)) les jours de recharge prévus."
        default: return "Rappel à \(t(s.planEveningMin)) les soirs de recharge prévus."
        }
    }
}

/// Histogramme de la semaine : batterie restante en fin de journée et km prévus.
struct WeekForecastCard: View {
    @EnvironmentObject var store: AppStore
    @AppStorage("rt_scenario") private var scenarioRaw = RechargeScenario.nightly.rawValue
    @AppStorage(ChargeDays.key) private var chargeDaysRaw = "1,2,3,4,5"

    private var scenario: RechargeScenario { RechargeScenario(rawValue: scenarioRaw) ?? .nightly }

    var body: some View {
        let fc = store.weekForecast(scenario: scenario)
        let any = fc.days.contains { $0.hasTrip }
        GlassCard(title: "Prévision · semaine", subtitle: fc.sourceLabel) {
            if !any {
                Text("Aucun trajet attendu cette semaine. Ajoute un itinéraire ou active le suivi automatique dans Plus › Itinéraires et prévision.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                if fc.days.count > 1 {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("Demain soir").font(.subheadline).foregroundStyle(.secondary)
                        Text((fc.days[1].isEstimated && fc.days[1].hasTrip ? "≈ " : "") + f0(fc.days[1].batteryPct) + " %")
                            .font(.title3.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(fc.days[1].isBelowThreshold ? Color.red : Color.primary)
                        Spacer()
                    }
                }
                ForecastBars(days: fc.days, threshold: fc.params.threshold, height: 72)
                if fc.estimated {
                    Text("Barres claires : km estimés, faute de trajets réels suffisants.").font(.caption).foregroundStyle(.secondary)
                }
                Picker("Recharge", selection: $scenarioRaw) {
                    ForEach(RechargeScenario.allCases) { Text("Recharge : " + $0.label.lowercased()).tag($0.rawValue) }
                }
                .pickerStyle(.menu)
                .font(.footnote)
                if scenario == .custom { ChargeDaysPicker(raw: $chargeDaysRaw) }
                if store.data.settings.notifPlan {
                    Label(planReminderText, systemImage: "bell.fill")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let f = fc.alert {
                    Label("Batterie insuffisante \(f.id == 0 ? "aujourd'hui" : f.dateLabel) : " + (f.startPct >= 99 ? "prévois une recharge en route ou du carburant." : "recharge conseillée avant."),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                } else {
                    Label("Batterie suffisante toute la semaine.", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(.green)
                }
            }
        }
        .onChange(of: scenarioRaw) { _, _ in store.refreshNotifications() }
        .onChange(of: chargeDaysRaw) { _, _ in store.refreshNotifications() }
    }
}
