import SwiftUI
import UIKit

@main
struct MGEHSApp: App {
    @StateObject private var store = AppStore.shared
    @Environment(\.scenePhase) private var phase

    init() {
        MGEHSShortcutsProvider.updateAppShortcutParameters()
        // Ici et non dans une vue : iOS peut relancer l'app en arrière-plan, sans écran, pour un changement de position.
        AutoTripTracker.shared.resume()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .appMotion(store.data.settings.animations)
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .onOpenURL { url in
                    // Boutons du widget : mgehs://start (démarrer un trajet) et mgehs://park (je me gare).
                    guard url.scheme == "mgehs" else { return }
                    switch url.host {
                    case "start": store.startTrip()
                    case "park": store.park()
                    default: break
                    }
                }
                .preferredColorScheme(store.data.settings.appearance.colorScheme)
                .environment(\.deepBlack, store.data.settings.appearance == .deepBlack)
                .animation(.easeInOut(duration: 0.35), value: store.data.settings.appearance)
                .onChange(of: phase) { _, newPhase in
                    if newPhase == .active {
                        store.refreshNow()
                        store.refreshFuelPrices()
                        store.checkAlerts()
                    }
                    if newPhase == .background { store.flushPersist(wait: true); BackupService.shared.flush() }
                }
        }
    }
}

struct RootTabView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var backup = BackupService.shared
    @State private var width: CGFloat = 0
    @State private var tab = 0
    @State private var showWhatsNew = false
    @Environment(\.verticalSizeClass) private var vSize

    /// En paysage, le contenu (deux colonnes) garde une largeur lisible (≈ 1 100 pt) et reste centré.
    private var sideMargin: CGFloat { max(0, (width - 1100) / 2) }

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .screenEntrance(active: tab == 0)
                .tabItem { Label { Text("Accueil") } icon: { Image(uiImage: TabIcon.mg()) } }
                .tag(0)
            ConsoView()
                .screenEntrance(active: tab == 1)
                .tabItem { Label("Conso", systemImage: "fuelpump.fill") }
                .tag(1)
            MaintenanceView()
                .screenEntrance(active: tab == 2)
                .tabItem { Label("Entretien", systemImage: "wrench.and.screwdriver.fill") }
                .tag(2)
            BatteryView()
                .screenEntrance(active: tab == 3)
                .tabItem { Label("Batterie", systemImage: "bolt.batteryblock.fill") }
                .tag(3)
            VehicleView()
                .screenEntrance(active: tab == 4)
                .tabItem { Label("Plus", systemImage: "ellipsis.circle.fill") }
                .tag(4)
        }
        .contentMargins(.horizontal, sideMargin, for: .scrollContent)
        .minimizeTabBarOnScroll(vSize == .compact)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { width = g.size.width }
                .onChange(of: g.size.width) { _, w in width = w }
        })
        .sensoryFeedback(.success, trigger: store.hapticOK)
        .sensoryFeedback(.warning, trigger: store.hapticWarn)
        .onAppear {
            backup.checkRestoreOffer()
            if WhatsNew.shouldShow(hasData: store.settings.odo > 0) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { showWhatsNew = true }
            }
        }
        .sheet(isPresented: $showWhatsNew, onDismiss: { WhatsNew.markSeen() }) {
            NavigationStack { WhatsNewView(asSheet: true) }
                .presentationDetents([.large])
        }
        .alert("Sauvegarde trouvée", isPresented: Binding(get: { backup.restoreOffer != nil }, set: { if !$0 { backup.restoreOffer = nil } })) {
            Button("Restaurer") {
                backup.restore()
                backup.restoreOffer = nil
            }
            Button("Ignorer", role: .cancel) { backup.restoreOffer = nil }
        } message: {
            Text("Une sauvegarde du \((backup.restoreOffer ?? Date()).formatted(date: .abbreviated, time: .shortened)) existe (Trousseau iCloud ou dossier iCloud Drive), et l’app est vide. La restaurer ?")
        }
    }
}

private extension View {
    /// iOS 26+ : la barre d'onglets se réduit quand on fait défiler, ce qui libère de la hauteur en paysage.
    /// Portrait : la barre reste fixe (sinon la bulle MG recouvre les boutons du bas). Paysage : elle se réduit.
    @ViewBuilder func minimizeTabBarOnScroll(_ enabled: Bool) -> some View {
        if #available(iOS 26.0, *) { self.tabBarMinimizeBehavior(enabled ? .onScrollDown : .never) } else { self }
    }
}

/// Icône MG de la barre d'onglets : redessinée à la taille exacte d'une icône d'onglet.
enum TabIcon {
    static func mg(size: CGFloat = 26) -> UIImage {
        guard let src = UIImage(named: "MGLogo") else { return UIImage(systemName: "house.fill") ?? UIImage() }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let img = renderer.image { _ in
            src.draw(in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        return img.withRenderingMode(.alwaysTemplate)
    }
}
