import SwiftUI
import UIKit

/// Profil du MG EHS (PNG détouré) : à l'ouverture, la voiture entre en roulant (jantes qui tournent) puis s'arrête
/// avec un léger tangage. En faisant défiler l'accueil vers le bas, elle disparaît dans un fondu flou.
struct CarSideView: View {
    @Environment(\.reduceAnimations) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var p: Double = 1          // 0 = hors écran à gauche, 1 = à l'arrêt
    @State private var pitch: Double = 0      // tangage à l'arrêt (°)
    @EnvironmentObject private var store: AppStore
    @State private var driveAngle: Double = 0   // rotation cumulée des roues pendant un trajet (°)
    @State private var spin: Double = 0         // vitesse de rotation (°/s)
    @State private var rolling = false
    @State private var bob: Double = 0
    private let tick = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    // Géométrie du PNG recadré (1230 × 510 px) : centres des roues.
    private let srcW = 1230.0, srcH = 510.0
    private let rear = CGPoint(x: 248, y: 368)
    private let front = CGPoint(x: 958, y: 368)
    private let wheelBox = 144.0
    private let turns = 3.0

    var body: some View {
        GeometryReader { g in
            let s = g.size.width / srcW
            ZStack(alignment: .topLeading) {
                Image("CarSide").resizable().frame(width: srcW * s, height: srcH * s)
                wheel("CarWheelR", at: rear, s: s)
                wheel("CarWheelF", at: front, s: s)
            }
            .frame(width: srcW * s, height: srcH * s)
            .modifier(NightBlend(on: scheme == .dark))
            .background(alignment: .bottom) {
                // Reflet au sol : la voiture est posée dans la lumière du fond, pas découpée dessus.
                if scheme == .dark {
                    Ellipse().fill(Color.cyan.opacity(0.16)).frame(width: srcW * s * 0.86, height: srcH * s * 0.16).blur(radius: 18).offset(y: 6)
                }
            }
            .rotationEffect(.degrees(pitch), anchor: .bottom)
            .offset(x: -(1 - p) * (g.size.width * 1.15), y: bob)
            .blur(radius: pow(1 - p, 3) * 3)
            .opacity(min(1, p * 6))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 8)
        }
        .aspectRatio(srcW / srcH, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .scrollTransition(axis: .vertical) { [reduceMotion] content, phase in
            let v = reduceMotion ? 0 : phase.value
            return content
                .opacity(1 - min(1, abs(v) * 1.5))
                .scaleEffect(1 - min(0.12, abs(v) * 0.12))
                .blur(radius: min(10, abs(v) * 12))
                .offset(y: v * -14)
        }
        .onAppear { drive(); setRolling(store.trip != nil) }
        .onChange(of: store.trip != nil) { _, on in setRolling(on) }
        .onReceive(tick) { _ in rollStep(1.0 / 60.0) }
        .accessibilityLabel("MG EHS, vue de profil")
    }

    private func wheel(_ name: String, at c: CGPoint, s: Double) -> some View {
        Image(name).resizable()
            .frame(width: wheelBox * s, height: wheelBox * s)
            .rotationEffect(.degrees(360 * turns * p + driveAngle))
            .position(x: c.x * s, y: c.y * s)
    }

    /// Trajet démarré : les roues tournent jusqu'à l'arrêt (vitesse GPS, bornée pour rester lisible).
    private func setRolling(_ on: Bool) {
        guard on != rolling else { return }
        rolling = on
        if !on {
            // Arrêt : freinage doux, les roues s'immobilisent sur un tour complet (jantes dans leur position d'origine).
            let target = ((driveAngle + spin * 0.9) / 360).rounded(.up) * 360
            spin = 0; bob = 0
            withAnimation(.easeOut(duration: 1.5)) { driveAngle = target }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        }
    }

    private func rollStep(_ dt: Double) {
        guard rolling, !reduceMotion else { return }
        let v = store.location.speedKmh
        let goal = v > 3 ? min(600, 150 + v * 5) : 280
        spin += (goal - spin) * min(1, dt * 2.5)        // montée en vitesse progressive
        driveAngle += spin * dt
        bob = sin(driveAngle * .pi / 180 * 2) * 0.5 * min(1, spin / 300)
    }

    /// Entrée en roulant, puis arrêt : freinage en douceur, petit tangage vers l'avant et retour.
    private func drive() {
        guard !reduceMotion else { p = 1; pitch = 0; return }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { p = 0; pitch = 0 }
        withAnimation(.timingCurve(0.12, 0.6, 0.18, 1.0, duration: 2.8)) { p = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.15) {
            withAnimation(.easeOut(duration: 0.18)) { pitch = 0.9 }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                withAnimation(.interpolatingSpring(stiffness: 90, damping: 9)) { pitch = 0 }
            }
        }
    }
}

/// Thème sombre : carrosserie teintée par la lumière du fond, bas de caisse qui se fond dans le noir.
private struct NightBlend: ViewModifier {
    let on: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if on {
            content
                .overlay {
                    LinearGradient(stops: [.init(color: Color(red: 0.03, green: 0.09, blue: 0.14).opacity(0.30), location: 0),
                                           .init(color: Color(red: 0.02, green: 0.05, blue: 0.09).opacity(0.46), location: 0.5),
                                           .init(color: Color(red: 0.01, green: 0.02, blue: 0.05).opacity(0.78), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .blendMode(.sourceAtop)
                }
                .compositingGroup()
        } else { content }
    }
}
