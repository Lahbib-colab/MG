import SwiftUI
import AVFoundation
import AppIntents

/// Lecture à voix haute : meilleure voix française installée (Premium > Améliorée > Standard), pauses entre les phrases,
/// vitesse et voix réglables.
@MainActor
final class VoiceReader: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = VoiceReader()
    @Published var speaking = false
    @Published var rate: Double { didSet { UserDefaults.standard.set(rate, forKey: "voice.rate") } }
    @Published var voiceID: String { didSet { UserDefaults.standard.set(voiceID, forKey: "voice.id") } }  // "" = automatique
    private let synth = AVSpeechSynthesizer()
    private var remaining = 0

    override init() {
        let r = UserDefaults.standard.double(forKey: "voice.rate")
        rate = r == 0 ? 1.0 : r
        voiceID = UserDefaults.standard.string(forKey: "voice.id") ?? ""
        super.init()
        synth.delegate = self
    }

    static func qualityRank(_ v: AVSpeechSynthesisVoice) -> Int {
        switch v.quality { case .premium: return 3; case .enhanced: return 2; default: return 1 }
    }
    static func qualityLabel(_ v: AVSpeechSynthesisVoice) -> String {
        switch v.quality { case .premium: return "Premium"; case .enhanced: return "Améliorée"; default: return "Standard" }
    }
    /// Voix françaises installées, meilleure qualité d'abord.
    static var frenchVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("fr") }
            .sorted { (qualityRank($0), $0.language == "fr-FR" ? 1 : 0) > (qualityRank($1), $1.language == "fr-FR" ? 1 : 0) }
    }
    var currentVoice: AVSpeechSynthesisVoice? {
        if !voiceID.isEmpty, let v = AVSpeechSynthesisVoice(identifier: voiceID) { return v }
        return Self.frenchVoices.first ?? AVSpeechSynthesisVoice(language: "fr-FR")
    }

    func speak(_ text: String) {
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        // une énoncé par phrase : respiration naturelle entre les phrases
        let sentences = text.replacingOccurrences(of: "\n", with: " ")
            .components(separatedBy: CharacterSet(charactersIn: ".!?"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let voice = currentVoice
        remaining = sentences.count
        guard remaining > 0 else { return }
        speaking = true
        for sentence in sentences {
            let u = AVSpeechUtterance(string: sentence + ".")
            u.voice = voice
            u.rate = min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * Float(rate))
            u.pitchMultiplier = 1.02
            u.postUtteranceDelay = 0.28
            synth.speak(u)
        }
    }
    func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        remaining = 0; speaking = false
    }
    private func oneDone() {
        remaining = max(0, remaining - 1)
        if remaining == 0 {
            speaking = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.oneDone() } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in self.oneDone() } }
}

/// Sujets que Siri sait détailler : « Donne-moi le carburant avec MG EHS ».
enum InfoTopic: String, AppEnum, CaseIterable {
    case point, batterie, carburant, autonomie, entretien, tempsDeCharge, alertes, consommation, cout, dernierTrajet, semaine, kilometrage, pneus
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Sujet"
    static let caseDisplayRepresentations: [InfoTopic: DisplayRepresentation] = [
        .point: "le point", .batterie: "le niveau de batterie",
        .carburant: "le carburant", .autonomie: "l'autonomie", .entretien: "l'entretien", .tempsDeCharge: "le temps de charge",
        .alertes: "les alertes", .consommation: "la consommation", .cout: "le coût aux 100", .dernierTrajet: "le dernier trajet",
        .semaine: "la semaine", .kilometrage: "le kilométrage", .pneus: "les pneus",
    ]
    var label: String {
        switch self {
        case .point: return "Le point"; case .batterie: return "Batterie"
        case .carburant: return "Carburant"; case .autonomie: return "Autonomie"; case .entretien: return "Entretien"
        case .tempsDeCharge: return "Temps de charge"; case .alertes: return "Alertes"; case .consommation: return "Consommation"
        case .cout: return "Coût aux 100"; case .dernierTrajet: return "Dernier trajet"; case .semaine: return "Ma semaine"
        case .kilometrage: return "Kilométrage"; case .pneus: return "Pneus"
        }
    }
    var icon: String {
        switch self {
        case .point: return "speaker.wave.3.fill"; case .batterie: return "battery.75percent"
        case .carburant: return "fuelpump.fill"; case .autonomie: return "gauge.with.dots.needle.67percent"; case .entretien: return "wrench.and.screwdriver.fill"
        case .tempsDeCharge: return "clock.fill"; case .alertes: return "exclamationmark.triangle.fill"; case .consommation: return "leaf.fill"
        case .cout: return "eurosign.circle.fill"; case .dernierTrajet: return "location.fill"; case .semaine: return "calendar"
        case .kilometrage: return "speedometer"; case .pneus: return "circle.circle"
        }
    }
}

private func dur(_ minutes: Double) -> String {
    let m = Int(minutes.rounded())
    if m < 60 { return "\(m) minutes" }
    let h = m / 60, r = m % 60
    return r == 0 ? "\(h) heures" : "\(h) heures \(r)"
}

extension AppStore {
    /// Réponse détaillée sur un sujet, rédigée pour être dite.
    func voiceAnswer(_ topic: InfoTopic) -> String {
        switch topic {
        case .point: return voiceBriefing
        case .batterie:
            guard let soc = socNow() else { return "Je n'ai pas encore de relevé de batterie." }
            return "La batterie est à \(Int(soc.rounded())) pour cent" + (electricKm().map { ", soit environ \(Int($0.rounded())) kilomètres en électrique" } ?? "") + (isCharging ? ". La voiture est en charge." : ".")
        case .carburant:
            guard let l = fuelLiters else { return "Je n'ai pas encore de relevé de carburant. Fais un relevé dans l'onglet Conso." }
            return "Il reste environ \(Int(l.rounded())) litres" + (fuelKm.map { ", soit environ \(Int($0.rounded())) kilomètres" } ?? "") + "."
        case .autonomie:
            let ev = electricKm().map { Int($0.rounded()) }
            if settings.driveMode == .hybrid, let c = combinedKm {
                return "En mode hybride, l'autonomie totale est d'environ \(Int(c.rounded())) kilomètres" + (ev.map { ", dont \($0) en électrique" } ?? "") + "."
            }
            guard let e = ev else { return "Je n'ai pas encore de relevé de batterie." }
            return "En mode électrique, il reste environ \(e) kilomètres" + (fuelKm.map { ", plus \(Int($0.rounded())) kilomètres de carburant ensuite" } ?? "") + "."
        case .entretien:
            let set = data.settings
            let sts = data.maint.map { ($0, Maintenance.status($0, odo: set.odo, reg: set.regDate)) }
            guard let n = sts.filter({ $0.1.state != .unknown }).min(by: { ($0.1.remKm ?? 1e9) < ($1.1.remKm ?? 1e9) }) else { return "Aucun entretien à signaler pour l'instant." }
            var t = "Prochain entretien : \(n.0.name)"
            if let r = n.1.remKm { t += r < 0 ? ", en retard de \(Int(-r)) kilomètres" : ", dans \(Int(r)) kilomètres" }
            if let d = n.1.remDays, d < 400 { t += d < 0 ? ", échéance dépassée" : ", ou dans \(d) jours" }
            return t + "."
        case .tempsDeCharge:
            guard let soc = socNow() else { return "Je n'ai pas encore de relevé de batterie." }
            if let c = data.charge {
                let p = ChargeParams(usableKWh: data.settings.usableKWh, powerKW: c.powerKW, efficiency: c.efficiency, kCharge: c.kCharge)
                let total = BatteryEstimator.minutes(from: c.soc0, to: 100, p)
                let left = max(0, total - Date().timeIntervalSince(c.start) / 60)
                let fin = c.start.addingTimeInterval(total * 60).formatted(date: .omitted, time: .shortened)
                return "Charge en cours, batterie à \(Int(soc.rounded())) pour cent. Il reste environ \(dur(left)), fin vers \(fin)."
            }
            return "La voiture n'est pas en charge. Une charge complète depuis \(Int(soc.rounded())) pour cent prendrait environ \(dur(chargeMinutes(from: soc, to: 100)))."
        case .alertes:
            return alerts.isEmpty ? "Aucune alerte en cours." : "Alertes en cours : " + alerts.prefix(4).joined(separator: ". ") + "."
        case .consommation:
            let c = consumption()
            guard let a = c.avg else { return "Pas assez de pleins enregistrés pour calculer la consommation." }
            return "Ta consommation moyenne de carburant est de \(String(format: "%.1f", a)) litres aux cent kilomètres."
        case .cout:
            let c = consumption()
            guard let x = c.cost100 else { return "Pas assez de données pour calculer le coût aux cent kilomètres." }
            return "Le coût moyen est de \(String(format: "%.1f", x)) euros aux cent kilomètres."
        case .dernierTrajet:
            guard let t = data.trips.max(by: { $0.end < $1.end }) else { return "Aucun trajet enregistré pour l'instant." }
            var s = "Dernier trajet : \(Int(t.km.rounded())) kilomètres, vitesse moyenne \(Int(t.avgKmh.rounded())) kilomètres par heure"
            s += ", le " + t.end.formatted(.dateTime.weekday(.wide).day().month(.wide))
            return s + "."
        case .semaine:
            let week = data.trips.filter { Date().timeIntervalSince($0.end) < 7 * 86400 }
            guard !week.isEmpty else { return "Aucun trajet sur les sept derniers jours." }
            return "Sur sept jours : \(week.count) trajet\(week.count > 1 ? "s" : ""), \(Int(week.map(\.km).reduce(0, +).rounded())) kilomètres."
        case .kilometrage:
            return "Le compteur indique environ \(Int(settings.odo.rounded())) kilomètres."
        case .pneus:
            return "Pneus : " + tyreSummary + "."
        }
    }

    var voiceGreeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return (h < 5 || h >= 18 ? "Bonsoir" : "Bonjour") + ", voici le point sur ta MG."
    }

    /// Le point complet de la voiture, rédigé pour être dit à voix haute.
    var voiceBriefing: String {
        var p: [String] = [voiceGreeting]
        let ev = electricKm().map { Int($0.rounded()) }
        if let soc = socNow() {
            var t = "La batterie est à \(Int(soc.rounded())) pour cent"
            if let e = ev { t += ", soit environ \(e) kilomètres en électrique" }
            if data.charge != nil { t += ". La voiture est en charge" }
            p.append(t + ".")
        } else {
            p.append("Je n'ai pas encore de relevé de batterie.")
        }
        if let l = fuelLiters {
            var t = "Il reste environ \(Int(l.rounded())) litres de carburant"
            if let k = fuelKm { t += ", soit \(Int(k.rounded())) kilomètres" }
            p.append(t + ".")
        }
        if settings.driveMode == .hybrid, let c = combinedKm {
            p.append("En mode hybride, l'autonomie totale est d'environ \(Int(c.rounded())) kilomètres.")
        }
        let set = data.settings
        let sts = data.maint.map { ($0, Maintenance.status($0, odo: set.odo, reg: set.regDate)) }
        if let n = sts.filter({ $0.1.state != .unknown }).min(by: { ($0.1.remKm ?? 1e9) < ($1.1.remKm ?? 1e9) }) {
            var t = "Prochain entretien : \(n.0.name)"
            if let r = n.1.remKm { t += r < 0 ? ", en retard de \(Int(-r)) kilomètres" : ", dans \(Int(r)) kilomètres" }
            p.append(t + ".")
        }
        if !alerts.isEmpty { p.append("Attention : " + alerts.prefix(3).joined(separator: ". ") + ".") }
        let week = data.trips.filter { Date().timeIntervalSince($0.end) < 7 * 86400 }
        if !week.isEmpty {
            p.append("Sur les sept derniers jours, \(week.count) trajet\(week.count > 1 ? "s" : ""), pour \(Int(week.map(\.km).reduce(0, +).rounded())) kilomètres.")
        }
        return p.joined(separator: " ")
    }
}

struct BriefingIntent: AppIntent {
    static let title: LocalizedStringResource = "Faire le point"
    static let description = IntentDescription("Lit à voix haute la batterie, le carburant, l'autonomie, l'entretien et les alertes.")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: AppStore.shared.voiceBriefing))
    }
}

struct InfoIntent: AppIntent {
    static let title: LocalizedStringResource = "Demander une info"
    static let description = IntentDescription("Lit à voix haute une information précise : carburant, autonomie, entretien, alertes, dernier trajet…")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Sujet") var topic: InfoTopic

    static var parameterSummary: some ParameterSummary { Summary("Donne-moi \(\.$topic)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: AppStore.shared.voiceAnswer(topic)))
    }
}

/// Carte « Point vocal » : lit le point de la voiture à voix haute, sans Apple Intelligence.
struct VoiceBriefingCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var voice = VoiceReader.shared

    var body: some View {
        GlassCard(title: "Point vocal", subtitle: "voix de l'iPhone") {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if voice.speaking { voice.stop() } else { voice.speak(store.voiceBriefing) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: voice.speaking ? "stop.fill" : "speaker.wave.3.fill").contentTransition(.symbolEffect(.replace))
                    Text(voice.speaking ? "Arrêter" : "Écouter le point complet").font(.subheadline.weight(.semibold))
                    Spacer()
                }
                .padding(12).frame(maxWidth: .infinity).glass(radius: 18)
            }
            .buttonStyle(PressScaleStyle())

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(InfoTopic.allCases.filter { $0 != .point }, id: \.self) { t in
                        Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); voice.speak(store.voiceAnswer(t)) } label: {
                            Label(t.label, systemImage: t.icon).font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 8).glass(radius: 16)
                        }
                        .buttonStyle(PressScaleStyle())
                    }
                }
            }

            Picker("Vitesse", selection: $voice.rate) {
                Text("Lent").tag(0.85); Text("Normal").tag(1.0); Text("Rapide").tag(1.15)
            }
            .pickerStyle(.segmented)

            Menu {
                Button { voice.voiceID = "" } label: { Label("Automatique (la meilleure)", systemImage: voice.voiceID.isEmpty ? "checkmark" : "wand.and.stars") }
                ForEach(VoiceReader.frenchVoices, id: \.identifier) { v in
                    Button { voice.voiceID = v.identifier } label: {
                        Label("\(v.name) · \(VoiceReader.qualityLabel(v))", systemImage: voice.voiceID == v.identifier ? "checkmark" : "person.wave.2")
                    }
                }
            } label: {
                HStack {
                    Label("Voix : " + (voice.currentVoice.map { "\($0.name) · \(VoiceReader.qualityLabel($0))" } ?? "—"), systemImage: "person.wave.2.fill")
                        .font(.footnote.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.tertiary)
                }
                .padding(12).glass(radius: 16)
            }

            if VoiceReader.frenchVoices.allSatisfy({ VoiceReader.qualityRank($0) < 2 }) {
                Text("Pour une voix plus naturelle : Réglages › Accessibilité › Contenu énoncé › Voix › Français, puis télécharge une voix Améliorée ou Premium.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button {
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            } label: {
                Label("Réglages Siri de l'app", systemImage: "gearshape.fill").font(.footnote.weight(.semibold))
            }.buttonStyle(.bordered)
            Text("Siri ne répond que si la phrase contient le nom de l'app : « … avec MG EHS » ou « … dans MG EHS ». Si rien ne marche : ouvre l'app une fois, ouvre Réglages Siri de l'app et active « Utiliser avec Demander à Siri », puis réessaie après une minute. Tu peux aussi dire « Mon MG » ou « MG Tracker » à la place du nom.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Avec Siri : « Fais le point avec MG EHS », « Dois-je recharger avec MG EHS », « Résume ma semaine avec MG EHS », « Donne-moi les alertes avec MG EHS »… Siri parle avec sa propre voix, réglée dans Réglages › Siri.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onDisappear { voice.stop() }
    }
}
