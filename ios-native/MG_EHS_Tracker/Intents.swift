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
            store.park()
        }
        return .result()
    }
}

struct MGShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartChargeIntent(),
                    phrases: ["Démarrer la charge avec \(.applicationName)", "Je branche la voiture avec \(.applicationName)", "Démarrer la charge dans \(.applicationName)", "Je branche dans \(.applicationName)", "Brancher avec \(.applicationName)"],
                    shortTitle: "Brancher", systemImageName: "powerplug.fill")
        AppShortcut(intent: StopChargeIntent(),
                    phrases: ["Arrêter la charge avec \(.applicationName)", "Arrêter la charge dans \(.applicationName)", "Je débranche avec \(.applicationName)"],
                    shortTitle: "Débrancher", systemImageName: "stop.fill")
        AppShortcut(intent: StartTripIntent(),
                    phrases: ["Démarrer un trajet avec \(.applicationName)", "Démarrer un trajet dans \(.applicationName)", "Je démarre avec \(.applicationName)"],
                    shortTitle: "Démarrer", systemImageName: "location.fill")
        AppShortcut(intent: ParkIntent(),
                    phrases: ["Je me gare avec \(.applicationName)", "Je me gare dans \(.applicationName)"],
                    shortTitle: "Je me gare", systemImageName: "parkingsign")
        AppShortcut(intent: BatteryLevelIntent(),
                    phrases: ["Niveau de batterie avec \(.applicationName)", "Quel est le niveau de batterie avec \(.applicationName)", "Combien de batterie avec \(.applicationName)", "Niveau de batterie dans \(.applicationName)", "Batterie avec \(.applicationName)"],
                    shortTitle: "Batterie", systemImageName: "battery.75percent")
        AppShortcut(intent: BriefingIntent(),
                    phrases: ["Fais le point avec \(.applicationName)", "Donne-moi les infos de la voiture avec \(.applicationName)", "Autonomie avec \(.applicationName)", "Fais le point dans \(.applicationName)", "Infos de la voiture avec \(.applicationName)"],
                    shortTitle: "Faire le point", systemImageName: "speaker.wave.3.fill")
        AppShortcut(intent: InfoIntent(),
                    phrases: ["Donne-moi \(\.$topic) avec \(.applicationName)", "Dis-moi \(\.$topic) avec \(.applicationName)", "Donne-moi \(\.$topic) dans \(.applicationName)", "Niveau de carburant avec \(.applicationName)", "Combien d'essence avec \(.applicationName)"],
                    shortTitle: "Demander une info", systemImageName: "text.bubble.fill")
        AppShortcut(intent: MaintenanceSiriIntent(),
                    phrases: ["Prochain entretien avec \(.applicationName)", "Entretien de la voiture avec \(.applicationName)"],
                    shortTitle: "Entretien", systemImageName: "wrench.and.screwdriver.fill")
        AppShortcut(intent: AskAssistantIntent(),
                    phrases: ["Pose une question avec \(.applicationName)", "Demande à l'assistant de \(.applicationName)", "Assistant \(.applicationName)", "J'ai une question sur la voiture avec \(.applicationName)"],
                    shortTitle: "Poser une question", systemImageName: "sparkles")
        AppShortcut(intent: SetDriveModeIntent(),
                    phrases: ["Passer en mode \(\.$mode) avec \(.applicationName)", "Changer de mode avec \(.applicationName)"],
                    shortTitle: "Mode", systemImageName: "bolt.horizontal.fill")
    }
}
