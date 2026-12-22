import AppIntents

/// Questions à Siri : « Quel est le niveau de batterie de la MG avec MG EHS ? » etc.
/// Les réponses sont lues à voix haute et affichées ; l'app ne s'ouvre pas.

private func hm(_ minutes: Double) -> String {
    let m = Int(minutes.rounded())
    if m < 60 { return "\(m) minutes" }
    let h = m / 60, r = m % 60
    return r == 0 ? "\(h) h" : "\(h) h \(r)"
}

struct BatteryLevelIntent: AppIntent {
    static let title: LocalizedStringResource = "Niveau de batterie"
    static let description = IntentDescription("Donne le niveau de batterie estimé et l'autonomie électrique.")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = AppStore.shared
        guard let soc = s.socNow() else {
            return .result(dialog: "Je n'ai pas encore de relevé de batterie. Ouvre l'app pour en saisir un.")
        }
        var text = "La batterie est à \(Int(soc.rounded())) %"
        if let km = s.electricKm() { text += ", soit environ \(Int(km.rounded())) km en électrique" }
        if s.data.charge != nil { text += ". La voiture est en charge" }
        return .result(dialog: IntentDialog(stringLiteral: text + "."))
    }
}

struct RangeIntent: AppIntent {
    static let title: LocalizedStringResource = "Autonomie totale"
    static let description = IntentDescription("Donne l'autonomie selon le mode (électrique ou hybride).")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = AppStore.shared
        let ev = s.electricKm().map { Int($0.rounded()) }
        var text: String
        if s.settings.driveMode == .hybrid, let c = s.combinedKm {
            text = "En mode hybride, l'autonomie totale est d'environ \(Int(c.rounded())) km"
            if let e = ev { text += ", dont \(e) km électriques" }
        } else if let e = ev {
            text = "En mode électrique, il reste environ \(e) km"
            if let f = s.fuelKm { text += ", plus \(Int(f.rounded())) km de carburant ensuite" }
        } else {
            return .result(dialog: "Je n'ai pas encore de relevé de batterie.")
        }
        return .result(dialog: IntentDialog(stringLiteral: text + "."))
    }
}

struct FuelLevelSiriIntent: AppIntent {
    static let title: LocalizedStringResource = "Niveau de carburant"
    static let description = IntentDescription("Donne le carburant restant estimé et l'autonomie thermique.")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = AppStore.shared
        guard let l = s.fuelLiters else {
            return .result(dialog: "Je n'ai pas encore de relevé de carburant. Fais un relevé dans l'onglet Conso.")
        }
        var text = "Il reste environ \(String(format: "%.0f", l)) litres"
        if let k = s.fuelKm { text += ", soit environ \(Int(k.rounded())) km" }
        return .result(dialog: IntentDialog(stringLiteral: text + "."))
    }
}

struct MaintenanceSiriIntent: AppIntent {
    static let title: LocalizedStringResource = "Prochain entretien"
    static let description = IntentDescription("Donne l'entretien le plus urgent et les alertes en cours.")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = AppStore.shared
        let set = s.data.settings
        let sts = s.data.maint.map { ($0, Maintenance.status($0, odo: set.odo, reg: set.regDate)) }
        guard let n = sts.filter({ $0.1.state != .unknown }).min(by: { ($0.1.remKm ?? 1e9) < ($1.1.remKm ?? 1e9) }) else {
            return .result(dialog: "Aucun entretien à signaler pour l'instant.")
        }
        var text = "Prochain entretien : \(n.0.name)"
        if let r = n.1.remKm { text += r < 0 ? ", en retard de \(Int(-r)) km" : ", dans \(Int(r)) km" }
        if let d = n.1.remDays, d < 400 { text += d < 0 ? ", échéance dépassée" : ", ou dans \(d) jours" }
        return .result(dialog: IntentDialog(stringLiteral: text + "."))
    }
}

struct ChargeTimeIntent: AppIntent {
    static let title: LocalizedStringResource = "Temps de charge restant"
    static let description = IntentDescription("Donne l'heure de fin de la charge en cours, ou la durée d'une charge complète.")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = AppStore.shared
        guard let soc = s.socNow() else {
            return .result(dialog: "Je n'ai pas encore de relevé de batterie.")
        }
        if let c = s.data.charge {
            let p = ChargeParams(usableKWh: s.data.settings.usableKWh,
                                 powerKW: c.powerKW, efficiency: c.efficiency, kCharge: c.kCharge)
            let total = BatteryEstimator.minutes(from: c.soc0, to: 100, p)
            let left = max(0, total - Date().timeIntervalSince(c.start) / 60)
            let fin = c.start.addingTimeInterval(total * 60).formatted(date: .omitted, time: .shortened)
            return .result(dialog: IntentDialog(stringLiteral: "Charge en cours, batterie à \(Int(soc.rounded())) %. Il reste environ \(hm(left)), fin vers \(fin)."))
        }
        let m = s.chargeMinutes(from: soc, to: 100)
        return .result(dialog: IntentDialog(stringLiteral: "La voiture n'est pas en charge. Une charge complète depuis \(Int(soc.rounded())) % prendrait environ \(hm(m))."))
    }
}

enum DriveModeOption: String, AppEnum {
    case electrique, hybride
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mode de conduite"
    static let caseDisplayRepresentations: [DriveModeOption: DisplayRepresentation] = [
        .electrique: "Électrique", .hybride: "Hybride"
    ]
}

struct SetDriveModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Changer de mode de conduite"
    static let description = IntentDescription("Bascule entre le mode électrique et le mode hybride.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Mode") var mode: DriveModeOption

    static var parameterSummary: some ParameterSummary { Summary("Passer en mode \(\.$mode)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        AppStore.shared.setDriveMode(mode == .electrique ? .ev : .hybrid)
        return .result(dialog: mode == .electrique ? "Mode électrique activé." : "Mode hybride activé.")
    }
}

struct AddReadingIntent: AppIntent {
    static let title: LocalizedStringResource = "Ajouter un relevé de batterie"
    static let description = IntentDescription("Enregistre le niveau de batterie lu sur la voiture (et calibre l'estimation).")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Batterie (%)") var percent: Int
    @Parameter(title: "Autonomie électrique affichée (km)") var rangeKm: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Relevé de batterie à \(\.$percent) %") { \.$rangeKm }
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard (0...100).contains(percent) else {
            return .result(dialog: "Le niveau doit être compris entre 0 et 100 %.")
        }
        AppStore.shared.addReading(soc: Double(percent), rangeKm: rangeKm.map(Double.init), fuelKm: nil, mode: "Relevé")
        return .result(dialog: IntentDialog(stringLiteral: "Relevé enregistré : \(percent) %."))
    }
}
