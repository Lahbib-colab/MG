import AppIntents

/// Raccourcis Siri / app Raccourcis / bouton Action : fonctionnent sans ouvrir l'app.
struct StartChargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Démarrer la charge"
    static let description = IntentDescription("Démarre le suivi de recharge de la MG EHS.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { AppStore.shared.startCharge() }
        return .result()
    }
}

struct StopChargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Arrêter la charge"
    static let description = IntentDescription("Arrête le suivi de recharge et enregistre le niveau estimé.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { AppStore.shared.stopCharge() }
        return .result()
    }
}

struct StartTripIntent: AppIntent {
    static let title: LocalizedStringResource = "Démarrer un trajet"
    static let description = IntentDescription("Démarre le suivi GPS d'un trajet.")
    /// Exception voulue : iOS refuse de lancer le GPS « en utilisation » depuis l'arrière-plan.
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run { AppStore.shared.startTrip() }
        return .result()
    }
}

struct ParkIntent: AppIntent {
    static let title: LocalizedStringResource = "Je me gare"
    static let description = IntentDescription("Termine le trajet en cours et mémorise l'emplacement de la voiture.")
    /// Exception voulue : iOS refuse de lancer le GPS « en utilisation » depuis l'arrière-plan.
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let store = AppStore.shared
            store.park()
        }
        return .result()
    }
}
