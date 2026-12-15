import SwiftUI

// MARK: - Modèle des pneus

enum TyrePos: String, Codable, CaseIterable, Identifiable {
    case fl, fr, rl, rr
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fl: return "Avant gauche"
        case .fr: return "Avant droite"
        case .rl: return "Arrière gauche"
        case .rr: return "Arrière droite"
        }
    }
    var short: String {
        switch self {
        case .fl: return "AVG"
        case .fr: return "AVD"
        case .rl: return "ARG"
        case .rr: return "ARD"
        }
    }
}

enum TyreSeason: String, Codable, CaseIterable, Identifiable {
    case ete, hiver, quatre
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ete: return "Été"
        case .hiver: return "Hiver"
        case .quatre: return "4 saisons"
        }
    }
}

enum TyreLevel: Int, Comparable {
    case unk = 0, ok, yel, warn, bad

    static func < (a: TyreLevel, b: TyreLevel) -> Bool { a.rawValue < b.rawValue }

    var color: Color {
        switch self {
        case .unk: return Color(red: 0.55, green: 0.58, blue: 0.65)
        case .ok: return Color(red: 0.24, green: 0.86, blue: 0.52)
        case .yel: return Color(red: 1.0, green: 0.82, blue: 0.25)
        case .warn: return Color(red: 1.0, green: 0.60, blue: 0.18)
        case .bad: return Color(red: 1.0, green: 0.30, blue: 0.35)
        }
    }
    var label: String {
        switch self {
        case .unk: return "Inconnu"
        case .ok: return "Bon"
        case .yel: return "Usure modérée"
        case .warn: return "Usure avancée"
        case .bad: return "Critique"
        }
    }
}

struct TyreDepth: Codable, Equatable, Identifiable {
    var id = UUID()
    var date: Date
    var mm: Double
}

struct Tyre: Codable, Equatable {
    var pressure: Double? = nil
    var size: String = ""
    var season: TyreSeason = .ete
    var brand: String = ""
    var dot: String = ""
    var depths: [TyreDepth] = []

    var depth: Double? { depths.max(by: { $0.date < $1.date })?.mm }
}

struct TyreSet: Codable, Equatable {
    var target: Double = 2.5
    var ts: Date? = nil
    var wheels: [String: Tyre] = [:]

    func tyre(_ p: TyrePos) -> Tyre { wheels[p.rawValue] ?? Tyre() }

    func pressureLevel(_ p: TyrePos) -> TyreLevel {
        guard let v = tyre(p).pressure else { return .unk }
        let d = abs(v - target)
        if d <= 0.2 { return .ok }
        if d <= 0.4 { return .warn }
        return .bad
    }

    func wearLevel(_ p: TyrePos) -> TyreLevel {
        let t = tyre(p)
        guard let mm = t.depth else { return .unk }
        let w = t.season == .hiver
        if mm >= (w ? 5 : 4) { return .ok }
        if mm >= (w ? 4 : 3) { return .yel }
        if mm >= (w ? 3 : 2) { return .warn }
        return .bad
    }

    /// La couleur suit l'usure ; sans mesure, la pression sert de repère.
    func level(_ p: TyrePos) -> TyreLevel {
        let w = wearLevel(p)
        return w != .unk ? w : pressureLevel(p)
    }

    var worst: TyreLevel { TyrePos.allCases.map { level($0) }.max() ?? .unk }
    var known: Int { TyrePos.allCases.filter { level($0) != .unk }.count }

    /// Pression hors plage sur au moins un pneu.
    var pressureBad: Bool {
        TyrePos.allCases.contains { let l = pressureLevel($0); return l == .warn || l == .bad }
    }

    func isStale(days: Int, now: Date = Date()) -> Bool {
        guard let t = ts else { return false }
        return now.timeIntervalSince(t) / 86400 > Double(days)
    }

    var messages: [String] {
        var out: [String] = []
        for p in TyrePos.allCases {
            let t = tyre(p)
            let pl = pressureLevel(p)
            if (pl == .warn || pl == .bad), let v = t.pressure {
                out.append("\(p.label) : \(f2(v)) bar, \(v < target ? "trop bas" : "trop haut")")
            }
            if let mm = t.depth {
                switch wearLevel(p) {
                case .bad: out.append("\(p.label) : usure critique (\(f1(mm)) mm), remplacement urgent")
                case .warn: out.append("\(p.label) : usure avancée (\(f1(mm)) mm), remplacement à prévoir")
                case .yel: out.append("\(p.label) : usure modérée (\(f1(mm)) mm), à surveiller")
                default: break
                }
            }
        }
        return out
    }
}

extension AppStore {
    func saveTyre(_ pos: TyrePos, _ t: Tyre) {
        var s = data.tyres
        s.wheels[pos.rawValue] = t
        if t.pressure != nil { s.ts = Date() }
        data.tyres = s
        hapticOK += 1
        checkAlerts()
    }

    var tyreSummary: String {
        let s = data.tyres
        if s.known == 0 { return "Pression et usure à renseigner" }
        let w = s.worst
        return w == .ok ? "Tout est bon" : (w == .yel ? "À surveiller" : "À vérifier")
    }
}

// MARK: - Écran

struct TyresView: View {
    @EnvironmentObject var store: AppStore
    @State private var editing: TyrePos? = nil

    var body: some View {
        let s = store.data.tyres
        ScrollView {
            VStack(spacing: 14) {
                GlassCard(title: "Pneus", subtitle: store.tyreSummary) {
                    diagram(s)
                    legend
                    let msgs = s.messages
                    if !msgs.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(msgs, id: \.self) { m in
                                Label(m, systemImage: "exclamationmark.triangle.fill")
                                    .font(.footnote).foregroundStyle(.orange)
                            }
                        }
                    }
                    Text("Touche un pneu pour renseigner sa pression, sa profondeur de gomme et ses caractéristiques.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                GlassCard(title: "Pression visée") {
                    Stepper(value: Binding(get: { store.data.tyres.target }, set: { store.data.tyres.target = $0 }),
                            in: 1.5...4.0, step: 0.1) {
                        Text(f2(s.target) + " bar").font(.title3.weight(.semibold)).monospacedDigit()
                    }
                    if let ts = s.ts {
                        Text("Dernier relevé le \(ts.formatted(date: .abbreviated, time: .omitted))" +
                             (s.isStale(days: store.settings.tyreDays) ? " · contrôle conseillé" : ""))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Stepper("Contrôle conseillé tous les \(store.settings.tyreDays) j",
                            value: Binding(get: { store.data.settings.tyreDays }, set: { store.data.settings.tyreDays = $0 }),
                            in: 7...90, step: 7)
                        .font(.subheadline)
                }
                TyreWearGuide()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(AppBackground())
        .navigationTitle("Pneus")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { p in
            TyreEditView(pos: p)
        }
    }

    /// Châssis vu du dessus (avant en haut) ; chaque pneu est une pastille tactile posée près de sa roue.
    private func diagram(_ s: TyreSet) -> some View {
        let w: CGFloat = 250
        let h: CGFloat = w * 1153 / 496
        return ZStack {
            Image("ChassisTop")
                .resizable().scaledToFit()
                .frame(width: w, height: h)
                .accessibilityHidden(true)
            wheel(.fl, s).position(x: w * 0.105 + 42, y: h * 0.198 + 4)
            wheel(.fr, s).position(x: w * 0.895 - 42, y: h * 0.198 + 4)
            wheel(.rl, s).position(x: w * 0.105 + 42, y: h * 0.80 - 4)
            wheel(.rr, s).position(x: w * 0.895 - 42, y: h * 0.80 - 4)
        }
        .frame(width: w, height: h)
        .frame(maxWidth: .infinity)
    }

    private func wheel(_ p: TyrePos, _ s: TyreSet) -> some View {
        let t = s.tyre(p)
        let lv = s.level(p)
        return Button {
            editing = p
        } label: {
            VStack(spacing: 1) {
                Text(p.short).font(.caption2.weight(.bold)).foregroundStyle(lv.color)
                Text(t.pressure.map { f2($0) } ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.primary)
                Text(t.depth.map { f1($0) + " mm" } ?? "– mm").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 74, height: 62)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .background(lv.color.opacity(0.22), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(lv.color.opacity(0.9), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pneu \(p.short)")
    }

    private var legend: some View {
        HStack(spacing: 10) {
            ForEach([("≥ 4 mm", TyreLevel.ok), ("3–4", .yel), ("2–3", .warn), ("< 2", .bad), ("?", .unk)], id: \.0) { item in
                HStack(spacing: 4) {
                    Circle().fill(item.1.color).frame(width: 8, height: 8)
                    Text(item.0).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Fiche d'un pneu

struct TyreEditView: View {
    @State private var pendingDepthDelete: [UUID] = []
    let pos: TyrePos
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var pressure = ""
    @State private var depth = ""
    @State private var season: TyreSeason = .ete
    @State private var size = ""
    @State private var brand = ""
    @State private var dot = ""
    @State private var loaded = false
    @State private var error: String? = nil

    private func num(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Mesures") {
                    HStack {
                        Text("Pression (bar)")
                        Spacer()
                        TextField("2,5", text: $pressure).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
                    }
                    HStack {
                        Text("Profondeur de gomme (mm)")
                        Spacer()
                        TextField("–", text: $depth).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
                    }
                }
                Section("Caractéristiques") {
                    Picker("Saison", selection: $season) {
                        ForEach(TyreSeason.allCases) { Text($0.label).tag($0) }
                    }
                    TextField("Dimension (ex. 235/50 R18 97W)", text: $size)
                    TextField("Marque", text: $brand)
                    TextField("DOT (ex. 2523)", text: $dot)
                }
                let hist = store.data.tyres.tyre(pos).depths.sorted { $0.date > $1.date }
                if !hist.isEmpty {
                    Section("Historique de l’usure") {
                        ForEach(hist) { d in
                            HStack {
                                Text(d.date.formatted(date: .abbreviated, time: .omitted))
                                Spacer()
                                Text(f1(d.mm) + " mm").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { idx in pendingDepthDelete = idx.map { hist[$0].id } }
                    }
                }
                if let e = error {
                    Section { Text(e).foregroundStyle(.red) }
                }
            }
        .keyboardDone()
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(pos.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer") { save() } }
            }
            .onAppear { load() }
            .confirmationDialog("Supprimer cette mesure d’usure ?", isPresented: Binding(get: { !pendingDepthDelete.isEmpty }, set: { if !$0 { pendingDepthDelete = [] } }), titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    var t = store.data.tyres.tyre(pos)
                    t.depths.removeAll { pendingDepthDelete.contains($0.id) }
                    store.data.tyres.wheels[pos.rawValue] = t
                    pendingDepthDelete = []
                }
                Button("Annuler", role: .cancel) { pendingDepthDelete = [] }
            }
        }
        .presentationDetents([.large])
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let t = store.data.tyres.tyre(pos)
        pressure = t.pressure.map { f2($0) } ?? ""
        depth = t.depth.map { f1($0) } ?? ""
        season = t.season
        size = t.size
        brand = t.brand
        dot = t.dot
    }

    private func save() {
        var t = store.data.tyres.tyre(pos)
        if pressure.trimmingCharacters(in: .whitespaces).isEmpty {
            t.pressure = nil
        } else if let p = num(pressure), p >= 0.5, p <= 6 {
            t.pressure = p
        } else {
            error = "Pression entre 0,5 et 6 bar."
            return
        }
        if !depth.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let mm = num(depth), mm >= 0, mm <= 12 else {
                error = "Profondeur entre 0 et 12 mm."
                return
            }
            if t.depth != mm {
                t.depths.append(TyreDepth(date: Date(), mm: mm))
            }
        }
        t.season = season
        t.size = size.trimmingCharacters(in: .whitespaces)
        t.brand = brand.trimmingCharacters(in: .whitespaces)
        t.dot = dot.trimmingCharacters(in: .whitespaces)
        store.saveTyre(pos, t)
        dismiss()
    }
}


// MARK: - Tutoriel : contrôler l'usure des pneus

struct TyreWearGuide: View {
    @State private var open = false

    private struct Step: Identifiable {
        let id: Int
        let icon: String
        let title: String
        let text: String
    }

    private let steps: [Step] = [
        Step(id: 1, icon: "car.fill", title: "Prépare la voiture",
             text: "Stationne sur un sol plat, roues droites, voiture à l’arrêt et pneus froids (moins de 2 km parcourus). Pour une pression fiable, contrôle toujours à froid."),
        Step(id: 2, icon: "arrow.left.and.right.circle", title: "Repère la rainure principale",
             text: "Choisis une des grandes rainures longitudinales de la bande de roulement. Évite le bord des blocs et les ergots (témoins d’usure) pour ne pas fausser la mesure."),
        Step(id: 3, icon: "ruler", title: "Mesure avec une jauge",
             text: "Enfonce la jauge de profondeur (quelques euros) au fond de la rainure, jusqu’à ce que sa base touche le sommet de la gomme. Lis la profondeur en mm."),
        Step(id: 4, icon: "3.circle", title: "Mesure en trois points",
             text: "Prends une mesure sur le bord intérieur, une au centre et une sur le bord extérieur, sur chaque pneu. Note la plus faible : c’est elle qui compte."),
        Step(id: 5, icon: "triangle", title: "Cherche les témoins d’usure",
             text: "Des petits ergots (repère « TWI » ou triangle sur le flanc) sont moulés dans les rainures. Quand la gomme arrive à leur niveau, il reste 1,6 mm : le pneu est hors limite légale."),
        Step(id: 6, icon: "square.and.pencil", title: "Saisis les mesures dans l’app",
             text: "Touche chaque pneu sur le schéma pour renseigner pression et profondeur. L’app colore le pneu selon l’usure et t’alerte quand il faut agir.")
    ]

    private let thresholds: [(String, String, Color)] = [
        ("≥ 4 mm", "Bon état, y compris pour l’hiver.", .green),
        ("3 – 4 mm", "À surveiller ; les performances sur sol mouillé baissent déjà.", .yellow),
        ("2 – 3 mm", "À changer bientôt, surtout avant l’hiver ou sous la pluie.", .orange),
        ("< 2 mm", "À changer rapidement. Limite légale en France : 1,6 mm.", .red)
    ]

    var body: some View {
        GlassCard(title: "Tutoriel", subtitle: "Contrôler l’usure des pneus") {
            Button {
                withAnimation(.snappy(duration: 0.3)) { open.toggle() }
            } label: {
                HStack {
                    Label(open ? "Masquer le tutoriel" : "Afficher le tutoriel", systemImage: "book.fill")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(open ? 180 : 0))
                }
                .tapTarget()
            }
            .buttonStyle(.plain)
            if open {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(steps) { st in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: st.icon)
                                .font(.body.weight(.semibold)).foregroundStyle(.tint)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(st.id). \(st.title)").font(.subheadline.weight(.semibold))
                                Text(st.text).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Divider()
                    Text("Que signifie la mesure ?").font(.subheadline.weight(.semibold))
                    ForEach(thresholds, id: \.0) { t in
                        HStack(alignment: .top, spacing: 8) {
                            Circle().fill(t.2).frame(width: 10, height: 10).padding(.top, 4)
                            Text(t.0 + " — ").font(.footnote.weight(.semibold)) + Text(t.1).font(.footnote).foregroundColor(.secondary)
                        }
                    }
                    Divider()
                    Text("Lire l’usure irrégulière").font(.subheadline.weight(.semibold))
                    wearRow("Usure sur les deux bords", "Pneu sous-gonflé : vérifie la pression.")
                    wearRow("Usure au centre", "Pneu sur-gonflé.")
                    wearRow("Un seul bord (intérieur ou extérieur)", "Géométrie / parallélisme à faire contrôler.")
                    wearRow("Zones plates ou en dents de scie", "Équilibrage ou amortisseurs à vérifier.")
                    Divider()
                    Text("À contrôler aussi")
                        .font(.subheadline.weight(.semibold))
                    Text("• Flancs : hernies, coupures, craquelures.\n• Corps étrangers dans la bande (clou, vis).\n• Âge : le code DOT (4 chiffres, semaine + année) ; au-delà de 6 à 10 ans, fais contrôler même si la gomme paraît bonne.\n• Les deux pneus d’un même essieu doivent avoir une usure et une marque proches.\n• Une hybride rechargeable est plus lourde et le couple électrique est immédiat : les pneus peuvent s’user plus vite.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("Repères généraux, à adapter aux préconisations de ton constructeur et de ton garagiste.")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func wearRow(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(a).font(.footnote.weight(.semibold))
            Text(b).font(.footnote).foregroundStyle(.secondary)
        }
    }
}
