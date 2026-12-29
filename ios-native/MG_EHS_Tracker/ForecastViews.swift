import SwiftUI

/// Histogramme de la semaine. Dessiné à la main : une colonne par `DayForecast`, donc barres, jours, dates et liste
/// ne peuvent pas se décaler. L'échelle garde une marge en haut et en bas : « 100 » n'est jamais rogné.
struct ForecastBars: View {
    let days: [DayForecast]
    let threshold: Double
    var height: CGFloat = 110
    @Environment(\.reduceAnimations) private var reduce
    @State private var shown = false

    private let inset: CGFloat = 7

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .trailing) {
                Text("100"); Spacer(minLength: 0); Text("50"); Spacer(minLength: 0); Text("0")
            }
            .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
            .frame(width: 24, height: height + inset * 2)
            .padding(.top, 16)
            HStack(alignment: .top, spacing: 6) {
                ForEach(days) { d in column(d) }
            }
            .background(alignment: .top) { grid.padding(.top, 16) }
        }
        .onAppear { shown = true }
    }

    private var grid: some View {
        ZStack(alignment: .top) {
            ForEach([0.0, 50.0, 100.0], id: \.self) { v in
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.7).offset(y: y(v))
            }
            Line().stroke(Color.red.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 4])).frame(height: 1).offset(y: y(threshold))
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .frame(height: height + inset * 2, alignment: .top)
    }

    private func y(_ pct: Double) -> CGFloat { inset + height * (1 - min(100, max(0, pct)) / 100) }

    private func column(_ d: DayForecast) -> some View {
        let h = max(3, height * min(100, max(0, d.batteryPct)) / 100)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return VStack(spacing: 0) {
            Text(d.hasTrip ? (d.isEstimated ? "≈" : "") + f0(d.km) : " ")
                .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(height: 16)
            ZStack(alignment: .bottom) {
                Color.clear
                if d.hasTrip {
                    shape.fill((d.isBelowThreshold ? Color.red : Color.cyan).gradient)
                        .opacity(d.isEstimated ? 0.6 : 1)
                        .frame(height: shown || reduce ? h : 3)
                } else {
                    // Aucun trajet : contour pointillé (le niveau ne change pas), jamais une barre pleine.
                    shape.strokeBorder(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .frame(height: h)
                }
            }
            .frame(height: height)
            .padding(.vertical, inset)
            .animation(.smooth(duration: 0.7).delay(Double(d.id) * 0.05), value: shown)
            .animation(.smooth(duration: 0.4), value: d.batteryPct)
            Text(d.shortLabel).font(.caption.weight(d.id == 0 ? .bold : .medium))
            Text(d.date.formatted(.dateTime.day())).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
            Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(.green)
                .opacity(d.isChargingNight ? 1 : 0)
                .padding(.top, 3)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(d.spoken)
    }

    private struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

extension DayForecast {
    var dayName: String { WeekDay.name(date) }
    /// « mardi 29 »
    var dateLabel: String { dayName + " " + date.formatted(.dateTime.day()) }
    fileprivate var spoken: String {
        dateLabel + ", " + (hasTrip ? "\(f0(km)) kilomètres, batterie \(f0(batteryPct)) pour cent en fin de journée" : "aucun trajet")
            + (isBelowThreshold ? ", batterie insuffisante" : "") + (isChargingNight ? ", recharge la nuit" : "")
    }
}

/// Liste des jours : mêmes `DayForecast` que le graphique.
struct ForecastList: View {
    let days: [DayForecast]
    var body: some View {
        let alert = BatteryForecast.alertDay(days)
        VStack(spacing: 10) {
            ForEach(days) { d in
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(d.id == 0 ? "Aujourd'hui" : d.dateLabel).font(.subheadline)
                        if d.hasTrip && d.isEstimated { Text("estimé · " + d.source.label).font(.caption2).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if d.hasTrip {
                        Text("\(d.isEstimated ? "≈ " : "")\(f0(d.km)) km · \(f0(d.batteryPct)) %")
                            .font(.subheadline).monospacedDigit()
                            .foregroundStyle(d.isBelowThreshold ? .red : .primary)
                        if d.id == alert?.id { Image(systemName: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red) }
                    } else {
                        Text("Aucun trajet").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Image(systemName: "bolt.fill").font(.caption).foregroundStyle(.green).opacity(d.isChargingNight ? 1 : 0)
                }
            }
        }
    }
}

/// Estimation pour demain (J+1).
struct TomorrowCard: View {
    let fc: WeekForecast
    var body: some View {
        if fc.days.count > 1 {
            let d = fc.days[1]
            GlassCard(title: "Demain", subtitle: d.dateLabel) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(f0(d.batteryPct)).font(.system(size: 46, weight: .light)).monospacedDigit().contentTransition(.numericText())
                        .foregroundStyle(d.isBelowThreshold ? Color.red : Color.primary)
                    Text("% demain soir").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                }
                Text(line(d)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func line(_ d: DayForecast) -> String {
        let start = "Départ à \(f0(d.startPct)) %" + (fc.days[0].isChargingNight ? " après la recharge de cette nuit" : ", sans recharge cette nuit")
        guard d.hasTrip else { return start + ". Aucun trajet attendu." }
        var t = start + ", puis \(d.isEstimated ? "environ " : "")\(f0(d.km)) km (\(d.source.label))"
        if d.electricKm < d.km - 1 { t += ", dont \(f0(d.electricKm)) à l'électrique et \(f0(d.km - d.electricKm)) au carburant" }
        return t + "."
    }
}

/// Activation du suivi automatique, avec demande d'autorisation en deux étapes expliquées.
struct AutoTrackCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var tracker = AutoTripTracker.shared

    var body: some View {
        GlassCard(title: "Suivi automatique", subtitle: store.settings.autoTrack ? (tracker.driving ? "trajet en cours" : (tracker.access == .ready ? "actif" : "à autoriser")) : "désactivé") {
            Toggle("Détecter mes trajets en voiture", isOn: Binding(get: { store.settings.autoTrack }, set: { tracker.setEnabled($0) }))
            Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let b = button {
                Button(b) { tracker.requestNext() }.buttonStyle(SoftButtonStyle())
            }
        }
    }

    private var button: String? {
        switch tracker.access {
        case .needWhenInUse: return "Étape 1 : autoriser la position"
        case .needAlways: return "Étape 2 : autoriser en arrière-plan"
        case .openSettings: return "Ouvrir les réglages de l'app"
        case .off, .ready: return nil
        }
    }

    private var text: String {
        switch tracker.access {
        case .off: return "L'app mesure tes km réels sans itinéraire ni bouton. Le GPS reste éteint quand la voiture est garée. Tes trajets restent sur l'iPhone et dans tes sauvegardes."
        case .needWhenInUse: return "D'abord, autorise la position pendant l'utilisation de l'app."
        case .needAlways: return "Pour détecter un départ quand l'app est fermée, iOS demande l'autorisation « Toujours ». Choisis « Passer à Toujours autoriser »."
        case .openSettings: return "Dans Réglages › Position, choisis « Toujours » et laisse « Position exacte » activée."
        case .ready: return "Un départ est détecté après environ 500 m ; la distance manquante est ajoutée. Évite de fermer l'app de force. Un trajet en taxi, bus ou train peut être compté : supprime-le dans Trajets, puis corrige la batterie."
        }
    }
}

/// Hypothèses du calcul, réglables.
struct ForecastSettingsCard: View {
    @EnvironmentObject var store: AppStore
    @State private var open = false

    var body: some View {
        let s = store.settings
        GlassCard {
            DisclosureGroup(isExpanded: $open) {
                VStack(spacing: 12) {
                    Stepper("Hiver (nov. à mars) : −\(f0(s.winterPct)) %", value: store.bind(\.winterPct), in: 0...40, step: 5)
                    Stepper("Marge de sécurité : +\(f0(s.safetyPct)) %", value: store.bind(\.safetyPct), in: 0...30, step: 5)
                    Stepper("Seuil d'alerte : \(s.lowSocAlert) %", value: store.bind(\.lowSocAlert), in: 15...50, step: 5)
                    Stepper("Profil semaine : \(f0(s.profileWeekKm)) km/jour", value: store.bind(\.profileWeekKm), in: 0...200, step: 5)
                    Stepper("Profil week-end : \(f0(s.profileWeekendKm)) km/jour", value: store.bind(\.profileWeekendKm), in: 0...200, step: 5)
                    Text("Le profil sert seulement tant que l'app n'a pas assez de trajets réels. Le seuil est le même que l'alerte de batterie basse.")
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.subheadline)
                .padding(.top, 12)
            } label: {
                Label("Réglages de l'estimation", systemImage: "slider.horizontal.3").font(.subheadline.weight(.semibold))
            }
            .tint(.primary)
        }
        .onChange(of: [s.winterPct, s.safetyPct, Double(s.lowSocAlert), s.profileWeekKm, s.profileWeekendKm]) { _, _ in store.refreshNotifications() }
    }
}

/// Fond totalement opaque pour un écran empilé : ni l'écran précédent ni le contenu qui défile
/// n'apparaissent à travers la barre d'onglets.
struct OpaqueScreen: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let base = scheme == .dark ? Color.black : Color(red: 0.93, green: 0.94, blue: 0.96)
        content
            .background { ZStack { base.ignoresSafeArea(); AppBackground() } }
            .overlay {
                GeometryReader { g in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        LinearGradient(stops: [.init(color: base.opacity(0), location: 0), .init(color: base.opacity(0.94), location: 0.35), .init(color: base, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: g.safeAreaInsets.bottom + 18)
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
                .allowsHitTesting(false)
            }
    }
}
extension View { func opaqueScreen() -> some View { modifier(OpaqueScreen()) } }
