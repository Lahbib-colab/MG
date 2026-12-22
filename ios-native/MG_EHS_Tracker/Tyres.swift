import SwiftUI
import UIKit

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
    /// Référence / modèle du pneu (ex. « Primacy 4 »). Optionnel pour rester compatible avec les anciennes sauvegardes.
    var model: String? = nil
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
    @Environment(\.reduceAnimations) private var reduceAnimations
    @EnvironmentObject var store: AppStore
    @State private var editing: TyrePos? = nil
    @State private var selected: TyrePos? = nil
    @State private var qPressure: Double = 2.4
    @State private var qDepth: Double = 6.0
    @State private var qDepthTouched = false

    private func select(_ p: TyrePos) {
        UISelectionFeedbackGenerator().selectionChanged()
        let t = store.data.tyres.tyre(p)
        qPressure = t.pressure ?? store.data.tyres.target
        qDepth = t.depth ?? 6.0
        qDepthTouched = false
        withAnimation(.snappy(duration: 0.3)) { selected = (selected == p ? nil : p) }
    }

    private func saveQuick(_ p: TyrePos) {
        var t = store.data.tyres.tyre(p)
        t.pressure = qPressure
        if qDepthTouched || t.depth != nil, abs((t.depth ?? -1) - qDepth) > 0.01 {
            t.depths.append(TyreDepth(date: Date(), mm: qDepth))
        }
        store.saveTyre(p, t)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.snappy) { selected = nil }
    }

    private func quickCard(_ p: TyrePos) -> some View {
        let lv = store.data.tyres.level(p)
        return GlassCard(title: p.label, subtitle: "mesure rapide") {
            HStack {
                Label("Pression", systemImage: "gauge.with.dots.needle.67percent").font(.subheadline.weight(.semibold))
                Spacer()
                Text(f2(qPressure) + " bar").font(.title3.weight(.bold)).monospacedDigit()
                    .contentTransition(.numericText(value: qPressure)).animation(.snappy, value: qPressure)
            }
            HStack(spacing: 8) {
                RoundStepButton(label: "−0,1") { qPressure = max(1.0, ((qPressure - 0.1) * 10).rounded() / 10) }
                RoundStepButton(label: "+0,1") { qPressure = min(4.5, ((qPressure + 0.1) * 10).rounded() / 10) }
                RoundStepButton(label: "= visée") { qPressure = store.data.tyres.target }
            }
            Divider()
            HStack {
                Label("Profondeur de gomme", systemImage: "ruler").font(.subheadline.weight(.semibold))
                Spacer()
                Text(f1(qDepth) + " mm").font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(lv.color)
                    .contentTransition(.numericText(value: qDepth)).animation(.snappy, value: qDepth)
            }
            HStack(spacing: 8) {
                RoundStepButton(label: "−0,5") { qDepth = max(0, qDepth - 0.5); qDepthTouched = true }
                RoundStepButton(label: "−0,1") { qDepth = max(0, ((qDepth - 0.1) * 10).rounded() / 10); qDepthTouched = true }
                RoundStepButton(label: "+0,1") { qDepth = min(10, ((qDepth + 0.1) * 10).rounded() / 10); qDepthTouched = true }
                RoundStepButton(label: "+0,5") { qDepth = min(10, qDepth + 0.5); qDepthTouched = true }
            }
            HStack(spacing: 10) {
                Button("Enregistrer") { saveQuick(p) }.buttonStyle(PrimaryButtonStyle())
                Button { editing = p } label: { Image(systemName: "slider.horizontal.3").frame(width: 54, height: 54) }
                    .buttonStyle(SoftButtonStyle())
                    .frame(width: 54)
                    .accessibilityLabel("Fiche complète")
            }
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var statusBanner: some View {
        let s = store.data.tyres
        let w = s.worst
        let (icon, color): (String, Color) = {
            if s.known == 0 { return ("questionmark.circle.fill", .gray) }
            switch w { case .ok: return ("checkmark.seal.fill", .green); case .yel: return ("eye.fill", .yellow); default: return ("exclamationmark.triangle.fill", .orange) }
        }()
        return HStack(spacing: 14) {
            IconBadge(icon: icon, tint: color, size: 46)
                .symbolEffect(.pulse, options: .repeating, isActive: !reduceAnimations && (w == .warn || w == .bad))
            VStack(alignment: .leading, spacing: 2) {
                Text(store.tyreSummary).font(.headline)
                if let ts = s.ts {
                    Text("Dernière pression le \(ts.formatted(date: .abbreviated, time: .omitted))" + (s.isStale(days: store.settings.tyreDays) ? " · contrôle conseillé" : ""))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Touche un pneu pour commencer").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 30)
        .cardMotion()
    }

    var body: some View {
        let s = store.data.tyres
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 14) {
                statusBanner
                if let p = selected {
                    VStack { TyreScene(pos: p, tyre: s.tyre(p), tyres: s) { editing = p }.id(p) }
                        .id("tyre-scene")
                        .transition(.blurScale)
                }
                GlassCard(title: "Pneus", subtitle: selected == nil ? "touche une roue" : "touche pour fermer") {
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
                }
                if let p = selected { quickCard(p) }
                GlassCard(title: "Réglages", subtitle: s.ts.map { "relevé du " + $0.formatted(date: .abbreviated, time: .omitted) }) {
                    HStack {
                        Text("Pression visée").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(f2(s.target) + " bar").font(.title3.weight(.semibold)).monospacedDigit()
                        RoundStepButton(label: "−") { store.data.tyres.target = max(1.5, ((store.data.tyres.target - 0.1) * 10).rounded() / 10) }.frame(width: 52)
                        RoundStepButton(label: "+") { store.data.tyres.target = min(4.0, ((store.data.tyres.target + 0.1) * 10).rounded() / 10) }.frame(width: 52)
                    }
                    HairlineDivider()
                    HStack {
                        Text("Contrôle conseillé").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("tous les \(store.settings.tyreDays) j").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        RoundStepButton(label: "−") { store.data.settings.tyreDays = max(7, store.data.settings.tyreDays - 7) }.frame(width: 52)
                        RoundStepButton(label: "+") { store.data.settings.tyreDays = min(90, store.data.settings.tyreDays + 7) }.frame(width: 52)
                    }
                }
                TyreReferenceCard(editing: $editing)
                TyreWearGuide(editing: $editing)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .animation(.smooth(duration: 0.45), value: selected)
        }
        .onChange(of: selected) { _, new in
            if new != nil { withAnimation(.smooth(duration: 0.5)) { proxy.scrollTo("tyre-scene", anchor: .top) } }
        }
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
            select(p)
        } label: {
            VStack(spacing: 1) {
                Text(p.short).font(.caption2.weight(.bold)).foregroundStyle(lv.color)
                Text(t.pressure.map { f2($0) } ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.primary)
                Text(t.depth.map { f1($0) + " mm" } ?? "– mm").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 74, height: 62)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .background(lv.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(lv.color.opacity(selected == p ? 0.95 : 0.55), lineWidth: selected == p ? 2.5 : 1))
            .scaleEffect(selected == p ? 1.1 : 1)
            .shadow(color: selected == p ? lv.color.opacity(0.6) : .clear, radius: 10)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: selected)
        }
        .buttonStyle(TapStyle())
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
    @State private var model = ""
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
                    TextField("Marque (ex. Michelin)", text: $brand)
                    TextField("Référence / modèle (ex. Primacy 4)", text: $model)
                    TextField("DOT (ex. 2523)", text: $dot)
                    if let info = TyreSizeInfo(size) {
                        Text(info.summary).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let d = TyreDOT(dot) {
                        Text(d.summary).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    DisclosureGroup("Où lire ces informations ?") {
                        TyreFigure(name: "TyreSide")
                        Text("Tout est moulé sur le flanc : la dimension (ex. 235/50 R18) et les indices de charge et de vitesse juste après (ex. 97W), le nom de la marque et du modèle, et le code DOT (« DOT » suivi de lettres, les 4 derniers chiffres donnent la semaine et l’année de fabrication).")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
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
        model = t.model ?? ""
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
        let mdl = model.trimmingCharacters(in: .whitespaces)
        t.model = mdl.isEmpty ? nil : mdl
        t.dot = dot.trimmingCharacters(in: .whitespaces)
        store.saveTyre(pos, t)
        dismiss()
    }
}


// MARK: - Tutoriel interactif : contrôler l'usure des pneus

/// Coupe d'une rainure : deux pavés de gomme, le témoin d'usure (TWI, 1,6 mm) au fond. La hauteur suit la profondeur.
struct GrooveSection: View {
    var depth: Double
    var maxDepth: Double = 8
    private let h: CGFloat = 120

    private var color: Color {
        depth >= 4 ? .green : (depth >= 3 ? .yellow : (depth >= 2 ? .orange : .red))
    }

    var body: some View {
        let bh = max(2, CGFloat(depth / maxDepth) * h)
        let twi = CGFloat(1.6 / maxDepth) * h
        ZStack(alignment: .bottom) {
            // règle
            HStack(spacing: 0) {
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach([8, 6, 4, 2, 0], id: \.self) { v in
                        Text("\(v)").font(.system(size: 9)).foregroundStyle(.secondary)
                            .frame(height: v == 0 ? 10 : h / 4, alignment: v == 0 ? .bottom : .top)
                    }
                }
                .frame(width: 18, height: h + 10, alignment: .top)
                Spacer()
            }
            VStack(spacing: 0) {
                HStack(alignment: .bottom, spacing: 0) {
                    block(bh)
                    ZStack(alignment: .bottom) {
                        Rectangle().fill(Color.clear)
                        RoundedRectangle(cornerRadius: 2).fill(Color.yellow)
                            .frame(width: 24, height: twi)
                            .overlay(Text("TWI").font(.system(size: 8, weight: .bold)).foregroundStyle(.black).opacity(twi > 7 ? 1 : 0))
                    }
                    .frame(width: 50, height: h)
                    block(bh)
                }
                .padding(.leading, 26)
                Rectangle().fill(Color.gray.opacity(0.55)).frame(height: 14)
                    .overlay(Text("carcasse").font(.system(size: 8)).foregroundStyle(.white.opacity(0.8)))
            }
            // ligne de la limite légale
            Rectangle().fill(Color.red.opacity(0.7)).frame(height: 1)
                .offset(y: -(14 + twi))
                .padding(.leading, 26)
        }
        .frame(height: h + 14)
        .accessibilityHidden(true)
    }

    private func block(_ bh: CGFloat) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 8)
            .fill(LinearGradient(colors: [color, color.opacity(0.7)], startPoint: .top, endPoint: .bottom))
            .frame(maxWidth: .infinity)
            .frame(height: bh, alignment: .bottom)
            .frame(height: h, alignment: .bottom)
    }
}

/// Profil de la bande de roulement (5 zones) pour illustrer l'usure irrégulière.
struct WearProfile: View {
    var heights: [Double]   // 0...1
    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, v in
                RoundedRectangle(cornerRadius: 6)
                    .fill(LinearGradient(colors: [v > 0.6 ? .green : (v > 0.4 ? .orange : .red), .gray.opacity(0.6)], startPoint: .top, endPoint: .bottom))
                    .frame(height: max(8, 90 * v))
            }
        }
        .frame(height: 96, alignment: .bottom)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: heights)
    }
}

struct TyreWearGuide: View {
    @Binding var editing: TyrePos?
    @State private var step = 0
    @State private var forward = true
    @State private var sim: Double = 6.0
    @State private var autoDepth: Double = 8.0
    @State private var pointsShown = 0
    @State private var checks = 0
    @State private var pulse = false
    @State private var pattern = 0
    @State private var started = false
    @State private var anatomy = 0

    private struct Step { let icon: String; let title: String }
    private let steps: [Step] = [
        Step(icon: "car.fill", title: "Préparer"),
        Step(icon: "square.3.layers.3d", title: "Anatomie"),
        Step(icon: "arrow.up.and.down.text.horizontal", title: "Rainure"),
        Step(icon: "ruler", title: "Mesurer"),
        Step(icon: "3.circle", title: "3 points"),
        Step(icon: "triangle", title: "Témoin"),
        Step(icon: "waveform.path.ecg", title: "Usure"),
        Step(icon: "checkmark.seal", title: "Noter")
    ]
    private let layers: [(name: String, chip: String, text: String, tint: Color)] = [
        ("Bande de roulement", "Gomme", "La gomme qui touche la route : elle s’use, c’est elle que tu mesures.", .blue),
        ("Rainures", "Rainures", "Elles évacuent l’eau. Profondeur neuve ≈ 8 mm, minimum légal 1,6 mm.", .cyan),
        ("Ceintures d’acier", "Ceintures", "Nappes d’acier croisées qui stabilisent la bande. Si elles se voient, change le pneu tout de suite.", .orange),
        ("Carcasse textile", "Carcasse", "L’armature qui porte la charge et retient la pression.", .purple)
    ]
    private let grooveXs: [Double] = [0.272, 0.432, 0.565, 0.726]
    private let patterns: [(String, [Double], String)] = [
        ("Deux bords", [0.35, 0.85, 1, 0.85, 0.35], "Pneu sous-gonflé : vérifie la pression."),
        ("Centre", [0.85, 0.6, 0.3, 0.6, 0.85], "Pneu sur-gonflé : baisse la pression à la valeur visée."),
        ("Un bord", [0.3, 0.5, 0.7, 0.85, 1], "Géométrie / parallélisme à faire contrôler."),
        ("Dents", [0.9, 0.5, 0.9, 0.5, 0.9], "Équilibrage ou amortisseurs à vérifier.")
    ]

    var body: some View {
        GlassCard(title: "Tutoriel interactif", subtitle: "étape \(step + 1) sur \(steps.count)") {
            progress
            ZStack {
                content
                    .id(step)
                    .transition(.asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .frame(maxWidth: .infinity, minHeight: 330, alignment: .top)
            .clipped()
            nav
            Text("Repères généraux, à adapter aux préconisations du constructeur et de ton garagiste.")
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .onChange(of: step) { _, _ in resetAnimations() }
        .task(id: step) { await runAnimation(for: step) }
    }

    // MARK: Navigation

    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(0..<steps.count, id: \.self) { i in
                Button {
                    go(i)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: steps[i].icon).font(.caption)
                            .foregroundStyle(i == step ? Color.white : (i < step ? Color.accentColor : Color.secondary))
                            .frame(width: 30, height: 30)
                            .background(i == step ? Color.accentColor : Color.primary.opacity(i < step ? 0.12 : 0.06), in: Circle())
                        Capsule().fill(i <= step ? Color.accentColor : Color.primary.opacity(0.12)).frame(height: 3)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(TapStyle())
                .accessibilityLabel(steps[i].title)
            }
        }
    }

    private var nav: some View {
        HStack(spacing: 10) {
            Button { go(step - 1) } label: { Label("Précédent", systemImage: "chevron.left").frame(maxWidth: .infinity) }
                .buttonStyle(SoftButtonStyle())
                .disabled(step == 0).opacity(step == 0 ? 0.4 : 1)
            Button {
                if step == steps.count - 1 { go(0) } else { go(step + 1) }
            } label: {
                Label(step == steps.count - 1 ? "Recommencer" : "Suivant", systemImage: step == steps.count - 1 ? "arrow.counterclockwise" : "chevron.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    private func go(_ i: Int) {
        guard i >= 0, i < steps.count, i != step else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        forward = i > step
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { step = i }
    }

    private func resetAnimations() {
        pointsShown = 0; checks = 0; autoDepth = 8.0; pulse = false; anatomy = 0
    }

    @MainActor private func runAnimation(for s: Int) async {
        switch s {
        case 0:
            for i in 1...3 {
                try? await Task.sleep(nanoseconds: 450_000_000)
                if Task.isCancelled { return }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { checks = i }
            }
        case 1:
            var tick = 0
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.9)) { pulse.toggle() }
                try? await Task.sleep(nanoseconds: 900_000_000)
                tick += 1
                if tick % 3 == 0 {
                    withAnimation(.easeInOut(duration: 0.5)) { anatomy = (anatomy + 1) % 4 }
                }
            }
        case 2:
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.9)) { pulse.toggle() }
                try? await Task.sleep(nanoseconds: 900_000_000)
            }
        case 4:
            while !Task.isCancelled {
                for i in 1...3 {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    if Task.isCancelled { return }
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { pointsShown = i }
                }
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                withAnimation(.easeOut(duration: 0.3)) { pointsShown = 0 }
            }
        case 5:
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.4)) { autoDepth = 8 }
                try? await Task.sleep(nanoseconds: 700_000_000)
                withAnimation(.easeInOut(duration: 4.0)) { autoDepth = 1.2 }
                try? await Task.sleep(nanoseconds: 5_200_000_000)
            }
        default: break
        }
    }

    // MARK: Contenu des étapes

    @ViewBuilder private var content: some View {
        switch step {
        case 0: prepStep
        case 1: anatomyStep
        case 2: grooveStep
        case 3: measureStep
        case 4: pointsStep
        case 5: twiStep
        case 6: wearStep
        default: saveStep
        }
    }

    private func head(_ t: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.headline)
            Text(sub).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var prepStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            head("Prépare la voiture", "Une mesure fiable demande de bonnes conditions.")
            ForEach(Array([("Sol plat et horizontal", "road.lanes"), ("Roues droites, voiture à l’arrêt", "steeringwheel"), ("Pneus froids (moins de 2 km)", "snowflake")].enumerated()), id: \.offset) { i, r in
                HStack(spacing: 12) {
                    Image(systemName: checks > i ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(checks > i ? Color.green : Color.secondary)
                        .scaleEffect(checks > i ? 1.0 : 0.85)
                    Image(systemName: r.1).frame(width: 26).foregroundStyle(.tint)
                    Text(r.0).font(.subheadline.weight(.semibold))
                    Spacer()
                }
                .padding(12)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            Text("Pour la pression, contrôle toujours à froid. Prends aussi une jauge de profondeur (quelques euros).")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var treadImage: some View {
        Image("TyreTread").resizable().scaledToFit()
            .tyreStage()
    }

    private var anatomyStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            head("Comprendre le pneu", "Vue en coupe : touche une couche pour la mettre en surbrillance.")
            TyreCutaway { size in anatomyOverlay(size) }
            HStack(spacing: 6) {
                ForEach(0..<layers.count, id: \.self) { i in
                    QuickChip(label: layers[i].chip, selected: anatomy == i) {
                        withAnimation(.easeInOut(duration: 0.4)) { anatomy = i }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(layers[anatomy].name).font(.subheadline.weight(.bold)).foregroundStyle(layers[anatomy].tint)
                Text(layers[anatomy].text).font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(anatomy)
            .transition(.opacity)
        }
    }

    @ViewBuilder private func anatomyOverlay(_ s: CGSize) -> some View {
        let w = s.width, h = s.height
        ZStack {
            switch anatomy {
            case 0:
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.blue.opacity(pulse ? 0.34 : 0.18))
                    .frame(width: w * 0.88, height: h * 0.55)
                    .position(x: w * 0.5, y: h * 0.28)
            case 1:
                ForEach(grooveXs, id: \.self) { x in
                    Capsule().fill(Color.cyan.opacity(pulse ? 0.85 : 0.35))
                        .frame(width: 7, height: h * 0.5)
                        .position(x: w * x, y: h * 0.27)
                }
            case 2:
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.orange.opacity(pulse ? 0.42 : 0.22))
                    .frame(width: w * 0.8, height: h * 0.19)
                    .position(x: w * 0.5, y: h * 0.67)
            default:
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.purple.opacity(pulse ? 0.45 : 0.25))
                    .frame(width: w * 0.9, height: h * 0.13)
                    .position(x: w * 0.5, y: h * 0.83)
            }
        }
        .id(anatomy)
        .transition(.opacity)
    }

    private var grooveStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            head("Repère la rainure principale", "Les grandes rainures longitudinales (en surbrillance).")
            TyreCutaway { size in
                ForEach(grooveXs, id: \.self) { x in
                    Capsule().fill(Color.accentColor.opacity(pulse ? 0.85 : 0.25))
                        .frame(width: 7, height: size.height * 0.5)
                        .position(x: size.width * x, y: size.height * 0.27)
                }
            }
            Text("Mesure dans une de ces rainures, pas sur le bord des blocs ni sur un ergot (témoin d’usure).")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func verdict(_ d: Double) -> (String, Color) {
        if d >= 4 { return ("Bon état", .green) }
        if d >= 3 { return ("À surveiller", .yellow) }
        if d >= 2 { return ("À changer bientôt", .orange) }
        if d >= 1.6 { return ("À changer rapidement", .red) }
        return ("Hors limite légale (1,6 mm)", .red)
    }

    private var measureStep: some View {
        let v = verdict(sim)
        return VStack(alignment: .leading, spacing: 10) {
            head("Mesure avec la jauge", "Essaie : fais glisser pour simuler la profondeur lue.")
            GrooveSection(depth: sim)
                .animation(.spring(response: 0.4, dampingFraction: 0.75), value: sim)
            HStack {
                Text(f1(sim) + " mm").font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText(value: sim)).animation(.snappy, value: sim)
                Spacer()
                Text(v.0).font(.subheadline.weight(.semibold)).foregroundStyle(v.1)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(v.1.opacity(0.15), in: Capsule())
            }
            Slider(value: $sim, in: 0...8, step: 0.1)
        }
    }

    private var pointsStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            head("Mesure en trois points", "Bord intérieur, centre, bord extérieur — garde la plus faible valeur.")
            TyreCutaway { size in
                ForEach(Array([(0.2, "1"), (0.5, "2"), (0.8, "3")].enumerated()), id: \.offset) { i, pt in
                    Text(pt.1).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Color.accentColor, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .shadow(radius: 4)
                        .scaleEffect(pointsShown > i ? 1 : 0.01)
                        .opacity(pointsShown > i ? 1 : 0)
                        .position(x: size.width * pt.0, y: size.height * 0.3)
                }
            }
            Text("Répète sur chaque pneu. Une grande différence entre les points signale une usure irrégulière (étape suivante).")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var twiStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            head("Les témoins d’usure (TWI)", "Des ergots de 1,6 mm moulés au fond des rainures. Regarde la gomme s’user :")
            GrooveSection(depth: autoDepth)
            HStack {
                Text(f1(max(0, autoDepth)) + " mm").font(.title2.weight(.bold)).monospacedDigit()
                Spacer()
                let v = verdict(autoDepth)
                Text(v.0).font(.footnote.weight(.semibold)).foregroundStyle(v.1)
            }
            Text("Quand la gomme arrive au niveau du témoin (repère « TWI » ou triangle sur le flanc), le pneu est hors limite légale.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var wearStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            head("Lire l’usure irrégulière", "Touche un profil pour voir la cause probable.")
            TyreCutaway { size in
                HStack(spacing: 0) {
                    ForEach(0..<5, id: \.self) { i in
                        Rectangle().fill(Color.red.opacity((1 - patterns[pattern].1[i]) * 0.75))
                    }
                }
                .frame(width: size.width * 0.8, height: size.height * 0.55)
                .blur(radius: 12)
                .position(x: size.width * 0.5, y: size.height * 0.28)
                .animation(.easeInOut(duration: 0.6), value: pattern)
                .allowsHitTesting(false)
            }
            HStack(spacing: 6) {
                ForEach(0..<patterns.count, id: \.self) { i in
                    QuickChip(label: patterns[i].0, selected: pattern == i) { pattern = i }
                }
            }
            Label(patterns[pattern].2, systemImage: "wrench.and.screwdriver.fill")
                .font(.subheadline.weight(.semibold))
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .id(pattern)
                .transition(.opacity)
            Text("Vérifie aussi : flancs (hernies, coupures), clous ou vis, âge (code DOT, 6 à 10 ans max), et l’usure comparable sur un même essieu.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var saveStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            head("Note tes mesures", "Choisis le pneu mesuré : l’app colore son état et t’alerte.")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(TyrePos.allCases) { p in
                    Button { editing = p } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "circle.circle.fill").font(.title2).foregroundStyle(.tint)
                            Text(p.label).font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(TapStyle())
                }
            }
            Text("Astuce : sur le schéma, touche un pneu pour une saisie rapide de la pression et de la profondeur.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Figure, dimensions et références

private struct TyreStage: ViewModifier {
    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(0.35), radius: 16, x: 0, y: 12)
            .background {
                // Halo doux et sol en dégradé : le pneu se détache sans cadre ni fond rapporté.
                ZStack(alignment: .bottom) {
                    RadialGradient(colors: [Color.accentColor.opacity(0.22), Color.clear], center: .center, startRadius: 4, endRadius: 190)
                        .scaleEffect(1.25)
                    Ellipse()
                        .fill(RadialGradient(colors: [Color.black.opacity(0.28), Color.clear], center: .center, startRadius: 2, endRadius: 90))
                        .frame(height: 26)
                        .offset(y: 10)
                }
            }
    }
}

extension View {
    /// Met en scène une image détourée (halo + ombre portée) au lieu d'un fond uni.
    func tyreStage() -> some View { modifier(TyreStage()) }
}

/// Pneu en coupe (bande, rainures, ceintures, carcasse) avec entrée animée ; `overlay` reçoit la taille de l'image.
struct TyreCutaway<Overlay: View>: View {
    let overlay: (CGSize) -> Overlay
    @State private var appear = false

    init(@ViewBuilder overlay: @escaping (CGSize) -> Overlay) {
        self.overlay = overlay
    }

    var body: some View {
        Image("TyreCutaway").resizable()
            .aspectRatio(900.0 / 530.0, contentMode: .fit)
            .tyreStage()
            .overlay { GeometryReader { g in overlay(g.size) } }
            .rotation3DEffect(.degrees(appear ? 0 : 16), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .scaleEffect(appear ? 1 : 0.92)
            .opacity(appear ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.8)) { appear = true } }
            .padding(.vertical, 4)
            .accessibilityHidden(true)
    }
}

struct TyreFigure: View {
    let name: String
    var caption: String? = nil
    var body: some View {
        VStack(spacing: 4) {
            Image(name).resizable().scaledToFit()
                .tyreStage()
                .padding(.vertical, 6)
                .accessibilityHidden(true)
            if let caption { Text(caption).font(.caption2).foregroundStyle(.secondary) }
        }
    }
}

/// Décodage d'une dimension de pneu : « 235/50 R18 97W ».
struct TyreSizeInfo {
    let width: Int, ratio: Int, rim: Int
    let load: String?, speed: String?

    init?(_ text: String) {
        let t = text.uppercased()
        guard let re = try? NSRegularExpression(pattern: #"(\d{3})\s*/\s*(\d{2})\s*(?:Z?R|-)?\s*(\d{2})(?:\s*(\d{2,3})\s*([A-Z]{1,2}))?"#),
              let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        func g(_ i: Int) -> String? {
            guard let r = Range(m.range(at: i), in: t) else { return nil }
            return String(t[r])
        }
        guard let w = g(1).flatMap(Int.init), let r = g(2).flatMap(Int.init), let d = g(3).flatMap(Int.init) else { return nil }
        width = w; ratio = r; rim = d; load = g(4); speed = g(5)
    }

    var sidewallMM: Double { Double(width) * Double(ratio) / 100 }
    var diameterMM: Double { Double(rim) * 25.4 + 2 * sidewallMM }

    var summary: String {
        var t = "Largeur \(width) mm · flanc \(Int(sidewallMM.rounded())) mm · jante \(rim)″ · diamètre ≈ \(Int(diameterMM.rounded())) mm"
        if let l = load, let sp = speed { t += " · indice \(l)\(sp)" }
        return t
    }
}

/// Code DOT : les 4 derniers chiffres = semaine + année.
struct TyreDOT {
    let week: Int, year: Int
    init?(_ text: String) {
        let digits = text.filter(\.isNumber)
        guard digits.count >= 4 else { return nil }
        let last = digits.suffix(4)
        guard let w = Int(last.prefix(2)), let y = Int(last.suffix(2)), (1...53).contains(w) else { return nil }
        week = w; year = 2000 + y
    }
    var summary: String {
        let age = Calendar.current.component(.year, from: Date()) - year
        return "Fabriqué semaine \(week) de \(year) · environ \(max(0, age)) an\(age > 1 ? "s" : "")"
    }
}

struct TyreReferenceCard: View {
    @EnvironmentObject var store: AppStore
    @Binding var editing: TyrePos?

    private var sample: String {
        TyrePos.allCases.map { store.data.tyres.tyre($0).size }.first { TyreSizeInfo($0) != nil } ?? "235/50 R18 97W"
    }

    var body: some View {
        GlassCard(title: "Dimensions et références", subtitle: sample) {
            TyreFigure(name: "TyrePerspective")
            let info = TyreSizeInfo(sample)
            VStack(alignment: .leading, spacing: 6) {
                legendRow("\(info?.width ?? 235)", "largeur de la bande, en millimètres")
                legendRow("\(info?.ratio ?? 50)", "hauteur du flanc, en % de la largeur (≈ \(Int((info?.sidewallMM ?? 117.5).rounded())) mm)")
                legendRow("R", "construction radiale")
                legendRow("\(info?.rim ?? 18)", "diamètre de la jante, en pouces")
                legendRow("97W", "indice de charge (97 ≈ 730 kg) et de vitesse (W = 270 km/h)")
                legendRow("DOT", "4 derniers chiffres : semaine et année de fabrication")
            }
            Divider()
            Text("Tes pneus").font(.subheadline.weight(.semibold))
            ForEach(TyrePos.allCases) { pos in
                let t = store.data.tyres.tyre(pos)
                Button { editing = pos } label: {
                    HStack(alignment: .top) {
                        Text(pos.short).font(.caption.weight(.bold)).frame(width: 36, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            let ref = [t.brand, t.model ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
                            Text(ref.isEmpty ? "Marque et référence non renseignées" : ref)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(ref.isEmpty ? .secondary : .primary)
                            Text((t.size.isEmpty ? "Dimension ?" : t.size) + (t.dot.isEmpty ? "" : " · DOT \(t.dot)"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .tapTarget()
                }
                .buttonStyle(TapStyle())
            }
        }
    }

    private func legendRow(_ key: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(key).font(.footnote.weight(.bold)).monospacedDigit()
                .frame(minWidth: 40, alignment: .leading)
            Text(text).font(.footnote).foregroundStyle(.secondary)
        }
    }
}
