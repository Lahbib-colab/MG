import SwiftUI
import Vision
import UIKit

// MARK: - Champs supplémentaires d'une carte

struct WalletField: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var label: String = ""
    var value: String = ""
    init() {}
    init(label: String, value: String) { self.label = label; self.value = value }
}

// MARK: - Lecture des données d'un scan (reconnaissance de texte sur l'iPhone)

enum WalletOCR {
    struct Parsed {
        var holder: String? = nil
        var num: String? = nil
        var exp: Date? = nil
        var fields: [WalletField] = []
    }

    static func lines(from image: UIImage) async -> [String] {
        guard let cg = image.cgImage else { return [] }
        return await withCheckedContinuation { (cont: CheckedContinuation<[String], Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.recognitionLanguages = ["fr-FR", "en-US"]
                req.usesLanguageCorrection = false
                try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
                let obs: [VNRecognizedTextObservation] = req.results ?? []
                cont.resume(returning: obs.compactMap { $0.topCandidates(1).first?.string })
            }
        }
    }

    private static let permisLabels: [String: String] = [
        "1": "Nom", "2": "Prénom", "3": "Naissance", "4a": "Délivré le", "4b": "Valable jusqu’au",
        "4c": "Autorité", "4d": "N° administratif", "5": "N° du permis", "9": "Catégories"
    ]
    /// Toutes les rubriques du certificat d'immatriculation (ordre d'affichage).
    static let griseOrder: [(String, String)] = [
        ("A", "Immatriculation"), ("B", "1re immatriculation"), ("C.1", "Titulaire"), ("C.2", "Nom d’usage"),
        ("C.3", "Adresse"), ("C.4", "Statut du titulaire"), ("C.4a", "Propriétaire"), ("C.4.1", "Co-titulaire"),
        ("D.1", "Marque"), ("D.2", "Type"), ("D.2.1", "Code national (CNIT)"), ("D.3", "Modèle"),
        ("E", "N° de série (VIN)"), ("F.1", "PTAC (kg)"), ("F.2", "PTAC en service (kg)"), ("F.3", "PTRA (kg)"),
        ("G", "Poids à vide (kg)"), ("G.1", "Poids à vide national (kg)"), ("H", "Durée de validité"),
        ("I", "Date du certificat"), ("J", "Catégorie"), ("J.1", "Genre national"), ("J.2", "Carrosserie CE"),
        ("J.3", "Carrosserie nationale"), ("K", "N° de réception"), ("L", "Nombre d’essieux"), ("M", "Empattement (mm)"),
        ("N.1", "Charge essieu 1 (kg)"), ("N.2", "Charge essieu 2 (kg)"), ("N.3", "Charge essieu 3 (kg)"),
        ("O.1", "Remorque freinée (kg)"), ("O.2", "Remorque non freinée (kg)"),
        ("P.1", "Cylindrée (cm³)"), ("P.2", "Puissance (kW)"), ("P.3", "Énergie"), ("P.4", "Régime moteur"),
        ("P.5", "N° d’identification moteur"), ("P.6", "Puissance fiscale (CV)"), ("Q", "Rapport puissance/masse (kW/kg)"),
        ("R", "Couleur"), ("S.1", "Places assises"), ("S.2", "Places debout"), ("T", "Vitesse maximale"),
        ("U.1", "Niveau sonore (dB)"), ("U.2", "Régime moteur (tr/min)"), ("V.7", "CO₂ (g/km)"),
        ("V.9", "Classe environnementale"), ("W", "Capacité du réservoir"), ("X.1", "Visite technique"),
        ("Y.1", "Taxe régionale"), ("Y.2", "Taxe formation professionnelle"), ("Y.3", "Malus écologique"),
        ("Y.4", "Taxe de gestion"), ("Y.5", "Redevance d’acheminement"), ("Y.6", "Total des taxes"),
        ("Z.1", "Mention spécifique 1"), ("Z.2", "Mention spécifique 2"), ("Z.3", "Mention spécifique 3"), ("Z.4", "Mention spécifique 4")
    ]
    private static let griseLabels: [String: String] = Dictionary(uniqueKeysWithValues: WalletOCR.griseOrder)
    /// Code de la rubrique pour un intitulé (ex. « Marque » → « D.1 »).
    static func griseCode(for label: String) -> String {
        griseOrder.first { $0.1 == label }?.0 ?? "·"
    }

    private static func matches(_ pattern: String, _ s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        var out: [String] = []
        for i in 1..<m.numberOfRanges {
            if let r = Range(m.range(at: i), in: s) { out.append(String(s[r])) } else { out.append("") }
        }
        return out
    }

    private static func date(in s: String) -> Date? {
        guard let g = matches("(\\d{2})[./\\-](\\d{2})[./\\-](\\d{4})", s) else { return nil }
        var c = DateComponents(); c.day = Int(g[0]); c.month = Int(g[1]); c.year = Int(g[2])
        return Calendar(identifier: .gregorian).date(from: c)
    }

    static func parse(_ lines: [String], type: WalletType) -> Parsed {
        let labels = type == .grise ? griseLabels : permisLabels
        var found: [String: String] = [:]
        let n = lines.count
        for (i, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            var key: String? = nil
            var rest = ""
            if type == .grise {
                if let g = matches("^([A-Z]\\.\\d{1,2}(?:\\.\\d)?[a-zA-Z]?)\\s*[.:)]?\\s*(.*)$", line) {
                    var k = g[0]
                    if labels[k] == nil, let last = k.last, last.isLetter, k.contains(".") {
                        k = String(k.dropLast()) + String(last).lowercased()
                    }
                    key = k; rest = g[1]
                }
                else if let g = matches("^([A-Z])\\s*[.:)]\\s*(.*)$", line) { key = g[0]; rest = g[1] }
            } else {
                if let g = matches("^(\\d{1,2}\\s?[abcdABCD]?)\\s*[.):]\\s*(.*)$", line) {
                    key = g[0].replacingOccurrences(of: " ", with: "").lowercased(); rest = g[1]
                }
            }
            guard let k = key, labels[k] != nil, found[k] == nil else { continue }
            var v = rest.trimmingCharacters(in: .whitespaces)
            if v.isEmpty, i + 1 < n { v = lines[i + 1].trimmingCharacters(in: .whitespaces) }   // valeur sur la ligne suivante
            if !v.isEmpty { found[k] = v }
        }
        var p = Parsed()
        let order = type == .grise ? griseOrder.map { $0.0 } : ["1", "2", "3", "4a", "4b", "4c", "4d", "5", "9"]
        for k in order { if let v = found[k], let l = labels[k] { p.fields.append(WalletField(label: l, value: v)) } }
        if type != .grise {
            let cats = "AM|A1|A2|A|B1|BE|B|C1E|C1|CE|C|D1E|D1|DE|D"
            for raw in lines {
                let line = raw.trimmingCharacters(in: .whitespaces).uppercased()
                guard let g = matches("^(" + cats + ")\\s+(\\d{2}[./\\-]\\d{2}[./\\-]\\d{2,4})(?:\\s+(\\d{2}[./\\-]\\d{2}[./\\-]\\d{2,4}))?", line) else { continue }
                let label = "Cat. " + g[0]
                if p.fields.contains(where: { $0.label == label }) { continue }
                let d1 = g[1].replacingOccurrences(of: ".", with: "/").replacingOccurrences(of: "-", with: "/")
                let d2 = g.count > 2 ? g[2].replacingOccurrences(of: ".", with: "/").replacingOccurrences(of: "-", with: "/") : ""
                p.fields.append(WalletField(label: label, value: d2.isEmpty ? d1 : d1 + " → " + d2))
            }
        }
        if type == .grise {
            p.holder = found["C.1"]
            p.num = found["A"]
        } else {
            let parts = [found["2"], found["1"]].compactMap { $0 }
            if !parts.isEmpty { p.holder = parts.joined(separator: " ") }
            p.num = found["5"]
            if let e = found["4b"] { p.exp = date(in: e) }
        }
        return p
    }

    /// Fusionne les données lues dans la carte : les champs vides sont remplis, les champs lus remplacent les anciens du même nom.
    static func apply(_ p: Parsed, to card: inout WalletCard) -> Int {
        var count = 0
        if card.holder.isEmpty, let h = p.holder { card.holder = h; count += 1 }
        if card.num.isEmpty, let n = p.num { card.num = n; count += 1 }
        if card.exp == nil, let e = p.exp { card.exp = e; count += 1 }
        for f in p.fields {
            if let i = card.fields.firstIndex(where: { $0.label == f.label }) { card.fields[i].value = f.value }
            else { card.fields.append(f) }
            count += 1
        }
        return count
    }
}

// MARK: - Carte exportable (image propre à charger dans « Créer un pass » de Wallet)

struct WalletExportFace: View {
    let card: WalletCard

    private var shown: [WalletField] {
        var out = card.fields.filter { !$0.value.isEmpty }
        if card.type == .permis { out.removeAll { $0.label == "Nom" || $0.label == "Prénom" } }
        if card.type == .grise { out.removeAll { $0.label == "Titulaire" } }
        return Array(out.prefix(14))
    }

    private var validity: String {
        guard let e = card.exp else { return "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "dd/MM/yyyy"
        return f.string(from: e)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: card.type.icon).font(.system(size: 34, weight: .semibold))
                Text(card.displayTitle.uppercased()).font(.system(size: 30, weight: .heavy)).tracking(2)
                Spacer()
            }
            Text(card.holder.isEmpty ? " " : card.holder.uppercased())
                .font(.system(size: 52, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5)
                .padding(.top, 26)
            if !card.num.isEmpty {
                Text(card.num).font(.system(size: 34, weight: .semibold, design: .monospaced)).opacity(0.9).padding(.top, 4)
            }
            Spacer(minLength: 14)
            let rows = stride(from: 0, to: shown.count, by: 2).map { Array(shown[$0..<min($0 + 2, shown.count)]) }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(r) { f in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.label.uppercased()).font(.system(size: 18, weight: .medium)).opacity(0.65)
                                Text(f.value).font(.system(size: 26, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if r.count == 1 { Spacer().frame(maxWidth: .infinity) }
                    }
                }
            }
            Spacer(minLength: 14)
            HStack(alignment: .bottom) {
                Text("Copie personnelle · non officielle").font(.system(size: 20, weight: .medium)).opacity(0.7)
                Spacer()
                if !validity.isEmpty {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("VALIDE JUSQU’AU").font(.system(size: 16, weight: .medium)).opacity(0.65)
                        Text(validity).font(.system(size: 30, weight: .bold)).monospacedDigit()
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(44)
        .frame(width: 1000, height: 630)
        .background(LinearGradient(colors: card.type.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    @MainActor
    static func render(_ card: WalletCard) -> UIImage? {
        let r = ImageRenderer(content: WalletExportFace(card: card))
        r.scale = 2
        return r.uiImage
    }
}
