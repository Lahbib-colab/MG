import SwiftUI
import Charts

extension AppStore {
    /// Prévision électrique de la semaine : itinéraires enregistrés, sinon habitudes des 4 dernières semaines.
    func weekForecast(scenario: RechargeScenario) -> (days: [DayForecast], fromRoutes: Bool) {
        var routes = data.routes
        var fromRoutes = true
        if routes.isEmpty {
            fromRoutes = false
            let since = Date().addingTimeInterval(-28 * 86400)
            let recent = data.trips.filter { $0.start >= since }
            for wd in 1...7 {
                let km = recent.filter { RoutePlanner.weekday($0.start) == wd }.reduce(0.0) { $0 + $1.km } / 4
                if km >= 1 { routes.append(SavedRoute(name: "Habitude", goKm: km, backKm: 0, days: [wd])) }
            }
        }
        let fc = RoutePlanner.forecast(routes: routes, soc: socNow() ?? 0, evKm100: data.settings.evKm100,
                                       kRange: data.calib.kRange, scenario: scenario, winterPct: 20,
                                       chargeDays: ChargeDays.parse(UserDefaults.standard.string(forKey: ChargeDays.key) ?? "1,2,3,4,5"))
        return (fc, fromRoutes)
    }
}

extension AppStore {
    /// Rappels « Brancher ce soir » : un par jour de recharge choisi dont la prévision de batterie justifie une recharge.
    func refreshChargePlanNotifications() {
        let svc = NotificationService.shared
        svc.cancel(prefix: "plan-")
        let s = data.settings
        guard s.notifPlan else { return }
        let ud = UserDefaults.standard
        let scenario = RechargeScenario(rawValue: ud.string(forKey: "rt_scenario") ?? "") ?? .nightly
        let chosen = ChargeDays.parse(ud.string(forKey: ChargeDays.key) ?? "1,2,3,4,5")
        let cal = Calendar.current
        for d in weekForecast(scenario: scenario).days {
            let wd = RoutePlanner.weekday(d.date)
            let isChargeDay: Bool
            switch scenario {
            case .nightly: isChargeDay = true
            case .weekend: isChargeDay = wd >= 6
            case .custom: isChargeDay = chosen.contains(wd)
            }
            guard isChargeDay, d.socEnd <= 90 else { continue }
            let day = Int(d.date.timeIntervalSince1970)
            let kmText = d.km > 0 ? " après \(f0(d.km)) km" : ""
            if s.planWhen != "morning" {
                let m = s.planEveningMin
                if let at = cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: d.date) {
                    let body = "Batterie prévue ≈ \(f0(d.socEnd)) % ce soir" + kmText + (d.short ? " : recharge nécessaire." : ". Pense à brancher la voiture.")
                    let title = d.short ? "Recharge nécessaire ce soir" : "Pense à brancher ce soir"
                    svc.scheduleCalendar(id: "plan-\(day)-soir", title: title, body: body, at: at, sound: s.soundPlan)
                }
            }
            if s.planWhen != "evening" {
                let m = s.planMorningMin
                if let at = cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: d.date) {
                    let body = "Batterie prévue ≈ \(f0(d.socEnd)) % ce soir" + kmText + (d.short ? " : prévois une recharge dès ce soir." : " : une recharge est prévue ce soir.")
                    let title = d.short ? "Recharge nécessaire aujourd’hui" : "Recharge prévue ce soir"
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
        let r = store.weekForecast(scenario: scenario)
        let fc = r.days
        let any = fc.contains { $0.km > 0 }
        GlassCard(title: "Prévision · semaine", subtitle: r.fromRoutes ? "itinéraires" : (any ? "habitudes" : "")) {
            if !any {
                Text("Ajoute un itinéraire (Plus > Itinéraires) ou fais quelques trajets : l’histogramme prévoit la batterie jour par jour.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Chart(fc) { d in
                    BarMark(x: .value("Jour", d.date, unit: .day), y: .value("Batterie", d.socEnd))
                        .foregroundStyle(d.short ? Color.red.gradient : Color.cyan.gradient)
                        .cornerRadius(6)
                        .annotation(position: .top, spacing: 2) {
                            if d.km > 0 {
                                Text(f0(d.km) + " km").font(.system(size: 8, weight: .medium)).foregroundStyle(.secondary)
                            }
                        }
                }
                .chartYScale(domain: 0...115)
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100]) { v in
                        AxisGridLine()
                        AxisValueLabel { if let x = v.as(Int.self) { Text("\(x) %") } }
                    }
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
                .frame(height: 92)
                .chartReveal(.vertical)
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
                if let f = fc.first(where: { $0.short }) {
                    Label("Batterie insuffisante dès \(RoutePlanner.dayNames[RoutePlanner.weekday(f.date) - 1]) : recharge conseillée.",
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
