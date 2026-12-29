import SwiftUI
import UniformTypeIdentifiers
import MapKit
import CoreLocation
import UserNotifications

// MARK: - Onglet Plus (hub)

struct VehicleView: View {
    @EnvironmentObject var store: AppStore
    @State private var notifStatus: UNAuthorizationStatus = .notDetermined

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return v + " (build " + b + ")"
    }

    private var walletSummary: String {
        let f = store.data.wallet.filter { $0.hasContent }
        if f.isEmpty { return "Permis, carte grise, documents" }
        if f.contains(where: { ($0.daysLeft ?? 999) <= 90 }) { return "À renouveler" }
        return "\(f.count) carte" + (f.count > 1 ? "s" : "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                AdaptiveColumns(spacing: 22) {
                    header.fullWidth()
                    group("Ma voiture") {
                        MoreRow(icon: "mappin.and.ellipse", tint: .red, title: "Stationnement et trajets",
                                subtitle: store.data.parking != nil ? "Voiture garée · position enregistrée" : (store.trip != nil ? "Trajet GPS en cours" : "\(store.data.trips.count) trajet\(store.data.trips.count > 1 ? "s" : "") suivi\(store.data.trips.count > 1 ? "s" : "")")) { ParkingTripScreen() }
                        MoreRow(icon: "speedometer", tint: .teal, title: "Analyse de conduite",
                                subtitle: driveSummary) { DriveView() }
                        MoreRow(icon: "point.topleft.down.curvedto.point.bottomright.up", tint: .mint, title: "Itinéraires et prévision",
                                subtitle: routesSummary) { RoutesView() }
                        MoreRow(icon: "ev.charger.fill", tint: .green, title: "Bornes de recharge",
                                subtitle: "Autour de ta voiture, dans Plans") { ChargersView() }
                        MoreRow(icon: "circle.circle", tint: .purple, title: "Pneus",
                                subtitle: store.tyreSummary) { TyresView() }
                        MoreRow(icon: "doc.viewfinder", tint: .brown, title: "Scanner une facture",
                                subtitle: "\(store.data.invoices.count) facture\(store.data.invoices.count > 1 ? "s" : "") enregistrée\(store.data.invoices.count > 1 ? "s" : "")") { InvoicesView() }
                        MoreRow(icon: "wallet.pass.fill", tint: .blue, title: "Wallet",
                                subtitle: walletSummary) { WalletView() }
                    }
                    group("Assistant et nouveautés") {
                        MoreRow(icon: "apple.intelligence", tint: .purple, title: "Assistant et point vocal",
                                subtitle: "Résumé de la semaine, conseils, questions") { AssistantView() }
                        MoreRow(icon: "sparkles", tint: .cyan, title: "Nouveautés",
                                subtitle: "Version " + WhatsNew.current) { WhatsNewView() }
                    }
                    group("Réglages") {
                        MoreRow(icon: "bell.badge.fill", tint: .orange, title: "Notifications, sons et vibreur",
                                subtitle: notifSummary) { NotificationSettingsView() }
                        MoreRow(icon: "car.fill", tint: .blue, title: "Véhicule et énergie",
                                subtitle: "Électrique, hybride et carburant, calibrage") { VehicleSettingsScreen() }
                        MoreRow(icon: "circle.lefthalf.filled", tint: .purple, title: "Apparence",
                                subtitle: store.settings.appearance.label + " · animations " + store.settings.animations.label.lowercased()) { AppearanceScreen() }
                        MoreRow(icon: "sparkles", tint: .green, title: "Suggestions ChatGPT",
                                subtitle: MGEHSSuggestionService.shared.isActive ? "Activées · repli sur l'iPhone" : "Désactivées · réponses sur l'iPhone") { ChatGPTSettingsScreen() }
                    }
                    group("Données") {
                        MoreRow(icon: "icloud.fill", tint: .cyan, title: "Sauvegarde cloud",
                                subtitle: BackupService.shared.folderName.map { "iCloud Drive · " + $0 } ?? "Dossier iCloud Drive, restauration") { BackupView() }
                        MoreRow(icon: "externaldrive.fill", tint: .gray, title: "Sauvegarde et données",
                                subtitle: "Export, import de la web app, effacement") { DataScreen() }
                    }
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles").font(.footnote.weight(.semibold))
                            Text("Développé par ").font(.footnote) + Text("Lahbib.AI").font(.footnote.weight(.semibold))
                        }
                        .foregroundStyle(LinearGradient(colors: [.cyan, .blue, .purple], startPoint: .leading, endPoint: .trailing))
                        Text("MG EHS Tracker")
                            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        Text("Version \(version)")
                            .font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .background(AppBackground())
            .navigationTitle("Plus")
            .toolbar(.hidden, for: .navigationBar)   // pas de titre : plus d'espace et une transition floue plus nette
            .onAppear { NotificationService.shared.status { notifStatus = $0 } }
        }
    }

    // MARK: En-tête

    private var header: some View {
        HStack(spacing: 14) {
            Image("CarHero")
                .resizable().scaledToFit()
                .carHeadlights()
                .frame(width: 92, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(store.settings.name.isEmpty ? "MG EHS" : store.settings.name)
                    .font(.title3.weight(.semibold))
                Text([store.settings.plate, f0(store.settings.odo) + " km"].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 26)
        .cardMotion()
    }

    private var routesSummary: String {
        let n = store.data.routes.count
        return n == 0 ? "Batterie de demain et de la semaine" : "\(n) itinéraire\(n > 1 ? "s" : "")"
    }

    private var driveSummary: String {
        let a = DriveAnalysis.aggregate(store.data.trips)
        if a.count == 0 { return "Score éco, vitesses, conseils" }
        return "Score éco \(a.score) · \(DriveAnalysis.grade(a.score).text)"
    }

    private var notifSummary: String {
        if notifStatus == .denied { return "Refusées dans iOS" }
        let n = NotifKind.allCases.filter { store.data.settings[keyPath: $0.enabled] }.count
        return "\(n) alerte\(n > 1 ? "s" : "") active\(n > 1 ? "s" : "")"
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold)).tracking(1.2)
                .foregroundStyle(.secondary)
                .padding(.leading, 6)
            VStack(spacing: 0) { content() }
                .glass(radius: 26)
        }
    }
}

/// Ligne de navigation du hub : pastille colorée, titre, sous-titre.
struct MoreRow<Destination: View>: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
    let destination: Destination

    init(icon: String, tint: Color, title: String, subtitle: String, @ViewBuilder destination: () -> Destination) {
        self.icon = icon
        self.tint = tint
        self.title = title
        self.subtitle = subtitle
        self.destination = destination()
    }

    var body: some View {
        NavigationLink {
            destination
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(tint.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(TapStyle())
    }
}
