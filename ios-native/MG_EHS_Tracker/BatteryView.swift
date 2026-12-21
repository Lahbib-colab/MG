import SwiftUI
import Charts

struct BatteryView: View {
    @EnvironmentObject var store: AppStore
    @State private var showReading = false
    @State private var readingToDelete: UUID? = nil
    @State private var askResetEV = false

    var body: some View {
        NavigationStack {
            ScrollView {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    AdaptiveColumns(spacing: 14) {
                        chargeCard(now: ctx.date)
                        SmartChargeCard()
                        sourceCard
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
                        .buttonStyle(TapStyle())
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .background(AppBackground())
            .navigationTitle("Batterie")
            .toolbar(.hidden, for: .navigationBar)   // pas de titre : plus d'espace et une transition floue plus nette
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showReading = true } label: { Image(systemName: "plus.circle.fill") }
                        .accessibilityLabel("Nouveau relevé")
                }
            }
            .sheet(isPresented: $showReading) { ReadingForm() }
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
                    .buttonStyle(TapStyle())
                    .glassCapsule(tint: s.place == p ? .cyan : nil, interactive: true)
                }
            }
            .disabled(store.isCharging)
            placeAutoRow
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

    /// Détection automatique du lieu de charge par GPS.
    private var placeAutoRow: some View {
        let s = store.settings
        let homeOK = store.savedPlace(.home) != nil
        let workOK = store.savedPlace(.work) != nil
        return VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { store.data.settings.autoPlace }, set: { store.data.settings.autoPlace = $0; if $0 { store.refreshPlace() } })) {
                Label("Lieu choisi automatiquement (GPS)", systemImage: "location.fill").font(.subheadline.weight(.semibold))
            }
            if s.autoPlace {
                HStack(spacing: 8) {
                    StatusPill(text: homeOK ? "Domicile ✓" : "Domicile à définir", color: homeOK ? .green : .orange)
                    StatusPill(text: workOK ? "Travail ✓" : "Travail à définir", color: workOK ? .green : .orange)
                    Spacer(minLength: 0)
                    Menu {
                        Button { store.saveCurrentPlace(.home) } label: { Label("Ici = Domicile", systemImage: "house.fill") }
                        Button { store.saveCurrentPlace(.work) } label: { Label("Ici = Travail", systemImage: "building.2.fill") }
                    } label: {
                        Label("Définir ici", systemImage: "mappin.and.ellipse").font(.footnote.weight(.semibold))
                    }
                }
                Text(store.hasSavedPlaces
                     ? "Près du domicile ou du travail (\(f0(s.placeRadius)) m) : lieu et puissance choisis tout seuls. Ailleurs : Autre. Si tu choisis un lieu à la main, il est gardé jusqu’à ce que tu changes de zone."
                     : "Va à ton domicile ou à ton travail et touche « Définir ici », ou choisis simplement Domicile / Travail une première fois sur place : la position est mémorisée.")
                    .font(.footnote).foregroundStyle(.secondary)
                if !store.location.isAuthorized {
                    Button("Autoriser la localisation") { store.location.requestAuthorization() }
                        .font(.footnote.weight(.semibold))
                }
            }
        }
    }

    private func binding<T>(_ kp: WritableKeyPath<VehicleSettings, T>) -> Binding<T> {
        Binding(get: { store.data.settings[keyPath: kp] }, set: { store.data.settings[keyPath: kp] = $0; store.syncPreset() })
    }

    // MARK: Ajustement manuel

    private var adjustCard: some View {
        let cal = store.data.calib
        return GlassCard(title: "Calibrage électrique", subtitle: cal.samples == 0 ? "Aucun relevé" : "\(cal.samples) relevé(s)") {
            Text("Compare le % et l’autonomie affichés par la voiture à l’estimation de l’app pour l’affiner. Ne concerne que le mode électrique.")
                .font(.footnote).foregroundStyle(.secondary)
            Button { showReading = true } label: {
                Label("Nouveau relevé de batterie", systemImage: "plus.circle.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftButtonStyle())
            HStack {
                Text("Coefficient autonomie ×\(f2(cal.kRange)) · charge ×\(f2(cal.kCharge))")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
                if cal.samples > 0 {
                    Button("Réinitialiser", role: .destructive) { askResetEV = true }
                        .font(.footnote)
                        .tapTarget()
                }
            }
        }
        .confirmationDialog("Réinitialiser le calibrage électrique ?", isPresented: $askResetEV, titleVisibility: .visible) {
            Button("Réinitialiser", role: .destructive) { store.resetEVCalibration() }
            Button("Annuler", role: .cancel) {}
        } message: { Text("L’apprentissage hybride et carburant n’est pas touché.") }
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
                }
                .swipeDelete("Supprimer ce relevé", confirm: false) { readingToDelete = r.id }
                Divider()
            }
            let hidden = store.data.readings.count - list.count
            if hidden > 0 {
                Text("\(hidden) relevé\(hidden > 1 ? "s" : "") plus ancien\(hidden > 1 ? "s" : "") conservé\(hidden > 1 ? "s" : "") en mémoire (utilisés pour le calibrage et les statistiques).")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .confirmationDialog("Supprimer ce relevé ?", isPresented: Binding(get: { readingToDelete != nil }, set: { if !$0 { readingToDelete = nil } }), titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let id = readingToDelete { store.deleteReading(id) }
                readingToDelete = nil
            }
            Button("Annuler", role: .cancel) { readingToDelete = nil }
        } message: { Text("Il ne sera plus pris en compte dans le calibrage ni les statistiques.") }
    }
}
