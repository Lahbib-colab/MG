import SwiftUI
import Foundation
import AVFoundation
import AudioToolbox
import UIKit
import UserNotifications

// MARK: - Sons de notification

/// Sons proposés pour les notifications. Les sons personnalisés sont synthétisés au premier lancement
/// dans Library/Sounds (dossier que iOS lit pour les sons de notification) : aucun fichier audio à embarquer.
enum NotifSound: String, Codable, CaseIterable, Identifiable {
    case system, carillon, cristal, pulsation, radar, fanfare, alerte, bip, vibration, silence

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "Son iOS par défaut"
        case .carillon: return "Carillon"
        case .cristal: return "Cristal"
        case .pulsation: return "Pulsation"
        case .radar: return "Radar"
        case .fanfare: return "Fanfare"
        case .alerte: return "Alerte"
        case .bip: return "Double bip"
        case .vibration: return "Vibration seule"
        case .silence: return "Silencieux"
        }
    }

    var detail: String {
        switch self {
        case .system: return "Le son standard de ton iPhone"
        case .carillon: return "Trois notes de cloche, douces"
        case .cristal: return "Deux notes aiguës et claires"
        case .pulsation: return "Trois battements graves"
        case .radar: return "Deux pings de sonar"
        case .fanfare: return "Arpège montant, très net"
        case .alerte: return "Deux tons alternés, difficile à rater"
        case .bip: return "Deux bips courts"
        case .vibration: return "Son quasi inaudible, la vibration fait le travail"
        case .silence: return "Bannière uniquement, ni son ni vibration"
        }
    }

    var icon: String {
        switch self {
        case .system: return "bell.fill"
        case .carillon: return "bell.badge.fill"
        case .cristal: return "sparkles"
        case .pulsation: return "waveform.path"
        case .radar: return "dot.radiowaves.left.and.right"
        case .fanfare: return "music.note"
        case .alerte: return "exclamationmark.triangle.fill"
        case .bip: return "speaker.wave.2.fill"
        case .vibration: return "iphone.radiowaves.left.and.right"
        case .silence: return "bell.slash.fill"
        }
    }

    var fileName: String? {
        switch self {
        case .system, .silence: return nil
        default: return "mgehs_" + rawValue + ".wav"
        }
    }

    /// Son à attacher à une notification (nil = aucun son).
    var unSound: UNNotificationSound? {
        switch self {
        case .system: return UNNotificationSound.default
        case .silence: return nil
        default: return UNNotificationSound(named: UNNotificationSoundName(fileName ?? ""))
        }
    }
}

// MARK: - Types de notification

enum NotifKind: String, CaseIterable, Identifiable {
    case charge, lowSoc, fuel, maint, tyres

    var id: String { rawValue }

    var title: String {
        switch self {
        case .charge: return "Fin de charge"
        case .lowSoc: return "Batterie basse"
        case .fuel: return "Réserve de carburant"
        case .maint: return "Rappels d’entretien"
        case .tyres: return "Pneus à contrôler"
        }
    }

    var icon: String {
        switch self {
        case .charge: return "bolt.fill"
        case .lowSoc: return "battery.25percent"
        case .fuel: return "fuelpump.fill"
        case .maint: return "wrench.and.screwdriver.fill"
        case .tyres: return "circle.dashed"
        }
    }

    var tint: Color {
        switch self {
        case .charge: return .green
        case .lowSoc: return .red
        case .fuel: return .orange
        case .maint: return .blue
        case .tyres: return .purple
        }
    }

    var enabled: WritableKeyPath<VehicleSettings, Bool> {
        switch self {
        case .charge: return \VehicleSettings.notifCharge
        case .lowSoc: return \VehicleSettings.notifLowSoc
        case .fuel: return \VehicleSettings.notifFuel
        case .maint: return \VehicleSettings.notifMaint
        case .tyres: return \VehicleSettings.notifTyres
        }
    }

    var sound: WritableKeyPath<VehicleSettings, NotifSound> {
        switch self {
        case .charge: return \VehicleSettings.soundCharge
        case .lowSoc: return \VehicleSettings.soundLowSoc
        case .fuel: return \VehicleSettings.soundFuel
        case .maint: return \VehicleSettings.soundMaint
        case .tyres: return \VehicleSettings.soundTyres
        }
    }

    var sampleTitle: String {
        switch self {
        case .charge: return "Recharge terminée"
        case .lowSoc: return "Batterie faible"
        case .fuel: return "Réserve de carburant"
        case .maint: return "Entretien à prévoir"
        case .tyres: return "Pneus à contrôler"
        }
    }

    var sampleBody: String {
        switch self {
        case .charge: return "La batterie de ta MG est pleine (100 %)."
        case .lowSoc: return "Il reste environ 18 % de batterie."
        case .fuel: return "Autonomie carburant d'environ 70 km."
        case .maint: return "Vidange dans 400 km."
        case .tyres: return "Pression à vérifier sur au moins un pneu."
        }
    }
}

// MARK: - Vibreur

enum HapticPattern: String, Codable, CaseIterable, Identifiable {
    case none, leger, fort, double, triple, crescendo

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Aucune"
        case .leger: return "Légère"
        case .fort: return "Forte"
        case .double: return "Double tap"
        case .triple: return "Triple tap"
        case .crescendo: return "Crescendo"
        }
    }

    /// Joue le motif (retour haptique du Taptic Engine, app ouverte).
    func play() {
        let steps: [(Double, UIImpactFeedbackGenerator.FeedbackStyle)]
        switch self {
        case .none: return
        case .leger: steps = [(0, .light)]
        case .fort: steps = [(0, .heavy)]
        case .double: steps = [(0, .medium), (0.18, .medium)]
        case .triple: steps = [(0, .medium), (0.15, .medium), (0.30, .medium)]
        case .crescendo: steps = [(0, .light), (0.16, .medium), (0.32, .heavy)]
        }
        DispatchQueue.main.async {
            for step in steps {
                DispatchQueue.main.asyncAfter(deadline: .now() + step.0) {
                    let g = UIImpactFeedbackGenerator(style: step.1)
                    g.prepare()
                    g.impactOccurred()
                }
            }
        }
    }
}

// MARK: - Bibliothèque de sons

enum SoundLibrary {
    private static let rate = 22050.0
    private static var player: AVAudioPlayer?

    static var directory: URL {
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        return lib.appendingPathComponent("Sounds", isDirectory: true)
    }

    /// Écrit les sons manquants dans Library/Sounds.
    static func install() {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        for s in NotifSound.allCases {
            guard let name = s.fileName else { continue }
            let url = directory.appendingPathComponent(name)
            if fm.fileExists(atPath: url.path) { continue }
            try? wav(samples(for: s)).write(to: url, options: .atomic)
        }
    }

    /// Écoute un son (réglages).
    static func preview(_ s: NotifSound) {
        switch s {
        case .silence:
            return
        case .system:
            AudioServicesPlaySystemSound(1007)
        default:
            install()
            guard let name = s.fileName else { return }
            let url = directory.appendingPathComponent(name)
            try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            player = try? AVAudioPlayer(contentsOf: url)
            player?.prepareToPlay()
            player?.play()
        }
    }

    // MARK: Synthèse

    private static func samples(for s: NotifSound) -> [Float] {
        var b = [Float](repeating: 0, count: Int(rate * 3))
        var maxN = 0

        func add(_ f: Double, _ t0: Double, _ d: Double, _ amp: Float, decay: Double = 4,
                 partials: [(Double, Float)] = [(1, 1)]) {
            let n0 = Int(t0 * rate)
            let n = Int(d * rate)
            let gain = max(0.0001, partials.reduce(Float(0)) { $0 + $1.1 })
            for i in 0..<n {
                let idx = n0 + i
                if idx >= b.count { break }
                let t = Double(i) / rate
                let attack = Float(min(1.0, t / 0.004))
                let release = Float(min(1.0, Double(n - i) / (0.012 * rate)))
                let env = attack * release * Float(exp(-decay * t / d))
                var v: Float = 0
                for p in partials { v += p.1 * Float(sin(2.0 * Double.pi * f * p.0 * t)) }
                b[idx] += amp * env * v / gain
            }
            maxN = max(maxN, min(b.count, n0 + n))
        }

        let bell: [(Double, Float)] = [(1, 1), (2.76, 0.35), (5.4, 0.12)]
        switch s {
        case .carillon:
            add(1046.5, 0.00, 1.3, 0.8, decay: 4, partials: bell)
            add(1318.5, 0.20, 1.3, 0.8, decay: 4, partials: bell)
            add(1568.0, 0.40, 1.8, 0.8, decay: 4, partials: bell)
        case .cristal:
            add(2093.0, 0.00, 1.1, 0.7, decay: 5, partials: [(1, 1), (1.5, 0.3)])
            add(2637.0, 0.22, 1.4, 0.7, decay: 5, partials: [(1, 1), (1.5, 0.3)])
        case .pulsation:
            for k in 0..<3 { add(330, Double(k) * 0.36, 0.32, 0.9, decay: 6, partials: [(1, 1), (2, 0.3)]) }
        case .radar:
            add(880, 0.0, 0.9, 0.8, decay: 6, partials: [(1, 1), (2, 0.2)])
            add(880, 0.9, 0.9, 0.8, decay: 6, partials: [(1, 1), (2, 0.2)])
        case .fanfare:
            let h: [(Double, Float)] = [(1, 1), (2, 0.4), (3, 0.2)]
            add(523.25, 0.00, 0.30, 0.8, decay: 2, partials: h)
            add(659.25, 0.13, 0.30, 0.8, decay: 2, partials: h)
            add(783.99, 0.26, 0.30, 0.8, decay: 2, partials: h)
            add(1046.5, 0.39, 1.00, 0.8, decay: 3, partials: h)
        case .alerte:
            for k in 0..<6 { add(k % 2 == 0 ? 660 : 880, Double(k) * 0.22, 0.2, 0.8, decay: 1.5, partials: [(1, 1), (3, 0.15)]) }
        case .bip:
            add(1000, 0.00, 0.12, 0.8, decay: 0.8)
            add(1000, 0.20, 0.12, 0.8, decay: 0.8)
        case .vibration:
            add(60, 0.0, 0.5, 0.04, decay: 0.1)
        case .system, .silence:
            break
        }
        return Array(b.prefix(max(1, maxN)))
    }

    private static func wav(_ x: [Float]) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { var l = v.littleEndian; d.append(Data(bytes: &l, count: 4)) }
        func u16(_ v: UInt16) { var l = v.littleEndian; d.append(Data(bytes: &l, count: 2)) }
        let bytes = x.count * 2
        d.append("RIFF".data(using: .ascii)!)
        u32(UInt32(36 + bytes))
        d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!)
        u32(16); u16(1); u16(1)
        u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
        d.append("data".data(using: .ascii)!)
        u32(UInt32(bytes))
        for v in x {
            var s = Int16(max(-1, min(1, v)) * 32767).littleEndian
            d.append(Data(bytes: &s, count: 2))
        }
        return d
    }
}
