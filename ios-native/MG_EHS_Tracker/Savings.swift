import SwiftUI
import Charts

/// Économies réalisées grâce à la recharge : km faits en électrique (décharge de la batterie relevée)
/// × (coût du carburant évité − coût de l'électricité).
struct SavingsWindow {
    var km: Double
    var saving: Double
    var recharges: Int
}

enum SavingsCalc {
    static func window(_ d: AppData, from t0: Date, to t1: Date) -> SavingsWindow {
        let rs = d.readings.sorted { $0.date < $1.date }
        var drop = 0.0
        if rs.count > 1 {
            for i in 1..<rs.count {
                let b = rs[i]
                if b.date < t0 || b.date >= t1 { continue }
                let dd = b.soc - rs[i - 1].soc
                if dd < 0 { drop += -dd }
            }
        }
        let s = d.settings
        let kmE = drop / 100.0 * s.evKm100 * max(0.5, d.calib.kRange)
        let eff = 0.85
        let elecKm = (s.usableKWh / eff) / max(1, s.evKm100) * s.elecPrice
        let fuelKm = s.fuelConsL100 / 100.0 * s.fuelPrice
        var rech = 0
        if rs.count > 0 {
            for i in 0..<rs.count {
                let b = rs[i]
                if b.date < t0 || b.date >= t1 { continue }
                let prev = i > 0 ? rs[i - 1].soc : b.soc
                if b.mode.lowercased().contains("recharge") || b.soc - prev >= 15 { rech += 1 }
            }
        }
        return SavingsWindow(km: kmE, saving: max(0, kmE * (fuelKm - elecKm)), recharges: rech)
    }
}

struct SavingsCard: View {
    @EnvironmentObject var store: AppStore
    @State private var byYear = false
    @State private var selected: Date? = nil

    private struct Month: Identifiable {
        var start: Date
        var w: SavingsWindow
        var id: Date { start }
    }

    private var cal: Calendar { Calendar.current }

    private var months: [Month] {
        let now = Date()
        let cur = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        return (0..<12).reversed().compactMap { i -> Month? in
            guard let s = cal.date(byAdding: .month, value: -i, to: cur),
                  let e = cal.date(byAdding: .month, value: 1, to: s) else { return nil }
            return Month(start: s, w: SavingsCalc.window(store.data, from: s, to: e))
        }
    }

    private func year(_ y: Int) -> SavingsWindow {
        let s = cal.date(from: DateComponents(year: y, month: 1, day: 1)) ?? Date()
        let e = cal.date(from: DateComponents(year: y + 1, month: 1, day: 1)) ?? Date()
        return SavingsCalc.window(store.data, from: s, to: e)
    }

    private func monthName(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "LLLL"
        return f.string(from: d)
    }

    private func letter(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "LLLLL"
        return f.string(from: d).uppercased()
    }

    private func eur(_ v: Double) -> String { "≈ " + f2(v) + " €" }

    var body: some View {
        GlassCard(title: "Économies et recharges", subtitle: "Grâce à la recharge électrique") {
            Picker("", selection: $byYear) {
                Text("Par mois").tag(false)
                Text("Par année").tag(true)
            }
            .pickerStyle(.segmented)
            // Hauteur fixe : mois et année ont le même format ; la liste des années défile si elle est longue.
            ZStack(alignment: .top) {
                if byYear {
                    ScrollView { yearly }.scrollIndicators(.hidden).transition(.blurFade)
                } else {
                    monthly.transition(.blurFade)
                }
            }
            .frame(height: 330, alignment: .top)
            .animation(.smooth(duration: 0.4), value: byYear)
            Text("Estimation : km parcourus en électrique (décharge relevée) × (carburant évité − électricité).")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }

    private var monthly: some View {
        let ms = months
        let sel = ms.first(where: { $0.start == selected }) ?? ms[ms.count - 1]
        let tot12 = ms.reduce(0) { $0 + $1.w.saving }
        let yNow = cal.component(.year, from: Date())
        let y = year(yNow)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                tile("Économies · " + monthName(sel.start), eur(sel.w.saving), "≈ " + f0(sel.w.km) + " km en électrique", .green)
                tile("Recharges", "\(sel.w.recharges)", "en " + monthName(sel.start), .yellow)
            }
            Chart(ms) { m in
                BarMark(x: .value("Mois", m.start, unit: .month), y: .value("€", max(m.w.saving, 0.0001)))
                    .foregroundStyle(m.start == sel.start ? Color.green.gradient : Color.green.opacity(0.35).gradient)
                    .cornerRadius(5)
                    .annotation(position: .top, spacing: 2) {
                        Text(m.w.saving >= 0.5 ? f0(m.w.saving) + "€" : "·")
                            .font(.system(size: 9, weight: .bold)).foregroundStyle(m.start == sel.start ? Color.primary : Color.green)
                            .fixedSize()
                    }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { v in
                    AxisValueLabel {
                        if let d = v.as(Date.self) { Text(letter(d)).font(.caption2.weight(.semibold)) }
                    }
                }
            }
            .chartYAxis(.hidden)
            .chartYScale(domain: 0...(max(1, (ms.map { $0.w.saving }.max() ?? 1)) * 1.25))
            .chartPlotStyle { $0.clipped() }
            .frame(height: 150)
            .chartReveal(.vertical)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onEnded { g in
                            let x = g.location.x - geo[proxy.plotAreaFrame].origin.x
                            if let d: Date = proxy.value(atX: x) {
                                selected = ms.min(by: { abs($0.start.timeIntervalSince(d)) < abs($1.start.timeIntervalSince(d)) })?.start
                            }
                        })
                }
            }
            HStack(spacing: 10) {
                tile("12 derniers mois", eur(tot12), nil, .green)
                tile("Année \(yNow)", eur(y.saving), nil, .green)
            }
        }
    }

    private var yearly: some View {
        let yNow = cal.component(.year, from: Date())
        let first = store.data.readings.map { cal.component(.year, from: $0.date) }.min() ?? yNow
        let ys = Array(first...yNow).reversed()
        let rows = ys.map { ($0, year($0)) }
        let total = rows.reduce(0) { $0 + $1.1.saving }
        let kmT = rows.reduce(0) { $0 + $1.1.km }
        let nMonths = max(1, Int(round(Date().timeIntervalSince(cal.date(from: DateComponents(year: first, month: 1, day: 1)) ?? Date()) / 2_629_800)))
        let mx = max(0.01, rows.map { $0.1.saving }.max() ?? 0.01)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                tile("Total économisé", eur(total), "≈ " + f0(kmT) + " km en électrique", .green)
                tile("Moyenne / mois", eur(total / Double(nMonths)), "depuis janv. \(first)", .green)
            }
            ForEach(rows, id: \.0) { r in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(String(r.0)).font(.headline)
                        if r.0 == yNow { Text("en cours").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text(eur(r.1.saving)).font(.title3.weight(.heavy)).foregroundStyle(.green).monospacedDigit()
                    }
                    GeometryReader { g in
                        Capsule().fill(Color.green.opacity(0.18))
                            .overlay(alignment: .leading) {
                                Capsule().fill(Color.green.gradient).frame(width: max(6, g.size.width * r.1.saving / mx))
                            }
                    }
                    .frame(height: 8)
                    Text("\(r.1.recharges) recharge" + (r.1.recharges > 1 ? "s" : "") + " · ≈ " + f0(r.1.km) + " km en électrique")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func tile(_ title: String, _ value: String, _ sub: String?, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.title2.weight(.heavy)).foregroundStyle(tint).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            if let sub = sub { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(tint.opacity(0.10)))
    }
}
