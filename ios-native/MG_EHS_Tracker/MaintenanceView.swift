import SwiftUI

struct MaintenanceView: View {
    @EnvironmentObject var store: AppStore
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            let s = store.settings
            let items = store.data.maint
            let budget = Maintenance.yearBudget(items, odo: s.odo, reg: s.regDate)
            ScrollView {
                AdaptiveColumns(spacing: 14) {
                    HeroCard(icon: "wrench.and.screwdriver.fill", tint: .teal, title: "Budget entretien estimé",
                             value: "\(f0(budget.low)) – \(f0(budget.high))", unit: "€",
                             caption: "année à venir · hors pneus et pannes · indicatif") {
                        let states = items.map { Maintenance.status($0, odo: s.odo, reg: s.regDate).state }
                        StatStrip(items: [
                            .init(label: "À jour", value: "\(states.filter { $0 == .ok }.count)", tint: .green),
                            .init(label: "Bientôt", value: "\(states.filter { $0 == .soon }.count)", tint: .orange),
                            .init(label: "En retard", value: "\(states.filter { $0 == .overdue }.count)", tint: .red)
                        ])
                    }
                    Button { showAdd = true } label: { Label("Ajouter un entretien", systemImage: "plus") }
                        .buttonStyle(SoftButtonStyle())
                    group("Importants", "Sécurité, moteur, garantie ou obligation légale", items.filter { $0.important })
                    group("Facultatifs", "Préventif et confort", items.filter { !$0.important })
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(AppBackground())
            .navigationTitle("Entretien")
            .toolbar(.hidden, for: .navigationBar)   // pas de titre : plus d'espace et une transition floue plus nette
            .sheet(isPresented: $showAdd) { AddMaintForm() }
        }
    }

    private func group(_ title: String, _ sub: String, _ list: [MaintItem]) -> some View {
        GlassCard(title: title, subtitle: "\(list.count)") {
            Text(sub).font(.footnote).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { idx, m in
                    if idx > 0 { HairlineDivider() }
                    NavigationLink {
                        MaintDetail(itemId: m.id)
                    } label: {
                        HStack(spacing: 10) {
                            MaintRow(item: m)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TapStyle())
                }
            }
        }
    }
}

struct MaintRow: View {
    @EnvironmentObject var store: AppStore
    var item: MaintItem

    var body: some View {
        let s = store.settings
        let st = Maintenance.status(item, odo: s.odo, reg: s.regDate)
        HStack(alignment: .top, spacing: 12) {
            IconBadge(icon: icon(st.state), tint: color(st.state), size: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    StatusPill(text: st.state.label, color: color(st.state))
                }
                let r = rule()
                if !r.isEmpty { Text(r).font(.caption).foregroundStyle(.secondary) }
                if let k = st.nextKm, let d = st.remKm {
                    Text(nextText(k, d)).font(.caption).foregroundStyle(d < 0 ? Color.red : Color.secondary)
                }
                if let due = st.dueDate {
                    Text("Échéance : \(due.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func icon(_ s: MaintState) -> String {
        switch s {
        case .ok: return "checkmark"
        case .soon: return "clock.fill"
        case .overdue: return "exclamationmark"
        case .unknown: return "questionmark"
        }
    }

    private func nextText(_ k: Double, _ d: Double) -> String {
        let rest = d >= 0 ? "dans " + f0(d) + " km" : "dépassé de " + f0(-d) + " km"
        return "Prochain : " + f0(k) + " km (" + rest + ")"
    }

    private func rule() -> String {
        var parts: [String] = []
        if item.intervalKm > 0 { parts.append("tous les \(f0(item.intervalKm)) km") }
        if item.intervalMonths > 0 {
            parts.append(item.intervalMonths % 12 == 0 ? "tous les \(item.intervalMonths / 12) an(s)" : "tous les \(item.intervalMonths) mois")
        }
        if item.costHigh > 0 { parts.append("≈ \(f0(item.costLow))–\(f0(item.costHigh)) €") }
        return parts.joined(separator: " · ")
    }

    private func color(_ s: MaintState) -> Color {
        switch s {
        case .ok: return .green
        case .soon: return .orange
        case .overdue: return .red
        case .unknown: return .gray
        }
    }
}

struct MaintDetail: View {
    @State private var askDelete = false
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var itemId: String
    @State private var date = Date()
    @State private var km: Double = 0

    var body: some View {
        let item = store.data.maint.first(where: { $0.id == itemId })
        Form {
            if let m = item {
                Section {
                    MaintRow(item: m)
                    Text(m.detail).font(.footnote).foregroundStyle(.secondary)
                }
                Section("Dernier passage") {
                    if m.done, let d = m.lastDate {
                        Text("\(d.formatted(date: .long, time: .omitted)) · \(f0(m.lastKm)) km")
                    } else {
                        Text("Non renseigné").foregroundStyle(.secondary)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    HStack {
                        Text("Kilométrage")
                        Spacer()
                        TextField("km", value: $km, format: .number.precision(.fractionLength(0)))
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    Button("Marquer comme fait") {
                        store.markMaintDone(m.id, date: date, km: km)
                    }
                    if m.done {
                        Button("Effacer le dernier passage", role: .destructive) { store.resetMaint(m.id) }
                    }
                }
                if !MaintenanceProfile.items.contains(where: { $0.id == m.id }) {
                    Section {
                        Button("Supprimer cet entretien", role: .destructive) { askDelete = true }
                            .confirmationDialog("Supprimer cet entretien ?", isPresented: $askDelete, titleVisibility: .visible) {
                                Button("Supprimer", role: .destructive) { store.deleteMaint(m.id); dismiss() }
                                Button("Annuler", role: .cancel) {}
                            } message: { Text("Son historique sera perdu.") }
                    }
                }
            } else {
                Text("Entretien introuvable.")
            }
        }
        .keyboardDone()
        .navigationTitle(item?.name ?? "Entretien")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { km = store.settings.odo }
    }
}

struct AddMaintForm: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var important = false
    @State private var months = 12
    @State private var km: Double = 0
    @State private var cost: Double = 0

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nom de l’entretien", text: $name)
                Toggle("Important", isOn: $important)
                Stepper("Tous les \(months) mois", value: $months, in: 0...120)
                HStack {
                    Text("Tous les (km)")
                    Spacer()
                    TextField("0", value: $km, format: .number.precision(.fractionLength(0)))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                HStack {
                    Text("Coût estimé (€)")
                    Spacer()
                    TextField("0", value: $cost, format: .number.precision(.fractionLength(0)))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
            }
        .keyboardDone()
            .navigationTitle("Nouvel entretien")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        guard !n.isEmpty else { return }
                        store.addMaint(MaintItem(id: "u" + String(UUID().uuidString.prefix(8)), name: n, important: important,
                                                 intervalKm: km, intervalMonths: months, costLow: cost, costHigh: cost, detail: ""))
                        dismiss()
                    }
                }
            }
        }
    }
}
