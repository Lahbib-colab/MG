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
    case system, aurore, zenith, recharge, carillon, cristal, marimba, gong, pulsation, radar, fanfare, alerte, bip, vibration, silence

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "Son iOS par défaut"
        case .aurore: return "Aurore"
        case .zenith: return "Zénith"
        case .recharge: return "Recharge"
        case .marimba: return "Marimba"
        case .gong: return "Gong"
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
        case .aurore: return "Accord chaud et lumineux qui se lève, avec une cloche"
        case .zenith: return "Gamme de notes de verre qui montent en scintillant"
        case .recharge: return "Souffle électrique ascendant, finale cristalline"
        case .carillon: return "Quatre cloches fines, réverbération de salle"
        case .cristal: return "Deux notes de verre, claires et très aiguës"
        case .marimba: return "Trois notes boisées, rondes et chaleureuses"
        case .gong: return "Gong grave et profond, long et élégant"
        case .pulsation: return "Deux battements graves et feutrés"
        case .radar: return "Deux pings de sonar avec écho"
        case .fanfare: return "Arpège de cuivres, final plein et net"
        case .alerte: return "Deux tons alternés, urgent mais propre"
        case .bip: return "Deux bips courts et nets"
        case .vibration: return "Son quasi inaudible, la vibration fait le travail"
        case .silence: return "Bannière uniquement, ni son ni vibration"
        }
    }

    var icon: String {
        switch self {
        case .system: return "bell.fill"
        case .aurore: return "sunrise.fill"
        case .zenith: return "sparkles"
        case .recharge: return "bolt.fill"
        case .carillon: return "bell.badge.fill"
        case .cristal: return "diamond.fill"
        case .marimba: return "pianokeys"
        case .gong: return "record.circle"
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
        default: return "mgehs_v2_" + rawValue + ".wav"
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
    case charge, lowSoc, fuel, maint, tyres, plan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .charge: return "Fin de charge"
        case .lowSoc: return "Batterie basse"
        case .fuel: return "Réserve de carburant"
        case .maint: return "Rappels d’entretien"
        case .tyres: return "Pneus à contrôler"
        case .plan: return "Recharge prévue"
        }
    }

    var icon: String {
        switch self {
        case .charge: return "bolt.fill"
        case .lowSoc: return "battery.25percent"
        case .fuel: return "fuelpump.fill"
        case .maint: return "wrench.and.screwdriver.fill"
        case .tyres: return "circle.dashed"
        case .plan: return "calendar.badge.clock"
        }
    }

    var tint: Color {
        switch self {
        case .charge: return .green
        case .lowSoc: return .red
        case .fuel: return .orange
        case .maint: return .blue
        case .tyres: return .purple
        case .plan: return .cyan
        }
    }

    var enabled: WritableKeyPath<VehicleSettings, Bool> {
        switch self {
        case .charge: return \VehicleSettings.notifCharge
        case .lowSoc: return \VehicleSettings.notifLowSoc
        case .fuel: return \VehicleSettings.notifFuel
        case .maint: return \VehicleSettings.notifMaint
        case .tyres: return \VehicleSettings.notifTyres
        case .plan: return \VehicleSettings.notifPlan
        }
    }

    var sound: WritableKeyPath<VehicleSettings, NotifSound> {
        switch self {
        case .charge: return \VehicleSettings.soundCharge
        case .lowSoc: return \VehicleSettings.soundLowSoc
        case .fuel: return \VehicleSettings.soundFuel
        case .maint: return \VehicleSettings.soundMaint
        case .tyres: return \VehicleSettings.soundTyres
        case .plan: return \VehicleSettings.soundPlan
        }
    }

    var sampleTitle: String {
        switch self {
        case .charge: return "Recharge terminée"
        case .lowSoc: return "Batterie faible"
        case .fuel: return "Réserve de carburant"
        case .maint: return "Entretien à prévoir"
        case .tyres: return "Pneus à contrôler"
        case .plan: return "Pense à brancher ce soir"
        }
    }

    var sampleBody: String {
        switch self {
        case .charge: return "La batterie de ta MG est pleine (100 %)."
        case .lowSoc: return "Il reste environ 18 % de batterie."
        case .fuel: return "Autonomie carburant d'environ 70 km."
        case .maint: return "Vidange dans 400 km."
        case .tyres: return "Pression à vérifier sur au moins un pneu."
        case .plan: return "Batterie prévue ≈ 35 % ce soir après 42 km."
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

// MARK: - Bibliothèque de sons (synthèse stéréo 44,1 kHz avec réverbération)

enum SoundLibrary {
    private static let rate = 44100.0
    private static var player: AVAudioPlayer?
    private static let lock = NSLock()

    static var directory: URL {
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        return lib.appendingPathComponent("Sounds", isDirectory: true)
    }

    /// Écrit les sons manquants dans Library/Sounds (en arrière-plan) et supprime l'ancienne génération.
    static func install() {
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
            if let old = try? fm.contentsOfDirectory(atPath: directory.path) {
                for f in old where f.hasPrefix("mgehs_") && !f.hasPrefix("mgehs_v2_") {
                    try? fm.removeItem(at: directory.appendingPathComponent(f))
                }
            }
            for s in NotifSound.allCases { ensure(s) }
        }
    }

    @discardableResult
    private static func ensure(_ s: NotifSound) -> URL? {
        guard let name = s.fileName else { return nil }
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        if fm.fileExists(atPath: url.path) { return url }
        let (l, r) = render(s)
        try? wav(l, r).write(to: url, options: .atomic)
        return url
    }

    /// Écoute un son (réglages).
    static func preview(_ s: NotifSound) {
        switch s {
        case .silence:
            return
        case .system:
            AudioServicesPlaySystemSound(1007)
        default:
            guard let url = ensure(s) else { return }
            try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            player = try? AVAudioPlayer(contentsOf: url)
            player?.prepareToPlay()
            player?.play()
        }
    }

    // MARK: Synthèse

    /// Partiel : (rapport de fréquence, amplitude, multiplicateur d'amortissement).
    private typealias Partial = (r: Double, a: Float, k: Double)

    private static let bellP: [Partial] = [(1, 1, 1), (2.01, 0.5, 1.8), (2.76, 0.28, 2.4), (4.07, 0.14, 3.4), (5.4, 0.07, 4.5)]
    private static let glassP: [Partial] = [(1, 1, 1), (2.0, 0.22, 1.5), (3.01, 0.10, 2.0)]
    private static let padP: [Partial] = [(1, 1, 1), (2, 0.32, 1.3), (3, 0.12, 1.6), (4, 0.05, 2)]
    private static let woodP: [Partial] = [(1, 1, 1), (4, 0.34, 6), (10, 0.10, 10)]
    private static let gongP: [Partial] = [(1, 1, 1), (1.5, 0.42, 1.1), (2.01, 0.5, 1.4), (2.52, 0.32, 1.8), (3.3, 0.2, 2.4), (4.7, 0.1, 3.2)]
    private static let brassP: [Partial] = [(1, 1, 1), (2, 0.6, 1.2), (3, 0.45, 1.4), (4, 0.3, 1.6), (5, 0.18, 2)]
    private static let subP: [Partial] = [(1, 1, 1), (2, 0.25, 2.5)]

    private final class Mix {
        let n: Int
        var l: [Float]
        var r: [Float]
        init(seconds: Double) { n = Int(seconds * SoundLibrary.rate); l = [Float](repeating: 0, count: n); r = l }

        /// Ajoute une note. f1 : fréquence finale pour un glissando exponentiel.
        func note(_ f: Double, _ t0: Double, _ d: Double, _ amp: Float, pan: Double = 0,
                  attack: Double = 0.004, decay: Double = 4, f1: Double? = nil, partials: [Partial]) {
            let rate = SoundLibrary.rate
            let n0 = Int(t0 * rate)
            let len = Int(d * rate)
            if len <= 0 { return }
            let gain = max(0.0001, partials.reduce(Float(0)) { $0 + $1.a })
            let gl = Float(cos((pan + 1) * Double.pi / 4)), gr = Float(sin((pan + 1) * Double.pi / 4))
            var phases = [Double](repeating: 0, count: partials.count)
            for i in 0..<len {
                let idx = n0 + i
                if idx >= n { break }
                let t = Double(i) / rate
                let a = Float(min(1.0, t / max(0.0005, attack)))
                let rel = Float(min(1.0, Double(len - i) / (0.02 * rate)))
                let fr = f1 == nil ? f : f * pow(f1! / f, t / d)
                var v: Float = 0
                for (k, p) in partials.enumerated() {
                    phases[k] += 2.0 * Double.pi * fr * p.r / rate
                    v += p.a * Float(exp(-decay * p.k * t / d)) * Float(sin(phases[k]))
                }
                let x = amp * a * rel * v / gain
                l[idx] += x * gl
                r[idx] += x * gr
            }
        }
    }

    /// Réverbération de Schroeder (peignes + passe-tout) ; renvoie la queue de réverbération.
    private static func reverb(_ x: [Float], delays: [Int], fb: Float, damp: Float) -> [Float] {
        var out = [Float](repeating: 0, count: x.count)
        for d in delays {
            var buf = [Float](repeating: 0, count: d)
            var idx = 0
            var lp: Float = 0
            for i in 0..<x.count {
                let y = buf[idx]
                lp = y * (1 - damp) + lp * damp
                buf[idx] = x[i] + lp * fb
                idx += 1
                if idx == d { idx = 0 }
                out[i] += y
            }
        }
        let sc = 1 / Float(delays.count)
        for i in 0..<out.count { out[i] *= sc }
        for d in [225, 556] {
            var buf = [Float](repeating: 0, count: d)
            var idx = 0
            for i in 0..<out.count {
                let b = buf[idx]
                let inp = out[i]
                out[i] = -0.5 * inp + b
                buf[idx] = inp + 0.5 * b
                idx += 1
                if idx == d { idx = 0 }
            }
        }
        return out
    }

    private static func render(_ s: NotifSound) -> ([Float], [Float]) {
        let m = Mix(seconds: 4.2)
        var wet: Float = 0.3
        switch s {
        case .aurore:
            wet = 0.5
            let chord: [(Double, Double)] = [(261.63, 0.00), (329.63, 0.07), (392.00, 0.14), (493.88, 0.21), (587.33, 0.28)]
            for (k, c) in chord.enumerated() {
                let pan = Double(k - 2) * 0.25
                m.note(c.0, c.1, 2.6, 0.55, pan: pan, attack: 0.28, decay: 1.6, partials: padP)
                m.note(c.0 * 1.004, c.1, 2.6, 0.35, pan: -pan, attack: 0.28, decay: 1.6, partials: padP)
            }
            m.note(1046.5, 0.85, 1.9, 0.5, pan: 0.1, decay: 4, partials: bellP)
        case .zenith:
            wet = 0.42
            let ladder: [Double] = [1046.5, 1174.7, 1318.5, 1568.0, 1760.0, 2093.0]
            for (k, f) in ladder.enumerated() {
                m.note(f, Double(k) * 0.085, 1.1, 0.5, pan: sin(Double(k)) * 0.5, decay: 4.5, partials: glassP)
            }
            m.note(2093.0, 0.55, 1.8, 0.45, decay: 4, partials: bellP)
            m.note(2637.0, 0.62, 1.8, 0.35, pan: 0.2, decay: 4, partials: glassP)
        case .recharge:
            wet = 0.35
            m.note(180, 0.0, 0.55, 0.5, attack: 0.05, decay: 1.5, f1: 900, partials: [(1, 1, 1), (2, 0.5, 1), (3, 0.3, 1)])
            m.note(360, 0.0, 0.55, 0.25, attack: 0.05, decay: 1.5, f1: 1800, partials: [(1, 1, 1), (1.5, 0.3, 1)])
            m.note(1568.0, 0.52, 1.5, 0.6, pan: -0.15, decay: 4, partials: bellP)
            m.note(2093.0, 0.64, 2.0, 0.6, pan: 0.15, decay: 4, partials: bellP)
        case .carillon:
            wet = 0.38
            let seq: [(Double, Double, Double, Double)] = [(1046.5, 0.00, -0.3, 0.7), (1318.5, 0.18, 0.0, 0.7),
                                                         (1568.0, 0.36, 0.3, 0.7), (2093.0, 0.58, 0.0, 0.8)]
            for q in seq { m.note(q.0, q.1, 2.4, Float(q.3), pan: q.2, decay: 4.5, partials: bellP) }
        case .cristal:
            wet = 0.45
            for dt in [1.0, 1.003] {
                m.note(2093.0 * dt, 0.00, 1.6, 0.4, pan: -0.25, decay: 4.5, partials: glassP)
                m.note(2637.0 * dt, 0.22, 2.0, 0.4, pan: 0.25, decay: 4.5, partials: glassP)
            }
        case .marimba:
            wet = 0.25
            m.note(523.25, 0.00, 0.7, 0.8, pan: -0.2, attack: 0.002, decay: 5, partials: woodP)
            m.note(659.25, 0.15, 0.7, 0.8, pan: 0.0, attack: 0.002, decay: 5, partials: woodP)
            m.note(783.99, 0.30, 1.1, 0.85, pan: 0.2, attack: 0.002, decay: 5, partials: woodP)
        case .gong:
            wet = 0.5
            m.note(110, 0.0, 3.4, 0.85, attack: 0.012, decay: 3.2, partials: gongP)
            m.note(55, 0.0, 3.0, 0.45, attack: 0.02, decay: 3, partials: subP)
        case .pulsation:
            wet = 0.22
            for t in [0.0, 0.30, 1.0, 1.30] {
                let soft: Float = (t == 0.30 || t == 1.30) ? 0.75 : 1
                m.note(78, t, 0.42, 0.95 * soft, attack: 0.004, decay: 4.5, f1: 44, partials: subP)
                m.note(150, t, 0.2, 0.25 * soft, attack: 0.002, decay: 5, f1: 80, partials: [(1, 1, 1)])
            }
        case .radar:
            wet = 0.5
            for (k, t) in [0.0, 1.05].enumerated() {
                let pan = k == 0 ? -0.35 : 0.35
                m.note(1760, t, 0.9, 0.7, pan: pan, attack: 0.003, decay: 6, partials: [(1, 1, 1), (2, 0.15, 1.4)])
                m.note(1760, t + 0.34, 0.8, 0.28, pan: -pan, attack: 0.003, decay: 6, partials: [(1, 1, 1)])
                m.note(1760, t + 0.68, 0.7, 0.12, pan: pan, attack: 0.003, decay: 6, partials: [(1, 1, 1)])
            }
        case .fanfare:
            wet = 0.3
            let notes: [Double] = [523.25, 659.25, 783.99]
            for (k, f) in notes.enumerated() {
                m.note(f, Double(k) * 0.12, 0.34, 0.7, pan: Double(k - 1) * 0.3, attack: 0.02, decay: 1.6, partials: brassP)
            }
            for f in [523.25, 659.25, 783.99, 1046.5] {
                m.note(f, 0.40, 1.5, 0.5, attack: 0.03, decay: 2.8, partials: brassP)
            }
            m.note(2093.0, 0.42, 1.8, 0.28, pan: 0.2, decay: 4, partials: bellP)
        case .alerte:
            wet = 0.12
            for k in 0..<6 {
                m.note(k % 2 == 0 ? 698.46 : 932.33, Double(k) * 0.2, 0.19, 0.8, pan: k % 2 == 0 ? -0.15 : 0.15,
                       attack: 0.005, decay: 1.2, partials: [(1, 1, 1), (3, 0.18, 1), (5, 0.07, 1)])
            }
        case .bip:
            wet = 0.1
            m.note(1568, 0.00, 0.10, 0.8, pan: -0.1, attack: 0.003, decay: 0.8, partials: [(1, 1, 1), (2, 0.12, 1)])
            m.note(1568, 0.18, 0.10, 0.8, pan: 0.1, attack: 0.003, decay: 0.8, partials: [(1, 1, 1), (2, 0.12, 1)])
        case .vibration:
            wet = 0
            m.note(60, 0.0, 0.5, 0.04, decay: 0.1, partials: [(1, 1, 1)])
        case .system, .silence:
            wet = 0
        }

        var l = m.l, r = m.r
        if wet > 0 {
            let wl = reverb(l, delays: [1557, 1617, 1491, 1422], fb: 0.80, damp: 0.25)
            let wr = reverb(r, delays: [1580, 1640, 1514, 1445], fb: 0.80, damp: 0.25)
            // le mélange croisé élargit l'image stéréo
            for i in 0..<l.count {
                l[i] += wet * (wl[i] * 0.85 + wr[i] * 0.15)
                r[i] += wet * (wr[i] * 0.85 + wl[i] * 0.15)
            }
        }
        // fin utile + fondu, puis normalisation à -1 dB
        var last = 0
        for i in stride(from: l.count - 1, through: 0, by: -1) where abs(l[i]) > 0.0015 || abs(r[i]) > 0.0015 { last = i; break }
        let n = min(l.count, last + Int(0.05 * rate))
        l = Array(l.prefix(max(1, n))); r = Array(r.prefix(max(1, n)))
        let fade = min(n, Int(0.05 * rate))
        for i in 0..<fade {
            let g = Float(i) / Float(fade)
            l[n - 1 - i] *= g
            r[n - 1 - i] *= g
        }
        var peak: Float = 0.0001
        for i in 0..<n { peak = max(peak, abs(l[i]), abs(r[i])) }
        let k: Float = (s == .vibration ? 1 : 0.89) / peak
        for i in 0..<n { l[i] *= k; r[i] *= k }
        return (l, r)
    }

    private static func wav(_ l: [Float], _ r: [Float]) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        let bytes = l.count * 4
        d.append("RIFF".data(using: .ascii)!)
        u32(UInt32(36 + bytes))
        d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!)
        u32(16); u16(1); u16(2)
        u32(UInt32(rate)); u32(UInt32(rate) * 4); u16(4); u16(16)
        d.append("data".data(using: .ascii)!)
        u32(UInt32(bytes))
        for i in 0..<l.count {
            var a = Int16(max(-1, min(1, l[i])) * 32767).littleEndian
            var b = Int16(max(-1, min(1, r[i])) * 32767).littleEndian
            d.append(Data(bytes: &a, count: 2))
            d.append(Data(bytes: &b, count: 2))
        }
        return d
    }
}
