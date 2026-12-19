import SwiftUI
import UIKit

/// Profil du MG EHS (PNG détouré) : à l'ouverture, la voiture entre en roulant (jantes qui tournent) puis s'arrête
/// avec un léger tangage. En faisant défiler l'accueil vers le bas, elle disparaît dans un fondu flou.
struct CarSideView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var p: Double = 1          // 0 = hors écran à gauche, 1 = à l'arrêt
    @State private var pitch: Double = 0      // tangage à l'arrêt (°)
    @State private var shown = true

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
            .rotationEffect(.degrees(pitch), anchor: .bottom)
            .offset(x: -(1 - p) * (g.size.width * 1.15))
            .blur(radius: pow(1 - p, 3) * 3)
            .opacity(min(1, p * 6))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 8)
        }
        .aspectRatio(srcW / srcH, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .scrollTransition(axis: .vertical) { content, phase in
            content
                .opacity(1 - min(1, abs(phase.value) * 1.5))
                .scaleEffect(1 - min(0.12, abs(phase.value) * 0.12))
                .blur(radius: min(10, abs(phase.value) * 12))
                .offset(y: phase.value * -14)
        }
        .onAppear { drive() }
        .accessibilityLabel("MG EHS, vue de profil")
    }

    private func wheel(_ name: String, at c: CGPoint, s: Double) -> some View {
        Image(name).resizable()
            .frame(width: wheelBox * s, height: wheelBox * s)
            .rotationEffect(.degrees(360 * turns * p))
            .position(x: c.x * s, y: c.y * s)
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
