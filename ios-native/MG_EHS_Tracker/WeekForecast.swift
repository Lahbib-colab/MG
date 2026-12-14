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
        GlassCard(title: "Prévision électrique · semaine", subtitle: r.fromRoutes ? "itinéraires" : (any ? "habitudes" : "")) {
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
                                Text(f0(d.km) + " km").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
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
                .frame(height: 160)
                Picker("Recharge", selection: $scenarioRaw) {
                    ForEach(RechargeScenario.allCases) { Text("Recharge : " + $0.label.lowercased()).tag($0.rawValue) }
                }
                .pickerStyle(.menu)
                .font(.footnote)
                if scenario == .custom { ChargeDaysPicker(raw: $chargeDaysRaw) }
                if let f = fc.first(where: { $0.short }) {
                    Label("Batterie insuffisante dès \(RoutePlanner.dayNames[RoutePlanner.weekday(f.date) - 1]) : recharge conseillée.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.orange)
                } else {
                    Label("Batterie suffisante toute la semaine.", systemImage: "checkmark.circle.fill")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.green)
                }
            }
        }
    }
}
