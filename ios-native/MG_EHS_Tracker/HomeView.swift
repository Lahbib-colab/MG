import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.verticalSizeClass) private var vSize
    @State private var showReading = false
    @State private var showCorrect = false

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let soc = store.socNow(ctx.date)
                ZStack {
                    AppBackground(glow: socGlow(soc, charging: store.isCharging, low: store.settings.lowSocAlert))
                    ScrollView {
                        content(now: ctx.date, soc: soc)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 30)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showReading) { ReadingForm() }
            .sheet(isPresented: $showCorrect) { ChargeCorrectForm() }
        }
    }

    // MARK: Contenu

    @ViewBuilder
    private func content(now: Date, soc: Double?) -> some View {
        let hasData = soc != nil
        let s = soc ?? 0
        let ev = store.electricKm(now) ?? 0
        let fk = store.fuelKm ?? 0
        let charging = store.isCharging
        AdaptiveColumns(spacing: vSize == .compact ? 12 : 16) {
            header(soc: soc).fullWidth()
            hero(total: hasData ? ev + fk : nil, ev: ev, fk: fk)

            modePicker

            if hasData {
                batteryCard(now: now, soc: s, charging: charging)
            } else {
                emptyCard
            }

            tripButton

            // Paysage : la prévision de la semaine est masquée pour répartir harmonieusement le reste.
            if hasData && vSize != .compact { WeekForecastCard() }

            if let t = store.trip { tripCard(t, now: now) }

            ForEach(store.alerts, id: \.self) { a in
                Label(a, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .glass(radius: 22)
            }

            ForEach(nextMaint()) { n in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(n.item.name).font(.subheadline.weight(.semibold))
                        Text(n.status.state.label).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "wrench.and.screwdriver").foregroundStyle(.secondary)
                }
                .padding(16)
                .glass(radius: 22)
            }
        }
    }

    // MARK: En-tête

    private func header(soc: Double?) -> some View {
        let sub = store.settings.plate.isEmpty ? "Hybride rechargeable" : store.settings.plate
        let status: String = store.isCharging ? "En charge" : (store.trip != nil ? "En trajet" : (soc == nil ? "Aucun relevé" : "Estimation"))
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.settings.name)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                Text(sub).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text(status)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .glassCapsule(tint: store.isCharging ? .green : nil, interactive: false)
            Button { showReading = true } label: {
                Image(systemName: "plus")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .glassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Nouveau relevé")
        }
        .padding(.top, 8)
    }

    // MARK: Héros

    /// Choix du mode de conduite : Électrique ou Hybride.
    private var modePicker: some View {
        let mode = store.settings.driveMode
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(DriveMode.allCases) { m in
                    Button {
                        withAnimation(.snappy(duration: 0.3)) { store.setDriveMode(m) }
                    } label: {
                        Label(m.label, systemImage: m.icon)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(mode == m ? Color.white : Color.secondary)
                            .background {
                                if mode == m {
                                    Capsule().fill(m == .ev ? Color.cyan.opacity(0.85) : Color.orange.opacity(0.85))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .glassCapsule(interactive: false)
            Text(mode == .ev
                 ? "Électrique forcé : 100 % batterie jusqu'à 15 %, puis hybride simple."
                 : "Hybride auto : ville ≈ 65 % électrique, route ≈ 20 %, autoroute ≈ 5 % ; sous 15 %, hybride simple.")
                .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let c = store.combinedKm {
                Text("Électrique \(f0(store.electricKm() ?? 0)) km · Thermique \(f0(store.fuelKm ?? 0)) km · Combinée \(f0(c)) km")
                    .font(.caption.weight(.semibold)).foregroundStyle(.primary).monospacedDigit()
                    .contentTransition(.numericText()).animation(.snappy(duration: 0.4), value: f0(c))
            }
        }
    }

    private func hero(total: Double?, ev: Double, fk: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("AUTONOMIE TOTALE")
                .font(.caption2.weight(.semibold)).tracking(2)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(total.map { f0($0) } ?? "–")
                    .font(.system(size: vSize == .compact ? 40 : 52, weight: .light, design: .default))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("km").font(.callout.weight(.light)).foregroundStyle(.secondary)
            }
            if store.isCharging {
                ChargeCarView(charging: true, kW: store.data.charge?.powerKW ?? store.plugKW, soc: store.socNow() ?? 0)
                    .padding(.top, vSize == .compact ? 0 : -6)
                    .frame(maxHeight: vSize == .compact ? 150 : nil)
            } else {
                CarSideView()
                    .padding(.top, 4)
                    .frame(maxHeight: vSize == .compact ? 150 : nil)
            }
            HStack(spacing: 12) {
                energyTile(icon: "bolt.fill", label: "Électrique", km: total == nil ? nil : ev,
                           fraction: ev / max(1, store.settings.evKm100), tint: .cyan)
                energyTile(icon: "fuelpump.fill", label: "Carburant", km: store.fuelKm,
                           fraction: fk / max(1, store.maxFuelKm), tint: .orange)
            }
            .padding(.top, 14)
        }
    }

    private func energyTile(icon: String, label: String, km: Double?, fraction: Double, tint: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RingGauge(value: km == nil ? 0 : fraction, tint: [tint.opacity(0.7), tint], lineWidth: 5)
                Image(systemName: icon).font(.caption).foregroundStyle(tint)
            }
            .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(km.map { f0($0) + " km" } ?? "–")
                    .font(.system(.headline, design: .rounded)).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .glass(radius: 24)
    }

    // MARK: Batterie

    private func batteryCard(now: Date, soc: Double, charging: Bool) -> some View {
        let tint = socTint(soc, charging: charging, low: store.settings.lowSocAlert)
        var line = "Dernier relevé"
        var detail = ""
        if let c = store.data.charge {
            // Algorithme intelligent à jour (vitesse apprise), et non le réglage figé au branchement.
            let p = store.chargeParams(kw: c.powerKW)
            let left = BatteryEstimator.minutes(from: soc, to: 100, p)
            let elapsed = now.timeIntervalSince(c.start) / 60
            if soc >= 99.5 {
                line = "Pleine"
            } else {
                line = "Reste " + hoursMinutes(left) + " · pleine vers " + now.addingTimeInterval(left * 60).formatted(date: .omitted, time: .shortened)
            }
            detail = "Branchée depuis " + hoursMinutes(elapsed) + " · +" + f0(max(0, soc - c.soc0)) + " %"
        } else {
            if let r = store.data.readings.filter({ $0.mode != "Relevé carburant" }).max(by: { $0.date < $1.date }) {
                line = r.mode + " · " + r.date.formatted(.relative(presentation: .named))
            }
            if soc < 99.5 {
                let kw = store.plugKW
                detail = "Charge complète en ≈ " + hoursMinutes(store.chargeMinutes(from: soc, to: 100, kw: kw)) + " à " + f1(kw) + " kW"
            }
        }
        let top = HStack(spacing: 22) {
            ZStack {
                RingGauge(value: soc / 100, tint: tint, lineWidth: 14)
                VStack(spacing: -2) {
                    Text(f0(soc))
                        .contentTransition(.numericText())
                        .animation(.snappy(duration: 0.4), value: f0(soc))
                        .font(.system(size: vSize == .compact ? 38 : 46, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("%").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(width: vSize == .compact ? 104 : 128, height: vSize == .compact ? 104 : 128)
            VStack(alignment: .leading, spacing: 6) {
                Text(charging ? "Recharge en cours" : "Batterie")
                    .font(.headline)
                Text(line).font(.subheadline.weight(charging ? .semibold : .regular)).foregroundStyle(charging ? .primary : .secondary)
                if !detail.isEmpty {
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
                if charging, let c = store.data.charge {
                    HStack(spacing: 10) {
                        Label(f1(c.powerKW) + " kW", systemImage: "bolt.fill")
                            .font(.footnote.weight(.semibold)).foregroundStyle(.green)
                        Button { showCorrect = true } label: {
                            Label("Corriger", systemImage: "slider.horizontal.3").font(.footnote.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        return VStack(spacing: 14) {
            top
            plugButton(charging: charging)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 30)
    }

    /// Brancher / Arrêter : intégré au bas de la carte batterie.
    private func plugButton(charging: Bool) -> some View {
        let tint: Color = charging ? .red : .green
        return Button {
            if charging { store.stopCharge() } else { store.startCharge() }
        } label: {
            Label(charging ? "Arrêter la charge" : "Brancher", systemImage: charging ? "stop.fill" : "powerplug.fill")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 42)
                .foregroundStyle(tint)
                .background(Capsule().fill(tint.opacity(0.14)))
                .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: charging)
    }

    /// Démarrer / Je me gare : sous la carte batterie.
    private var tripButton: some View {
        Button {
            if store.trip != nil { store.park() } else { store.startTrip() }
        } label: {
            Label(store.trip != nil ? "Je me gare" : "Démarrer", systemImage: store.trip != nil ? "parkingsign" : "location.fill")
        }
        .buttonStyle(PrimaryButtonStyle(tint: store.trip != nil ? .red : .blue))
    }


    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bienvenue").font(.title3.weight(.semibold))
            Text("Fais un premier relevé de ta batterie pour afficher l’autonomie, ou importe ta sauvegarde de la web app depuis l’onglet Plus.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button { showReading = true } label: { Label("Premier relevé", systemImage: "plus") }
                .buttonStyle(PrimaryButtonStyle(tint: .cyan))
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 30)
    }

    private func tripCard(_ t: TripState, now: Date) -> some View {
        GlassCard(title: "Trajet en cours", subtitle: store.location.isAuthorized ? "GPS actif" : "GPS non autorisé") {
            HStack(spacing: 10) {
                StatTile(label: "Vitesse", value: f0(store.location.speedKmh), unit: "km/h")
                StatTile(label: "Distance", value: f1(t.km), unit: "km")
            }
            HStack(spacing: 10) {
                StatTile(label: "Facteur conso", value: f2(t.emaFactor), unit: "×")
                StatTile(label: "Durée", value: hoursMinutes(now.timeIntervalSince(t.start) / 60))
            }
            // Répartition en direct Électrique / Essence (vitesse lissée par EMA).
            let share = min(1, max(0, t.liveElecShare))
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { g in
                    HStack(spacing: 2) {
                        Capsule().fill(Color.cyan).frame(width: max(4, g.size.width * share))
                        Capsule().fill(Color.orange)
                    }
                }
                .frame(height: 10)
                .animation(.snappy(duration: 0.5), value: share)
                HStack {
                    Label("Électrique \(f0(share * 100)) %", systemImage: "bolt.fill").foregroundStyle(.cyan)
                    Spacer()
                    Label("Essence \(f0((1 - share) * 100)) %", systemImage: "fuelpump.fill").foregroundStyle(.orange)
                }
                .font(.caption.weight(.semibold))
            }
            HStack(spacing: 10) {
                StatTile(label: "Conso élec.", value: f1(t.liveKWh100), unit: "kWh/100")
                StatTile(label: "Conso essence", value: f1(t.liveL100), unit: "L/100")
            }
            Text(HybridModel.band(t.emaKmh > 0 ? t.emaKmh : store.location.speedKmh).rawValue
                 + (t.socEst <= HybridModel.bmsPct + 0.05 ? " · hybride simple (batterie au tampon)" : ""))
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: Entretien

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
