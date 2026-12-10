import AppIntents

/// Raccourcis Siri / app Raccourcis / bouton Action : fonctionnent sans ouvrir l'app.
struct StartChargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Démarrer la charge"
    static let description = IntentDescription("Démarre le suivi de recharge de la MG EHS.")

    func perform() async throws -> some IntentResult {
        await MainActor.run { AppStore.shared.startCharge() }
        return .result()
    }
}

struct StopChargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Arrêter la charge"
    static let description = IntentDescription("Arrête le suivi de recharge et enregistre le niveau estimé.")

    func perform() async throws -> some IntentResult {
        await MainActor.run { AppStore.shared.stopCharge() }
        return .result()
    }
}

struct StartTripIntent: AppIntent {
    static let title: LocalizedStringResource = "Démarrer un trajet"
    static let description = IntentDescription("Démarre le suivi GPS d'un trajet.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run { AppStore.shared.startTrip() }
        return .result()
    }
}

struct ParkIntent: AppIntent {
    static let title: LocalizedStringResource = "Je me gare"
    static let description = IntentDescription("Termine le trajet en cours et mémorise l'emplacement de la voiture.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let store = AppStore.shared
            if store.trip != nil { store.stopTrip() }
            store.parkHere()
        }
        return .result()
    }
}

struct MGShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartChargeIntent(),
                    phrases: ["Démarrer la charge avec \(.applicationName)", "Je branche la voiture avec \(.applicationName)"],
                    shortTitle: "Brancher", systemImageName: "powerplug.fill")
        AppShortcut(intent: StopChargeIntent(),
                    phrases: ["Arrêter la charge avec \(.applicationName)"],
                    shortTitle: "Débrancher", systemImageName: "stop.fill")
        AppShortcut(intent: StartTripIntent(),
                    phrases: ["Démarrer un trajet avec \(.applicationName)"],
                    shortTitle: "Démarrer", systemImageName: "location.fill")
        AppShortcut(intent: ParkIntent(),
                    phrases: ["Je me gare avec \(.applicationName)"],
                    shortTitle: "Je me gare", systemImageName: "parkingsign")
    }
}
