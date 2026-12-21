import SwiftUI
import AVFoundation
import AppIntents

/// Lecture à voix haute (voix système française).
@MainActor
final class VoiceReader: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = VoiceReader()
    @Published var speaking = false
    private let synth = AVSpeechSynthesizer()
    override init() { super.init(); synth.delegate = self }

    func speak(_ text: String) {
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "fr-FR")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.97
        speaking = true
        synth.speak(u)
    }
    func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        speaking = false
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false; try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }
}

extension AppStore {
    /// Le point complet de la voiture, rédigé pour être dit à voix haute.
    var voiceBriefing: String {
        var p: [String] = []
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

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: AppStore.shared.voiceBriefing))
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
                    Text(voice.speaking ? "Arrêter" : "Écouter le point").font(.subheadline.weight(.semibold))
                    Spacer()
                }
                .padding(12).glass(radius: 18)
            }
            .buttonStyle(PressScaleStyle())
            Text("Dis aussi « Dis Siri, fais le point avec MG EHS » : Siri lit la batterie, le carburant, l'entretien et les alertes.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onDisappear { voice.stop() }
    }
}
