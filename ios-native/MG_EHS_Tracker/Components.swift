import UIKit
import SwiftUI

// MARK: - Thème noir profond (OLED)

private struct DeepBlackKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var deepBlack: Bool {
        get { self[DeepBlackKey.self] }
        set { self[DeepBlackKey.self] = newValue }
    }
}

// MARK: - Surface « verre » (Liquid Glass sur iOS 26+, matériaux avant)

struct GlassSurface: ViewModifier {
    var radius: CGFloat = 28
    var tint: Color? = nil
    var capsule = false
    var interactive = false
    @Environment(\.deepBlack) private var deepBlack

    func body(content: Content) -> some View {
        surface(content)
            .background {
                // Noir profond : léger voile et liseré pour garder les cartes lisibles sur le noir pur.
                if deepBlack {
                    let shape = RoundedRectangle(cornerRadius: capsule ? 999 : radius, style: .continuous)
                    shape.fill(Color.white.opacity(0.045))
                        .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6))
                }
            }
    }

    @ViewBuilder
    private func surface(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if capsule {
                content.glassEffect(nativeGlass(), in: .capsule)
            } else {
                content.glassEffect(nativeGlass(), in: .rect(cornerRadius: radius))
            }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private func nativeGlass() -> Glass {
        var g = Glass.regular
        if let t = tint { g = g.tint(t.opacity(0.38)) }
        if interactive { g = g.interactive() }
        return g
    }
    #endif

    @ViewBuilder
    private func fallback(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: capsule ? 999 : radius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let t = tint { shape.fill(t.opacity(0.22)) }
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.04), Color.white.opacity(0.12)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }
}

extension View {
    func glass(radius: CGFloat = 28, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassSurface(radius: radius, tint: tint, capsule: false, interactive: interactive))
    }
    func glassCapsule(tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(GlassSurface(radius: 999, tint: tint, capsule: true, interactive: interactive))
    }
}

// MARK: - Fond ambiant

struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.deepBlack) private var deepBlack
    var glow: Color = .cyan

    var body: some View {
        ZStack {
            if deepBlack {
                Color.black
                RadialGradient(colors: [glow.opacity(0.06), .clear], center: .top, startRadius: 0, endRadius: 360)
            } else if scheme == .dark {
                LinearGradient(colors: [Color.black, Color(red: 0.012, green: 0.016, blue: 0.035), Color(red: 0.03, green: 0.04, blue: 0.095)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [glow.opacity(0.17), .clear], center: .top, startRadius: 0, endRadius: 400)
                RadialGradient(colors: [Color.indigo.opacity(0.16), .clear], center: .bottom, startRadius: 0, endRadius: 480)
            } else {
                Color(red: 0.93, green: 0.94, blue: 0.96)
                RadialGradient(colors: [glow.opacity(0.22), .clear], center: .topLeading, startRadius: 0, endRadius: 420)
                RadialGradient(colors: [Color.indigo.opacity(0.12), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 460)
            }
        }
        .animation(.easeInOut(duration: 0.8), value: glow)
        .ignoresSafeArea()
    }
}

// MARK: - Carte

struct GlassCard<Content: View>: View {
    let title: String?
    let subtitle: String?
    let content: Content

    init(title: String? = nil, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if title != nil || subtitle != nil {
                HStack {
                    if let t = title {
                        Text(t)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let s = subtitle {
                        Text(s).font(.footnote).foregroundStyle(.tertiary)
                    }
                }
            }
            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 30)
        .cardMotion()
    }
}

// MARK: - Animations premium

private struct ReduceAnimationsKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Vrai si l'app doit limiter ses mouvements (Apparence › Animations, ou réglage de l'iPhone).
    var reduceAnimations: Bool {
        get { self[ReduceAnimationsKey.self] }
        set { self[ReduceAnimationsKey.self] = newValue }
    }
}

/// Applique le choix d'animation à toute l'app ; en mode réduit, les transitions restantes deviennent un fondu bref.
private struct AppMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var systemReduce
    let mode: AnimationMode

    func body(content: Content) -> some View {
        let reduce = mode == .reduced || (mode == .system && systemReduce)
        content
            .environment(\.reduceAnimations, reduce)
            .transaction { t in
                if reduce, t.animation != nil { t.animation = .easeOut(duration: 0.15) }
            }
    }
}
extension View {
    func appMotion(_ mode: AnimationMode) -> some View { modifier(AppMotion(mode: mode)) }
}

/// Apparition douce d'une carte (fondu + légère montée) et effet de défilement discret (fondu/échelle sur les bords).
private struct CardMotion: ViewModifier {
    @Environment(\.reduceAnimations) private var reduce
    @State private var shown = false

    func body(content: Content) -> some View {
        if reduce {
            content
        } else {
            content
                .opacity(shown ? 1 : 0)
                .offset(y: shown ? 0 : 16)
                .blur(radius: shown ? 0 : 10)
                .scrollTransition(.animated(.smooth(duration: 0.4)).threshold(.visible(0.15))) { v, phase in
                    v.opacity(phase.isIdentity ? 1 : 0.35)
                     .scaleEffect(phase.isIdentity ? 1 : 0.96)
                     .blur(radius: phase.isIdentity ? 0 : 10)
                }
                .onAppear {
                    guard !shown else { return }
                    withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.6).delay(0.04)) { shown = true }
                }
        }
    }
}

/// Entrée d'un onglet : fondu, montée et léger flou qui se dissipe (rejoué à chaque changement d'onglet).
private struct ScreenEntrance: ViewModifier {
    @Environment(\.reduceAnimations) private var reduce
    var active: Bool
    @State private var shown = true

    func body(content: Content) -> some View {
        if reduce {
            content
        } else {
            content
                .opacity(shown ? 1 : 0)
                .offset(y: shown ? 0 : 10)
                .scaleEffect(shown ? 1 : 0.975, anchor: .top)
                .blur(radius: shown ? 0 : 16)
                .onChange(of: active) { _, now in if now { play() } }
                .onAppear { if active { play() } }
        }
    }

    /// Fondu flou à l'arrivée sur l'onglet : le contenu se précise en ~0,55 s.
    private func play() {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { shown = false }
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.55)) { shown = true }
        }
    }
}

extension View {
    func cardMotion() -> some View { modifier(CardMotion()) }
    func screenEntrance(active: Bool = true) -> some View { modifier(ScreenEntrance(active: active)) }
}

// MARK: - Jauge circulaire

struct RingGauge: View {
    var value: Double
    var tint: [Color]
    var lineWidth: CGFloat = 18
    /// Pas d'animation au premier affichage : l'anneau apparaît directement à sa valeur (jamais « ouvert » à 100 %).
    @State private var animated = false

    /// Anneau plein : couleur unie (pas de couture visible à 12 h) ; sinon dégradé qui suit l'arc.
    private var ringStyle: AnyShapeStyle {
        if value >= 0.97 { return AnyShapeStyle(tint.last ?? .cyan) }
        return AnyShapeStyle(AngularGradient(colors: tint, center: .center, startAngle: .degrees(0),
                                             endAngle: .degrees(360 * min(1, max(0.05, value)))))
    }

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.09), lineWidth: lineWidth)
            if value > 0.004 {
                Circle()
                    .trim(from: 0, to: value >= 0.995 ? 1 : CGFloat(min(1, value)))
                    .stroke(ringStyle, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: (tint.last ?? .cyan).opacity(0.55), radius: 10)
                    .animation(animated ? .spring(response: 0.8, dampingFraction: 0.85) : nil, value: value)
            }
        }
        .onAppear { DispatchQueue.main.async { animated = true } }
    }
}

func socTint(_ soc: Double, charging: Bool, low: Int) -> [Color] {
    if charging { return [Color.green.opacity(0.7), Color.mint] }
    if soc < Double(low) { return [Color.red.opacity(0.75), Color.red] }
    if soc < Double(low) + 15 { return [Color.orange.opacity(0.75), Color.yellow] }
    return [Color.cyan.opacity(0.7), Color.cyan]
}

func socGlow(_ soc: Double?, charging: Bool, low: Int) -> Color {
    guard let s = soc else { return .cyan }
    if charging { return .green }
    if s < Double(low) { return .red }
    if s < Double(low) + 15 { return .orange }
    return .cyan
}

// MARK: - Tuiles et boutons

struct StatTile: View {
    var label: String
    var value: String
    var unit: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.4), value: value)
                if !unit.isEmpty { Text(unit).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = .accentColor
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(.white)
            .glassCapsule(tint: tint, interactive: true)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct SoftButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .glassCapsule(tint: nil, interactive: true)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension AppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .dark, .deepBlack: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

// MARK: - Deux colonnes en paysage

private struct FullWidthKey: LayoutValueKey { static let defaultValue = false }

extension View {
    /// Dans `AdaptiveColumns` : cette vue occupe toute la largeur (en-tête, bandeau…).
    func fullWidth(_ on: Bool = true) -> some View { layoutValue(key: FullWidthKey.self, value: on) }
}

/// Empile les cartes en une colonne (portrait) ou les répartit sur deux colonnes équilibrées (paysage, largeur ≥ 640 pt).
struct AdaptiveColumns: Layout {
    var spacing: CGFloat = 14
    var minTwoColumn: CGFloat = 640

    private struct Item { var index: Int; var rect: CGRect }

    private func arrange(width: CGFloat, subviews: Subviews) -> (items: [Item], height: CGFloat) {
        var items: [Item] = []
        if width < minTwoColumn {
            var y: CGFloat = 0
            for (i, s) in subviews.enumerated() {
                let sz = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
                if sz.height <= 0.5 { items.append(Item(index: i, rect: CGRect(x: 0, y: y, width: width, height: 0))); continue }
                items.append(Item(index: i, rect: CGRect(x: 0, y: y, width: width, height: sz.height)))
                y += sz.height + spacing
            }
            return (items, max(0, y - spacing))
        }
        let colW = (width - spacing) / 2
        var ys: [CGFloat] = [0, 0]
        for (i, s) in subviews.enumerated() {
            if s[FullWidthKey.self] {
                let sz = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
                if sz.height <= 0.5 { items.append(Item(index: i, rect: .zero)); continue }
                let y = max(ys[0], ys[1])
                items.append(Item(index: i, rect: CGRect(x: 0, y: y, width: width, height: sz.height)))
                ys = [y + sz.height + spacing, y + sz.height + spacing]
            } else {
                let sz = s.sizeThatFits(ProposedViewSize(width: colW, height: nil))
                if sz.height <= 0.5 { items.append(Item(index: i, rect: .zero)); continue }
                let c = ys[0] <= ys[1] ? 0 : 1
                items.append(Item(index: i, rect: CGRect(x: CGFloat(c) * (colW + spacing), y: ys[c], width: colW, height: sz.height)))
                ys[c] += sz.height + spacing
            }
        }
        return (items, max(0, max(ys[0], ys[1]) - spacing))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 400
        return CGSize(width: w, height: arrange(width: w, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let a = arrange(width: bounds.width, subviews: subviews)
        for it in a.items {
            subviews[it.index].place(at: CGPoint(x: bounds.minX + it.rect.minX, y: bounds.minY + it.rect.minY),
                                     anchor: .topLeading,
                                     proposal: ProposedViewSize(width: it.rect.width, height: it.rect.height > 0 ? it.rect.height : nil))
        }
    }
}

// MARK: - Clavier

private struct KeyboardDone: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Terminé") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                    .fontWeight(.semibold)
                }
            }
    }
}

extension View {
    /// Bouton « Terminé » au-dessus du clavier (le pavé décimal n'a pas de touche Retour) et fermeture du clavier en faisant défiler.
    func keyboardDone() -> some View { modifier(KeyboardDone()) }
}

// MARK: - Glisser pour supprimer

private struct SwipeDelete: ViewModifier {
    let title: String
    let message: String?
    let confirm: Bool
    let action: () -> Void
    @State private var offset: CGFloat = 0
    @State private var open = false
    @State private var asking = false
    private let reveal: CGFloat = 100

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .trailing) {
                Button {
                    if confirm { asking = true } else { close(); action() }
                } label: {
                    Text("Supprimer").font(.footnote.weight(.semibold)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: 84, height: 40)
                        .background(Color.red, in: Capsule())
                }
                .buttonStyle(TapStyle())
                .accessibilityLabel(title)
                .opacity(offset < -8 ? 1 : 0)
                .allowsHitTesting(open)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { v in
                        guard abs(v.translation.width) > abs(v.translation.height) * 1.6 else { return }
                        let base: CGFloat = open ? -reveal : 0
                        offset = min(0, max(-reveal - 12, base + v.translation.width))
                    }
                    .onEnded { v in
                        guard abs(v.translation.width) > abs(v.translation.height) * 1.6 else { close(); return }
                        let base: CGFloat = open ? -reveal : 0
                        let end = base + v.translation.width
                        withAnimation(.snappy(duration: 0.25)) {
                            if end < -reveal / 2 { offset = -reveal; open = true } else { offset = 0; open = false }
                        }
                    }
            )
            .confirmationDialog(title, isPresented: $asking, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { close(); action() }
                Button("Annuler", role: .cancel) { close() }
            } message: { if let message { Text(message) } }
            .accessibilityAction(named: Text(title)) { if confirm { asking = true } else { action() } }
    }

    private func close() {
        withAnimation(.snappy(duration: 0.25)) { offset = 0; open = false }
    }
}

extension View {
    /// Glissement vers la gauche pour révéler une corbeille (lignes hors `List`). `confirm` demande une confirmation avant d'agir.
    func swipeDelete(_ title: String, message: String? = nil, confirm: Bool = true, action: @escaping () -> Void) -> some View {
        modifier(SwipeDelete(title: title, message: message, confirm: confirm, action: action))
    }
    /// Zone de toucher d'au moins 44 × 44 pt (recommandation Apple).
    func tapTarget() -> some View {
        frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }
}

// MARK: - Design premium harmonisé (Conso, Entretien, Trajets, Pneus)

/// Bandeau de chiffres épuré : valeurs alignées, séparées par un filet fin, sans cases.
struct StatStrip: View {
    struct Item: Identifiable {
        let id = UUID()
        var label: String
        var value: String
        var unit: String = ""
        var tint: Color = .primary
    }
    var items: [Item]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                if i > 0 {
                    Rectangle().fill(Color.primary.opacity(0.10)).frame(width: 1, height: 36)
                        .padding(.horizontal, 12)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(it.label)
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(it.value)
                            .font(.system(.title3, design: .rounded).weight(.semibold))
                            .monospacedDigit().foregroundStyle(it.tint)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        if !it.unit.isEmpty {
                            Text(it.unit).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Petite pastille d'état (texte coloré sur fond teinté).
struct StatusPill: View {
    var text: String
    var color: Color
    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// Pastille ronde avec icône (en-tête de carte, ligne de liste).
struct IconBadge: View {
    var icon: String
    var tint: Color
    var size: CGFloat = 38
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.15), in: Circle())
    }
}

/// Filet de séparation discret pour les listes.
struct HairlineDivider: View {
    var body: some View { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }
}

/// Carte « héros » d'un onglet : icône, grand chiffre, légende, puis contenu libre.
struct HeroCard<Content: View>: View {
    var icon: String
    var tint: Color
    var title: String
    var value: String
    var unit: String
    var caption: String?
    let content: Content

    init(icon: String, tint: Color, title: String, value: String, unit: String = "", caption: String? = nil,
         @ViewBuilder content: () -> Content) {
        self.icon = icon
        self.tint = tint
        self.title = title
        self.value = value
        self.unit = unit
        self.caption = caption
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconBadge(icon: icon, tint: tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    if let c = caption {
                        Text(c).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.6)
                if !unit.isEmpty { Text(unit).font(.callout).foregroundStyle(.secondary) }
            }
            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 30)
        .cardMotion()
    }
}


/// Bouton d'action en pilule de verre teintée : même style pour Démarrer, Brancher, Corriger… (thème clair, sombre et noir profond).
struct ActionPill: View {
    var title: String
    var icon: String
    var tint: Color
    var compact = false
    var action: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()   // retour immédiat, avant tout traitement
            action()
        } label: {
            Label(title, systemImage: icon)
                .font((compact ? Font.footnote : Font.subheadline).weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, compact ? 12 : 14)
                .frame(height: compact ? 32 : 40)
                .foregroundStyle(tint)
                .glassCapsule(tint: tint, interactive: true)
        }
        .buttonStyle(PressScaleStyle())
        .fixedSize()
    }
}


/// Transition « flou + échelle » : l'élément apparaît en se précisant, disparaît en se floutant.
struct BlurScaleModifier: ViewModifier {
    var active: Bool
    func body(content: Content) -> some View {
        content
            .opacity(active ? 0 : 1)
            .scaleEffect(active ? 0.82 : 1, anchor: .leading)
            .blur(radius: active ? 8 : 0)
    }
}
extension AnyTransition {
    static var blurScale: AnyTransition {
        .modifier(active: BlurScaleModifier(active: true), identity: BlurScaleModifier(active: false))
    }
}


/// Transition « fondu + flou » (sans changement d'échelle) pour permuter le contenu d'une carte à taille fixe.
struct BlurFadeModifier: ViewModifier {
    var active: Bool
    func body(content: Content) -> some View {
        content.opacity(active ? 0 : 1).blur(radius: active ? 8 : 0)
    }
}
extension AnyTransition {
    static var blurFade: AnyTransition {
        .modifier(active: BlurFadeModifier(active: true), identity: BlurFadeModifier(active: false))
    }
}


/// Animation d'apparition des graphiques : le tracé se dévoile de gauche à droite (courbes) ou de bas en haut (barres),
/// à l'affichage et à chaque changement des données. Sans effet si « Réduire les animations » est activé.
enum RevealAxis { case horizontal, vertical }

private struct ChartReveal: ViewModifier {
    @Environment(\.reduceAnimations) private var reduce
    var axis: RevealAxis
    @State private var p: CGFloat = 0

    func body(content: Content) -> some View {
        if reduce {
            content
        } else {
            content
                .mask(alignment: axis == .horizontal ? .leading : .bottom) {
                    GeometryReader { g in
                        Rectangle()
                            .frame(width: axis == .horizontal ? g.size.width * p : g.size.width,
                                   height: axis == .vertical ? g.size.height * p : g.size.height)
                            .frame(width: g.size.width, height: g.size.height,
                                   alignment: axis == .horizontal ? .leading : .bottom)
                    }
                }
                .opacity(0.25 + 0.75 * Double(min(1, p * 2)))
                .onAppear { play() }
        }
    }

    private func play() {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { p = 0 }
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.25, 0.8, 0.25, 1, duration: 1.0)) { p = 1 }
        }
    }
}

extension View {
    func chartReveal(_ axis: RevealAxis = .horizontal) -> some View { modifier(ChartReveal(axis: axis)) }
}


/// Retour visuel instantané à l'appui : léger rétrécissement et assombrissement, sans attendre l'action.
/// Bouton sans effet visuel mais dont toute la zone répond (y compris les espaces vides) : évite les touchers perdus.
struct TapStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())   // toute la zone du bouton répond, y compris les espaces vides
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}


/// Emblème « algorithme intelligent » : badge MG en verre dont les lettres s'illuminent aux couleurs d'accent du thème.
/// Une énergie balaie les lettres, l'éclair bat comme un cœur, un éclat fait le tour du cadre, un halo respire derrière.
/// Fixe si « Réduire les animations » est activé.
struct AlgoLogo: View {
    var size: CGFloat = 48
    @Environment(\.reduceAnimations) private var reduce

    var body: some View {
        if reduce {
            content(t: 0.9)
        } else {
            // 30 images/s, et rendu aplati par le GPU : l'animation ne gêne plus les touches
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                content(t: ctx.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func content(t: Double) -> some View {
        let accent = Color.accentColor
        let breath = 0.5 + 0.5 * sin(t * 1.9)                                         // respiration générale
        let beat = pow(max(0, sin(t * 2.6)), 6)                                       // battement de l'éclair
        let flow = CGFloat((t * 0.42).truncatingRemainder(dividingBy: 1.6))           // énergie : 1 passage ~ toutes les 3,8 s
        let orbit = (t * 70).truncatingRemainder(dividingBy: 360)                     // éclat qui tourne sur le cadre
        let L = size * 0.92
        func layer(_ name: String) -> some View { Image(name).resizable().scaledToFit().frame(width: L, height: L) }
        return ZStack {
            // halo aux couleurs d'accent
            Circle().fill(accent)
                .frame(width: size * 0.8, height: size * 0.8)
                .blur(radius: size * 0.3)
                .opacity(0.28 + 0.40 * breath)
                .scaleEffect(1.0 + 0.22 * breath)
            ZStack {
                layer("AlgoLogo")
                // lueur douce qui respire dans les lettres
                accent.opacity(0.10 + 0.20 * breath)
                    .frame(width: L, height: L)
                    .mask(layer("AlgoLetters"))
                    .blendMode(.overlay)
                // énergie qui monte en diagonale à travers les lettres
                LinearGradient(colors: [.clear, accent.opacity(0.85), .white.opacity(0.65), accent.opacity(0.85), .clear],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: L * 0.34, height: L * 1.5)
                    .rotationEffect(.degrees(24))
                    .offset(x: (flow - 0.8) * L * 1.7)
                    .frame(width: L, height: L)
                    .mask(layer("AlgoLetters"))
                    .blendMode(.plusLighter)
                // éclat qui court autour du cadre
                AngularGradient(colors: [.clear, .clear, accent.opacity(0.95), .white.opacity(0.9), accent.opacity(0.95), .clear, .clear],
                                center: .center, angle: .degrees(orbit))
                    .frame(width: L, height: L)
                    .mask(layer("AlgoFrame"))
                    .blendMode(.plusLighter)
                // éclair : cœur d'accent + lueur qui bat
                accent.frame(width: L, height: L)
                    .mask(layer("AlgoBolt"))
                    .opacity(0.35 + 0.55 * beat + 0.10 * breath)
                    .blendMode(.plusLighter)
                accent.frame(width: L, height: L)
                    .mask(layer("AlgoBolt"))
                    .blur(radius: size * 0.05)
                    .opacity(0.25 + 0.6 * beat)
                    .blendMode(.plusLighter)
            }
            .drawingGroup()
            .shadow(color: accent.opacity(0.25 + 0.30 * breath), radius: size * 0.08)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
