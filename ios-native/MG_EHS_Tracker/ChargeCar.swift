import SwiftUI

/// Voiture de l'accueil : au repos, la vue 3/4 ; pendant la recharge, elle est remplacée en fondu par la vue de profil
/// (trappe fermée → ouverte → câble branché et alimenté). Au débranchement : câble retiré, trappe refermée, retour à la vue 3/4.
struct ChargeCarView: View {
    var charging: Bool
    var kW: Double
    var soc: Double

    @Environment(\.reduceAnimations) private var reduce
    @Environment(\.colorScheme) private var scheme
    @State private var shown = false
    /// 0 = trappe fermée, 1 = trappe ouverte, 2 = câble branché
    @State private var phase = 0
    @State private var job: Task<Void, Never>?

    // Tracé du câble (fractions de l'image 1100 × 451), du sol vers la prise.
    private static let cable: [CGPoint] = [
        CGPoint(x: 80, y: 415), CGPoint(x: 115, y: 395), CGPoint(x: 140, y: 350),
        CGPoint(x: 150, y: 285), CGPoint(x: 155, y: 220), CGPoint(x: 157, y: 180)
    ].map { CGPoint(x: $0.x / 1100, y: $0.y / 451) }
    private static let port = CGPoint(x: 165.0 / 1100, y: 168.0 / 451)

    var body: some View {
        ZStack {
            if !shown {
                // Au repos : la voiture de l'accueil (3/4 avant).
                Image("CarHero")
                    .resizable()
                    .scaledToFit()
                    .carHeadlights()
                    .frame(maxWidth: .infinity)
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 10)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 1.03)),
                        removal: .opacity.combined(with: .scale(scale: 0.96))))
            }
            if shown {
                VStack(spacing: 6) {
                    scene
                    HStack(spacing: 6) {
                        Image(systemName: phase == 2 ? "bolt.fill" : "lock.open.fill")
                            .foregroundStyle(phase == 2 ? Color.green : Color.secondary)
                        Text(phase == 0 ? "Trappe fermée" : (phase == 1 ? (charging ? "Trappe ouverte…" : "Débranchée") : "Câble branché · " + String(format: "%.1f", kW).replacingOccurrences(of: ".", with: ",") + " kW"))
                            .contentTransition(.opacity)
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .animation(.easeInOut(duration: 0.3), value: phase)
                }
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.96)),
                    removal: .opacity.combined(with: .scale(scale: 1.03))))
            }
        }
        .onAppear {
            if charging { shown = true; phase = 2 }
        }
        .onChange(of: charging) { _, now in run(now) }
    }

    private var scene: some View {
        ZStack {
            image("CarSideClosed", visible: phase == 0)
            image("CarSideOpen", visible: phase == 1)
            image("CarSidePlugged", visible: phase == 2)
            if phase == 2 && !reduce { EnergyFlow(cable: Self.cable, port: Self.port).transition(.opacity) }
            else if phase == 2 { EnergyStatic(port: Self.port) }
        }
        .aspectRatio(1100.0 / 451.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .shadow(color: .black.opacity(0.35), radius: 12, y: 8)
    }

    private func image(_ name: String, visible: Bool) -> some View {
        Image(name).resizable().scaledToFit()
            .modifier(NightBlend(on: scheme == .dark))
            .opacity(visible ? 1 : 0)
            .scaleEffect(visible ? 1 : 0.995)
            .animation(.easeInOut(duration: 0.55), value: visible)
    }

    private func run(_ on: Bool) {
        job?.cancel()
        job = Task { @MainActor in
            if on {
                withAnimation(.easeInOut(duration: 0.6)) { shown = true }
                try? await Task.sleep(nanoseconds: 450_000_000)
                if Task.isCancelled { return }
                phase = 1                                   // la trappe s'ouvre
                try? await Task.sleep(nanoseconds: 850_000_000)
                if Task.isCancelled { return }
                phase = 2                                   // le câble se branche
            } else {
                if phase == 2 { phase = 1 }                 // câble retiré
                try? await Task.sleep(nanoseconds: 800_000_000)
                if Task.isCancelled { return }
                phase = 0                                   // la trappe se referme
                try? await Task.sleep(nanoseconds: 900_000_000)
                if Task.isCancelled { return }
                withAnimation(.easeInOut(duration: 0.6)) { shown = false }
            }
        }
    }
}

/// Câble alimenté : halo vert qui respire + impulsions d'énergie qui remontent du sol vers la prise.
private struct EnergyFlow: View {
    let cable: [CGPoint]
    let port: CGPoint

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                var path = Path()
                for (i, p) in cable.enumerated() {
                    let q = CGPoint(x: p.x * size.width, y: p.y * size.height)
                    if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
                }
                let line = max(2, size.width * 0.004)
                // halo de fond
                let breathe = 0.5 + 0.5 * sin(t * 2.2)
                g.drawLayer { l in
                    l.addFilter(.shadow(color: .green.opacity(0.9), radius: 6))
                    l.stroke(path, with: .color(.green.opacity(0.25 + 0.2 * breathe)),
                             style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
                }
                // impulsions
                for k in 0..<3 {
                    let head = (t * 0.55 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                    let tail = max(0, head - 0.16)
                    g.drawLayer { l in
                        l.addFilter(.shadow(color: .mint, radius: 8))
                        l.stroke(path.trimmedPath(from: tail, to: head), with: .color(.mint),
                                 style: StrokeStyle(lineWidth: line * 1.4, lineCap: .round, lineJoin: .round))
                    }
                }
                // halo de la prise
                let c = CGPoint(x: port.x * size.width, y: port.y * size.height)
                let r = size.width * (0.018 + 0.010 * breathe)
                let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                g.fill(Path(ellipseIn: rect), with: .radialGradient(
                    Gradient(colors: [.green.opacity(0.75), .green.opacity(0)]), center: c, startRadius: 0, endRadius: r))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Version sans mouvement (Réduire les animations).
private struct EnergyStatic: View {
    let port: CGPoint
    var body: some View {
        GeometryReader { g in
            Circle().fill(Color.green.opacity(0.5)).frame(width: g.size.width * 0.03)
                .position(x: port.x * g.size.width, y: port.y * g.size.height)
                .blur(radius: 4)
        }
    }
}

// MARK: - Phares allumés en mode nuit

/// En mode sombre (nuit, Noir profond), les phares et antibrouillards de la voiture s'allument avec un léger fondu.
struct CarHeadlights: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.reduceAnimations) private var reduceMotion
    @State private var on = false

    /// Image de la voiture : 1140 × 634 ; positions des feux en pixels de cette image.
    private static let ratio: CGFloat = 1140.0 / 634.0
    private static let lamps: [(x: CGFloat, y: CGFloat, r: CGFloat, a: Double)] = [
        (668, 252, 95, 1.0),      // phare avant gauche (côté visible)
        (1083, 252, 40, 0.8),     // phare avant droit (en retrait)
        (692, 396, 42, 0.7),      // antibrouillard gauche
        (1100, 378, 30, 0.6)      // antibrouillard droit
    ]

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { g in
                    // Zone réellement occupée par l'image (aspect « fit »).
                    let w = min(g.size.width, g.size.height * Self.ratio)
                    let h = w / Self.ratio
                    let ox = (g.size.width - w) / 2, oy = (g.size.height - h) / 2
                    let k = w / 1140
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(Self.lamps.enumerated()), id: \.offset) { _, l in
                            let d = l.r * 2 * k
                            Circle()
                                .fill(RadialGradient(colors: [Color(red: 0.96, green: 0.98, blue: 1.0).opacity(0.95 * l.a),
                                                              Color(red: 0.75, green: 0.88, blue: 1.0).opacity(0.45 * l.a),
                                                              .clear],
                                                     center: .center, startRadius: 0, endRadius: l.r * k))
                                .frame(width: d, height: d)
                                .position(x: ox + l.x * k, y: oy + l.y * k)
                                .blendMode(.plusLighter)
                        }
                        // Faisceau : lueur douce qui s'étend vers l'avant de la voiture.
                        Ellipse()
                            .fill(RadialGradient(colors: [Color(red: 0.85, green: 0.93, blue: 1.0).opacity(0.28), .clear],
                                                 center: .center, startRadius: 0, endRadius: 150 * k))
                            .frame(width: 300 * k, height: 130 * k)
                            .position(x: ox + 800 * k, y: oy + 275 * k)
                            .blendMode(.plusLighter)
                    }
                    .opacity(on ? 1 : 0)
                }
                .allowsHitTesting(false)
            }
            .onAppear { set(scheme == .dark) }
            .onChange(of: scheme) { _, s in set(s == .dark) }
    }

    private func set(_ dark: Bool) {
        if reduceMotion { on = dark; return }
        withAnimation(.easeInOut(duration: 0.9).delay(dark ? 0.25 : 0)) { on = dark }
    }
}

extension View {
    func carHeadlights() -> some View { modifier(CarHeadlights()) }
}
