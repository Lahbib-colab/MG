import SwiftUI
import UIKit

/// Vue 360° du véhicule : on fait tourner la voiture au doigt (inertie), rotation lente automatique au repos.
/// 8 prises de vue (face, 3/4, profil, 3/4 arrière, arrière) ; le côté opposé est obtenu par symétrie.
struct Car360View: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var angle: Double = 38          // degrés : 0 = face, 90 = profil, 180 = arrière
    @State private var velocity: Double = 0        // °/s
    @State private var dragging = false
    @State private var lastDragAngle: Double = 0
    @State private var idleSince = Date()
    @State private var topView = false
    @State private var touched = false
    @State private var lastIndex = 0
    private let tick = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()
    private let autoSpeed = 9.0
    private let names = ["Face", "3/4 avant", "Profil", "3/4 arrière", "Arrière", "3/4 arrière", "Profil", "3/4 avant"]

    var body: some View {
        ZStack(alignment: .bottom) {
            studio
            ZStack {
                if topView {
                    Image("Car360_Top").resizable().scaledToFit().blendMode(.multiply)
                        .transition(.opacity)
                } else {
                    Car360Frames(angle: angle)
                        .transition(.opacity)
                }
            }
            .compositingGroup()
            .padding(.horizontal, 6).padding(.top, 8).padding(.bottom, 26)
            .gesture(topView ? nil : dragGesture)
            HStack(spacing: 8) {
                Text(topView ? "Vue de dessus" : names[Int(((angle / 45).rounded()).truncatingRemainder(dividingBy: 8) + 8) % 8])
                    .font(.caption2.weight(.semibold)).foregroundStyle(Color.black.opacity(0.55))
                    .contentTransition(.opacity)
                Spacer()
                if !touched && !topView {
                    Label("Glisse pour tourner", systemImage: "hand.draw")
                        .font(.caption2).foregroundStyle(Color.black.opacity(0.45))
                        .transition(.opacity)
                }
                chip("360°", on: !topView) { withAnimation(.easeInOut(duration: 0.3)) { topView = false } }
                chip("Dessus", on: topView) { withAnimation(.easeInOut(duration: 0.3)) { topView = true } }
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1000.0 / 571.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .onReceive(tick) { _ in step(1.0 / 30.0) }
        .accessibilityElement()
        .accessibilityLabel("Vue 360 degrés du MG EHS")
        .accessibilityHint("Glisse horizontalement pour faire tourner le véhicule")
    }

    private var studio: some View {
        LinearGradient(colors: [Color(white: 0.97), Color(white: 0.88)], startPoint: .top, endPoint: .bottom)
    }

    private func chip(_ t: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.caption2.weight(.bold))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(on ? Color.black.opacity(0.78) : Color.black.opacity(0.07)))
                .foregroundStyle(on ? Color.white : Color.black.opacity(0.6))
        }
        .buttonStyle(.plain)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                if !dragging { dragging = true; velocity = 0; lastDragAngle = angle; withAnimation { touched = true } }
                let target = lastDragAngle - Double(v.translation.width) * 0.5
                velocity = (target - angle) * 30      // °/s estimé
                angle = target
                haptic()
            }
            .onEnded { _ in
                dragging = false
                velocity = max(-420, min(420, velocity))
                idleSince = Date()
            }
    }

    private func step(_ dt: Double) {
        guard phase == .active, !topView, !dragging else { return }
        if abs(velocity) > 0.5 {
            angle += velocity * dt
            velocity *= pow(0.12, dt)               // inertie qui s'éteint en ~1,5 s
            haptic()
        } else if !reduceMotion, Date().timeIntervalSince(idleSince) > (touched ? 3.5 : 0.8) {
            angle += autoSpeed * dt
        }
        if angle > 720 || angle < -720 { angle = angle.truncatingRemainder(dividingBy: 360) }
    }

    private func haptic() {
        let i = Int((angle / 45).rounded(.down))
        if i != lastIndex { lastIndex = i; if dragging { UISelectionFeedbackGenerator().selectionChanged() } }
    }
}

/// Deux prises de vue voisines fondues l'une dans l'autre (fondu court au milieu de l'intervalle pour limiter l'effet fantôme).
private struct Car360Frames: View {
    let angle: Double
    var body: some View {
        let pos = (angle / 45).truncatingRemainder(dividingBy: 8)
        let p = pos < 0 ? pos + 8 : pos
        let i0 = Int(p.rounded(.down)) % 8
        let i1 = (i0 + 1) % 8
        let t = p - p.rounded(.down)
        let u = min(1, max(0, (t - 0.3) / 0.4))
        let k = u * u * (3 - 2 * u)
        ZStack {
            frame(i0)
            frame(i1).opacity(k)
        }
    }
    private func frame(_ i: Int) -> some View {
        // 0 face · 1 3/4 avant · 2 profil · 3 3/4 arrière · 4 arrière · 5-7 : côté opposé par symétrie
        Image("Car360_\(i)").resizable().scaledToFit()
            .blendMode(.multiply)
    }
}
