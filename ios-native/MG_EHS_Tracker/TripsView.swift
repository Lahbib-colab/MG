import SwiftUI
import Charts

/// Trajets GPS : résumé de la semaine, graphique par jour, liste détaillée.
struct TripsView: View {
    @EnvironmentObject var store: AppStore

    struct DayKm: Identifiable {
        var id: Date { day }
        var day: Date
        var km: Double
    }

    private func lastDays(_ n: Int) -> [DayKm] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var out: [DayKm] = []
        for i in stride(from: n - 1, through: 0, by: -1) {
            guard let d = cal.date(byAdding: .day, value: -i, to: today) else { continue }
            let km = store.data.trips.filter { cal.isDate($0.start, inSameDayAs: d) }.reduce(0.0) { $0 + $1.km }
            out.append(DayKm(day: d, km: km))
        }
        return out
    }

    var body: some View {
        let trips = store.data.trips.sorted { $0.start > $1.start }
        let week = lastDays(7)
        let weekKm = week.reduce(0.0) { $0 + $1.km }
        let weekTrips = trips.filter { $0.start > Date().addingTimeInterval(-7 * 86400) }
        let socUsed = weekTrips.reduce(0.0) { $0 + max(0, $1.socStart - $1.socEnd) }
        ScrollView {
            VStack(spacing: 14) {
                GlassCard(title: "Cette semaine") {
                    HStack(spacing: 10) {
                        StatTile(label: "Distance", value: f1(weekKm), unit: "km")
                        StatTile(label: "Trajets", value: "\(weekTrips.count)")
                    }
                    HStack(spacing: 10) {
                        StatTile(label: "Batterie utilisée", value: f0(socUsed), unit: "%")
                        StatTile(label: "Vitesse moy.", value: weekTrips.isEmpty ? "–" : f0(weekTrips.reduce(0.0) { $0 + $1.avgKmh } / Double(weekTrips.count)), unit: "km/h")
                    }
                    Chart(week) { d in
                        BarMark(x: .value("Jour", d.day, unit: .day), y: .value("km", d.km))
                            .foregroundStyle(Color.cyan.gradient)
                            .cornerRadius(6)
                    }
                    .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                    .frame(height: 140)
                }
                GlassCard(title: "Historique", subtitle: "\(trips.count)") {
                    if trips.isEmpty {
                        Text("Aucun trajet. Appuie sur « Démarrer » sur l’accueil au départ.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(trips.prefix(40)) { t in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(t.start.formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(f1(t.km) + " km").font(.subheadline.weight(.semibold)).monospacedDigit()
                                if let sc = DriveAnalysis.tripScore(t) {
                                    Text("\(sc)")
                                        .font(.caption.weight(.bold)).monospacedDigit()
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 8).padding(.vertical, 2)
                                        .background(DriveAnalysis.grade(sc).color, in: Capsule())
                                }
                            }
                            if let b = t.bins, b.reduce(0, +) > 0 {
                                SpeedBar(bins: b)
                            }
                            Text("moy. \(f0(t.avgKmh)) km/h · max \(f0(t.maxKmh)) km/h · batterie \(f0(t.socStart)) → \(f0(t.socEnd)) %")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button(role: .destructive) {
                                store.data.trips.removeAll { $0.id == t.id }
                            } label: { Label("Supprimer ce trajet", systemImage: "trash") }
                        }
                        .swipeDelete("Supprimer ce trajet", message: "Les statistiques de la semaine seront recalculées.") {
                            store.data.trips.removeAll { $0.id == t.id }
                        }
                        Divider()
                    }
                    if !trips.isEmpty {
                        Text("Glisse un trajet vers la gauche (ou appui long) pour le supprimer.").font(.caption).foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(AppBackground())
        .navigationTitle("Trajets")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Historique des recharges : énergie, coût et courbe par session.
struct ChargeLogView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        let log = store.data.chargeLog.sorted { $0.start > $1.start }
        let kwh = log.reduce(0.0) { $0 + $1.kWh }
        let cost = log.reduce(0.0) { $0 + $1.cost }
        ScrollView {
            VStack(spacing: 14) {
                GlassCard(title: "Total") {
                    HStack(spacing: 10) {
                        StatTile(label: "Recharges", value: "\(log.count)")
                        StatTile(label: "Énergie", value: f1(kwh), unit: "kWh")
                    }
                    HStack(spacing: 10) {
                        StatTile(label: "Coût estimé", value: f2(cost), unit: "€")
                        StatTile(label: "Coût moyen", value: log.isEmpty ? "–" : f2(cost / Double(log.count)), unit: "€")
                    }
                    if log.count >= 2 {
                        Chart(log.reversed()) { e in
                            BarMark(x: .value("Date", e.start, unit: .day), y: .value("kWh", e.kWh))
                                .foregroundStyle(Color.green.gradient)
                                .cornerRadius(5)
                        }
                        .frame(height: 140)
                    }
                }
                GlassCard(title: "Sessions", subtitle: "\(log.count)") {
                    if log.isEmpty {
                        Text("Aucune recharge enregistrée. Utilise « Brancher » puis « Arrêter » (ou laisse la charge se terminer).")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(log.prefix(50)) { e in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(e.start.formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(f1(e.kWh) + " kWh · " + f2(e.cost) + " €").font(.subheadline).monospacedDigit()
                            }
                            Text("\(e.place) · \(f1(e.kw)) kW · \(f0(e.soc0)) → \(f0(e.soc1)) % · \(hoursMinutes(e.end.timeIntervalSince(e.start) / 60))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .swipeDelete("Supprimer cette recharge", message: "Les totaux seront recalculés.") {
                            store.data.chargeLog.removeAll { $0.id == e.id }
                        }
                        Divider()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(AppBackground())
        .navigationTitle("Recharges")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Barre des tranches de vitesse d'un trajet.
struct SpeedBar: View {
    let bins: [Double]

    var body: some View {
        let tot = max(0.0001, bins.reduce(0, +))
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(0..<5, id: \.self) { i in
                    if bins[i] > 0 {
                        Rectangle()
                            .fill(DriveAnalysis.colors[i])
                            .frame(width: max(2, geo.size.width * bins[i] / tot))
                    }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 5)
    }
}
