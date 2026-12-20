import SwiftUI
import Charts
import UIKit

struct ConsoView: View {
    @EnvironmentObject var store: AppStore
    @State private var showFill = false
    @State private var showFuelLevel = false
    @State private var fillToDelete: UUID? = nil
    @State private var chart = 0
    @State private var selDate: Date? = nil

    var body: some View {
        NavigationStack {
            let c = store.consumption()
            ScrollView {
                AdaptiveColumns(spacing: 14) {
                    consoHero(c)
                    HStack(spacing: 12) {
                        Button { showFill = true } label: { Label("Plein", systemImage: "plus") }
                            .buttonStyle(PrimaryButtonStyle(tint: .orange))
                        Button { showFuelLevel = true } label: { Label("Relevé carburant", systemImage: "fuelpump") }
                            .buttonStyle(SoftButtonStyle())
                    }
                    FuelPriceCard()
                    if !store.data.fills.isEmpty { chartCard(c) }
                    historyCard(c.rows)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(AppBackground())
            .refreshable {
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    store.refreshFuelPrices(force: true) { cont.resume() }
                }
            }
            .navigationTitle("Consommation")
            .toolbar(.hidden, for: .navigationBar)   // pas de titre : plus d'espace et une transition floue plus nette
            .sheet(isPresented: $showFill) { FillForm() }
            .sheet(isPresented: $showFuelLevel) { FuelLevelForm() }
        }
    }

    private func consoHero(_ c: ConsData) -> some View {
        let l = store.fuelLiters
        let k = store.fuelKm
        return HeroCard(icon: "fuelpump.fill", tint: .orange, title: "Consommation moyenne",
                        value: c.avg.map { f1($0) } ?? "–", unit: "L/100 km",
                        caption: "Prix du litre \(f2(store.settings.fuelPrice)) €") {
            if let l = l, let k = k {
                tankBar(min(1, max(0, l / max(1, store.settings.tankL))))
                StatStrip(items: [
                    .init(label: "Réservoir", value: f0(l), unit: "L"),
                    .init(label: "Autonomie", value: f0(k), unit: "km"),
                    .init(label: "Dernier plein", value: c.rows.last.map { f1($0.cons) } ?? "–", unit: "L/100")
                ])
            } else {
                StatStrip(items: [
                    .init(label: "Dernier plein", value: c.rows.last.map { f1($0.cons) } ?? "–", unit: "L/100"),
                    .init(label: "Coût", value: c.cost100.map { f1($0) } ?? "–", unit: "€/100")
                ])
                Text("Enregistre un plein ou un relevé carburant pour estimer l’autonomie thermique.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func tankBar(_ frac: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(LinearGradient(colors: [Color.orange.opacity(0.65), Color.orange], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(8, g.size.width * frac))
            }
        }
        .frame(height: 8)
    }

    typealias ConsData = (rows: [AppStore.ConsRow], avg: Double?, cost100: Double?)

    private func chartCard(_ c: ConsData) -> some View {
        let months = monthly(store.data.fills.sorted { $0.date < $1.date })
        return GlassCard(title: "Courbes", subtitle: chartSubtitle) {
            Picker("Graphique", selection: $chart) {
                Text("Consommation").tag(0)
                Text("Coût/100 km").tag(1)
                Text("Dépenses").tag(2)
            }
            .pickerStyle(.segmented)
            .onChange(of: chart) { _, _ in selDate = nil }
            // Trois blocs de hauteur fixe : la carte garde exactement le même format pour les trois graphiques.
            ZStack(alignment: .top) { summaryGrid(c, months).id(chart) .transition(.blurFade) }
                .frame(height: 142, alignment: .top)
            readout(c, months)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 20, maxHeight: 20, alignment: .leading)
            ZStack(alignment: .top) {
                if chart == 2 {
                    spendChart(months).id(2).transition(.blurFade)
                } else {
                    lineChart(c).id(chart).transition(.blurFade)
                }
            }
            .frame(height: 172, alignment: .top)
            Text(helpText)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(4).minimumScaleFactor(0.9)
                .frame(maxWidth: .infinity, minHeight: 66, maxHeight: 66, alignment: .topLeading)
                .id(chart)
        }
        .animation(.smooth(duration: 0.4), value: chart)
    }

    private var chartSubtitle: String {
        switch chart {
        case 0: return "Litres consommés pour 100 km, entre deux pleins"
        case 1: return "Coût du carburant pour 100 km"
        default: return "Total dépensé en carburant par mois"
        }
    }

    private var helpText: String {
        switch chart {
        case 0: return "Chaque point est un plein complet. Plus la courbe est basse, plus tu consommes peu. Le trait en pointillé est ta moyenne. Une conduite surtout électrique fait baisser cette valeur."
        case 1: return "Consommation × prix du litre au moment du plein. Elle monte si tu consommes plus ou si le carburant devient plus cher."
        default: return "Somme des pleins de chaque mois (litres × prix). Le trait en pointillé est ta dépense moyenne par mois."
        }
    }

    private func tile(_ title: String, _ value: String, _ sub: String? = nil, _ tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.title3.weight(.heavy)).foregroundStyle(tint).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            if let sub = sub { Text(sub).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 66, maxHeight: 66, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    private func trend(_ cur: Double, _ prev: Double?, unit: String) -> (String, Color)? {
        guard let p = prev, p > 0 else { return nil }
        let d = cur - p
        if abs(d) < 0.05 { return ("stable", .secondary) }
        return ((d > 0 ? "▲ +" : "▼ −") + f1(abs(d)) + " " + unit, d > 0 ? .red : .green)
    }

    @ViewBuilder
    private func summaryGrid(_ c: ConsData, _ months: [MonthSum]) -> some View {
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        if chart == 2 {
            let tot = months.reduce(0) { $0 + $1.total }
            let avgM = months.isEmpty ? 0 : tot / Double(months.count)
            let cur = months.last
            let mx = months.max(by: { $0.total < $1.total })
            LazyVGrid(columns: cols, spacing: 10) {
                tile("Total", f0(tot) + " €", "\(store.data.fills.count) plein\(store.data.fills.count > 1 ? "s" : "")")
                tile("Moyenne / mois", f0(avgM) + " €", "sur \(months.count) mois")
                tile("Dernier mois", cur.map { f0($0.total) + " €" } ?? "–", cur.map { monthLabel($0.month) })
                tile("Mois le plus cher", mx.map { f0($0.total) + " €" } ?? "–", mx.map { monthLabel($0.month) }, .orange)
            }
        } else if !c.rows.isEmpty {
            let vals = c.rows.map { chart == 0 ? $0.cons : $0.cost100 }
            let unit = chart == 0 ? "L/100" : "€/100"
            let last = vals.last ?? 0
            let prev = vals.count > 1 ? vals[vals.count - 2] : nil
            let avg = chart == 0 ? c.avg : c.cost100
            let tr = trend(last, prev, unit: unit)
            LazyVGrid(columns: cols, spacing: 10) {
                tile("Dernier plein", f1(last), tr?.0 ?? unit, tr?.1 ?? .primary)
                tile("Moyenne", avg.map { f1($0) } ?? "–", unit)
                tile("Meilleur", f1(vals.min() ?? 0), "le plus bas", .green)
                tile("Plus élevé", f1(vals.max() ?? 0), "le plus haut", .orange)
            }
        } else {
            Text("Il faut au moins deux pleins complets pour calculer une consommation.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func monthLabel(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "LLLL yyyy"
        return f.string(from: d)
    }

    private func nearest(_ rows: [AppStore.ConsRow]) -> AppStore.ConsRow? {
        guard let d = selDate else { return nil }
        return rows.min(by: { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) })
    }

    @ViewBuilder
    private func readout(_ c: ConsData, _ months: [MonthSum]) -> some View {
        if chart == 2 {
            if let d = selDate, let m = months.min(by: { abs($0.month.timeIntervalSince(d)) < abs($1.month.timeIntervalSince(d)) }) {
                Text(monthLabel(m.month).capitalized + " : " + f2(m.total) + " €")
                    .font(.subheadline.weight(.semibold))
            } else if !months.isEmpty {
                Text("Touche une barre pour lire le montant du mois.").font(.caption).foregroundStyle(.tertiary)
            }
        } else if let r = nearest(c.rows) {
            let day: String = r.date.formatted(date: .abbreviated, time: .omitted)
            let kmTxt: String = f0(r.km) + " km parcourus"
            let valTxt: String = chart == 0 ? (f1(r.cons) + " L/100 km") : (f1(r.cost100) + " €/100 km")
            let line: String = [day, kmTxt, valTxt].joined(separator: " · ")
            Text(line).font(.subheadline.weight(.semibold))
        } else if !c.rows.isEmpty {
            Text("Touche la courbe pour lire chaque plein.").font(.caption).foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private func lineChart(_ c: ConsData) -> some View {
        let rows = c.rows
        let color: Color = chart == 0 ? .orange : .pink
        let unit = chart == 0 ? "L/100 km" : "€/100 km"
        let vals = rows.map { chart == 0 ? $0.cons : $0.cost100 }
        let avg = chart == 0 ? c.avg : c.cost100
        let lo = max(0, ((vals.min() ?? 0) * 0.85 * 2).rounded(.down) / 2)
        let hi = max(lo + 1, ((vals.max() ?? 1) * 1.15 * 2).rounded(.up) / 2)
        let sel = nearest(rows)
        if rows.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(unit).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Chart {
                    ForEach(rows) { r in
                        let v = chart == 0 ? r.cons : r.cost100
                        AreaMark(x: .value("Date", r.date), yStart: .value("Base", lo), yEnd: .value(unit, v))
                            .foregroundStyle(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.catmullRom)
                        LineMark(x: .value("Date", r.date), y: .value(unit, v))
                            .foregroundStyle(color)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.catmullRom)
                        PointMark(x: .value("Date", r.date), y: .value(unit, v))
                            .foregroundStyle(color)
                            .symbolSize(rows.count > 14 ? 24 : 60)
                            .annotation(position: .top, spacing: 3) {
                                if rows.count <= 8 { Text(f1(v)).font(.system(size: 10, weight: .bold)).foregroundStyle(.primary) }
                            }
                    }
                    if let a = avg {
                        RuleMark(y: .value("Moyenne", a))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .foregroundStyle(.secondary)
                            .annotation(position: .top, alignment: .leading, spacing: 2) {
                                Text("Moyenne " + f1(a)).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            }
                    }
                    if let r = sel {
                        RuleMark(x: .value("Sélection", r.date)).foregroundStyle(.secondary.opacity(0.4))
                        PointMark(x: .value("Date", r.date), y: .value(unit, chart == 0 ? r.cons : r.cost100))
                            .symbolSize(140).foregroundStyle(.white)
                    }
                }
                .chartYScale(domain: lo...hi)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.4, dash: [2, 3]))
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.4))
                        AxisValueLabel()
                    }
                }
                .chartXSelection(value: $selDate)
                .chartPlotStyle { $0.clipped() }
                .frame(height: 150)
                .chartReveal(.horizontal)
                .clipped()
            }
        }
    }

    @ViewBuilder
    private func spendChart(_ months: [MonthSum]) -> some View {
        let tot = months.reduce(0) { $0 + $1.total }
        let avg = months.isEmpty ? 0 : tot / Double(months.count)
        let selMonth = selDate.flatMap { d in months.min(by: { abs($0.month.timeIntervalSince(d)) < abs($1.month.timeIntervalSince(d)) })?.month }
        if months.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("€ par mois").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Chart {
                    ForEach(months) { m in
                        BarMark(x: .value("Mois", m.month, unit: .month), y: .value("€", m.total))
                            .foregroundStyle(m.month == selMonth ? Color.orange.gradient : Color.orange.opacity(0.6).gradient)
                            .cornerRadius(6)
                            .annotation(position: .top, spacing: 2) {
                                if months.count <= 8 { Text(f0(m.total) + " €").font(.system(size: 10, weight: .bold)) }
                            }
                    }
                    RuleMark(y: .value("Moyenne", avg))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .foregroundStyle(.secondary)
                        .annotation(position: .top, alignment: .leading, spacing: 2) {
                            Text("Moyenne " + f0(avg) + " €").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                }
                .chartYScale(domain: 0...(max(10, (months.map { $0.total }.max() ?? 10)) * 1.3))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month)) { v in
                        AxisValueLabel {
                            if let d = v.as(Date.self) {
                                let f = DateFormatter()
                                let _ = f.locale = Locale(identifier: "fr_FR")
                                let _ = f.dateFormat = months.count > 6 ? "LLLLL" : "LLL"
                                Text(f.string(from: d)).font(.caption2)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.4))
                        AxisValueLabel()
                    }
                }
                .chartXSelection(value: $selDate)
                .chartPlotStyle { $0.clipped() }
                .frame(height: 150)
                .chartReveal(.vertical)
                .clipped()
            }
        }
    }

    struct MonthSum: Identifiable {
        var month: Date
        var total: Double
        var id: Date { month }
    }

    private func monthly(_ fills: [FuelFill]) -> [MonthSum] {
        let cal = Calendar.current
        var sums: [Date: Double] = [:]
        for f in fills {
            let m = cal.date(from: cal.dateComponents([.year, .month], from: f.date)) ?? f.date
            sums[m, default: 0] += f.liters * f.price
        }
        return sums.keys.sorted().map { MonthSum(month: $0, total: sums[$0] ?? 0) }
    }

    private func historyCard(_ rows: [AppStore.ConsRow]) -> some View {
        let sorted = store.data.fills.sorted { $0.odo > $1.odo }
        var byId: [UUID: AppStore.ConsRow] = [:]
        for r in rows { byId[r.id] = r }
        return GlassCard(title: "Historique des pleins", subtitle: "\(sorted.count)") {
            if sorted.isEmpty {
                Text("Aucun plein enregistré. Note le kilométrage et les litres à chaque plein ; la consommation se calcule entre deux pleins complets.")
                    .foregroundStyle(.secondary)
            }
            ForEach(sorted) { f in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(f.date.formatted(date: .abbreviated, time: .omitted)) · \(f0(f.odo)) km")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                    }
                    Text("\(f2(f.liters)) L à \(String(format: "%.3f", f.price).replacingOccurrences(of: ".", with: ",")) €/L = \(f2(f.liters * f.price)) €" + (f.full ? "" : " · plein partiel"))
                        .font(.caption).foregroundStyle(.secondary)
                    if let r = byId[f.id] {
                        Text("\(f1(r.cons)) L/100 km")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.green.opacity(0.2), in: Capsule())
                    }
                }
                .swipeDelete("Supprimer ce plein", confirm: false) { fillToDelete = f.id }
                Divider()
            }
        }
        .confirmationDialog("Supprimer ce plein ?", isPresented: Binding(get: { fillToDelete != nil }, set: { if !$0 { fillToDelete = nil } }), titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let id = fillToDelete { store.deleteFill(id) }
                fillToDelete = nil
            }
            Button("Annuler", role: .cancel) { fillToDelete = nil }
        } message: { Text("La consommation sera recalculée sans ce plein.") }
    }
}

// MARK: - Saisie d'un plein

struct FillForm: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var odo: Double = 0
    @State private var liters: Double = 30
    @State private var price: Double = 1.85
    @State private var full = true

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date", selection: $date, displayedComponents: .date)
                HStack {
                    Text("Kilométrage")
                    Spacer()
                    TextField("km", value: $odo, format: .number.precision(.fractionLength(0)))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                HStack {
                    Text("Litres")
                    Spacer()
                    TextField("L", value: $liters, format: .number.precision(.fractionLength(0...2)))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                HStack {
                    Text("Prix du litre (€)")
                    Spacer()
                    TextField("€/L", value: $price, format: .number.precision(.fractionLength(0...3)))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                Toggle("Plein complet", isOn: $full)
                Text("Total : \(f2(liters * price)) €").foregroundStyle(.secondary)
            }
        .keyboardDone()
            .navigationTitle("Nouveau plein")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        guard liters > 0, odo > 0 else { return }
                        store.addFill(FuelFill(date: date, odo: odo, liters: liters, price: price, full: full))
                        dismiss()
                    }
                }
            }
            .onAppear {
                odo = store.settings.odo
                price = store.settings.fuelPrice
            }
        }
    }
}

// MARK: - Relevé carburant

struct FuelLevelForm: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var km: Double = 300
    @State private var text = ""
    @FocusState private var focus: Bool

    private var cons: Double { store.settings.fuelConsL100 }
    private var liters: Double { km * cons / 100 }

    private func set(_ v: Double) {
        km = min(store.maxFuelKm, max(0, v.rounded()))
        text = f0(km)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    heroCard
                    equivalentCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .keyboardDone()
            .background(AppBackground())
            .safeAreaInset(edge: .bottom) {
                Button("Enregistrer le relevé") {
                    let soc = store.socNow() ?? 0
                    store.addReading(soc: soc, rangeKm: nil, fuelKm: km, mode: "Relevé carburant")
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .navigationTitle("Relevé carburant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
            }
            .onAppear { set(store.fuelKm ?? 300) }
        }
    }

    private var fillRatio: Double { store.maxFuelKm > 0 ? km / store.maxFuelKm : 0 }

    private var heroCard: some View {
        GlassCard(title: "Autonomie carburant", subtitle: "tableau de bord") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("0", text: $text)
                    .keyboardType(.numberPad)
                    .focused($focus)
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.leading)
                    .onChange(of: text) { _, t in
                        if let v = Double(t.filter { $0.isNumber }) { km = min(store.maxFuelKm, v) }
                    }
                Text("km").font(.title2.weight(.semibold)).foregroundStyle(.secondary)
            }
            LevelBar(value: fillRatio,
                     colors: fillRatio < 0.15 ? [.red, .orange] : (fillRatio < 0.3 ? [.orange, .yellow] : [.cyan, .blue]),
                     icon: "fuelpump.fill")
            Slider(value: Binding(get: { km }, set: { set($0) }), in: 0...store.maxFuelKm, step: 5)
            HStack(spacing: 8) {
                RoundStepButton(label: "−10") { set(km - 10) }
                RoundStepButton(label: "−1") { set(km - 1) }
                RoundStepButton(label: "+1") { set(km + 1) }
                RoundStepButton(label: "+10") { set(km + 10) }
            }
            HStack(spacing: 6) {
                ForEach([("Vide", 0.0), ("¼", 0.25), ("½", 0.5), ("¾", 0.75), ("Plein", 1.0)], id: \.0) { q in
                    QuickChip(label: q.0, selected: abs(fillRatio - q.1) < 0.01) { set(store.maxFuelKm * q.1) }
                }
            }
        }
    }

    private var equivalentCard: some View {
        GlassCard(title: "Équivalent") {
            CompareRow(title: "Dans le réservoir", value: f1(liters) + " L sur " + f0(store.settings.tankL) + " L")
            CompareRow(title: "Remplissage", value: f0(liters / store.settings.tankL * 100) + " %")
            if let est = store.fuelKm {
                Divider()
                let d = km - est
                CompareRow(title: "Estimation de l’app", value: "≈ " + f0(est) + " km")
                CompareRow(title: "Écart", value: (d >= 0 ? "+" : "−") + f0(abs(d)) + " km", emphasis: deltaColor(d, tolerance: 8))
                Text("En enregistrant, l’app corrige son estimation et apprend ta consommation réelle pour être plus précise ensuite.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let k = store.data.calib.kFuel {
                CompareRow(title: "Coefficient appris", value: "× " + f2(k))
            }
        }
    }
}
