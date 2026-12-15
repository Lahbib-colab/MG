import SwiftUI

/// Algorithme intelligent du temps de charge : affiche la vitesse apprise, les références utilisées
/// et permet de caler l'app sur le temps annoncé par la voiture.
struct SmartChargeCard: View {
    @EnvironmentObject var store: AppStore
    @State private var hours = 2
    @State private var mins = 45
    @State private var confirm = false

    var body: some View {
        let soc = store.socNow() ?? 0
        let kw = store.data.charge?.powerKW ?? store.plugKW
        let sk = store.smartK(kw: kw)
        let est = store.chargeMinutes(from: soc, to: 100, kw: kw)
        let refs = (store.data.calib.refs ?? []).sorted { $0.date > $1.date }
        return GlassCard(title: "Algorithme intelligent", subtitle: "Calage du temps de charge") {
            LabeledContent("Prise", value: f1(kw) + " kW")
            LabeledContent("Batterie", value: f0(soc) + " %")
            LabeledContent("Estimation 100 %", value: soc >= 99.5 ? "Pleine" : hoursMinutes(est))
            LabeledContent("Vitesse apprise", value: "× " + f2(sk.k))
            Text(sk.count == 0 ? "Aucune charge de référence : le modèle de base est utilisé."
                 : (sk.exact > 0 ? "\(sk.exact) référence\(sk.exact > 1 ? "s" : "") sur cette puissance"
                    : "Aucune référence sur cette puissance : conversion depuis les autres charges") + " · \(sk.count) au total")
                .font(.footnote).foregroundStyle(.secondary)

            if soc < 97 && store.data.charge == nil {
                Divider()
                Text("Temps annoncé par la voiture (de \(f0(soc)) % à 100 %)").font(.subheadline.weight(.semibold))
                HStack(spacing: 14) {
                    Stepper("\(hours) h", value: $hours, in: 0...14)
                    Stepper("\(mins) min", value: $mins, in: 0...59, step: 1)
                }
                Button {
                    store.addChargeRef(ChargeRef(date: Date(), kw: kw, s0: soc, s1: 100, minutes: Double(hours * 60 + mins), source: "voiture"))
                    confirm = true
                } label: { Label("Caler sur la voiture", systemImage: "scope").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .disabled(hours * 60 + mins < 10)
                Text("La voiture annonce souvent un temps prudent : une charge chronométrée (début → fin) pèse deux fois plus qu'un temps annoncé.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if !refs.isEmpty {
                Divider()
                Text("Références").font(.subheadline.weight(.semibold))
                ForEach(refs.prefix(6)) { r in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(f0(r.s0)) → \(f0(r.s1)) % · \(f1(r.kw)) kW · \(hoursMinutes(r.minutes))")
                                .font(.footnote.weight(.semibold))
                            Text((r.source == "voiture" ? "annoncé par la voiture" : "charge mesurée") + " · " + r.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) { store.deleteChargeRef(r.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .tapTarget()
                            .accessibilityLabel("Supprimer cette référence")
                    }
                }
            }
        }
        .sensoryFeedback(.success, trigger: confirm)
    }
}

/// Correction du niveau pendant une charge : le niveau lu dans la voiture remplace l'estimation, et l'app recalcule le temps restant.
struct ChargeCorrectForm: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var soc: Double = 50

    var body: some View {
        NavigationStack {
            let est = store.socNow() ?? 0
            let kw = store.data.charge?.powerKW ?? store.plugKW
            Form {
                Section("Niveau lu dans la voiture") {
                    HStack(alignment: .firstTextBaseline) {
                        Text(f0(soc)).font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit()
                        Text("%").font(.title2).foregroundStyle(.secondary)
                    }
                    Slider(value: $soc, in: 0...100, step: 1)
                    Stepper("Ajuster", value: $soc, in: 0...100, step: 1)
                }
                Section("Résultat") {
                    LabeledContent("Estimation de l’app", value: f0(est) + " %")
                    LabeledContent("Temps restant", value: soc >= 99.5 ? "Pleine" : hoursMinutes(store.chargeMinutes(from: soc, to: 100, kw: kw)))
                    Text("La charge continue depuis ce niveau. Le temps déjà passé sert à affiner l’algorithme intelligent.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        .keyboardDone()
            .navigationTitle("Corriger la charge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Valider") { store.correctCharge(soc: soc); dismiss() }
                }
            }
            .onAppear { soc = (store.socNow() ?? 50).rounded() }
        }
    }
}
