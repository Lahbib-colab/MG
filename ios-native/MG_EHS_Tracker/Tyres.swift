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

    private func diagram(_ s: TyreSet) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 46, style: .continuous)
                .fill(Color.primary.opacity(0.06))
                .frame(width: 124, height: 250)
            VStack {
                HStack { wheel(.fl, s); Spacer(); wheel(.fr, s) }
                Spacer()
                HStack { wheel(.rl, s); Spacer(); wheel(.rr, s) }
            }
            .frame(maxWidth: 300)
            .frame(height: 250)
        }
        .frame(maxWidth: .infinity)
    }

    private func wheel(_ p: TyrePos, _ s: TyreSet) -> some View {
        let t = s.tyre(p)
        let lv = s.level(p)
        return Button {
            editing = p
        } label: {
            VStack(spacing: 2) {
                Text(p.short).font(.caption2.weight(.bold)).foregroundStyle(lv.color)
                Text(t.pressure.map { f2($0) } ?? "–").font(.headline).monospacedDigit().foregroundStyle(.primary)
                Text(t.depth.map { f1($0) + " mm" } ?? "– mm").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 86, height: 78)
            .background(lv.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(lv.color.opacity(0.9), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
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
