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
    @Published var speakReplies: Bool { didSet { UserDefaults.standard.set(speakReplies, forKey: "assistant.speak") } }
    private var sessionBox: Any? = nil           // LanguageModelSession (iOS 26+)
    private var task: Task<Void, Never>? = nil

    init() { speakReplies = UserDefaults.standard.bool(forKey: "assistant.speak") }

    static let instructions = """
    Tu es l'assistant de l'application MG EHS Tracker, pour un MG EHS hybride rechargeable en France. \
    Réponds en français, de façon claire, concrète et courte (6 phrases maximum), sans titres ni listes à puces. \
    Appuie-toi uniquement sur les données fournies. Si une donnée manque, dis-le sans l'inventer. \
    Pour la sécurité (pneus, freins), recommande de voir un professionnel en cas de doute.
    """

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

    func reset() {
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
        defer { busy = false }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let prompt = question + "\n\nDonnées à jour de la voiture :\n" + context
            for attempt in 0..<2 {
                do {
                    let session = (sessionBox as? LanguageModelSession) ?? LanguageModelSession(instructions: Self.instructions)
                    sessionBox = session
                    for try await partial in session.streamResponse(to: prompt) {
                        if Task.isCancelled { return }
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
                let s = LanguageModelSession(instructions: instructions + " Pour une réponse vocale, 3 phrases maximum.")
                let r = try await s.respond(to: question + "\n\nDonnées à jour de la voiture :\n" + context)
                return r.content
            } catch { return "Je n'ai pas pu répondre. Réessaie ou reformule." }
        }
        #endif
        return "Apple Intelligence n'est pas disponible."
    }
}

extension AppStore {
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
        let a = await AssistantModel.oneShot(question, context: AppStore.shared.assistantContext)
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
                        if !model.busy, let last = model.messages.last, last.role == .assistant, !last.failed, !last.text.isEmpty {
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
                    if m.text.isEmpty { TypingDots() }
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
        model.send(q, context: store.assistantContext)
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
