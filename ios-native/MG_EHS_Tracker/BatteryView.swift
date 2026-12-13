import SwiftUI
import Charts

struct BatteryView: View {
    @EnvironmentObject var store: AppStore
    @State private var showReading = false
    @State private var manualSoc: Double = 50
    @State private var manualRange: Int = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    VStack(spacing: 14) {
                        chargeCard(now: ctx.date)
                        SmartChargeCard()
                        sourceCard
                        curveCard(now: ctx.date)
                        SavingsCard()
                        adjustCard
                        readingsCard
                        NavigationLink { ChargeLogView() } label: {
                            HStack {
                                Label("Historique des recharges", systemImage: "chart.bar.fill")
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(18)
                            .glass(radius: 24)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .background(AppBackground())
            .navigationTitle("Batterie")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showReading = true } label: { Image(systemName: "plus.circle.fill") }
                        .accessibilityLabel("Nouveau relevé")
                }
            }
            .sheet(isPresented: $showReading) { ReadingForm() }
            .onAppear {
                manualSoc = (store.socNow() ?? 50).rounded()
            }
        }
    }

    // MARK: Charge

    private func chargeCard(now: Date) -> some View {
        let soc = store.socNow(now) ?? 0
        let charging = store.isCharging
        let p = store.chargeParams(kw: store.data.charge?.powerKW)
        let left = BatteryEstimator.minutes(from: soc, to: 100, p)
        let kwh = BatteryEstimator.gridKWh(from: soc, to: 100, p)
        let eta = now.addingTimeInterval(left * 60)
        let lead = charging ? "En charge" : "Si tu branches maintenant"
        let etaText = lead + " : 100 % vers " + eta.formatted(date: .omitted, time: .shortened)
        return GlassCard(title: "Charge", subtitle: charging ? "En cours" : "Estimation") {
            HStack(alignment: .firstTextBaseline) {
                Text(soc >= 99.5 ? "Pleine" : "≈ \(hoursMinutes(left))")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                Spacer()
                Text("\(f0(soc)) %")
                    .font(.system(.title, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if soc < 99.5 {
                Text(etaText)
                    .font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                StatTile(label: "Énergie à ajouter", value: f1(kwh), unit: "kWh")
                StatTile(label: "Coût estimé", value: f2(kwh * store.settings.elecPrice), unit: "€")
            }
            Button {
                if charging { store.stopCharge() } else { store.startCharge() }
            } label: {
                Label(charging ? "Arrêter la charge" : "Brancher maintenant", systemImage: charging ? "stop.fill" : "powerplug.fill")
            }
            .buttonStyle(PrimaryButtonStyle(tint: charging ? .red : .green))
        }
    }

    // MARK: Source de charge

    private var sourceCard: some View {
        let s = store.settings
        let kw = store.plugKW
        return GlassCard(title: "Lieu de charge", subtitle: "\(f2(kw)) kW") {
            HStack(spacing: 8) {
                ForEach(PlaceKind.allCases) { p in
                    Button { store.selectPlace(p) } label: {
                        Label(p.label, systemImage: p.icon)
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.plain)
                    .glassCapsule(tint: s.place == p ? .cyan : nil, interactive: true)
                }
            }
            .disabled(store.isCharging)
            Picker("Source de charge", selection: binding(\.plug)) {
                ForEach(PlugType.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(store.isCharging)

            switch s.plug {
            case .domestic:
                Picker("Intensité", selection: binding(\.domesticAmps)) {
                    Text("8 A · 1,8 kW").tag(8)
                    Text("10 A · 2,3 kW").tag(10)
                }
                .pickerStyle(.segmented)
            case .reinforced:
                Toggle("Câble compatible 16 A (Green’up)", isOn: binding(\.cableGreenUp))
                if !s.cableGreenUp {
                    Text("Câble d’origine : limité à 10 A, donc 2,3 kW même sur prise renforcée.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            case .station:
                Stepper("Puissance de la borne : \(f1(s.stationKW)) kW", value: binding(\.stationKW), in: 1.4...7.4, step: 0.1)
                if s.stationKW > s.vehicleAcMaxKW {
                    Text("Limité par le chargeur embarqué (\(f1(s.vehicleAcMaxKW)) kW).")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Text("Temps de charge calculé en deux phases (courant constant jusqu’à 97 %, puis fin plus lente) et calibré sur tes charges de référence.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func binding<T>(_ kp: WritableKeyPath<VehicleSettings, T>) -> Binding<T> {
        Binding(get: { store.data.settings[keyPath: kp] }, set: { store.data.settings[keyPath: kp] = $0; store.syncPreset() })
    }

    // MARK: Courbe

    private func curveCard(now: Date) -> some View {
        let c = store.data.charge
        let start = c?.soc0 ?? (store.socNow(now) ?? 0)
        let p = store.chargeParams(kw: c?.powerKW)
        let pts = BatteryEstimator.curve(from: start, to: 100, p)
        let elapsed = c.map { now.timeIntervalSince($0.start) / 60 }
        return GlassCard(title: "Courbe de recharge", subtitle: "\(f0(start)) → 100 %") {
            Chart {
                ForEach(pts) { pt in
                    AreaMark(x: .value("Minutes", pt.minute), y: .value("Batterie", pt.soc)).interpolationMethod(.catmullRom)
                        .foregroundStyle(LinearGradient(colors: [Color.cyan.opacity(0.35), Color.cyan.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Minutes", pt.minute), y: .value("Batterie", pt.soc)).interpolationMethod(.catmullRom)
                        .foregroundStyle(Color.cyan)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                if let e = elapsed {
                    RuleMark(x: .value("Maintenant", e))
                        .foregroundStyle(Color.green)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
            .chartYScale(domain: 0...100)
            .chartYAxisLabel("%")
            .chartXAxisLabel("minutes")
            .frame(height: 180)
        }
    }

    // MARK: Ajustement manuel

    private var adjustCard: some View {
        let cal = store.data.calib
        return GlassCard(title: "Ajuster", subtitle: cal.samples == 0 ? "Calibrage : aucun" : "Calibrage : \(cal.samples) relevé(s)") {
            HStack {
                Text("% réel").font(.subheadline)
                Spacer()
                Text("\(f0(manualSoc)) %").font(.system(.title3, design: .rounded).weight(.semibold))
            }
            Slider(value: $manualSoc, in: 0...100, step: 1)
            Stepper(manualRange == 0 ? "Autonomie constatée : non renseignée" : "Autonomie constatée : \(manualRange) km",
                    value: $manualRange, in: 0...80)
            Button("Enregistrer et calibrer") {
                store.addReading(soc: manualSoc, rangeKm: manualRange > 0 ? Double(manualRange) : nil, fuelKm: nil, mode: "Relevé")
                manualRange = 0
            }
            .buttonStyle(SoftButtonStyle())
            HStack {
                Text("Coefficient autonomie ×\(f2(cal.kRange)) · charge ×\(f2(cal.kCharge))")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
                if cal.samples > 0 {
                    Button("Réinitialiser", role: .destructive) { store.resetCalibration() }
                        .font(.footnote)
                }
            }
        }
    }

    // MARK: Relevés

    private var readingsCard: some View {
        let list = store.data.readings.sorted { $0.date > $1.date }.prefix(5)
        return GlassCard(title: "Relevés", subtitle: "\(store.data.readings.count)") {
            if list.isEmpty {
                Text("Aucun relevé pour l’instant.").foregroundStyle(.secondary)
            }
            ForEach(Array(list)) { r in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(f0(r.soc)) %  ·  \(r.mode)").font(.subheadline.weight(.semibold))
                        Text(r.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if r.estimated { Text("estimé").font(.caption2).foregroundStyle(.secondary) }
                    Button(role: .destructive) { store.deleteReading(r.id) } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Supprimer ce relevé")
                }
                Divider()
            }
            let hidden = store.data.readings.count - list.count
            if hidden > 0 {
                Text("\(hidden) relevé\(hidden > 1 ? "s" : "") plus ancien\(hidden > 1 ? "s" : "") conservé\(hidden > 1 ? "s" : "") en mémoire (utilisés pour le calibrage et les statistiques).")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
