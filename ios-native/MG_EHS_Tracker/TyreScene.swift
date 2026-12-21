import SwiftUI
import UIKit

/// Petite scène animée d'un pneu (photos du pneu 235/50 R18 sur la jante MG) : profil tournant, bande de roulement,
/// vue 3/4 orientable, avec anneau d'usure, jauge de pression et profondeur de gomme.
struct TyreScene: View {
    let pos: TyrePos
    let tyre: Tyre
    let tyres: TyreSet
    var onEdit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var angle: Double = 0
    @State private var vel: Double = 1100            // °/s : lancement, puis ralentit jusqu'au tour lent
    @State private var appeared = false
    @State private var view: TyreView = .side
    @State private var tilt: Double = 0
    @State private var sway: Double = 0
    @State private var t0 = Date()
    private let idle = 16.0
    private let tick = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    private var isFront: Bool { pos == .fl || pos == .fr }
    private var isRight: Bool { pos == .fr || pos == .rr }
    private var level: TyreLevel { tyres.level(pos) }

    var body: some View {
        VStack(spacing: 12) {
            header
            viewPicker
            HStack(alignment: .center, spacing: 6) {
                pressureGauge.frame(maxWidth: .infinity)
                wheelView
                    .frame(width: 176, height: 176)
                    .offset(x: appeared ? 0 : (isRight ? 120 : -120))
                    .scaleEffect(appeared ? 1 : 0.55)
                    .blur(radius: appeared ? 0 : 10)
                    .opacity(appeared ? 1 : 0)
                    .onTapGesture { if view == .side { spinBurst() } }
                depthBar.frame(maxWidth: .infinity)
            }
            footer
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(
            ZStack(alignment: .bottom) {
                RadialGradient(colors: [level.color.opacity(0.22), .clear], center: .center, startRadius: 10, endRadius: 220)
                Ellipse().fill(.black.opacity(0.35)).frame(width: 150, height: 14).blur(radius: 8).offset(y: -34)
            }
        )
        .glass(radius: 28)
        .onReceive(tick) { _ in step(1.0 / 60.0) }
        .onAppear {
            if reduce { appeared = true; vel = idle; return }
            withAnimation(.spring(response: 0.7, dampingFraction: 0.78)) { appeared = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pneu \(pos.label)")
    }

    // MARK: Éléments

    private var header: some View {
        HStack(spacing: 8) {
            Text(pos.label).font(.headline)
            StatusPill(text: level.label, color: level.color)
            Spacer()
            Button(action: onEdit) { Label("Fiche", systemImage: "slider.horizontal.3").font(.footnote.weight(.semibold)) }
                .buttonStyle(TapStyle()).foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            let parts = [tyre.brand, tyre.model ?? "", tyre.size].filter { !$0.isEmpty }
            Text(parts.isEmpty ? "Dimension et marque à renseigner dans la fiche" : parts.joined(separator: " · "))
                .font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            if let d = TyreDOT(tyre.dot) {
                Text(d.summary).font(.caption).foregroundStyle(.secondary)
            }
            Text(view == .side ? "Touche la roue pour la relancer" : "Glisse pour faire pivoter")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }

    /// Pneu réel (photos) : profil tournant, bande de roulement ou vue 3/4 orientable.
    private var wheelView: some View {
        let d: CGFloat = 176
        let depthFrac = min(1, max(0, (tyre.depth ?? 0) / 8))
        return ZStack {
            // anneau d'usure (fixe)
            Circle().stroke(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .frame(width: d + 10, height: d + 10)
            Circle().trim(from: 0, to: tyre.depth == nil ? 0 : depthFrac)
                .stroke(level.color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: d + 10, height: d + 10)
                .shadow(color: level.color.opacity(0.6), radius: 6)
            // Ombre fixe et circulaire (elle ne tourne pas avec la roue, donc ne la déforme pas).
            Circle().fill(.black.opacity(0.42))
                .frame(width: d * 0.94, height: d * 0.94)
                .blur(radius: 12).offset(y: 12)
                .opacity(view == .side ? 1 : 0)
            Group {
                switch view {
                case .side:
                    Image("TyreSide").resizable().scaledToFit()
                        .frame(width: d, height: d)
                        .scaleEffect(x: isRight ? -1 : 1, y: 1)
                        .rotationEffect(.degrees(angle))
                        .blur(radius: min(3.5, max(0, (abs(vel) - 300) / 260)))
                case .tread:
                    Image("TyreTread").resizable().scaledToFit()
                        .frame(height: d)
                        .rotation3DEffect(.degrees(tilt * 0.5), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                        .overlay(alignment: .center) { treadMarks }
                        .shadow(color: .black.opacity(0.4), radius: 12, y: 10)
                case .quarter:
                    Image("TyreQuarter").resizable().scaledToFit()
                        .frame(height: d)
                        .scaleEffect(x: isRight ? -1 : 1, y: 1)
                        .rotation3DEffect(.degrees(tilt + sway), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                        .shadow(color: .black.opacity(0.4), radius: 12, y: 10)
                }
            }
            .id(view)
            .transition(.blurFade)
            // reflet fixe
            Circle().fill(LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .topLeading, endPoint: .center))
                .frame(width: d, height: d).allowsHitTesting(false)
                .opacity(view == .side ? 1 : 0)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 4)
            .onChanged { v in if view != .side { tilt = max(-40, min(40, Double(v.translation.width) * 0.4)) } }
            .onEnded { _ in withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { tilt = 0 } })
        .animation(.smooth(duration: 0.45), value: view)
    }

    /// Repères posés sur la bande de roulement : sillons principaux et niveau d'usure.
    private var treadMarks: some View {
        let mm = tyre.depth
        return VStack {
            Spacer()
            if let mm {
                Text(f1(mm) + " mm")
                    .font(.caption2.weight(.bold)).monospacedDigit()
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(level.color.opacity(0.85), in: Capsule())
                    .foregroundStyle(.black)
                    .padding(.bottom, 10)
            }
        }
    }

    private var viewPicker: some View {
        HStack(spacing: 6) {
            ForEach(TyreView.allCases) { v in
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.smooth(duration: 0.45)) { view = v; tilt = 0 }
                } label: {
                    Text(v.label).font(.caption.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(view == v ? Color.primary.opacity(0.18) : Color.primary.opacity(0.06)))
                        .foregroundStyle(view == v ? Color.primary : Color.secondary)
                }
                .buttonStyle(TapStyle())
            }
        }
    }

    /// Pression : arc 270° avec repère de la pression visée.
    private var pressureGauge: some View {
        let pl = tyres.pressureLevel(pos)
        let v = tyre.pressure
        let frac = min(1, max(0, (v ?? 0) / 4.0))
        let targetFrac = min(1, tyres.target / 4.0)
        return VStack(spacing: 4) {
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: v == nil ? 0 : 0.75 * (appeared ? frac : 0))
                    .stroke(pl.color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .animation(.smooth(duration: 1.1).delay(0.3), value: appeared)
                // repère pression visée
                Capsule().fill(Color.primary.opacity(0.6)).frame(width: 2, height: 11)
                    .offset(y: -34)
                    .rotationEffect(.degrees(-135 + 270 * targetFrac))
                VStack(spacing: 0) {
                    Text(v.map { f2($0) } ?? "–").font(.title3.weight(.semibold)).monospacedDigit()
                    Text("bar").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 78, height: 78)
            Text("visée " + f2(tyres.target)).font(.caption2).foregroundStyle(.secondary)
        }
    }

    /// Profondeur de gomme : barre verticale, repère des témoins d'usure à 1,6 mm.
    private var depthBar: some View {
        let wl = tyres.wearLevel(pos)
        let mm = tyre.depth
        let frac = min(1, max(0, (mm ?? 0) / 8))
        return VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 6) {
                ZStack(alignment: .bottom) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule().fill(LinearGradient(colors: [wl.color, wl.color.opacity(0.5)], startPoint: .top, endPoint: .bottom))
                        .frame(height: mm == nil ? 0 : 78 * (appeared ? frac : 0))
                        .animation(.smooth(duration: 1.1).delay(0.3), value: appeared)
                    Rectangle().fill(Color.red.opacity(0.8)).frame(height: 1.5).offset(y: -78 * 1.6 / 8)
                }
                .frame(width: 14, height: 78)
                VStack(alignment: .leading, spacing: 0) {
                    Text(mm.map { f1($0) } ?? "–").font(.title3.weight(.semibold)).monospacedDigit()
                    Text("mm").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Text("témoin 1,6 mm").font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: Mouvement

    private func step(_ dt: Double) {
        guard !reduce else { return }
        vel += (idle - vel) * (1 - exp(-dt * 1.5))      // ralentit en douceur jusqu'au tour lent
        angle += vel * dt
        sway = sin(Date().timeIntervalSince(t0) * 1.1) * 7        // léger balancement de la vue 3/4
        if angle > 3600 { angle = angle.truncatingRemainder(dividingBy: 360) }
    }

    private func spinBurst() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7)
        vel = max(vel, 1100)
    }
}

enum TyreView: String, CaseIterable, Identifiable {
    case side, tread, quarter
    var id: String { rawValue }
    var label: String { switch self { case .side: return "Profil"; case .tread: return "Bande"; case .quarter: return "3/4" } }
}
