import AppIntents

// Actions Siri de l'assistant. Toutes dans la cible principale (ni extension, ni App Group) et exécutées en arrière-plan.
// Les quatre premières sont calculées sur l'iPhone et marchent hors ligne ; seul le conseil de conduite peut utiliser ChatGPT.

struct CheckRangeForTripIntent: AppIntent {
    static let title: LocalizedStringResource = "Puis-je faire ce trajet ?"
    static let description = IntentDescription("Dit si une distance est faisable en électrique ou en hybride, avec le carburant nécessaire.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Distance (km)", requestValueDialog: "Combien de kilomètres ?") var distanceKm: Int

    static var parameterSummary: some ParameterSummary { Summary("Puis-je faire \(\.$distanceKm) km ?") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let t = MGEHSAssistantService.answer(.trajet(km: Double(distanceKm)), MGEHSAssistantService.snapshot(), court: true)
        return .result(dialog: IntentDialog(stringLiteral: t))
    }
}

struct ShouldIChargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Dois-je recharger ?"
    static let description = IntentDescription("Compare la batterie à tes prochains trajets et dit s'il faut recharger.")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let t = MGEHSAssistantService.answer(.recharge, MGEHSAssistantService.snapshot(), court: true)
        return .result(dialog: IntentDialog(stringLiteral: t))
    }
}

struct GetWeeklySummaryIntent: AppIntent {
    static let title: LocalizedStringResource = "Résumé de ma semaine"
    static let description = IntentDescription("Trajets, kilomètres, recharges et points à surveiller des 7 derniers jours.")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let t = MGEHSAssistantService.answer(.semaine, MGEHSAssistantService.snapshot(), court: true)
        return .result(dialog: IntentDialog(stringLiteral: t))
    }
}

struct GetMaintenanceAlertsIntent: AppIntent {
    static let title: LocalizedStringResource = "Entretien à surveiller"
    static let description = IntentDescription("Entretiens en retard ou proches, avec leur échéance.")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let t = MGEHSAssistantService.answer(.entretien, MGEHSAssistantService.snapshot(), court: true)
        return .result(dialog: IntentDialog(stringLiteral: t))
    }
}

struct GetSmartDrivingAdviceIntent: AppIntent {
    static let title: LocalizedStringResource = "Conseil de conduite"
    static let description = IntentDescription("Un conseil court pour consommer moins. Utilise ChatGPT si tu l'as activé dans l'app, sinon le calcul de l'iPhone.")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let t = await MGEHSSuggestionService.shared.answer(.conso, question: "Donne-moi un conseil pour réduire ma consommation.", vocal: true)
        return .result(dialog: IntentDialog(stringLiteral: t))
    }
}

/// Charge et mode de conduite, regroupés en un seul raccourci : iOS limite une app à 10 raccourcis Siri.
enum CarCommandOption: String, AppEnum {
    case demarrerCharge, jeBranche, arreterCharge, jeDebranche, modeElectrique, modeHybride
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Commande"
    static let caseDisplayRepresentations: [CarCommandOption: DisplayRepresentation] = [
        .demarrerCharge: "Démarrer la charge", .jeBranche: "Je branche la voiture",
        .arreterCharge: "Arrêter la charge", .jeDebranche: "Je débranche la voiture",
        .modeElectrique: "Passer en mode électrique", .modeHybride: "Passer en mode hybride",
    ]
}

struct CarCommandIntent: AppIntent {
    static let title: LocalizedStringResource = "Commander la charge ou le mode"
    static let description = IntentDescription("Démarre ou arrête le suivi de charge, ou change le mode de conduite suivi par l'app.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Commande") var commande: CarCommandOption

    static var parameterSummary: some ParameterSummary { Summary("\(\.$commande)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let action: PendingAction
        let ok: String
        switch commande {
        case .demarrerCharge, .jeBranche: action = .startCharge; ok = "Suivi de charge démarré."
        case .arreterCharge, .jeDebranche: action = .stopCharge; ok = "Suivi de charge arrêté."
        case .modeElectrique: action = .modeEV; ok = "Mode électrique activé."
        case .modeHybride: action = .modeHybrid; ok = "Mode hybride activé."
        }
        let store = AppStore.shared
        if let why = action.problem(store) { return .result(dialog: IntentDialog(stringLiteral: why)) }
        action.perform(store)
        return .result(dialog: IntentDialog(stringLiteral: ok))
    }
}

/// Unique fournisseur de raccourcis de l'app (iOS n'en accepte qu'un) : 10 raccourcis au maximum.
struct MGEHSShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CheckRangeForTripIntent(),
                    phrases: ["Puis-je faire un trajet avec \(.applicationName)", "Est-ce que je peux faire ce trajet avec \(.applicationName)", "Ai-je assez d'autonomie avec \(.applicationName)", "Vérifie un trajet dans \(.applicationName)"],
                    shortTitle: "Puis-je faire… ?", systemImageName: "map.fill")
        AppShortcut(intent: ShouldIChargeIntent(),
                    phrases: ["Dois-je recharger avec \(.applicationName)", "Dois-je recharger \(.applicationName)", "Est-ce que je dois recharger \(.applicationName)", "Faut-il recharger \(.applicationName)"],
                    shortTitle: "Dois-je recharger ?", systemImageName: "bolt.fill")
        AppShortcut(intent: GetWeeklySummaryIntent(),
                    phrases: ["Résume ma semaine avec \(.applicationName)", "Résume ma semaine dans \(.applicationName)", "Bilan de la semaine avec \(.applicationName)"],
                    shortTitle: "Ma semaine", systemImageName: "calendar")
        AppShortcut(intent: GetMaintenanceAlertsIntent(),
                    phrases: ["Entretien à surveiller avec \(.applicationName)", "Quel entretien dois-je surveiller avec \(.applicationName)", "Prochain entretien avec \(.applicationName)", "Entretien de la voiture avec \(.applicationName)"],
                    shortTitle: "Entretien", systemImageName: "wrench.and.screwdriver.fill")
        AppShortcut(intent: GetSmartDrivingAdviceIntent(),
                    phrases: ["Donne-moi un conseil de conduite avec \(.applicationName)", "Conseil de conduite avec \(.applicationName)", "Comment réduire ma conso avec \(.applicationName)"],
                    shortTitle: "Conseil", systemImageName: "leaf.fill")
        AppShortcut(intent: CarCommandIntent(),
                    phrases: ["\(\.$commande) avec \(.applicationName)", "\(\.$commande) dans \(.applicationName)"],
                    shortTitle: "Brancher", systemImageName: "powerplug.fill")
        AppShortcut(intent: StartTripIntent(),
                    phrases: ["Démarrer un trajet avec \(.applicationName)", "Démarrer un trajet dans \(.applicationName)", "Je démarre avec \(.applicationName)"],
                    shortTitle: "Démarrer", systemImageName: "location.fill")
        AppShortcut(intent: ParkIntent(),
                    phrases: ["Je me gare avec \(.applicationName)", "Je me gare dans \(.applicationName)"],
                    shortTitle: "Je me gare", systemImageName: "parkingsign")
        AppShortcut(intent: InfoIntent(),
                    phrases: ["Fais \(\.$topic) avec \(.applicationName)", "Donne-moi \(\.$topic) avec \(.applicationName)", "Dis-moi \(\.$topic) avec \(.applicationName)", "Quel est \(\.$topic) avec \(.applicationName)", "Donne-moi \(\.$topic) dans \(.applicationName)"],
                    shortTitle: "Demander une info", systemImageName: "text.bubble.fill")
        AppShortcut(intent: AskAssistantIntent(),
                    phrases: ["Pose une question avec \(.applicationName)", "Demande à l'assistant de \(.applicationName)", "Assistant \(.applicationName)", "J'ai une question sur la voiture avec \(.applicationName)"],
                    shortTitle: "Poser une question", systemImageName: "sparkles")
    }
}
