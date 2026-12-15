import SwiftUI

/// Relevé manuel : % de batterie, autonomie électrique et autonomie carburant affichées au tableau de bord.
struct ReadingForm: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var soc: Double = 50
    @State private var useRange = false
    @State private var rangeKm: Int = 30
    @State private var useFuel = false
    @State private var fuelKm: Double = 300

    var body: some View {
        NavigationStack {
            Form {
                Section("Niveau de batterie") {
                    HStack {
                        Text("\(f0(soc)) %")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                        Spacer()
                        Stepper("", value: $soc, in: 0...100, step: 1).labelsHidden()
                    }
                    Slider(value: $soc, in: 0...100, step: 1)
                }
                Section {
                    Toggle("Autonomie électrique affichée", isOn: $useRange)
                    if useRange {
                        Stepper("\(rangeKm) km", value: $rangeKm, in: 0...80)
                    }
                } footer: {
                    Text("Sert à affiner automatiquement le coefficient correcteur personnel (borné).")
                }
                Section {
                    Toggle("Autonomie carburant affichée", isOn: $useFuel)
                    if useFuel {
                        Text("\(f0(fuelKm)) km").font(.headline)
                        Slider(value: $fuelKm, in: 0...store.maxFuelKm, step: 10)
                    }
                }
            }
        .keyboardDone()
            .navigationTitle("Nouveau relevé")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        store.addReading(soc: soc, rangeKm: useRange ? Double(rangeKm) : nil,
                                         fuelKm: useFuel ? fuelKm : nil, mode: "Relevé")
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let s = store.socNow() { soc = s.rounded() }
                if let k = store.electricKm() { rangeKm = Int(k.rounded()) }
                if let f = store.fuelKm { fuelKm = (f / 10).rounded() * 10 }
            }
        }
    }
}
