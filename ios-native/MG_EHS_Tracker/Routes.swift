import SwiftUI
import MapKit
import Charts
import CoreLocation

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
    /// Étapes ordonnées (au moins 2). Les anciens itinéraires sont migrés depuis `from` / `to`.
    var waypoints: [RouteWaypoint] = []
    /// Retour direct (dernier → premier point) au lieu du trajet aller inversé.
    var backDirect: Bool = false
    /// Distance de chaque tronçon de l'aller (km), mémorisée au dernier calcul.
    var legKm: [Double] = []

    enum CodingKeys: String, CodingKey { case id, name, from, to, goKm, backKm, days, waypoints, backDirect, legKm }

    init(id: UUID = UUID(), name: String, from: String = "", to: String = "", goKm: Double, backKm: Double, days: [Int],
         waypoints: [RouteWaypoint] = [], backDirect: Bool = false, legKm: [Double] = []) {
        self.id = id; self.name = name; self.from = from; self.to = to
        self.goKm = goKm; self.backKm = backKm; self.days = days
        self.waypoints = waypoints; self.backDirect = backDirect; self.legKm = legKm
        migrate()
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Itinéraire"
        from = (try? c.decodeIfPresent(String.self, forKey: .from)) ?? ""
        to = (try? c.decodeIfPresent(String.self, forKey: .to)) ?? ""
        goKm = (try? c.decodeIfPresent(Double.self, forKey: .goKm)) ?? 0
        backKm = (try? c.decodeIfPresent(Double.self, forKey: .backKm)) ?? goKm
        days = (try? c.decodeIfPresent([Int].self, forKey: .days)) ?? [1, 2, 3, 4, 5]
        waypoints = (try? c.decodeIfPresent([RouteWaypoint].self, forKey: .waypoints)) ?? []
        backDirect = (try? c.decodeIfPresent(Bool.self, forKey: .backDirect)) ?? false
        legKm = (try? c.decodeIfPresent([Double].self, forKey: .legKm)) ?? []
        migrate()
    }

    /// Migration : un ancien itinéraire (départ / arrivée) devient une liste de deux étapes.
    private mutating func migrate() {
        if waypoints.count < 2 {
            if !from.isEmpty || !to.isEmpty || waypoints.isEmpty {
                waypoints = [RouteWaypoint(text: from), RouteWaypoint(text: to)]
            } else {
                waypoints.append(RouteWaypoint())
            }
        }
    }
}

enum RechargeScenario: String, CaseIterable, Identifiable {
    case nightly, weekend, custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .nightly: return "Chaque soir"
        case .weekend: return "Week-end"
        case .custom: return "Jours choisis"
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

/// Jours de charge choisis (1 = lundi … 7 = dimanche), mémorisés sous forme « 1,3,5 ».
enum ChargeDays {
    static let key = "rt_charge_days"
    static func parse(_ s: String) -> Set<Int> { Set(s.split(separator: ",").compactMap { Int($0) }.filter { (1...7).contains($0) }) }
    static func string(_ d: Set<Int>) -> String { d.sorted().map(String.init).joined(separator: ",") }
}

/// Sélecteur L M M J V S D : le soir de ces jours, la voiture est rechargée à 100 %.
struct ChargeDaysPicker: View {
    @Binding var raw: String
    var body: some View {
        let sel = ChargeDays.parse(raw)
        VStack(alignment: .leading, spacing: 6) {
            Text("Je recharge le soir de :").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { d in
                    Button {
                        var n = sel
                        if n.contains(d) { n.remove(d) } else { n.insert(d) }
                        raw = ChargeDays.string(n)
                    } label: {
                        Text(RoutePlanner.dayLetters[d - 1])
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(sel.contains(d) ? Color.cyan : Color.primary.opacity(0.08), in: Circle())
                            .foregroundStyle(sel.contains(d) ? Color.black : Color.primary)
                    }
                    .buttonStyle(TapStyle())
                }
            }
        }
    }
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
                         scenario: RechargeScenario, winterPct: Double, chargeDays: Set<Int> = []) -> [DayForecast] {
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
            level -= km / per100 * 100.0
            let short = level < HybridModel.bmsPct
            out.append(DayForecast(id: i, date: d, km: km, socEnd: max(HybridModel.bmsPct, level), short: short))
            switch scenario {
            case .nightly: level = 100
            case .weekend: if wd >= 6 { level = 100 } else { level = max(HybridModel.bmsPct, level) }
            case .custom: if chargeDays.contains(wd) { level = 100 } else { level = max(HybridModel.bmsPct, level) }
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
    @AppStorage(ChargeDays.key) private var chargeDaysRaw = "1,2,3,4,5"
    @State private var editing: SavedRoute? = nil
    @State private var adding = false

    private var scenario: RechargeScenario { RechargeScenario(rawValue: scenarioRaw) ?? .nightly }

    var body: some View {
        let routes = store.data.routes
        let soc = store.socNow() ?? 0
        let fc = RoutePlanner.forecast(routes: routes, soc: soc, evKm100: store.settings.evKm100,
                                       kRange: store.data.calib.kRange, scenario: scenario, winterPct: 20,
                                       chargeDays: ChargeDays.parse(chargeDaysRaw))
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
                        if scenario == .custom { ChargeDaysPicker(raw: $chargeDaysRaw) }
                        Chart(fc) { d in
                            BarMark(x: .value("Jour", d.date, unit: .day), y: .value("Batterie", d.socEnd))
                                .foregroundStyle(d.short ? Color.red.gradient : Color.cyan.gradient)
                                .cornerRadius(5)
                        }
                        .chartYScale(domain: 0...100)
                        .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                        .frame(height: 130)
                        .chartReveal(.vertical)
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
                                    Text("\(f0(r.goKm)) km aller · \(f0(r.backKm)) km retour · " + (r.waypoints.count > 2 ? "\(r.waypoints.count) étapes · " : "") +
                                         r.days.sorted().map { RoutePlanner.dayLetters[$0 - 1] }.joined(separator: " "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(TapStyle())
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
        .cardMotion()
    }
}

// MARK: - Formulaire

struct RouteForm: View {
    @State private var askDelete = false
    let route: SavedRoute?
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var search = LocationSearchService()
    @FocusState private var focus: UUID?
    @State private var name = ""
    @State private var waypoints: [RouteWaypoint] = [RouteWaypoint(), RouteWaypoint()]
    @State private var goKm = ""
    @State private var backKm = ""
    @State private var days: Set<Int> = [1, 2, 3, 4, 5]
    @State private var backDirect = false
    @State private var legKm: [Double] = []
    @State private var plan: RoutePlan? = nil
    @State private var camera: MapCameraPosition = .automatic
    @State private var busy = false
    @State private var message: String? = nil
    @State private var loaded = false
    @State private var editMode: EditMode = .inactive

    private func num(_ s: String) -> Double? { Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) }

    private func letter(_ i: Int) -> String { String(UnicodeScalar(UInt8(65 + min(i, 25)))) }
    private func tint(_ i: Int) -> Color {
        if i == 0 { return .green }
        return i == waypoints.count - 1 ? .red : .orange
    }
    private func role(_ i: Int) -> String {
        if i == 0 { return "Départ" }
        return i == waypoints.count - 1 ? "Arrivée" : "Étape \(letter(i))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Nom") {
                    TextField("Nom (ex. Domicile – travail)", text: $name)
                }
                stopsSection
                Section {
                    mapPreview
                    Button { Task { await compute() } } label: {
                        HStack {
                            Label("Calculer la distance", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                            if busy { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(busy || waypoints.contains { $0.text.trimmingCharacters(in: .whitespaces).isEmpty })
                    if let m = message { Text(m).font(.footnote).foregroundStyle(.secondary) }
                }
                if let p = plan { resultSection(p) }
                Section("Distances") {
                    HStack { Text("Aller"); Spacer(); TextField("0", text: $goKm).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90); Text("km").foregroundStyle(.secondary) }
                    HStack { Text("Retour"); Spacer(); TextField("0", text: $backKm).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90); Text("km").foregroundStyle(.secondary) }
                }
                if let p = plan { energySection(p) }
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
                            .buttonStyle(TapStyle())
                        }
                    }
                }
                if route != nil {
                    Section {
                        Button("Supprimer cet itinéraire", role: .destructive) { askDelete = true }
                            .confirmationDialog("Supprimer cet itinéraire ?", isPresented: $askDelete, titleVisibility: .visible) {
                                Button("Supprimer", role: .destructive) {
                                    if let r = route { store.data.routes.removeAll { $0.id == r.id } }
                                    dismiss()
                                }
                                Button("Annuler", role: .cancel) {}
                            }
                    }
                }
            }
        .keyboardDone()
            .environment(\.editMode, $editMode)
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
                search.setCenter(store.location.lastLocation?.coordinate)
                if let r = route {
                    name = r.name
                    waypoints = r.waypoints.count >= 2 ? r.waypoints : [RouteWaypoint(text: r.from), RouteWaypoint(text: r.to)]
                    goKm = f1(r.goKm).replacingOccurrences(of: ",", with: ".")
                    backKm = f1(r.backKm).replacingOccurrences(of: ",", with: ".")
                    days = Set(r.days)
                    backDirect = r.backDirect
                    legKm = r.legKm
                }
                recenter()
            }
        }
    }

    // MARK: Étapes

    private var stopsSection: some View {
        Section {
            ForEach($waypoints) { $w in
                let i = waypoints.firstIndex(where: { $0.id == w.id }) ?? 0
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text(letter(i)).font(.caption.weight(.heavy)).foregroundStyle(.white)
                            .frame(width: 26, height: 26).background(tint(i), in: Circle())
                        VStack(alignment: .leading, spacing: 0) {
                            Text(role(i)).font(.caption2).foregroundStyle(.secondary)
                            TextField("Adresse ou lieu", text: Binding(
                                get: { w.text },
                                set: { v in
                                    w.text = v
                                    w.lat = nil; w.lon = nil         // texte modifié : coordonnées à résoudre de nouveau
                                    plan = nil
                                    if focus == w.id { search.update(v) }
                                }))
                                .focused($focus, equals: w.id)
                                .textContentType(.fullStreetAddress)
                                .submitLabel(.done)
                        }
                        if w.coordinate != nil { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.footnote) }
                    }
                    if focus == w.id {
                        Button { useCurrentLocation(for: w.id) } label: {
                            Label("Ma position actuelle", systemImage: "location.fill").font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                        .frame(minHeight: 44, alignment: .leading)
                        ForEach(search.results, id: \.self) { c in
                            Button { pick(c, for: w.id) } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(c.title).font(.subheadline).foregroundStyle(.primary)
                                    if !c.subtitle.isEmpty { Text(c.subtitle).font(.caption).foregroundStyle(.secondary) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .onMove { from, to in waypoints.move(fromOffsets: from, toOffset: to); plan = nil }
            .onDelete { idx in
                guard waypoints.count - idx.count >= 2 else { message = "Un itinéraire comporte au moins deux étapes."; return }
                waypoints.remove(atOffsets: idx); plan = nil
            }
            Button {
                let new = RouteWaypoint()
                waypoints.insert(new, at: max(1, waypoints.count - 1))
                plan = nil
                focus = new.id
            } label: { Label("Ajouter un arrêt", systemImage: "plus.circle.fill") }
        } header: {
            HStack {
                Text("Itinéraire")
                Spacer()
                if waypoints.count > 2 {
                    Button(editMode == .active ? "OK" : "Réordonner") { withAnimation { editMode = editMode == .active ? .inactive : .active } }
                        .font(.footnote).textCase(nil)
                }
            }
        } footer: {
            Text("Glisse une étape pour la déplacer, balaie vers la gauche pour la supprimer.")
        }
    }

    private func pick(_ c: MKLocalSearchCompletion, for id: UUID) {
        focus = nil
        search.clear()
        Task {
            guard let r = await search.resolve(c) else { message = "Adresse introuvable."; return }
            await MainActor.run {
                if let i = waypoints.firstIndex(where: { $0.id == id }) {
                    waypoints[i].text = r.text; waypoints[i].lat = r.lat; waypoints[i].lon = r.lon
                    plan = nil
                    recenter()
                }
            }
        }
    }

    private func useCurrentLocation(for id: UUID) {
        focus = nil
        search.clear()
        message = "Recherche de ta position…"
        store.location.freshFix { loc in
            Task {
                guard let loc = loc else { message = "Position indisponible : autorise la localisation."; return }
                let pm = try? await CLGeocoder().reverseGeocodeLocation(loc).first
                let parts = [pm?.name, pm?.locality].compactMap { $0 }
                let text = parts.isEmpty ? "Ma position" : parts.joined(separator: ", ")
                await MainActor.run {
                    if let i = waypoints.firstIndex(where: { $0.id == id }) {
                        waypoints[i].text = text
                        waypoints[i].lat = loc.coordinate.latitude
                        waypoints[i].lon = loc.coordinate.longitude
                        plan = nil
                        message = nil
                        recenter()
                    }
                }
            }
        }
    }

    // MARK: Aperçu de la carte

    @ViewBuilder
    private var mapPreview: some View {
        let known = waypoints.enumerated().filter { $0.element.coordinate != nil }
        if known.isEmpty {
            HStack {
                Image(systemName: "map").foregroundStyle(.secondary)
                Text("Choisis des adresses pour voir l’aperçu du tracé.").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 60)
        } else {
            ZStack(alignment: .topTrailing) {
                Map(position: $camera) {
                    if let p = plan {
                        ForEach(Array(p.polylines.enumerated()), id: \.offset) { _, pl in
                            MapPolyline(pl).stroke(Color.white.opacity(0.9), lineWidth: 8)
                            MapPolyline(pl).stroke(Color.cyan, lineWidth: 5)
                        }
                    }
                    ForEach(known, id: \.offset) { item in
                        if let c = item.element.coordinate {
                            Annotation("", coordinate: c) {
                                Text(letter(item.offset)).font(.caption.weight(.heavy)).foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                                    .background(tint(item.offset), in: Circle())
                                    .overlay(Circle().stroke(.white, lineWidth: 2))
                                    .shadow(radius: 2)
                            }
                        }
                    }
                }
                .frame(height: 190)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Button { withAnimation { recenter() } } label: {
                    Image(systemName: "scope").padding(12).background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.borderless)
                .padding(8)
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
        }
    }

    private func recenter() {
        let coords = waypoints.compactMap { $0.coordinate }
        if let r = RouteCalculatorService.rect(polylines: plan?.polylines ?? [], coords: coords) {
            camera = .rect(r)
        }
    }

    // MARK: Résultats

    private func resultSection(_ p: RoutePlan) -> some View {
        Section("Tronçons") {
            ForEach(p.legs) { l in
                HStack {
                    Text("\(l.from) → \(l.to)").font(.subheadline).lineLimit(1)
                    Spacer()
                    Text("\(f1(l.km)) km · \(f0(l.seconds / 60)) min").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack {
                Text("Aller").font(.subheadline.weight(.semibold)); Spacer()
                Text("\(f1(p.goKm)) km · \(f0(p.goSeconds / 60)) min").font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            if waypoints.count > 2 {
                Picker("Retour", selection: $backDirect) {
                    Text("Identique inversé").tag(false)
                    Text("Direct \(letter(0)) ← \(letter(waypoints.count - 1))").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: backDirect) { _, _ in applyBack(p) }
            }
            HStack {
                Text("Retour").font(.subheadline.weight(.semibold)); Spacer()
                Text("\(f1(num(backKm) ?? 0)) km").font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            Button {
                let items = p.waypoints.compactMap { w -> MKMapItem? in
                    guard let c = w.coordinate else { return nil }
                    let it = MKMapItem(placemark: MKPlacemark(coordinate: c))
                    it.name = w.shortName
                    return it
                }
                MKMapItem.openMaps(with: items, launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
            } label: { Label("Lancer dans Plans", systemImage: "arrow.triangle.turn.up.right.diamond.fill") }
        }
    }

    private func applyBack(_ p: RoutePlan) {
        if backDirect, let d = p.direct { backKm = f1(d.km).replacingOccurrences(of: ",", with: ".") }
        else { backKm = f1(p.goKm).replacingOccurrences(of: ",", with: ".") }
    }

    private func backLegs(_ p: RoutePlan) -> [RouteLeg] {
        if backDirect, let d = p.direct { return [d] }
        return p.legs
    }

    private func energySection(_ p: RoutePlan) -> some View {
        let evKm = store.settings.evKm100, k = store.data.calib.kRange, kf = store.data.calib.kFuel ?? 1.0
        let soc = store.socNow() ?? 100
        let go = p.legs
        let day = p.legs + backLegs(p)
        let goFull = RouteEnergy.estimate(legs: go, startSoc: 100, evKm100: evKm, kRange: k, kFuel: kf)
        let dayFull = RouteEnergy.estimate(legs: day, startSoc: 100, evKm100: evKm, kRange: k, kFuel: kf)
        let dayNow = RouteEnergy.estimate(legs: day, startSoc: soc, evKm100: evKm, kRange: k, kFuel: kf)
        return Section {
            energyRow("Aller", goFull)
            energyRow("Journée (aller + retour)", dayFull)
            HStack(spacing: 8) {
                Image(systemName: dayFull.evOnly ? "bolt.fill" : "fuelpump.fill")
                    .foregroundStyle(dayFull.evOnly ? Color.green : Color.orange)
                Text(dayFull.evOnly
                     ? "Faisable en 100 % électrique depuis une batterie pleine."
                     : "Appoint hybride nécessaire : ≈ \(f0(dayFull.fuelKm)) km, ≈ \(f1(dayFull.liters)) L d’essence.")
                    .font(.subheadline.weight(.semibold))
            }
            HStack(spacing: 8) {
                Image(systemName: dayNow.evOnly ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(dayNow.evOnly ? Color.green : Color.orange)
                Text(dayNow.evOnly
                     ? "Avec la batterie actuelle (\(f0(soc)) %) : 100 % électrique."
                     : "Avec la batterie actuelle (\(f0(soc)) %) : ≈ \(f0(dayNow.fuelKm)) km à l’essence (≈ \(f1(dayNow.liters)) L).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } header: { Text("Estimation MG EHS") } footer: {
            Text("Estimation depuis la vitesse moyenne de chaque tronçon, ton autonomie à 100 % et ton calibrage" + (RoutePlanner.isWinter() ? " (hiver : −20 %)." : "."))
        }
    }

    private func energyRow(_ label: String, _ e: RouteEnergy) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.subheadline.weight(.semibold))
            Text("\(f1(e.km)) km · \(f0(e.pctNeeded)) % de batterie · \(f1(e.kWh)) kWh" + (e.evOnly ? "" : " · \(f1(e.liters)) L"))
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    // MARK: Actions

    private func compute() async {
        busy = true
        message = nil
        focus = nil
        let (p, err) = await RouteCalculatorService.plan(waypoints, wantDirect: waypoints.count > 2)
        if let p = p {
            waypoints = p.waypoints
            plan = p
            legKm = p.legs.map { $0.km }
            goKm = f1(p.goKm).replacingOccurrences(of: ",", with: ".")
            applyBack(p)
            message = "Distance par la route : \(f1(p.goKm)) km."
            recenter()
        } else {
            message = (err ?? "Itinéraire introuvable") + " Saisis la distance à la main si besoin."
        }
        busy = false
    }

    private func save() {
        let go = num(goKm) ?? 0
        let back = num(backKm) ?? go
        let first = waypoints.first?.shortName ?? ""
        let last = waypoints.last?.shortName ?? ""
        let auto = (first.isEmpty || last.isEmpty) ? "Itinéraire" : "\(first) → \(last)"
        let n = name.trimmingCharacters(in: .whitespaces).isEmpty ? auto : name
        let full = waypoints.first?.text ?? ""
        let fullTo = waypoints.last?.text ?? ""
        if let r = route, let i = store.data.routes.firstIndex(where: { $0.id == r.id }) {
            store.data.routes[i].name = n
            store.data.routes[i].from = full
            store.data.routes[i].to = fullTo
            store.data.routes[i].waypoints = waypoints
            store.data.routes[i].backDirect = backDirect
            store.data.routes[i].legKm = legKm
            store.data.routes[i].goKm = go
            store.data.routes[i].backKm = back
            store.data.routes[i].days = days.sorted()
        } else {
            store.data.routes.append(SavedRoute(name: n, from: full, to: fullTo, goKm: go, backKm: back, days: days.sorted(),
                                                waypoints: waypoints, backDirect: backDirect, legKm: legKm))
        }
        dismiss()
    }
}
