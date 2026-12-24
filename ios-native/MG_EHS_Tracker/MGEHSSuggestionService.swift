import Foundation
import Combine
import Security

/// D'où vient une réponse (affiché discrètement sous chaque bulle).
enum AnswerSource: String {
    case chatgpt, apple, local
    var label: String {
        switch self {
        case .chatgpt: return "ChatGPT"
        case .apple: return "Apple Intelligence"
        case .local: return "Calculé sur l'iPhone"
        }
    }
}

/// Clé API OpenAI : dans le Trousseau de cet iPhone uniquement (ni iCloud, ni sauvegarde JSON de l'app).
/// Lisible écran verrouillé après le premier déverrouillage, pour que Siri fonctionne en arrière-plan.
enum OpenAIKeyStore {
    private static let base: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.lahbib.mgehstracker.openai",
        kSecAttrAccount as String: "api-key",
    ]

    static func load() -> String? {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        delete()
        var q = base
        q[kSecValueData as String] = Data(key.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete() { SecItemDelete(base as CFDictionary) }
}

enum ChatGPTError: Error {
    case network, timeout, http(Int), empty

    var message: String {
        switch self {
        case .network: return "Pas de connexion à OpenAI. Vérifie le réseau."
        case .timeout: return "OpenAI n'a pas répondu à temps."
        case .http(401): return "Clé refusée par OpenAI. Vérifie que tu l'as copiée en entier."
        case .http(403), .http(404): return "Cette clé n'a pas accès au modèle \(ChatGPTClient.model)."
        case .http(429): return "Quota ou crédit OpenAI épuisé, ou trop de demandes. Vérifie la facturation de ton compte OpenAI."
        case .http(let c): return "OpenAI a répondu par une erreur (\(c)). Réessaie plus tard."
        case .empty: return "OpenAI a renvoyé une réponse vide."
        }
    }
}

/// Appel à l'API Responses d'OpenAI. Aucune dépendance, aucune donnée conservée sur l'iPhone.
enum ChatGPTClient {
    static let model = "gpt-6-luna"
    private static let endpoint = URL(string: "https://api.openai.com/v1/responses")!

    struct Turn { let role: String; let text: String }

    private struct Reply: Decodable {
        struct Item: Decodable { let type: String; let content: [Part]? }
        struct Part: Decodable { let type: String; let text: String? }
        let status: String?
        let output: [Item]
    }

    static func send(key: String, instructions: String, turns: [Turn], timeout: TimeInterval) async throws -> String {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": model,
            "instructions": instructions,
            "input": turns.map { ["role": $0.role, "content": $0.text] },
            "reasoning": ["effort": "none"],
            "max_output_tokens": 500,
            "store": false,
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let conf = URLSessionConfiguration.ephemeral
        conf.timeoutIntervalForRequest = timeout
        conf.timeoutIntervalForResource = timeout     // durée totale maximale
        conf.waitsForConnectivity = false             // hors ligne : échec immédiat, donc repli immédiat
        let session = URLSession(configuration: conf)
        defer { session.finishTasksAndInvalidate() }

        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: req) }
        catch let e as URLError { throw e.code == .timedOut ? ChatGPTError.timeout : ChatGPTError.network }

        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw ChatGPTError.http(code) }
        guard let r = try? JSONDecoder().decode(Reply.self, from: data), r.status != "incomplete" else { throw ChatGPTError.empty }
        let text = r.output.filter { $0.type == "message" }
            .flatMap { $0.content ?? [] }
            .filter { $0.type == "output_text" }
            .compactMap(\.text).joined()
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !MGEHSAssistantService.estIllisible(text) else { throw ChatGPTError.empty }
        return text
    }
}

/// Mode optionnel « Suggestions ChatGPT », avec repli silencieux sur les réponses calculées sur l'iPhone.
@MainActor
final class MGEHSSuggestionService: ObservableObject {
    static let shared = MGEHSSuggestionService()

    @Published var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "chatgpt.enabled") } }
    @Published private(set) var hasKey: Bool

    private init() {
        enabled = UserDefaults.standard.bool(forKey: "chatgpt.enabled")
        hasKey = OpenAIKeyStore.load() != nil
    }

    var isActive: Bool { enabled && hasKey }

    @discardableResult
    func saveKey(_ raw: String) -> Bool {
        let k = raw.components(separatedBy: .whitespacesAndNewlines).joined()
        guard !k.isEmpty else { return false }
        hasKey = OpenAIKeyStore.save(k)
        return hasKey
    }

    func deleteKey() { OpenAIKeyStore.delete(); hasKey = false; enabled = false }

    private static let instructions = """
    Tu es l'assistant d'une application de suivi pour un SUV hybride rechargeable MG EHS, en France. \
    Réponds en français, en tutoyant, de façon concrète et concise, en texte simple sans titre, liste ni Markdown. \
    L'état de la voiture est fourni en JSON : utilise uniquement ces valeurs, sans en inventer ni les modifier. \
    Si « Réponse calculée » est fournie, sa conclusion et ses chiffres font foi : reformule-la et ajoute au plus un ou deux conseils utiles. \
    Si une donnée manque, dis-le. Tu ne peux déclencher aucune action sur la voiture. \
    Pour les freins ou les pneus, conseille un professionnel en cas de doute.
    """

    /// Réponse de ChatGPT, ou nil (mode désactivé, pas de clé, hors ligne, erreur ou délai dépassé).
    func suggestion(_ question: String, topic: AssistantTopic?, followUp: AssistantFollowUp? = nil, snapshot: MGEHSSnapshot,
                    history: [ChatGPTClient.Turn] = [], vocal: Bool = false) async -> String? {
        guard isActive, let key = OpenAIKeyStore.load() else { return nil }
        let snap = snapshot.anonymise
        var prompt = "État de la voiture :\n\(snap.json())"
        if let t = topic { prompt += "\n\nRéponse calculée : " + (followUp.map { MGEHSAssistantService.followUp($0, t, snap) } ?? MGEHSAssistantService.answer(t, snap)) }
        prompt += "\n\nQuestion : " + question
        let limite = vocal ? " La réponse sera lue par Siri : 2 phrases courtes maximum, sans symbole ni abréviation." : " 5 phrases maximum."
        return try? await ChatGPTClient.send(key: key, instructions: Self.instructions + limite,
                                             turns: history + [.init(role: "user", text: prompt)], timeout: vocal ? 6 : 10)
    }

    /// Réponse à un sujet connu : ChatGPT si possible, sinon le calcul local.
    func answer(_ topic: AssistantTopic, question: String, vocal: Bool) async -> String {
        let snap = MGEHSAssistantService.snapshot()
        if let t = await suggestion(question, topic: topic, snapshot: snap, vocal: vocal) { return t }
        return MGEHSAssistantService.answer(topic, snap, court: vocal)
    }

    /// Question libre posée à Siri : ChatGPT, puis calcul local, puis Apple Intelligence.
    func freeAnswer(_ question: String) async -> String {
        let snap = MGEHSAssistantService.snapshot()
        if let t = await suggestion(question, topic: MGEHSAssistantService.topic(for: question), snapshot: snap, vocal: true) { return t }
        if let t = MGEHSAssistantService.localAnswer(question, court: true) { return t }
        return await AssistantModel.oneShot(question, snapshot: snap)
            ?? "Je n'ai pas compris la question. Demande par exemple l'autonomie, la batterie, l'entretien ou ta semaine."
    }

    /// Bouton « Tester » des réglages : nil si tout va bien, sinon le problème en clair.
    func test() async -> String? {
        guard let key = OpenAIKeyStore.load() else { return "Enregistre d'abord une clé." }
        do {
            _ = try await ChatGPTClient.send(key: key, instructions: "Réponds uniquement : OK", turns: [.init(role: "user", text: "Test")], timeout: 12)
            return nil
        } catch let e as ChatGPTError { return e.message } catch { return ChatGPTError.network.message }
    }
}
