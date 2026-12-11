import SwiftUI
import Charts

/// Carte « Prix du litre » : choix du carburant, évolution, stations les moins chères.
struct FuelPriceCard: View {
    @EnvironmentObject var store: AppStore
    @State private var showAll = false
    @State private var sortByDistance = false

    var body: some View {
        let fp = store.data.fuelPrices
        let kind = store.settings.fuelKind
        GlassCard(title: "Prix du litre", subtitle: subtitle(fp)) {
            Picker("Carburant", selection: Binding(get: { kind }, set: { k in
                withAnimation(.smooth(duration: 0.35)) { store.setFuelKind(k) }
            })) {
                ForEach(FuelKind.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)

            Group {
                if let m = fp.median {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(f3(m) + " €")
                            .font(.system(size: 40, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("/ litre").foregroundStyle(.secondary)
                        if let d = delta(kind, current: m) {
                            Text((d >= 0 ? "+" : "−") + f3(abs(d)))
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background((d > 0 ? Color.orange : Color.green).opacity(0.2), in: Capsule())
                                .foregroundStyle(d > 0 ? Color.orange : Color.green)
                        }
                    }
                } else if let e = fp.error {
                    Text(e).font(.subheadline).foregroundStyle(.secondary)
                    if store.location.authorization == .notDetermined || !store.location.isAuthorized {
                        Button("Autoriser la localisation") { store.location.requestAuthorization() }
                            .font(.subheadline)
                    }
                } else {
                    HStack { ProgressView(); Text("Recherche des stations…").foregroundStyle(.secondary) }
                }

                chart(kind)

                if !fp.stations.isEmpty { stationList(fp) }
            }
            .id(kind)
            .transition(.opacity.combined(with: .offset(y: 8)))
        }
        .animation(.smooth(duration: 0.35), value: kind)
        .task { store.refreshFuelPrices() }
    }

    // MARK: Éléments

    private func subtitle(_ fp: FuelPriceState) -> String {
        guard let u = fp.updatedAt else { return "" }
        return fp.stations.count > 0 ? "\(fp.stations.count) stations · " + u.formatted(.relative(presentation: .named)) : ""
    }

    private func f3(_ v: Double) -> String { String(format: "%.3f", v).replacingOccurrences(of: ".", with: ",") }

    private func delta(_ kind: FuelKind, current: Double) -> Double? {
        let pts = store.data.fuelPrices.history.filter { $0.fuel == kind }.sorted { $0.date < $1.date }
        guard pts.count >= 2 else { return nil }
        let d = current - pts[pts.count - 2].price
        return abs(d) >= 0.0005 ? d : nil
    }

    @ViewBuilder
    private func chart(_ kind: FuelKind) -> some View {
        let pts = store.data.fuelPrices.history.filter { $0.fuel == kind }.sorted { $0.date < $1.date }
        if pts.count >= 2 {
            let lo = pts.map { $0.price }.min() ?? 0
            let hi = pts.map { $0.price }.max() ?? 0
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Évolution du prix").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("min " + f3(lo) + " · max " + f3(hi)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Chart(pts) { p in
                    AreaMark(x: .value("Date", p.date), yStart: .value("Base", lo - 0.02), yEnd: .value("Prix", p.price))
                        .foregroundStyle(LinearGradient(colors: [Color.orange.opacity(0.35), Color.orange.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.catmullRom)
                    LineMark(x: .value("Date", p.date), y: .value("Prix", p.price))
                        .foregroundStyle(Color.orange)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        .interpolationMethod(.catmullRom)
                    PointMark(x: .value("Date", p.date), y: .value("Prix", p.price))
                        .foregroundStyle(Color.orange)
                        .symbolSize(28)
                }
                .chartYScale(domain: (lo - 0.02)...(hi + 0.02))
                .chartPlotStyle { $0.clipped() }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { v in
                        AxisGridLine()
                        AxisValueLabel { if let d = v.as(Double.self) { Text(f3(d)) } }
                    }
                }
                .frame(height: 150)
                .clipped()
            }
        } else {
            let prices = store.data.fuelPrices.stations.map { $0.price }.sorted()
            if prices.count >= 3 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Prix des stations autour de toi").font(.caption).foregroundStyle(.secondary)
                    Chart(Array(prices.enumerated()), id: \.offset) { item in
                        LineMark(x: .value("Rang", item.offset), y: .value("Prix", item.element))
                            .foregroundStyle(Color.orange)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                            .interpolationMethod(.catmullRom)
                        AreaMark(x: .value("Rang", item.offset), yStart: .value("Base", (prices.first ?? 0) - 0.01), yEnd: .value("Prix", item.element))
                            .foregroundStyle(LinearGradient(colors: [Color.orange.opacity(0.3), Color.orange.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.catmullRom)
                    }
                    .chartYScale(domain: ((prices.first ?? 0) - 0.01)...((prices.last ?? 0) + 0.01))
                    .chartPlotStyle { $0.clipped() }
                    .chartXAxis(.hidden)
                    .frame(height: 110)
                    .clipped()
                    Text("La courbe d’évolution dans le temps se construit à chaque jour d’ouverture de l’app.")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func stationList(_ fp: FuelPriceState) -> some View {
        let sorted: [FuelStation] = sortByDistance
            ? fp.stations.sorted { ($0.distKm ?? 1e9) < ($1.distKm ?? 1e9) }
            : fp.stations.sorted { $0.price < $1.price }
        let shown = showAll ? Array(sorted.prefix(15)) : Array(sorted.prefix(3))
        let best = fp.cheapest ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Moins chères").font(.subheadline.weight(.semibold))
                Spacer()
                Picker("Tri", selection: $sortByDistance) {
                    Text("Prix").tag(false)
                    Text("Distance").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 170)
            }
            ForEach(shown) { st in
                let cheap = abs(st.price - best) < 0.0005
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(f3(st.price) + " €")
                                .font(.system(.headline, design: .rounded)).monospacedDigit()
                                .foregroundStyle(cheap ? Color.green : Color.primary)
                            if cheap {
                                Text("Le moins cher").font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.green.opacity(0.2), in: Capsule())
                                    .foregroundStyle(Color.green)
                            }
                        }
                        Text(st.address + (st.city.isEmpty ? "" : " · " + st.city) + (st.distKm.map { " · " + String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",") + " km" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if let la = st.lat, let lo = st.lon {
                        Button {
                            let q = st.address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                            if let u = URL(string: "http://maps.apple.com/?daddr=\(la),\(lo)&q=\(q)&dirflg=d") {
                                UIApplication.shared.open(u)
                            }
                        } label: {
                            Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                .frame(width: 40, height: 40)
                                .glassCapsule(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Itinéraire vers cette station")
                    }
                }
                .padding(12)
                .background(cheap ? Color.green.opacity(0.10) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            if sorted.count > 3 {
                Button(showAll ? "Afficher moins" : "Afficher plus") { withAnimation { showAll.toggle() } }
                    .font(.subheadline)
            }
        }
    }
}
