import SwiftUI

// MARK: - Surface « verre » (Liquid Glass sur iOS 26+, matériaux avant)

struct GlassSurface: ViewModifier {
    var radius: CGFloat = 28
    var tint: Color? = nil
    var capsule = false
    var interactive = false

    func body(content: Content) -> some View {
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
    var glow: Color = .cyan

    var body: some View {
        ZStack {
            if scheme == .dark {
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
    }
}

// MARK: - Jauge circulaire

struct RingGauge: View {
    var value: Double
    var tint: [Color]
    var lineWidth: CGFloat = 18

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.09), lineWidth: lineWidth)
            if value > 0.004 {
                Circle()
                    .trim(from: 0, to: CGFloat(min(1, value)))
                    .stroke(AngularGradient(colors: tint, center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * min(1, max(0.05, value)))),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: (tint.last ?? .cyan).opacity(0.55), radius: 10)
                    .animation(.spring(response: 0.8, dampingFraction: 0.85), value: value)
            }
        }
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
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}
