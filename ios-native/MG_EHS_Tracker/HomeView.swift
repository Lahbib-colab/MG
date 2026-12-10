import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @State private var showReading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    content(now: ctx.date)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(AppBackground())
            .navigationTitle(store.settings.name)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showReading = true } label: { Image(systemName: "plus.circle.fill") }
                        .accessibilityLabel("Nouveau relevé")
                }
            }
            .sheet(isPresented: $showReading) { ReadingForm() }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let soc = store.socNow(now) ?? 0
        let ev = store.electricKm(now) ?? 0
        let fk = store.fuelKm ?? 0
        let evMax = max(1, store.settings.evKm100)
        let charging = store.isCharging
        VStack(spacing: 14) {
            ForEach(store.alerts, id: \.self) { a in
                Label(a, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            GlassCard(title: "Autonomie totale", subtitle: store.latestReading == nil ? "Aucun relevé" : (charging ? "En charge" : (store.trip != nil ? "En trajet" : "Estimation"))) {
                HStack(spacing: 18) {
                    ZStack {
                        RingGauge(value: soc / 100, tint: socTint(soc, charging: charging, low: store.settings.lowSocAlert), lineWidth: 16)
                        VStack(spacing: 0) {
                            Text("\(f0(soc))")
                                .font(.system(size: 44, weight: .bold, design: .rounded))
                                .contentTransition(.numericText())
                            Text("% batterie").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 150, height: 150)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(f0(ev + fk))")
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                        Text("km au total").font(.subheadline).foregroundStyle(.secondary)
                        if let c = store.data.charge {
                            let p = ChargeParams(usableKWh: store.settings.usableKWh, powerKW: c.powerKW, efficiency: c.efficiency, kCharge: c.kCharge)
                            let left = BatteryEstimator.minutes(from: soc, to: 100, p)
                            Text("Plein dans \(hoursMinutes(left))")
                                .font(.footnote.weight(.semibold)).foregroundStyle(.mint)
                        }
                    }
                }
                HStack(spacing: 12) {
                    rangeGauge(title: "Électrique", km: ev, value: ev / evMax, tint: .cyan)
                    rangeGauge(title: "Carburant", km: fk, value: fk / max(1, store.maxFuelKm), tint: .orange)
                }
            }

            HStack(spacing: 12) {
                Button {
                    if charging { store.stopCharge() } else { store.startCharge() }
                } label: {
                    Label(charging ? "Arrêter" : "Brancher", systemImage: charging ? "stop.fill" : "powerplug.fill")
                }
                .buttonStyle(PrimaryButtonStyle(tint: charging ? .red : .green))

                Button {
                    if store.trip != nil { store.stopTrip() } else { store.startTrip() }
                } label: {
                    Label(store.trip != nil ? "Je me gare" : "Démarrer", systemImage: store.trip != nil ? "parkingsign" : "location.fill")
                }
                .buttonStyle(PrimaryButtonStyle(tint: store.trip != nil ? .red : .blue))
            }

            if let t = store.trip {
                GlassCard(title: "Trajet en cours", subtitle: store.location.isAuthorized ? "GPS actif" : "GPS non autorisé") {
                    HStack(spacing: 10) {
                        StatTile(label: "Vitesse", value: f0(store.location.speedKmh), unit: "km/h")
                        StatTile(label: "Distance", value: f1(t.km), unit: "km")
                    }
                    HStack(spacing: 10) {
                        StatTile(label: "Facteur conso", value: f2(t.emaFactor), unit: "×")
                        StatTile(label: "Durée", value: hoursMinutes(now.timeIntervalSince(t.start) / 60))
                    }
                }
            }

            ForEach(nextMaint()) { n in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.item.name).font(.subheadline.weight(.semibold))
                        Text(n.status.state.label).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private func rangeGauge(title: String, km: Double, value: Double, tint: Color) -> some View {
        Gauge(value: min(1, max(0, value))) {
            Text(title)
        } currentValueLabel: {
            Text("\(f0(km)) km")
        }
        .gaugeStyle(.accessoryLinearCapacity)
        .tint(tint)
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    struct NextMaint: Identifiable {
        var item: MaintItem
        var status: MaintStatus
        var id: String { item.id }
    }

    private func nextMaint() -> [NextMaint] {
        let s = store.settings
        var out: [NextMaint] = []
        for m in store.data.maint {
            let st = Maintenance.status(m, odo: s.odo, reg: s.regDate)
            if st.state == .overdue || st.state == .soon { out.append(NextMaint(item: m, status: st)) }
        }
        return Array(out.prefix(3))
    }
}
