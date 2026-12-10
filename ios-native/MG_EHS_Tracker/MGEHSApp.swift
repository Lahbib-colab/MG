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
                }
        }
    }
}

struct RootTabView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Accueil", systemImage: "gauge.with.dots.needle.67percent") }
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
    }
}
