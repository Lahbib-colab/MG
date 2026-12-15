import SwiftUI
import UIKit

/// Relevé de batterie (mode électrique) : % de batterie et autonomie électrique affichées au tableau de bord.
/// Le relevé carburant (mode hybride) se fait depuis l'onglet Conso.
struct ReadingForm: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var soc: Double = 50
    @State private var useRange = false
    @State private var rangeKm: Int = 30

    private var socColors: [Color] {
        switch soc {
        case ..<15: return [.red, .orange]
        case ..<30: return [.orange, .yellow]
        case ..<60: return [.yellow, .green]
        default: return [.green, .mint]
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    levelCard
                    rangeCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackground())
            .safeAreaInset(edge: .bottom) {
                Button("Enregistrer le relevé") { save() }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .navigationTitle("Nouveau relevé")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
            }
            .onAppear {
                if let s = store.socNow() { soc = s.rounded() }
                if let k = store.electricKm() { rangeKm = Int(k.rounded()) }
            }
        }
    }

    private func save() {
        store.addReading(soc: soc, rangeKm: useRange ? Double(rangeKm) : nil, fuelKm: nil, mode: "Relevé")
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }

    private func setSoc(_ v: Double) { soc = min(100, max(0, v.rounded())) }

    // MARK: Niveau

    private var levelCard: some View {
        GlassCard(title: "Niveau de batterie", subtitle: "lu sur la voiture") {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(Int(soc))")
                    .font(.system(size: 72, weight: .bold, design: .rounded))
                    .contentTransition(.numericText(value: soc))
                    .animation(.snappy, value: soc)
                Text("%").font(.title2.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
            }
            LevelBar(value: soc / 100, colors: socColors, icon: "bolt.fill")
            Slider(value: Binding(get: { soc }, set: { setSoc($0) }), in: 0...100, step: 1)
            HStack(spacing: 8) {
                RoundStepButton(label: "−5") { setSoc(soc - 5) }
                RoundStepButton(label: "−1") { setSoc(soc - 1) }
                RoundStepButton(label: "+1") { setSoc(soc + 1) }
                RoundStepButton(label: "+5") { setSoc(soc + 5) }
            }
            HStack(spacing: 6) {
                ForEach([10.0, 25.0, 50.0, 75.0, 100.0], id: \.self) { v in
                    QuickChip(label: "\(Int(v))", selected: soc == v) { setSoc(v) }
                }
            }
            if let est = store.socNow() {
                Divider()
                let d = soc - est
                CompareRow(title: "Estimation de l’app", value: "≈ \(f0(est)) %")
                CompareRow(title: "Écart", value: (d >= 0 ? "+" : "−") + f0(abs(d)) + " pt", emphasis: deltaColor(d, tolerance: 2))
            }
        }
    }

    // MARK: Autonomie

    private var rangeCard: some View {
        GlassCard(title: "Autonomie électrique", subtitle: useRange ? "optionnel" : nil) {
            Toggle(isOn: $useRange.animation(.snappy)) {
                Label("Ajouter l’autonomie affichée", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.subheadline.weight(.semibold))
            }
            if useRange {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(rangeKm)")
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .contentTransition(.numericText(value: Double(rangeKm)))
                        .animation(.snappy, value: rangeKm)
                    Text("km").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                }
                HStack(spacing: 8) {
                    RoundStepButton(label: "−5") { rangeKm = max(0, rangeKm - 5) }
                    RoundStepButton(label: "−1") { rangeKm = max(0, rangeKm - 1) }
                    RoundStepButton(label: "+1") { rangeKm = min(80, rangeKm + 1) }
                    RoundStepButton(label: "+5") { rangeKm = min(80, rangeKm + 5) }
                }
                if let est = store.electricKm() {
                    Divider()
                    let d = Double(rangeKm) - est
                    CompareRow(title: "Estimation de l’app", value: "≈ \(f0(est)) km")
                    CompareRow(title: "Écart", value: (d >= 0 ? "+" : "−") + f0(abs(d)) + " km", emphasis: deltaColor(d, tolerance: 2))
                }
            }
            Text("Sert à affiner le coefficient correcteur électrique (borné). Pour l’autonomie carburant, utilise « Relevé carburant » dans l’onglet Conso.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
