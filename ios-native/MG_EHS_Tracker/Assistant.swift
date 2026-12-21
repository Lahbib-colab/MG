import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Assistant Apple Intelligence : modèle de langage embarqué (FoundationModels, iOS 26+). Les données de la voiture sont
/// résumées dans la requête et ne quittent jamais l'iPhone.
@MainActor
final class AssistantModel: ObservableObject {
    enum Status: Equatable { case checking, available, unavailable(String) }
    @Published var status: Status = .checking
    @Published var shown = ""           // texte révélé mot à mot
    @Published var busy = false
    @Published var error: String? = nil
    private var revealTask: Task<Void, Never>? = nil

    /// Appelé tout de suite au toucher : l'interface réagit sans attendre le modèle.
    func begin() { busy = true; error = nil; shown = ""; revealTask?.cancel() }

    func refresh() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: status = .available
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible: status = .unavailable("Cet appareil ne prend pas en charge Apple Intelligence.")
                case .appleIntelligenceNotEnabled: status = .unavailable("Active Apple Intelligence dans Réglages › Apple Intelligence et Siri.")
                default: status = .unavailable("Le modèle se prépare (téléchargement). Réessaie dans quelques minutes.")
                }
            }
            return
        }
        #endif
        status = .unavailable("Nécessite iOS 26 ou plus récent avec Apple Intelligence.")
    }

    func ask(_ question: String, context: String) async {
        defer { busy = false }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            do {
                let session = LanguageModelSession(instructions: """
                Tu es l'assistant de l'application MG EHS Tracker, pour un MG EHS hybride rechargeable en France. \
                Réponds en français, de façon claire, concrète et courte (6 phrases maximum). \
                Appuie-toi uniquement sur les données fournies. Si une donnée manque, dis-le sans l'inventer. \
                Pour la sécurité (pneus, freins), recommande de voir un professionnel en cas de doute.
                """)
                let r = try await session.respond(to: question + "\n\nDonnées de la voiture :\n" + context)
                reveal(r.content)
            } catch {
                self.error = "Le modèle n'a pas pu répondre. Réessaie ou reformule."
            }
            return
        }
        #endif
        error = "Apple Intelligence n'est pas disponible sur cet appareil."
    }

    /// Révèle la réponse mot à mot.
    private func reveal(_ full: String) {
        let words = full.split(separator: " ", omittingEmptySubsequences: false)
        revealTask = Task { [weak self] in
            var out = ""
            for w in words {
                if Task.isCancelled { return }
                out += (out.isEmpty ? "" : " ") + w
                self?.shown = out
                try? await Task.sleep(nanoseconds: 28_000_000)
            }
        }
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

struct AssistantView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var model = AssistantModel()
    @State private var question = ""
    @FocusState private var focus: Bool

    private let suggestions: [(String, String, String)] = [
        ("calendar", "Résume ma semaine", "Fais un résumé de ma semaine : trajets, kilomètres, batterie et ce que je devrais surveiller."),
        ("leaf.fill", "Réduire ma conso", "Donne-moi des conseils concrets pour réduire ma consommation, d'après mes données."),
        ("wrench.and.screwdriver.fill", "Entretien à surveiller", "Quels entretiens ou contrôles dois-je surveiller en priorité, d'après mes données ?"),
        ("bolt.fill", "Dois-je recharger ?", "D'après ma batterie et mes trajets récents, dois-je recharger aujourd'hui ?"),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                VoiceBriefingCard()
                switch model.status {
                case .checking:
                    ProgressView().padding()
                case .unavailable(let why):
                    GlassCard(title: "Indisponible", subtitle: nil) {
                        Label(why, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(.secondary)
                        Text("Les autres fonctions de l'app ne changent pas.").font(.footnote).foregroundStyle(.tertiary)
                    }
                case .available:
                    chips
                    askField
                    answer
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 28)
        }
        .background(AppBackground())
        .navigationTitle("Assistant")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onAppear { model.refresh() }
    }

    private var header: some View {
        VStack(spacing: 10) {
            AlgoLogo(size: 72)
            Text("Assistant Apple Intelligence").font(.title3.weight(.semibold))
            Text("Réponses générées sur ton iPhone à partir des données de ta voiture. Elles peuvent contenir des erreurs.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.vertical, 8)
    }

    private var chips: some View {
        VStack(spacing: 8) {
            ForEach(suggestions, id: \.1) { s in
                Button { run(s.2) } label: {
                    HStack(spacing: 12) {
                        IconBadge(icon: s.0, tint: .purple, size: 34)
                        Text(s.1).font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "arrow.up.forward").font(.footnote).foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glass(radius: 20)
                }
                .buttonStyle(PressScaleStyle())
                .opacity(model.busy ? 0.5 : 1)
            }
        }
    }

    private var askField: some View {
        HStack(spacing: 10) {
            TextField("Pose une question…", text: $question, axis: .vertical)
                .focused($focus).lineLimit(1...3).submitLabel(.send)
                .onSubmit { send() }
            Button { send() } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title2)
                    .foregroundStyle(question.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary : Color.blue)
            }
            .buttonStyle(PressScaleStyle())
            .frame(width: 44, height: 44)
            .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty || model.busy)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .glass(radius: 22)
    }

    @ViewBuilder private var answer: some View {
        if model.busy || !model.shown.isEmpty || model.error != nil {
            GlassCard(title: "Réponse", subtitle: model.busy ? "réflexion…" : nil) {
                if model.busy {
                    HStack(spacing: 10) { ProgressView(); Text("L'assistant réfléchit").font(.subheadline).foregroundStyle(.secondary) }
                }
                if let e = model.error {
                    Label(e, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(.orange)
                }
                if !model.shown.isEmpty {
                    Text(model.shown).font(.body).fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    if !model.busy {
                        Button { VoiceReader.shared.speak(model.shown) } label: {
                            Label("Lire à voix haute", systemImage: "speaker.wave.2.fill").font(.footnote.weight(.semibold))
                        }.buttonStyle(.bordered).tint(.purple)
                    }
                }
            }
            .transition(.blurFade)
        }
    }

    private func send() {
        let q = question.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        focus = false
        question = ""
        run(q)
    }

    private func run(_ q: String) {
        guard !model.busy else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        model.begin()                       // réaction immédiate : « L'assistant réfléchit »
        let ctx = store.assistantContext
        Task { await model.ask(q, context: ctx) }
    }
}
