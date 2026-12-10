import SwiftUI

@main
struct MGEHSApp: App {
    @StateObject private var store = AppStore.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .preferredColorScheme(store.data.settings.appearance.colorScheme)
                .onChange(of: phase) { _, newPhase in
                    if newPhase == .active {
                        store.refreshFuelPrices()
                        store.checkAlerts()
                    }
                    if newPhase == .background { BackupService.shared.flush() }
                }
        }
    }
}

struct RootTabView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var backup = BackupService.shared

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Accueil", image: "MGLogo") }
            ConsoView()
                .tabItem { Label("Conso", systemImage: "fuelpump.fill") }
            MaintenanceView()
                .tabItem { Label("Entretien", systemImage: "wrench.and.screwdriver.fill") }
            BatteryView()
                .tabItem { Label("Batterie", systemImage: "bolt.batteryblock.fill") }
            VehicleView()
                .tabItem { Label("Plus", systemImage: "ellipsis.circle.fill") }
        }
        .sensoryFeedback(.success, trigger: store.hapticOK)
        .sensoryFeedback(.warning, trigger: store.hapticWarn)
        .onAppear { backup.checkRestoreOffer() }
        .alert("Sauvegarde trouvée", isPresented: Binding(get: { backup.restoreOffer != nil }, set: { if !$0 { backup.restoreOffer = nil } })) {
            Button("Restaurer") {
                backup.restore()
                backup.restoreOffer = nil
            }
            Button("Ignorer", role: .cancel) { backup.restoreOffer = nil }
        } message: {
            Text("Une sauvegarde du \((backup.restoreOffer ?? Date()).formatted(date: .abbreviated, time: .shortened)) existe dans ton dossier cloud, et l’app est vide. La restaurer ?")
        }
    }
}
