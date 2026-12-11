import SwiftUI
import Charts

struct ConsoView: View {
    @EnvironmentObject var store: AppStore
    @State private var showFill = false
    @State private var showFuelLevel = false
    @State private var chart = 0

    var body: some View {
        NavigationStack {
            let c = store.consumption()
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        StatTile(label: "Moyenne", value: c.avg.map { f1($0) } ?? "–", unit: "L/100 km")
                        StatTile(label: "Dernier plein", value: c.rows.last.map { f1($0.cons) } ?? "–", unit: "L/100 km")
                    }
                    HStack(spacing: 12) {
                        Button { showFill = true } label: { Label("Plein", systemImage: "plus") }
                            .buttonStyle(PrimaryButtonStyle(tint: .orange))
                        Button { showFuelLevel = true } label: { Label("Relevé carburant", systemImage: "fuelpump") }
                            .buttonStyle(SoftButtonStyle())
                    }
                    fuelStateCard
                    FuelPriceCard()
                    if !store.data.fills.isEmpty { chartCard(c.rows) }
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
            .sheet(isPresented: $showFill) { FillForm() }
            .sheet(isPresented: $showFuelLevel) { FuelLevelForm() }
        }
    }

    private var fuelStateCard: some View {
        let l = store.fuelLiters
        let k = store.fuelKm
        return GlassCard(title: "Carburant", subtitle: "Prix du litre \(f2(store.settings.fuelPrice)) €") {
            if let l = l, let k = k {
                Gauge(value: min(1, l / store.settings.tankL)) {
                    Text("Réservoir")
                } currentValueLabel: {
                    Text("\(f0(l)) L · ≈ \(f0(k)) km")
                }
                .gaugeStyle(.accessoryLinearCapacity)
                .tint(.orange)
            } else {
                Text("Enregistre un plein ou un relevé carburant pour estimer l’autonomie thermique.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func chartCard(_ rows: [AppStore.ConsRow]) -> some View {
        let fills = store.data.fills.sorted { $0.date < $1.date }
        return GlassCard(title: "Courbes") {
            Picker("Graphique", selection: $chart) {
                Text("Consommation").tag(0)
                Text("Coût/100 km").tag(1)
                Text("Dépenses").tag(2)
            }
            .pickerStyle(.segmented)
            Chart {
                if chart == 2 {
                    ForEach(monthly(fills)) { m in
                        BarMark(x: .value("Mois", m.month, unit: .month), y: .value("€", m.total))
                            .foregroundStyle(Color.orange.gradient)
                            .cornerRadius(5)
                    }
                } else {
                    ForEach(rows) { r in
                        BarMark(x: .value("Date", r.date, unit: .day),
                                y: .value(chart == 0 ? "L/100" : "€/100", chart == 0 ? r.cons : r.cost100))
                            .foregroundStyle(chart == 0 ? Color.orange.gradient : Color.pink.gradient)
                    }
                }
            }
            .chartYScale(domain: .automatic(includesZero: true))
            .chartPlotStyle { $0.clipped() }
            .frame(height: 190)
            .clipped()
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
                        Button(role: .destructive) { store.deleteFill(f.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Supprimer ce plein")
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
                Divider()
            }
        }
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

    var body: some View {
        NavigationStack {
            Form {
                Section("Autonomie carburant affichée") {
                    Text("\(f0(km)) km").font(.system(size: 40, weight: .bold, design: .rounded))
                    Slider(value: $km, in: 0...store.maxFuelKm, step: 10)
                    Text("≈ \(f1(km * store.settings.fuelConsL100 / 100)) L dans le réservoir")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Relevé carburant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        let soc = store.socNow() ?? 0
                        store.addReading(soc: soc, rangeKm: nil, fuelKm: km, mode: "Relevé carburant")
                        dismiss()
                    }
                }
            }
            .onAppear { if let f = store.fuelKm { km = (f / 10).rounded() * 10 } }
        }
    }
}
