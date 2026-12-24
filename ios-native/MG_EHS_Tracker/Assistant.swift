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
    var source: AnswerSource? = nil
}

/// Conversation de l'écran Assistant. Toutes les réponses partent du même snapshot JSON (`MGEHSAssistantService`).
/// Ordre : action reconnue (à confirmer) → ChatGPT s'il est activé → calcul local pour les cartes → Apple Intelligence → calcul local.
@MainActor
final class AssistantModel: ObservableObject {
    @Published var appleReady = false            // Apple Intelligence disponible (iOS 26+)
    @Published var messages: [ChatMessage] = []
    @Published var busy = false
    @Published var pending: PendingAction? = nil   // action proposée, en attente de confirmation
    @Published var activity: String? = nil
    @Published var speakReplies: Bool { didSet { UserDefaults.standard.set(speakReplies, forKey: "assistant.speak") } }
    private var sessionBox: Any? = nil           // LanguageModelSession (iOS 26+)
    private var sessionFacts = ""                // état de la voiture connu de cette session
    private var lastTopic: AssistantTopic? = nil // sujet en cours, pour les relances
    private var task: Task<Void, Never>? = nil

    init() { speakReplies = UserDefaults.standard.bool(forKey: "assistant.speak") }

    static let instructions = """
    Tu es l'assistant de l'application MG EHS Tracker, pour un MG EHS hybride rechargeable en France. \
    Réponds en français, de façon claire, concrète et courte (5 phrases maximum), sans titres ni listes à puces. \
    L'état de la voiture est donné plus bas : ne cite que ce qui répond à la question, avec tes propres mots, sans jamais recopier la liste. N'invente jamais un chiffre ; si une donnée manque, dis-le. \
    Pour savoir si une distance est faisable, appelle faisabilite_trajet ; pour une durée ou un coût de recharge, appelle estimation_recharge. \
    Pour une action (charge, trajet, stationnement, mode), appelle proposer_action puis invite l'utilisateur à confirmer : tu n'exécutes jamais rien toi-même. \
    Pour la sécurité (pneus, freins), recommande de voir un professionnel en cas de doute.
    """

    static func activityLabel(_ tool: String) -> String {
        switch tool {
        case "faisabilite_trajet": return "Calcule le trajet…"
        case "estimation_recharge": return "Estime la recharge…"
        case "proposer_action": return "Prépare l'action…"
        default: return "Consulte les données…"
        }
    }

    static var appleIntelligenceReady: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    var hasTopic: Bool { lastTopic != nil }

    func refresh() { appleReady = Self.appleIntelligenceReady }

    func confirmPending(_ store: AppStore) {
        guard let a = pending else { return }
        pending = nil
        if let why = a.problem(store) { messages.append(ChatMessage(role: .assistant, text: why, source: .local)); return }
        a.perform(store)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        messages.append(ChatMessage(role: .assistant, text: "C'est fait : \(a.title.lowercasedFirst).", source: .local))
    }

    func cancelPending() {
        guard pending != nil else { return }
        pending = nil
        messages.append(ChatMessage(role: .assistant, text: "D'accord, j'annule.", source: .local))
    }

    func reset() {
        pending = nil
        task?.cancel(); task = nil
        sessionBox = nil; lastTopic = nil; busy = false; activity = nil; messages = []
        VoiceReader.shared.stop()
    }

    func stop() {
        task?.cancel(); task = nil
        busy = false; activity = nil
        if let i = messages.indices.last, messages[i].role == .assistant, messages[i].text.isEmpty { messages.remove(at: i) }
    }

    /// Réaction immédiate : le message et la bulle de réflexion apparaissent tout de suite.
    /// `topic` est fourni par les cartes ; une question libre passe par nil.
    func send(_ question: String, topic: AssistantTopic? = nil) {
        guard !busy else { return }
        pending = nil
        messages.append(ChatMessage(role: .user, text: question))
        messages.append(ChatMessage(role: .assistant, text: ""))
        busy = true
        task = Task { [weak self] in
            await self?.run(question, topic: topic)
            guard !Task.isCancelled else { return }
            self?.busy = false; self?.activity = nil
        }
    }

    private func setLast(_ text: String, _ source: AnswerSource) {
        guard let i = messages.indices.last, messages[i].role == .assistant else { return }
        messages[i].text = text; messages[i].source = source
    }

    private func finish(_ text: String, _ source: AnswerSource) {
        setLast(text, source)
        if speakReplies, !text.isEmpty { VoiceReader.shared.speak(text) }
    }

    private func run(_ question: String, topic: AssistantTopic?) async {
        let store = AppStore.shared
        // 1. Commande explicite (« branche la voiture ») : proposée, jamais exécutée sans confirmation.
        if topic == nil, let a = PendingAction.detect(question) {
            if let why = a.problem(store) { finish(why, .local) }
            else { finish("Tu confirmes ?", .local); pending = a }
            return
        }
        let snap = MGEHSAssistantService.snapshot(store)
        // Relance (« Plus de détails ») : elle porte sur le dernier sujet traité.
        let relance = topic == nil && lastTopic != nil ? AssistantFollowUp.detect(question) : nil
        let sujet = topic ?? (relance != nil ? lastTopic : MGEHSAssistantService.topic(for: question))
        lastTopic = sujet
        // 2. ChatGPT, si activé et joignable.
        let gpt = MGEHSSuggestionService.shared
        if gpt.isActive {
            activity = "Demande à ChatGPT…"
            let t = await gpt.suggestion(question, topic: sujet, followUp: relance, snapshot: snap, history: gptHistory)
            if Task.isCancelled { return }
            activity = nil
            if let t { finish(t, .chatgpt); return }
        }
        // 3. Cartes, relances et questions reconnues : calcul local, toujours exact et lisible.
        if let sujet {
            finish(relance.map { MGEHSAssistantService.followUp($0, sujet, snap) } ?? MGEHSAssistantService.answer(sujet, snap), .local)
            return
        }
        // 4. Apple Intelligence.
        if await runApple(question, snap) { return }
        if Task.isCancelled { return }
        // 5. Calcul local par mots-clés.
        finish(MGEHSAssistantService.localAnswer(question, store: store)
               ?? "Je n'ai pas compris. Essaie une des cartes, ou demande l'autonomie, la batterie, le carburant, les pneus ou les alertes.", .local)
    }

    /// Échanges précédents envoyés à ChatGPT : seulement ceux auxquels il a lui-même répondu (4 messages au plus).
    /// Les réponses locales restent sur l'iPhone, car elles peuvent contenir le compteur ou un entretien personnalisé.
    private var gptHistory: [ChatGPTClient.Turn] {
        var out: [ChatGPTClient.Turn] = []
        let past = Array(messages.dropLast(2))
        for (i, m) in past.enumerated() where m.source == .chatgpt && i > 0 && past[i - 1].role == .user {
            out.append(.init(role: "user", text: past[i - 1].text))
            out.append(.init(role: "assistant", text: m.text))
        }
        return Array(out.suffix(4))
    }

    /// true si une réponse a été affichée.
    private func runApple(_ question: String, _ snap: MGEHSSnapshot) async -> Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), Self.appleIntelligenceReady {
            let facts = MGEHSAssistantService.faits(snap)
            for _ in 0..<2 {
                do {
                    // L'état fait partie des consignes : s'il change, on ouvre une session neuve avec l'échange précédent.
                    let old = facts == sessionFacts ? sessionBox as? LanguageModelSession : nil
                    let session = old ?? Self.makeSession(onUse: { [weak self] n in
                        Task { @MainActor in self?.activity = Self.activityLabel(n) }
                    }, onAction: { [weak self] a in
                        Task { @MainActor in self?.pending = a }
                    }, facts: facts)
                    sessionBox = session; sessionFacts = facts
                    var prompt = ""
                    let past = Array(messages.dropLast(2))
                    if let a = past.last, a.role == .assistant, a.source != .apple || old == nil, let u = past.last(where: { $0.role == .user }) {
                        prompt += "Échange précédent :\nQuestion : \(u.text)\nRéponse : \(a.text)\n\n"
                    }
                    prompt += question
                    var last = ""
                    for try await partial in session.streamResponse(to: prompt) {
                        if Task.isCancelled { return true }
                        activity = nil
                        last = partial.content
                        if MGEHSAssistantService.estIllisible(last) { break }
                        setLast(last, .apple)
                    }
                    if Task.isCancelled { return true }
                    if last.isEmpty || MGEHSAssistantService.estIllisible(last) { sessionBox = nil; pending = nil; setLast("", .apple); continue }
                    finish(last, .apple)
                    return true
                } catch {
                    if Task.isCancelled { return true }
                    sessionBox = nil          // conversation trop longue ou session en échec : on repart à neuf
                }
            }
        }
        #endif
        return false
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    static func makeSession(onUse: @escaping @Sendable (String) -> Void, onAction: (@Sendable (PendingAction) -> Void)? = nil, facts: String, extra: String = "") -> LanguageModelSession {
        var tools: [any Tool] = [PlanTool(onUse: onUse), ChargeCalcTool(onUse: onUse)]
        if let onAction { tools.append(ActionTool(onUse: onUse, onAction: onAction)) }
        return LanguageModelSession(tools: tools, instructions: instructions + extra + "\n\nÉtat de la voiture :\n" + facts)
    }
    #endif

    /// Réponse unique d'Apple Intelligence (utilisée par Siri), ou nil si le modèle est indisponible.
    static func oneShot(_ question: String, snapshot: MGEHSSnapshot) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), appleIntelligenceReady {
            let s = makeSession(onUse: { _ in }, facts: MGEHSAssistantService.faits(snapshot), extra: " Pour une réponse vocale, 3 phrases maximum.")
            guard let t = try? await s.respond(to: question).content, !t.isEmpty, !MGEHSAssistantService.estIllisible(t) else { return nil }
            return t
        }
        #endif
        return nil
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
    /// Commande courte et explicite dans une phrase (« branche la voiture »). Les questions sont ignorées.
    static func detect(_ phrase: String) -> PendingAction? {
        let q = MGEHSAssistantService.normalize(phrase)
        guard q.split(separator: " ").count <= 8, !q.contains("?") else { return nil }
        for w in ["dois", "puis-je", "faut", "quand", "combien", "est-ce", "comment", "pourquoi", "quel", "si je", "ne pas", "n'"] where q.contains(w) { return nil }
        func has(_ w: String...) -> Bool { w.contains { q.contains($0) } }
        if has("debranch") || (has("arret", "stop", "termine") && has("charge")) { return .stopCharge }
        if has("branch") || (has("demarre", "lance", "commence") && has("charge")) { return .startCharge }
        if has("demarre", "lance", "commence"), has("trajet") { return .startTrip }
        if has("me gare", "suis gare") { return .park }
        if has("passe", "mets", "active", "change") {
            if has("mode electrique", "en electrique") { return .modeEV }
            if has("mode hybride", "en hybride") { return .modeHybrid }
        }
        return nil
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
        return await MainActor.run { MGEHSAssistantService.answer(.trajet(km: km), MGEHSAssistantService.snapshot()) }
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
}

/// « Dis Siri, pose une question avec MG EHS » : Siri demande la question, l'assistant répond à voix haute.
struct AskAssistantIntent: AppIntent {
    static let title: LocalizedStringResource = "Poser une question à l'assistant"
    static let description = IntentDescription("Pose une question libre sur ta voiture : l'assistant répond à voix haute, sans ouvrir l'app.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Question", requestValueDialog: "Que veux-tu savoir sur ta voiture ?") var question: String

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let a = await MGEHSSuggestionService.shared.freeAnswer(question)
        return .result(dialog: IntentDialog(stringLiteral: a))
    }
}

// MARK: - Interface de conversation

struct AssistantView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var model = AssistantModel()
    @ObservedObject private var voice = VoiceReader.shared
    @ObservedObject private var gpt = MGEHSSuggestionService.shared
    @State private var text = ""
    @State private var showVoice = false
    @State private var showGPT = false
    @FocusState private var focus: Bool

    private let suggestions: [(icon: String, title: String, topic: AssistantTopic)] = [
        ("calendar", "Résume ma semaine", .semaine),
        ("leaf.fill", "Réduire ma conso", .conso),
        ("wrench.and.screwdriver.fill", "Entretien à surveiller", .entretien),
        ("bolt.fill", "Dois-je recharger ?", .recharge),
        ("brain.head.profile", "Mes habitudes", .habitudes),
        ("map.fill", "Puis-je faire 80 km ?", .trajet(km: 80)),
    ]
    private let followUps = AssistantFollowUp.allCases.map(\.label)

    var body: some View {
        ZStack {
            AppBackground()
            chat
        }
        .navigationTitle("Assistant")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { model.reset() } label: { Label("Nouvelle conversation", systemImage: "square.and.pencil") }
                    Toggle(isOn: $model.speakReplies) { Label("Réponses à voix haute", systemImage: "speaker.wave.2.fill") }
                    Button { showVoice = true } label: { Label("Point vocal", systemImage: "speaker.wave.3.fill") }
                    Button { showGPT = true } label: { Label("Suggestions ChatGPT", systemImage: gpt.isActive ? "checkmark.circle.fill" : "sparkles") }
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
        .sheet(isPresented: $showGPT) {
            NavigationStack {
                ChatGPTSettingsScreen()
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("OK") { showGPT = false } } }
            }
            .environmentObject(store)
        }
        .onAppear { model.refresh() }
        .onDisappear { voice.stop() }
    }

    // MARK: écrans

    /// Un modèle de langage peut suivre la conversation (relances, questions libres).
    private var canChat: Bool { gpt.isActive || model.appleReady }

    private var modeText: String {
        if gpt.isActive { return "ChatGPT reformule les calculs de l'app à partir de mesures anonymes. Hors ligne, tout est calculé sur ton iPhone. Les réponses peuvent contenir des erreurs." }
        if model.appleReady { return "Les cartes sont calculées sur ton iPhone. Tes questions libres vont à Apple Intelligence, sur l'appareil, qui peut faire des erreurs." }
        return "Réponses calculées sur ton iPhone. Pour des questions libres, active Apple Intelligence ou les suggestions ChatGPT."
    }

    private var hero: some View {
        VStack(spacing: 10) {
            AlgoLogo(size: model.messages.isEmpty ? 92 : 56)
            Text("Assistant").font(.title2.weight(.semibold))
            Text(modeText)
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
                            ForEach(suggestions, id: \.title) { s in
                                Button { send(s.title, topic: s.topic) } label: {
                                    VStack(alignment: .leading, spacing: 10) {
                                        IconBadge(icon: s.icon, tint: .accentColor, size: 34)
                                        Text(s.title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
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
                        else if !model.busy, canChat || model.hasTopic, let last = model.messages.last, last.role == .assistant, !last.text.isEmpty {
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
                        Text(m.text).font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !m.text.isEmpty && !(isLast && model.busy) {
                        HStack(spacing: 14) {
                            Button { voice.speaking ? voice.stop() : voice.speak(m.text) } label: {
                                Image(systemName: voice.speaking ? "stop.fill" : "speaker.wave.2.fill")
                            }
                            Button { UIPasteboard.general.string = m.text; UINotificationFeedbackGenerator().notificationOccurred(.success) } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            if let src = m.source { Text(src.label).font(.caption2).foregroundStyle(.tertiary) }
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
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))   // le texte qui défile dessous ne gêne plus la lecture
        .glass(radius: 28)
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 6)
    }

    private func send(_ raw: String, topic: AssistantTopic? = nil) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !model.busy else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        text = ""
        model.send(q, topic: topic)
    }
}

/// Trois points qui respirent pendant que l'assistant réfléchit.
struct TypingDots: View {
    @Environment(\.reduceAnimations) private var reduce
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: reduce)) { ctx in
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
