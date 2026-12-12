import SwiftUI
import MapKit
import Charts

// MARK: - Modèle

struct SavedRoute: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var from: String = ""
    var to: String = ""
    var goKm: Double
    var backKm: Double
    /// 1 = lundi … 7 = dimanche
    var days: [Int]
}

enum RechargeScenario: String, CaseIterable, Identifiable {
    case nightly, weekend, never
    var id: String { rawValue }
    var label: String {
        switch self {
        case .nightly: return "Chaque soir"
        case .weekend: return "Week-end"
        case .never: return "Jamais"
        }
    }
}

struct DayForecast: Identifiable {
    var id: Int
    var date: Date
    var km: Double
    var socEnd: Double
    var short: Bool
}

enum RoutePlanner {
    static let dayLetters = ["L", "M", "M", "J", "V", "S", "D"]
    static let dayNames = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    /// 1 = lundi … 7 = dimanche
    static func weekday(_ d: Date) -> Int { (Calendar.current.component(.weekday, from: d) + 5) % 7 + 1 }

    static func isWinter(_ d: Date = Date()) -> Bool {
        let m = Calendar.current.component(.month, from: d)
        return m >= 11 || m <= 3
    }

    static func forecast(routes: [SavedRoute], soc: Double, evKm100: Double, kRange: Double,
                         scenario: RechargeScenario, winterPct: Double) -> [DayForecast] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let winter = isWinter() ? (1 - winterPct / 100) : 1
        let per100 = max(1, evKm100 * kRange * winter)
        var level = soc
        var out: [DayForecast] = []
        for i in 0..<7 {
            guard let d = cal.date(byAdding: .day, value: i, to: today) else { continue }
            let wd = weekday(d)
            let km = routes.filter { $0.days.contains(wd) }.reduce(0.0) { $0 + $1.goKm + $1.backKm }
            level -= km / per100 * (100 - HybridModel.bmsPct)
            let short = level < HybridModel.bmsPct
            out.append(DayForecast(id: i, date: d, km: km, socEnd: max(HybridModel.bmsPct, level), short: short))
            switch scenario {
            case .nightly: level = 100
            case .weekend: if wd >= 6 { level = 100 } else { level = max(HybridModel.bmsPct, level) }
            case .never: level = max(HybridModel.bmsPct, level)
            }
        }
        return out
    }

    static func distanceKm(from: String, to: String) async -> Double? {
        func item(_ q: String) async -> MKMapItem? {
            let r = MKLocalSearch.Request()
            r.naturalLanguageQuery = q
            let res = try? await MKLocalSearch(request: r).start()
            return res?.mapItems.first
        }
        guard let a = await item(from), let b = await item(to) else { return nil }
        let req = MKDirections.Request()
        req.source = a
        req.destination = b
        req.transportType = .automobile
        let resp = try? await MKDirections(request: req).calculate()
        if let d = resp?.routes.first?.distance { return d / 1000 }
        return nil
    }
}

// MARK: - Écran

struct RoutesView: View {
    @EnvironmentObject var store: AppStore
    @AppStorage("rt_scenario") private var scenarioRaw = RechargeScenario.nightly.rawValue
    @State private var editing: SavedRoute? = nil
    @State private var adding = false

    private var scenario: RechargeScenario { RechargeScenario(rawValue: scenarioRaw) ?? .nightly }

    var body: some View {
        let routes = store.data.routes
        let soc = store.socNow() ?? 0
        let fc = RoutePlanner.forecast(routes: routes, soc: soc, evKm100: store.settings.evKm100,
                                       kRange: store.data.calib.kRange, scenario: scenario, winterPct: 20)
        ScrollView {
            VStack(spacing: 14) {
                if routes.isEmpty {
                    GlassCard(title: "Itinéraires et autonomie") {
                        Text("Ajoute ton trajet domicile-travail : l’app vérifie chaque jour si l’autonomie électrique suffit et te dit combien de batterie il te reste en fin de journée.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    summary(fc)
                    GlassCard(title: "Cette semaine") {
                        Picker("Recharge", selection: $scenarioRaw) {
                            ForEach(RechargeScenario.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        Chart(fc) { d in
                            BarMark(x: .value("Jour", d.date, unit: .day), y: .value("Batterie", d.socEnd))
                                .foregroundStyle(d.short ? Color.red.gradient : Color.cyan.gradient)
                                .cornerRadius(5)
                        }
                        .chartYScale(domain: 0...100)
                        .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                        .frame(height: 130)
                        ForEach(fc) { d in
                            HStack {
                                Text(d.date.formatted(.dateTime.weekday(.wide).day())).font(.subheadline)
                                Spacer()
                                if d.km > 0 {
                                    Text("\(f0(d.km)) km · \(f0(d.socEnd)) %")
                                        .font(.subheadline).monospacedDigit()
                                        .foregroundStyle(d.short ? .red : .primary)
                                    if d.short { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                                } else {
                                    Text("Aucun trajet").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        if RoutePlanner.isWinter() {
                            Text("Hiver : autonomie réduite de 20 % dans le calcul.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    GlassCard(title: "Mes itinéraires", subtitle: "\(routes.count)") {
                        ForEach(routes) { r in
                            Button { editing = r } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(r.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                                    }
                                    Text("\(f0(r.goKm)) km aller · \(f0(r.backKm)) km retour · " +
                                         r.days.sorted().map { RoutePlanner.dayLetters[$0 - 1] }.joined(separator: " "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                Button { adding = true } label: { Label("Ajouter un itinéraire", systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(SoftButtonStyle())
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(AppBackground())
        .navigationTitle("Itinéraires")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $adding) { RouteForm(route: nil) }
        .sheet(item: $editing) { r in RouteForm(route: r) }
    }

    private func summary(_ fc: [DayForecast]) -> some View {
        let first = fc.first { $0.short }
        let any = fc.contains { $0.km > 0 }
        let text: String
        let tint: Color
        if !any {
            text = "Aucun trajet prévu cette semaine"
            tint = .secondary
        } else if let f = first {
            text = "Batterie insuffisante dès \(RoutePlanner.dayNames[RoutePlanner.weekday(f.date) - 1]) · recharge conseillée"
            tint = .red
        } else {
            text = "Batterie suffisante cette semaine"
            tint = .green
        }
        return HStack(spacing: 10) {
            Circle().fill(tint).frame(width: 10, height: 10)
            Text(text).font(.subheadline.weight(.semibold))
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 22)
    }
}

// MARK: - Formulaire

struct RouteForm: View {
    let route: SavedRoute?
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var from = ""
    @State private var to = ""
    @State private var goKm = ""
    @State private var backKm = ""
    @State private var days: Set<Int> = [1, 2, 3, 4, 5]
    @State private var busy = false
    @State private var message: String? = nil
    @State private var loaded = false

    private func num(_ s: String) -> Double? { Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Itinéraire") {
                    TextField("Nom (ex. Domicile – travail)", text: $name)
                    TextField("Départ (adresse ou lieu)", text: $from)
                    TextField("Arrivée (adresse ou lieu)", text: $to)
                    Button {
                        Task { await compute() }
                    } label: {
                        HStack {
                            Label("Calculer la distance", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                            if busy { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(busy || from.isEmpty || to.isEmpty)
                    if let m = message { Text(m).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Distances") {
                    HStack { Text("Aller"); Spacer(); TextField("0", text: $goKm).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90); Text("km").foregroundStyle(.secondary) }
                    HStack { Text("Retour"); Spacer(); TextField("0", text: $backKm).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90); Text("km").foregroundStyle(.secondary) }
                }
                Section("Jours") {
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { d in
                            Button {
                                if days.contains(d) { days.remove(d) } else { days.insert(d) }
                            } label: {
                                Text(RoutePlanner.dayLetters[d - 1])
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(days.contains(d) ? Color.accentColor : Color.primary.opacity(0.08), in: Circle())
                                    .foregroundStyle(days.contains(d) ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if route != nil {
                    Section {
                        Button("Supprimer cet itinéraire", role: .destructive) {
                            if let r = route { store.data.routes.removeAll { $0.id == r.id } }
                            dismiss()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(route == nil ? "Nouvel itinéraire" : "Itinéraire")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }.disabled((num(goKm) ?? 0) <= 0 || days.isEmpty)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let r = route {
                    name = r.name; from = r.from; to = r.to
                    goKm = f1(r.goKm).replacingOccurrences(of: ",", with: ".")
                    backKm = f1(r.backKm).replacingOccurrences(of: ",", with: ".")
                    days = Set(r.days)
                }
            }
        }
    }

    private func compute() async {
        busy = true
        message = nil
        if let km = await RoutePlanner.distanceKm(from: from, to: to) {
            goKm = f1(km).replacingOccurrences(of: ",", with: ".")
            backKm = goKm
            message = "Distance par la route : \(f1(km)) km."
        } else {
            message = "Itinéraire introuvable : précise les adresses ou saisis la distance à la main."
        }
        busy = false
    }

    private func save() {
        let go = num(goKm) ?? 0
        let back = num(backKm) ?? go
        let n = name.trimmingCharacters(in: .whitespaces).isEmpty ? "Itinéraire" : name
        if let r = route, let i = store.data.routes.firstIndex(where: { $0.id == r.id }) {
            store.data.routes[i].name = n
            store.data.routes[i].from = from
            store.data.routes[i].to = to
            store.data.routes[i].goKm = go
            store.data.routes[i].backKm = back
            store.data.routes[i].days = days.sorted()
        } else {
            store.data.routes.append(SavedRoute(name: n, from: from, to: to, goKm: go, backKm: back, days: days.sorted()))
        }
        dismiss()
    }
}
