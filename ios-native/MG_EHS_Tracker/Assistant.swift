import SwiftUI
import AppIntents
#if canImport(FoundationModels)
import FoundationModels
#endif

struct ChatMessage: Identifiable, Equatable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    var text: String
    var failed = false
}

/// Assistant Apple Intelligence : modèle de langage embarqué (FoundationModels, iOS 26+). Conversation à plusieurs tours,
/// réponse en flux. Les données de la voiture sont résumées dans la requête et ne quittent jamais l'iPhone.
@MainActor
final class AssistantModel: ObservableObject {
    enum Status: Equatable { case checking, available, unavailable(String) }
    @Published var status: Status = .checking
    @Published var messages: [ChatMessage] = []
    @Published var busy = false
    @Published var pending: PendingAction? = nil   // action proposée, en attente de confirmation
    @Published var activity: String? = nil       // « Consulte la batterie… » pendant qu'un outil tourne
    @Published var speakReplies: Bool { didSet { UserDefaults.standard.set(speakReplies, forKey: "assistant.speak") } }
    private var sessionBox: Any? = nil           // LanguageModelSession (iOS 26+)
    private var task: Task<Void, Never>? = nil

    init() { speakReplies = UserDefaults.standard.bool(forKey: "assistant.speak") }

    static let instructions = """
    Tu es l'assistant de l'application MG EHS Tracker, pour un MG EHS hybride rechargeable en France. \
    Réponds en français, de façon claire, concrète et courte (6 phrases maximum), sans titres ni listes à puces. \
    Tu disposes d'outils qui lisent les vraies données de la voiture : appelle-les AVANT de répondre à toute question \
    sur la batterie, le carburant, l'autonomie, l'entretien, les trajets, la consommation, les coûts ou les pneus. \
    Pour une action (charge, trajet, stationnement, mode), appelle l'outil proposer_action puis invite l'utilisateur à confirmer : tu n'exécutes jamais rien toi-même. \
    N'invente jamais un chiffre ; si un outil indique qu'une donnée manque, dis-le. \
    Pour une comparaison ou un conseil, appelle plusieurs outils puis raisonne sur les chiffres obtenus. \
    Pour la sécurité (pneus, freins), recommande de voir un professionnel en cas de doute.
    """

    /// Libellé affiché pendant qu'un outil est consulté.
    static func activityLabel(_ tool: String) -> String {
        switch tool {
        case "batterie": return "Consulte la batterie…"
        case "carburant": return "Consulte le carburant…"
        case "autonomie": return "Calcule l'autonomie…"
        case "entretien": return "Vérifie l'entretien…"
        case "temps_de_charge": return "Calcule le temps de charge…"
        case "alertes": return "Cherche les alertes…"
        case "consommation", "cout_aux_100": return "Analyse la consommation…"
        case "dernier_trajet", "trajets", "semaine": return "Relit tes trajets…"
        case "kilometrage": return "Lit le compteur…"
        case "pneus": return "Inspecte les pneus…"
        case "faisabilite_trajet": return "Calcule le trajet…"
        case "estimation_recharge": return "Estime la recharge…"
        case "comparaison_semaines": return "Compare tes semaines…"
        case "habitudes": return "Analyse tes habitudes…"
        case "proposer_action": return "Prépare l'action…"
        default: return "Consulte les données…"
        }
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    static func makeSession(onUse: @escaping @Sendable (String) -> Void, onAction: (@Sendable (PendingAction) -> Void)? = nil, extra: String = "") -> LanguageModelSession {
        LanguageModelSession(tools: CarTool.all(onUse: onUse, onAction: onAction), instructions: instructions + extra)
    }
    #endif

    /// nil si le modèle est disponible, sinon le message à afficher.
    static func unavailableMessage() -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible: return "Cet appareil ne prend pas en charge Apple Intelligence."
                case .appleIntelligenceNotEnabled: return "Active Apple Intelligence dans Réglages › Apple Intelligence et Siri."
                default: return "Le modèle se prépare (téléchargement). Réessaie dans quelques minutes."
                }
            }
        }
        #endif
        return "Nécessite iOS 26 ou plus récent avec Apple Intelligence."
    }

    func refresh() {
        if let m = Self.unavailableMessage() { status = .unavailable(m) } else { status = .available }
    }

    func confirmPending(_ store: AppStore) {
        guard let a = pending else { return }
        pending = nil
        if let why = a.problem(store) { messages.append(ChatMessage(role: .assistant, text: why)); return }
        a.perform(store)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        messages.append(ChatMessage(role: .assistant, text: "C'est fait : \(a.title.lowercased())."))
    }

    func cancelPending() {
        guard pending != nil else { return }
        pending = nil
        messages.append(ChatMessage(role: .assistant, text: "D'accord, j'annule."))
    }

    func reset() {
        pending = nil
        task?.cancel(); task = nil
        sessionBox = nil; busy = false; messages = []
        VoiceReader.shared.stop()
    }

    func stop() {
        task?.cancel(); task = nil
        busy = false
        if let i = messages.indices.last, messages[i].role == .assistant, messages[i].text.isEmpty { messages.remove(at: i) }
    }

    /// Réaction immédiate : le message et la bulle de réflexion apparaissent tout de suite.
    func send(_ question: String, context: String) {
        guard !busy else { return }
        pending = nil
        messages.append(ChatMessage(role: .user, text: question))
        messages.append(ChatMessage(role: .assistant, text: ""))
        busy = true
        task = Task { [weak self] in await self?.run(question, context: context) }
    }

    private func setLast(_ text: String, failed: Bool = false) {
        guard let i = messages.indices.last else { return }
        messages[i].text = text; messages[i].failed = failed
    }

    private func run(_ question: String, context: String) async {
        defer { busy = false; activity = nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let prompt = context + "\n\n" + question
            for attempt in 0..<2 {
                do {
                    let session = (sessionBox as? LanguageModelSession) ?? Self.makeSession(onUse: { [weak self] n in
                        Task { @MainActor in self?.activity = Self.activityLabel(n) }
                    }, onAction: { [weak self] a in
                        Task { @MainActor in self?.pending = a }
                    })
                    sessionBox = session
                    for try await partial in session.streamResponse(to: prompt) {
                        if Task.isCancelled { return }
                        activity = nil
                        setLast(partial.content)
                    }
                    if speakReplies, let t = messages.last?.text, !t.isEmpty { VoiceReader.shared.speak(t) }
                    return
                } catch {
                    if Task.isCancelled { return }
                    sessionBox = nil          // la conversation est trop longue ou la session a échoué : on repart à neuf
                    if attempt == 1 { setLast("Je n'ai pas pu répondre. Réessaie ou reformule.", failed: true) }
                }
            }
            return
        }
        #endif
        setLast("Apple Intelligence n'est pas disponible sur cet appareil.", failed: true)
    }

    /// Réponse unique (utilisée par Siri) : pas de conversation, réponse courte.
    static func oneShot(_ question: String, context: String) async -> String {
        if let m = unavailableMessage() { return m }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            do {
                let s = makeSession(onUse: { _ in }, extra: " Pour une réponse vocale, 3 phrases maximum.")
                let r = try await s.respond(to: context + "\n\n" + question)
                return r.content
            } catch { return "Je n'ai pas pu répondre. Réessaie ou reformule." }
        }
        #endif
        return "Apple Intelligence n'est pas disponible."
    }
}

/// Action que l'assistant peut proposer ; elle n'est exécutée qu'après confirmation.
enum PendingAction: String, Identifiable {
    case startCharge, stopCharge, startTrip, park, modeEV, modeHybrid
    var id: String { rawValue }
    var title: String {
        switch self {
        case .startCharge: return "Démarrer la charge"
        case .stopCharge: return "Arrêter la charge"
        case .startTrip: return "Démarrer un trajet"
        case .park: return "Je me gare"
        case .modeEV: return "Passer en mode électrique"
        case .modeHybrid: return "Passer en mode hybride"
        }
    }
    var icon: String {
        switch self {
        case .startCharge: return "bolt.fill"
        case .stopCharge: return "bolt.slash.fill"
        case .startTrip: return "location.fill"
        case .park: return "parkingsign"
        case .modeEV: return "leaf.fill"
        case .modeHybrid: return "fuelpump.fill"
        }
    }
    /// Raison pour laquelle l'action n'a pas de sens maintenant (nil si possible).
    @MainActor func problem(_ s: AppStore) -> String? {
        switch self {
        case .startCharge: return s.isCharging ? "La voiture est déjà en charge." : nil
        case .stopCharge: return s.isCharging ? nil : "Aucune charge en cours."
        case .startTrip: return s.trip != nil ? "Un trajet est déjà en cours." : nil
        case .park: return nil
        case .modeEV: return s.settings.driveMode == .ev ? "Le mode électrique est déjà actif." : nil
        case .modeHybrid: return s.settings.driveMode == .hybrid ? "Le mode hybride est déjà actif." : nil
        }
    }
    @MainActor func perform(_ s: AppStore) {
        switch self {
        case .startCharge: s.startCharge()
        case .stopCharge: s.stopCharge()
        case .startTrip: s.startTrip()
        case .park: s.park()
        case .modeEV: s.setDriveMode(.ev)
        case .modeHybrid: s.setDriveMode(.hybrid)
        }
    }
}

#if canImport(FoundationModels)
/// Outils que le modèle appelle lui-même pour lire les vraies données (aucune donnée n'est collée d'avance dans la requête).
@available(iOS 26.0, *)
struct CarTool: Tool {
    @Generable struct Arguments {
        @Guide(description: "Période en jours (7 par défaut, 90 au maximum) ; ignoré par les outils sans période")
        var jours: Int?
    }
    let name: String
    let description: String
    let run: @Sendable (Int?) async -> String
    let onUse: @Sendable (String) -> Void

    func call(arguments: Arguments) async throws -> String {
        onUse(name)
        return await run(arguments.jours)
    }

    static func all(onUse: @escaping @Sendable (String) -> Void, onAction: (@Sendable (PendingAction) -> Void)?) -> [any Tool] {
        func tool(_ n: String, _ d: String, _ f: @escaping @MainActor @Sendable (AppStore, Int?) -> String) -> CarTool {
            CarTool(name: n, description: d, run: { days in await MainActor.run { f(AppStore.shared, days) } }, onUse: onUse)
        }
        var l: [any Tool] = [
            tool("batterie", "Batterie en %, autonomie électrique, état de charge, compteur en km.") { s, _ in s.batteryText },
            tool("trajets", "Trajets récents (km, vitesse moyenne) sur une période en jours.") { s, d in s.tripsText(days: d ?? 7) },
            tool("carburant", "Litres restants et autonomie carburant.") { s, _ in s.voiceAnswer(.carburant) },
            tool("autonomie", "Autonomie électrique, carburant et totale.") { s, _ in s.voiceAnswer(.autonomie) },
            tool("entretien", "Prochain entretien et son échéance.") { s, _ in s.voiceAnswer(.entretien) },
            tool("temps_de_charge", "Temps de charge restant ou nécessaire jusqu'à 100 %.") { s, _ in s.voiceAnswer(.tempsDeCharge) },
            tool("alertes", "Alertes en cours sur la voiture.") { s, _ in s.voiceAnswer(.alertes) },
            tool("consommation", "Consommation moyenne L/100 km et coût moyen aux 100 km.") { s, _ in s.voiceAnswer(.consommation) + " " + s.voiceAnswer(.cout) },
            tool("pneus", "État, usure et pression des pneus.") { s, _ in s.voiceAnswer(.pneus) },
            tool("comparaison_semaines", "Compare les 7 derniers jours aux 7 jours d'avant (trajets, km).") { s, _ in s.weeksCompareText() },
            tool("habitudes", "Habitudes : jours et heures de départ, longueur des trajets, habitudes de charge, prix du kWh.") { s, _ in s.habitsText },
            PlanTool(onUse: onUse),
            ChargeCalcTool(onUse: onUse),
        ]
        if let onAction { l.append(ActionTool(onUse: onUse, onAction: onAction)) }
        return l
    }
}

/// Peut-on faire ce trajet ? (électrique seul, hybride, carburant nécessaire)
@available(iOS 26.0, *)
struct PlanTool: Tool {
    @Generable struct Arguments {
        @Guide(description: "Distance du trajet en kilomètres")
        var km: Double
    }
    let name = "faisabilite_trajet"
    let description = "Calcule si un trajet de N km est faisable en électrique ou en hybride, et le carburant nécessaire."
    let onUse: @Sendable (String) -> Void
    func call(arguments: Arguments) async throws -> String {
        onUse(name)
        let km = arguments.km
        return await MainActor.run { AppStore.shared.tripPlanText(km: km) }
    }
}

/// Temps et coût d'une recharge d'un niveau à un autre.
@available(iOS 26.0, *)
struct ChargeCalcTool: Tool {
    @Generable struct Arguments {
        @Guide(description: "Niveau de batterie de départ en pour cent")
        var de: Double
        @Guide(description: "Niveau de batterie visé en pour cent")
        var vers: Double
    }
    let name = "estimation_recharge"
    let description = "Estime durée, énergie et coût pour recharger de X % à Y %."
    let onUse: @Sendable (String) -> Void
    func call(arguments: Arguments) async throws -> String {
        onUse(name)
        let a = arguments.de, b = arguments.vers
        return await MainActor.run { AppStore.shared.chargeEstimateText(from: a, to: b) }
    }
}

@available(iOS 26.0, *)
@Generable enum ActionChoice {
    case demarrerCharge, arreterCharge, demarrerTrajet, seGarer, modeElectrique, modeHybride
    var pending: PendingAction {
        switch self {
        case .demarrerCharge: return .startCharge
        case .arreterCharge: return .stopCharge
        case .demarrerTrajet: return .startTrip
        case .seGarer: return .park
        case .modeElectrique: return .modeEV
        case .modeHybride: return .modeHybrid
        }
    }
}

/// L'assistant ne fait jamais l'action lui-même : il la propose, l'utilisateur confirme sur l'écran.
@available(iOS 26.0, *)
struct ActionTool: Tool {
    @Generable struct Arguments {
        @Guide(description: "Action à proposer à l'utilisateur")
        var action: ActionChoice
    }
    let name = "proposer_action"
    let description = "Propose une action (démarrer ou arrêter la charge, démarrer un trajet, se garer, changer de mode). L'utilisateur confirme."
    let onUse: @Sendable (String) -> Void
    let onAction: @Sendable (PendingAction) -> Void
    func call(arguments: Arguments) async throws -> String {
        onUse(name)
        let p = arguments.action.pending
        let problem: String? = await MainActor.run { p.problem(AppStore.shared) }
        if let problem { return problem }
        onAction(p)
        return "Action « \(p.title) » proposée : une demande de confirmation s'affiche à l'utilisateur. Demande-lui de confirmer ; tu ne peux pas l'exécuter toi-même."
    }
}
#endif

extension AppStore {
    /// Repères donnés au modèle à chaque question ; le reste est lu à la demande par les outils.
    var assistantHeader: String {
        "Aujourd'hui : " + Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
    }

    func tripPlanText(km: Double) -> String {
        guard km > 0 else { return "Distance invalide." }
        var l: [String] = []
        let ev = electricKm()
        if let e = ev {
            l.append(km <= e ? "En électrique seul : possible, l'autonomie électrique est de \(f0(e)) km." : "En électrique seul : impossible, il manque environ \(f0(km - e)) km (autonomie électrique \(f0(e)) km).")
        } else { l.append("Autonomie électrique inconnue : pas de relevé de batterie.") }
        let rest = max(0, km - (ev ?? 0))
        if rest > 0 {
            if let avg = consumption().avg { l.append("En hybride : environ \(f0(rest)) km au carburant, soit près de \(f1(rest * avg / 100)) litres.") }
            if let f = fuelKm { l.append(f >= rest ? "Le carburant suffit (autonomie carburant \(f0(f)) km)." : "Le carburant ne suffit pas (\(f0(f)) km) : il faudra faire le plein en route.") }
        }
        return l.joined(separator: " ")
    }

    /// Prix moyen payé par kWh d'après les charges enregistrées.
    var avgPricePerKWh: Double? {
        let kwh = data.chargeLog.map(\.kWh).reduce(0, +), cost = data.chargeLog.map(\.cost).reduce(0, +)
        return kwh > 0 && cost > 0 ? cost / kwh : nil
    }

    func chargeEstimateText(from: Double, to: Double) -> String {
        let a = min(max(from, 0), 100), b = min(max(to, 0), 100)
        guard b > a else { return "Le niveau visé doit être supérieur au niveau de départ." }
        let m = Int(chargeMinutes(from: a, to: b).rounded())
        let kwh = (b - a) / 100 * data.settings.usableKWh
        var t = "De \(f0(a)) % à \(f0(b)) % : environ \(m / 60 > 0 ? "\(m / 60) h " : "")\(m % 60) min, \(f1(kwh)) kWh"
        if let p = avgPricePerKWh { t += ", soit environ \(f1(kwh * p)) € à ton prix moyen de \(String(format: "%.2f", p)) €/kWh" }
        return t + "."
    }

    func weeksCompareText() -> String {
        let now = Date()
        func sum(_ a: Double, _ b: Double) -> (Int, Double) {
            let t = data.trips.filter { let d = now.timeIntervalSince($0.end); return d >= a * 86400 && d < b * 86400 }
            return (t.count, t.map(\.km).reduce(0, +))
        }
        let w = sum(0, 7), p = sum(7, 14)
        var t = "7 derniers jours : \(w.0) trajet(s), \(f0(w.1)) km. 7 jours d'avant : \(p.0) trajet(s), \(f0(p.1)) km."
        if p.1 > 0 { let d = (w.1 - p.1) / p.1 * 100; t += " Évolution des km : \(d >= 0 ? "+" : "")\(f0(d)) %." }
        return t
    }

    var habitsText: String {
        let cal = Calendar.current
        var l: [String] = []
        let ts = data.trips
        if ts.isEmpty { l.append("Pas encore de trajets enregistrés.") } else {
            let avg = ts.map(\.km).reduce(0, +) / Double(ts.count)
            l.append("\(ts.count) trajets enregistrés, \(f1(avg)) km en moyenne ; \(ts.filter { $0.km >= 30 }.count) de 30 km ou plus.")
            if let first = ts.map(\.start).min() {
                let weeks = max(1, Date().timeIntervalSince(first) / (7 * 86400))
                l.append("Environ \(f1(Double(ts.count) / weeks)) trajets par semaine.")
            }
            let days = Dictionary(grouping: ts, by: { cal.component(.weekday, from: $0.start) }).mapValues(\.count)
            if let d = days.max(by: { $0.value < $1.value }) { l.append("Jour le plus actif : \(cal.weekdaySymbols[d.key - 1]).") }
            let hrs = Dictionary(grouping: ts, by: { cal.component(.hour, from: $0.start) }).mapValues(\.count)
            if let h = hrs.max(by: { $0.value < $1.value }) { l.append("Heure de départ la plus fréquente : \(h.key) h.") }
        }
        let cs = data.chargeLog
        if cs.isEmpty { l.append("Pas encore de charges enregistrées.") } else {
            l.append("\(cs.count) charges enregistrées ; branchée en moyenne à \(f0(cs.map(\.soc0).reduce(0, +) / Double(cs.count))) % et \(f1(cs.map(\.kWh).reduce(0, +) / Double(cs.count))) kWh par charge.")
            let hrs = Dictionary(grouping: cs, by: { cal.component(.hour, from: $0.start) }).mapValues(\.count)
            if let h = hrs.max(by: { $0.value < $1.value }) { l.append("Heure de branchement la plus fréquente : \(h.key) h.") }
            let pl = Dictionary(grouping: cs, by: { $0.place.isEmpty ? "Autre" : $0.place }).mapValues(\.count)
            if let p = pl.max(by: { $0.value < $1.value }) { l.append("Lieu de charge principal : \(p.key) (\(p.value) fois).") }
            if let p = avgPricePerKWh { l.append("Prix moyen : \(String(format: "%.2f", p)) €/kWh.") }
        }
        return l.joined(separator: " ")
    }

    var batteryText: String {
        guard let soc = socNow() else { return "Aucun relevé de batterie." }
        var t = "Batterie à \(Int(soc.rounded())) %"
        if let e = electricKm() { t += ", autonomie électrique environ \(Int(e.rounded())) km" }
        t += data.charge != nil ? ", la voiture est en charge." : ", la voiture n'est pas en charge."
        t += " Compteur : \(f0(settings.odo)) km."
        return t
    }

    func tripsText(days: Int) -> String {
        let d = min(max(days, 1), 90)
        let ts = data.trips.filter { Date().timeIntervalSince($0.end) < Double(d) * 86400 }.sorted { $0.end > $1.end }
        guard !ts.isEmpty else { return "Aucun trajet sur les \(d) derniers jours." }
        var l = ["\(ts.count) trajet(s), \(f0(ts.map(\.km).reduce(0, +))) km sur \(d) jours."]
        for t in ts.prefix(12) {
            l.append("\(t.end.formatted(date: .abbreviated, time: .omitted)) : \(f1(t.km)) km, vitesse moyenne \(f0(t.avgKmh)) km/h")
        }
        return l.joined(separator: "\n")
    }

    /// Résumé factuel de la voiture, transmis au modèle local.
    var assistantContext: String {
        var l: [String] = []
        l.append("Kilométrage : \(f0(settings.odo)) km")
        if let s = socNow() { l.append("Batterie : \(f0(s)) %") }
        if let k = fuelKm { l.append("Autonomie carburant estimée : \(f0(k)) km") }
        l.append("Pneus : \(tyreSummary)")
        let tm = data.tyres.messages
        if !tm.isEmpty { l.append("Alertes pneus : " + tm.joined(separator: " ; ")) }
        if !alerts.isEmpty { l.append("Alertes : " + alerts.joined(separator: " ; ")) }
        let cons = consumption()
        if let a = cons.avg { l.append("Consommation moyenne carburant : \(f1(a)) L/100 km") }
        if let c = cons.cost100 { l.append("Coût moyen : \(f1(c)) € / 100 km") }
        let week = data.trips.filter { Date().timeIntervalSince($0.end) < 7 * 86400 }
        l.append("Sur 7 jours : \(week.count) trajet(s), \(f0(week.map(\.km).reduce(0, +))) km")
        for t in data.trips.sorted(by: { $0.end > $1.end }).prefix(5) {
            l.append("Trajet du \(t.end.formatted(date: .abbreviated, time: .omitted)) : \(f1(t.km)) km, vitesse moyenne \(f0(t.avgKmh)) km/h")
        }
        l.append("Charges enregistrées : \(data.chargeLog.count)")
        l.append("Pleins enregistrés : \(data.fills.count)")
        return l.joined(separator: "\n")
    }
}

/// « Dis Siri, pose une question avec MG EHS » : Siri demande la question, l'assistant répond à voix haute.
struct AskAssistantIntent: AppIntent {
    static let title: LocalizedStringResource = "Poser une question à l'assistant"
    static let description = IntentDescription("Pose une question libre sur ta voiture : l'assistant Apple Intelligence répond à voix haute.")

    @Parameter(title: "Question", requestValueDialog: "Que veux-tu savoir sur ta voiture ?") var question: String

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let a = await AssistantModel.oneShot(question, context: AppStore.shared.assistantHeader)
        return .result(dialog: IntentDialog(stringLiteral: a))
    }
}

// MARK: - Interface de conversation

struct AssistantView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var model = AssistantModel()
    @ObservedObject private var voice = VoiceReader.shared
    @State private var text = ""
    @State private var showVoice = false
    @FocusState private var focus: Bool

    private let suggestions: [(String, String, String)] = [
        ("calendar", "Résume ma semaine", "Fais un résumé de ma semaine : trajets, kilomètres, batterie et ce que je devrais surveiller."),
        ("leaf.fill", "Réduire ma conso", "Donne-moi des conseils concrets pour réduire ma consommation, d'après mes données."),
        ("wrench.and.screwdriver.fill", "Entretien à surveiller", "Quels entretiens ou contrôles dois-je surveiller en priorité, d'après mes données ?"),
        ("bolt.fill", "Dois-je recharger ?", "D'après ma batterie et mes trajets récents, dois-je recharger aujourd'hui ?"),
        ("brain.head.profile", "Mes habitudes", "Analyse mes habitudes de conduite et de charge, et dis-moi ce que tu remarques."),
        ("map.fill", "Puis-je faire 80 km ?", "Puis-je faire un trajet de 80 km en électrique ? Et en hybride, combien de carburant ?"),
    ]
    private let followUps = ["Plus de détails", "Résume en une phrase", "Que dois-je faire ?"]

    var body: some View {
        ZStack {
            AppBackground()
            switch model.status {
            case .checking: ProgressView()
            case .unavailable(let why): unavailable(why)
            case .available: chat
            }
        }
        .navigationTitle("Assistant")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { model.reset() } label: { Label("Nouvelle conversation", systemImage: "square.and.pencil") }
                    Toggle(isOn: $model.speakReplies) { Label("Réponses à voix haute", systemImage: "speaker.wave.2.fill") }
                    Button { showVoice = true } label: { Label("Point vocal", systemImage: "speaker.wave.3.fill") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $showVoice) {
            NavigationStack {
                ScrollView { VoiceBriefingCard().padding(16) }
                    .background(AppBackground())
                    .navigationTitle("Point vocal").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("OK") { showVoice = false } } }
            }
            .environmentObject(store)
            .presentationDetents([.medium, .large])
        }
        .onAppear { model.refresh() }
        .onDisappear { voice.stop() }
    }

    // MARK: écrans

    private func unavailable(_ why: String) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                hero
                GlassCard(title: "Indisponible", subtitle: nil) {
                    Label(why, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(.secondary)
                    Text("Le point vocal reste disponible, sans Apple Intelligence.").font(.footnote).foregroundStyle(.tertiary)
                }
                VoiceBriefingCard()
            }
            .padding(.horizontal, 16).padding(.bottom, 28)
        }
    }

    private var hero: some View {
        VStack(spacing: 10) {
            AlgoLogo(size: model.messages.isEmpty ? 92 : 56)
            Text("Assistant").font(.title2.weight(.semibold))
            Text("Réponses générées sur ton iPhone à partir des données de ta voiture. Elles peuvent contenir des erreurs.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .padding(.top, 8).padding(.bottom, 6)
    }

    private var chat: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 14) {
                    if model.messages.isEmpty {
                        hero
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(suggestions, id: \.1) { s in
                                Button { send(s.2) } label: {
                                    VStack(alignment: .leading, spacing: 10) {
                                        IconBadge(icon: s.0, tint: .accentColor, size: 34)
                                        Text(s.1).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .padding(14).frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                                    .glass(radius: 22)
                                }
                                .buttonStyle(PressScaleStyle())
                            }
                        }
                        .transition(.blurFade)
                    } else {
                        ForEach(model.messages) { m in
                            bubble(m, isLast: m.id == model.messages.last?.id)
                                .transition(.blurFade)
                        }
                        if !model.busy, let a = model.pending { pendingCard(a).transition(.blurFade) }
                        else if !model.busy, let last = model.messages.last, last.role == .assistant, !last.failed, !last.text.isEmpty {
                            followUpRow.transition(.blurFade)
                        }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 12)
                .animation(.smooth(duration: 0.4), value: model.messages.count)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.messages.last?.text) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: model.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
    }

    // MARK: bulles

    @ViewBuilder private func bubble(_ m: ChatMessage, isLast: Bool) -> some View {
        switch m.role {
        case .user:
            HStack {
                Spacer(minLength: 56)
                Text(m.text).font(.body).foregroundStyle(.white)
                    .padding(.horizontal, 15).padding(.vertical, 10)
                    .background(LinearGradient(colors: [Color.accentColor, Color.accentColor.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: Color.accentColor.opacity(0.25), radius: 8, y: 3)
            }
        case .assistant:
            HStack(alignment: .top, spacing: 8) {
                Image("AlgoLogo").resizable().scaledToFit().frame(width: 20, height: 20)
                    .padding(6)
                    .background(Circle().fill(Color.accentColor.opacity(0.14)))
                    .overlay(Circle().strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 0.8))
                VStack(alignment: .leading, spacing: 8) {
                    if m.text.isEmpty {
                        HStack(spacing: 10) {
                            TypingDots()
                            if let a = model.activity {
                                Text(a).font(.footnote).foregroundStyle(.secondary).transition(.blurFade)
                            }
                        }
                        .animation(.smooth, value: model.activity)
                    }
                    else {
                        Text(m.text).font(.body).foregroundStyle(m.failed ? Color.orange : Color.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !m.text.isEmpty && !(isLast && model.busy) && !m.failed {
                        HStack(spacing: 14) {
                            Button { voice.speaking ? voice.stop() : voice.speak(m.text) } label: {
                                Image(systemName: voice.speaking ? "stop.fill" : "speaker.wave.2.fill")
                            }
                            Button { UIPasteboard.general.string = m.text; UINotificationFeedbackGenerator().notificationOccurred(.success) } label: {
                                Image(systemName: "doc.on.doc")
                            }
                        }
                        .font(.footnote).foregroundStyle(.secondary)
                        .buttonStyle(TapStyle())
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .glass(radius: 22)
                .contextMenu {
                    Button { UIPasteboard.general.string = m.text } label: { Label("Copier", systemImage: "doc.on.doc") }
                    Button { voice.speak(m.text) } label: { Label("Lire à voix haute", systemImage: "speaker.wave.2.fill") }
                }
                Spacer(minLength: 28)
            }
        }
    }

    private func pendingCard(_ a: PendingAction) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                IconBadge(icon: a.icon, tint: .accentColor, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.title + " ?").font(.headline)
                    Text("L'assistant propose, toi tu décides.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button { model.cancelPending() } label: {
                    Text("Annuler").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12).glass(radius: 16)
                }.buttonStyle(PressScaleStyle())
                Button { model.confirmPending(store) } label: {
                    Text("Confirmer").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }.buttonStyle(PressScaleStyle())
            }
        }
        .padding(14).glass(radius: 24)
        .padding(.leading, 34)
    }

    private var followUpRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(followUps, id: \.self) { f in
                    Button { send(f) } label: {
                        Text(f).font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 8).glass(radius: 16)
                    }
                    .buttonStyle(PressScaleStyle())
                }
            }
        }
        .padding(.leading, 34)
    }

    // MARK: saisie

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Pose une question…", text: $text, axis: .vertical)
                .focused($focus).lineLimit(1...4).submitLabel(.send)
                .onSubmit { send(text) }
                .padding(.vertical, 8)
            Button {
                if model.busy { model.stop() } else { send(text) }
            } label: {
                Image(systemName: model.busy ? "stop.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(model.busy || !text.trimmingCharacters(in: .whitespaces).isEmpty ? Color.accentColor : Color.secondary.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(PressScaleStyle())
            .frame(width: 44, height: 44)
            .disabled(!model.busy && text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 3)
        .glass(radius: 28)
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 6)
    }

    private func send(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !model.busy else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        text = ""
        model.send(q, context: store.assistantHeader)
    }
}

/// Trois points qui respirent pendant que l'assistant réfléchit.
struct TypingDots: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    let p = 0.5 + 0.5 * sin(t * 5 - Double(i) * 0.9)
                    Circle().fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                        .scaleEffect(0.65 + 0.45 * p)
                        .opacity(0.35 + 0.65 * p)
                }
            }
            .padding(.vertical, 6)
        }
    }
}
