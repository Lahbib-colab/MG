import SwiftUI

/// Algorithme intelligent du temps de charge : affiche la vitesse apprise, les références utilisées
/// et permet de caler l'app sur le temps annoncé par la voiture.
struct SmartChargeCard: View {
    @EnvironmentObject var store: AppStore
    @State private var minutesAnnounced = 165
    @State private var confirm = false
    @State private var showCorrect = false

    /// 0 = modèle de base … 4 = très fiable.
    private func confidence(_ sk: (k: Double, count: Int, exact: Int)) -> (level: Int, label: String, color: Color) {
        if sk.count == 0 { return (0, "Modèle de base", .gray) }
        if sk.exact >= 3 { return (4, "Très fiable", .green) }
        if sk.exact >= 1 { return (3, "Fiable", .mint) }
        if sk.count >= 3 { return (2, "Correcte", .yellow) }
        return (1, "À affiner", .orange)
    }

    var body: some View {
        let soc = store.socNow() ?? 0
        let kw = store.data.charge?.powerKW ?? store.plugKW
        let sk = store.smartK(kw: kw)
        let est = store.chargeMinutes(from: soc, to: 100, kw: kw)
        let refs = (store.data.calib.refs ?? []).sorted { $0.date > $1.date }
        let conf = confidence(sk)
        return GlassCard {
            header(conf: conf)
            hero(soc: soc, kw: kw, est: est)
            tiles(soc: soc, kw: kw, sk: sk)
            confidenceMeter(conf: conf, sk: sk)
            if store.data.charge != nil {
                Button { showCorrect = true } label: { Label("Caler sur la voiture", systemImage: "scope") }
                    .buttonStyle(SoftButtonStyle())
            } else if soc < 97 { announce(soc: soc, kw: kw) }
            if !refs.isEmpty { references(refs) }
        }
        .sensoryFeedback(.success, trigger: confirm)
        .sheet(isPresented: $showCorrect) { ChargeCorrectForm() }
        .onAppear { if minutesAnnounced == 165 { minutesAnnounced = Int(est.rounded() / 5) * 5 } }
    }

    // MARK: Sections

    private func header(conf: (level: Int, label: String, color: Color)) -> some View {
        HStack(spacing: 12) {
            AlgoLogo(size: 48)
            VStack(alignment: .leading, spacing: 1) {
                Text("Algorithme intelligent").font(.headline)
                Text("Apprend la vitesse de charge de ta prise").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(conf.label)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(conf.color.opacity(0.18), in: Capsule())
                .foregroundStyle(conf.color)
        }
    }

    private func hero(soc: Double, kw: Double, est: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(soc >= 99.5 ? "BATTERIE" : "CHARGE COMPLÈTE DANS")
                .font(.caption2.weight(.semibold)).tracking(1.5).foregroundStyle(.secondary)
            Text(soc >= 99.5 ? "Pleine" : hoursMinutes(est))
                .font(.system(size: 50, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: Int(est))
            LevelBar(value: soc / 100, colors: [.cyan, .green], icon: "bolt.fill", height: 36)
            HStack {
                Text("\(f0(soc)) % → 100 %").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                if soc < 99.5 {
                    Text("fin vers " + Date().addingTimeInterval(est * 60).formatted(date: .omitted, time: .shortened))
                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func tile(icon: String, tint: Color, value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.subheadline).foregroundStyle(tint)
            Text(value).font(.system(.headline, design: .rounded)).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func tiles(soc: Double, kw: Double, sk: (k: Double, count: Int, exact: Int)) -> some View {
        let delta = (sk.k - 1) * 100
        let speed = abs(delta) < 1 ? "= modèle" : (delta > 0 ? "+" : "−") + f0(abs(delta)) + " %"
        return HStack(spacing: 10) {
            tile(icon: "powerplug.fill", tint: .green, value: f1(kw) + " kW", label: "Prise")
            tile(icon: "speedometer", tint: .cyan, value: "× " + f2(sk.k), label: "Vitesse · " + speed)
            tile(icon: "list.bullet.rectangle", tint: .purple, value: "\(sk.count)", label: sk.exact > 0 ? "\(sk.exact) sur cette prise" : "références")
        }
    }

    private func confidenceMeter(conf: (level: Int, label: String, color: Color), sk: (k: Double, count: Int, exact: Int)) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                ForEach(1...4, id: \.self) { i in
                    Capsule().fill(i <= conf.level ? conf.color : Color.primary.opacity(0.1)).frame(height: 6)
                }
            }
            Text(sk.count == 0 ? "Aucune charge de référence : le modèle de base est utilisé."
                 : (sk.exact > 0 ? "Appris sur \(sk.exact) charge\(sk.exact > 1 ? "s" : "") à cette puissance."
                    : "Aucune référence à cette puissance : conversion depuis les autres charges."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func announce(soc: Double, kw: Double) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Label("Caler sur la voiture", systemImage: "scope").font(.subheadline.weight(.semibold))
            Text("Temps annoncé de \(f0(soc)) % à 100 %").font(.caption).foregroundStyle(.secondary)
            Text(hoursMinutes(Double(minutesAnnounced)))
                .font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText(value: Double(minutesAnnounced)))
                .animation(.snappy, value: minutesAnnounced)
            HStack(spacing: 8) {
                RoundStepButton(label: "−1 h") { minutesAnnounced = max(0, minutesAnnounced - 60) }
                RoundStepButton(label: "−5") { minutesAnnounced = max(0, minutesAnnounced - 5) }
                RoundStepButton(label: "+5") { minutesAnnounced = min(14 * 60, minutesAnnounced + 5) }
                RoundStepButton(label: "+1 h") { minutesAnnounced = min(14 * 60, minutesAnnounced + 60) }
            }
            Button {
                store.addChargeRef(ChargeRef(date: Date(), kw: kw, s0: soc, s1: 100, minutes: Double(minutesAnnounced), source: "voiture"))
                confirm.toggle()
            } label: { Label("Caler l’algorithme", systemImage: "sparkles") }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(minutesAnnounced < 10)
                .opacity(minutesAnnounced < 10 ? 0.5 : 1)
            Text("La voiture annonce souvent un temps prudent : une charge chronométrée (début → fin) pèse deux fois plus qu’un temps annoncé.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func references(_ refs: [ChargeRef]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("Références").font(.subheadline.weight(.semibold))
            ForEach(refs.prefix(6)) { r in
                HStack(spacing: 12) {
                    Image(systemName: r.source == "voiture" ? "car.fill" : "stopwatch.fill")
                        .font(.footnote).foregroundStyle(r.source == "voiture" ? Color.orange : Color.green)
                        .frame(width: 30, height: 30)
                        .background((r.source == "voiture" ? Color.orange : Color.green).opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(f0(r.s0)) → \(f0(r.s1)) % · \(f1(r.kw)) kW · \(hoursMinutes(r.minutes))")
                            .font(.footnote.weight(.semibold))
                        Text((r.source == "voiture" ? "annoncé par la voiture" : "charge mesurée") + " · " + r.date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .swipeDelete("Supprimer cette référence", confirm: false) { store.deleteChargeRef(r.id) }
            }
        }
    }
}

/// Correction du niveau pendant une charge : le niveau lu dans la voiture remplace l'estimation, et l'app recalcule le temps restant.
struct ChargeCorrectForm: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var soc: Double = 50
    @State private var touched = false          // niveau réglé à la main
    @State private var useAnnounced = false
    @State private var minutes = 180

    private func setSoc(_ v: Double) { soc = min(100, max(0, v.rounded())); touched = true }
    private var announced: Double? { useAnnounced && soc < 97 ? Double(minutes) : nil }
    /// Avec un temps annoncé seul, le niveau reste une estimation : il ne doit pas devenir une mesure.
    private var measured: Bool { touched || !useAnnounced }

    private var announceCard: some View {
        GlassCard(title: "Temps annoncé par la voiture", subtitle: "jusqu'à 100 %") {
            Toggle("Utiliser ce temps", isOn: $useAnnounced.animation(.snappy))
            if useAnnounced {
                Text(hoursMinutes(Double(minutes)))
                    .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(minutes)))
                    .animation(.snappy, value: minutes)
                HStack(spacing: 8) {
                    RoundStepButton(label: "−1 h") { minutes = max(10, minutes - 60) }
                    RoundStepButton(label: "−5") { minutes = max(10, minutes - 5) }
                    RoundStepButton(label: "+5") { minutes = min(14 * 60, minutes + 5) }
                    RoundStepButton(label: "+1 h") { minutes = min(14 * 60, minutes + 60) }
                }
                Text("Vérifie aussi le niveau ci-dessus. La voiture étant souvent prudente, ce temps compte deux fois moins qu'une charge mesurée : le résultat peut donc différer un peu.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    var body: some View {
        NavigationStack {
            let est = store.socNow() ?? 0
            let kw = store.data.charge?.powerKW ?? store.plugKW
            ScrollView {
                VStack(spacing: 14) {
                    GlassCard(title: "Niveau lu dans la voiture", subtitle: "pendant la charge") {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(Int(soc))")
                                .font(.system(size: 72, weight: .bold, design: .rounded))
                                .contentTransition(.numericText(value: soc))
                                .animation(.snappy, value: soc)
                            Text("%").font(.title2.weight(.semibold)).foregroundStyle(.secondary)
                            Spacer()
                        }
                        LevelBar(value: soc / 100, colors: [.cyan, .green], icon: "bolt.fill")
                        Slider(value: Binding(get: { soc }, set: { setSoc($0) }), in: 0...100, step: 1)
                        HStack(spacing: 8) {
                            RoundStepButton(label: "−5") { setSoc(soc - 5) }
                            RoundStepButton(label: "−1") { setSoc(soc - 1) }
                            RoundStepButton(label: "+1") { setSoc(soc + 1) }
                            RoundStepButton(label: "+5") { setSoc(soc + 5) }
                        }
                    }
                    if soc < 97 { announceCard }
                    GlassCard(title: "Résultat") {
                        let left = store.minutesAfterCorrection(soc: soc, announced: announced, measured: measured)
                        CompareRow(title: "Estimation de l’app", value: f0(est) + " %")
                        let d = soc - est
                        CompareRow(title: "Écart", value: (d >= 0 ? "+" : "−") + f0(abs(d)) + " pt", emphasis: deltaColor(d, tolerance: 2))
                        CompareRow(title: "Temps restant", value: soc >= 99.5 ? "Pleine" : hoursMinutes(left))
                        if soc < 99.5 {
                            CompareRow(title: "Fin prévue", value: Date().addingTimeInterval(left * 60).formatted(date: .omitted, time: .shortened))
                        }
                        Text("La charge continue depuis ce niveau. Le temps déjà passé sert à affiner l’algorithme intelligent.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
            }
            .background(AppBackground())
            .safeAreaInset(edge: .bottom) {
                Button("Valider la correction") { store.correctCharge(soc: soc, announced: announced, measured: measured); dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .navigationTitle("Corriger la charge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
            }
            .onAppear {
                soc = (store.socNow() ?? 50).rounded()
                minutes = max(10, Int((store.chargeMinutes(from: soc, to: 100, kw: kw) / 5).rounded()) * 5)
            }
        }
    }
}
