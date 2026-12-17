import SwiftUI
import UIKit

// MARK: - Documents dématérialisés (recto / verso) pour le permis et la carte grise
// Copies personnelles : couleurs et mise en page inspirées des vrais documents, sans emblème officiel ni élément de sécurité,
// avec la mention « Copie personnelle · non officielle » sur chaque face.

enum WalletDocStyle {
    /// Permis : format carte ID-1 (85,6 × 54 mm). Carte grise : format document paysage 2:1.
    static func size(_ t: WalletType) -> CGSize {
        t == .grise ? CGSize(width: 1000, height: 500) : CGSize(width: 1000, height: 630)
    }
    static let ink = Color(red: 0.10, green: 0.13, blue: 0.30)
    static let accent = Color(red: 0.16, green: 0.30, blue: 0.62)

    static func palette(_ t: WalletType) -> [Color] {
        switch t {
        case .grise:
            return [Color(red: 0.96, green: 0.85, blue: 0.87), Color(red: 0.93, green: 0.91, blue: 0.80), Color(red: 0.80, green: 0.90, blue: 0.85)]
        default:
            return [Color(red: 0.96, green: 0.80, blue: 0.88), Color(red: 0.83, green: 0.79, blue: 0.93), Color(red: 0.75, green: 0.87, blue: 0.96)]
        }
    }
}

private struct Guilloche: View {
    var tint: Color
    var body: some View {
        Canvas { ctx, size in
            let n = 30
            for i in 0..<n {
                var p = Path()
                let y0 = size.height * CGFloat(i) / CGFloat(n)
                p.move(to: CGPoint(x: 0, y: y0))
                var x: CGFloat = 0
                while x <= size.width {
                    let wave = CGFloat(sin(Double(x) / 55 + Double(i) * 0.45)) * 13
                    p.addLine(to: CGPoint(x: x, y: y0 + wave))
                    x += 8
                }
                ctx.stroke(p, with: .color(tint.opacity(0.09)), lineWidth: 1.2)
            }
        }
    }
}

struct WalletDocFace: View {
    let card: WalletCard
    let side: WalletSide

    private var ink: Color { WalletDocStyle.ink }
    private var accent: Color { WalletDocStyle.accent }

    private func v(_ label: String) -> String {
        card.fields.first { $0.label == label }?.value.trimmingCharacters(in: .whitespaces) ?? ""
    }

    private var expText: String {
        guard let e = card.exp else { return "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "dd/MM/yyyy"
        return f.string(from: e)
    }

    var body: some View {
        let sz = WalletDocStyle.size(card.type)
        let radius: CGFloat = card.type == .grise ? 30 : 40
        ZStack {
            LinearGradient(colors: WalletDocStyle.palette(card.type), startPoint: .topLeading, endPoint: .bottomTrailing)
            Guilloche(tint: accent)
            RadialGradient(colors: [Color.white.opacity(0.55), Color.clear], center: .topLeading, startRadius: 10, endRadius: sz.width * 0.7)
            content
        }
        .frame(width: sz.width, height: sz.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.white.opacity(0.6), lineWidth: 3))
    }

    @ViewBuilder private var content: some View {
        switch (card.type, side) {
        case (.grise, .front): griseFront
        case (.grise, .back): griseBack
        case (_, .front): permisFront
        default: permisBack
        }
    }

    // MARK: Éléments communs

    private func header(_ title: String, _ sub: String) -> some View {
        HStack(spacing: 14) {
            Text("F")
                .font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                .frame(width: 50, height: 64)
                .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 32, weight: .heavy)).tracking(1.5).foregroundStyle(ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(sub).font(.system(size: 17, weight: .semibold)).tracking(2).foregroundStyle(ink.opacity(0.6))
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ code: String, _ label: String, _ value: String, size: CGFloat = 28) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Text(code).font(.system(size: 17, weight: .heavy)).foregroundStyle(accent)
                Text(label.uppercased()).font(.system(size: 14, weight: .semibold)).foregroundStyle(ink.opacity(0.55))
                    .lineLimit(1)
            }
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: size, weight: .semibold, design: .rounded)).foregroundStyle(ink)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        HStack {
            Text("Copie personnelle · non officielle")
                .font(.system(size: 16, weight: .medium)).foregroundStyle(ink.opacity(0.55))
            Spacer()
            Text(side == .front ? "RECTO" : "VERSO")
                .font(.system(size: 14, weight: .heavy)).tracking(2).foregroundStyle(ink.opacity(0.4))
        }
    }

    // MARK: Permis

    /// Ligne numérotée façon permis : « 1. DUPONT ».
    private func line(_ code: String, _ value: String, size: CGFloat = 30, weight: Font.Weight = .bold) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(code + ".").font(.system(size: size * 0.62, weight: .heavy)).foregroundStyle(accent)
                .frame(minWidth: 40, alignment: .leading)
            Text(value.isEmpty ? "—" : value).font(.system(size: size, weight: weight)).foregroundStyle(ink)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
    }

    private var permisFront: some View {
        let nom = v("Nom").isEmpty ? card.holder.uppercased() : v("Nom")
        let numero = card.num.isEmpty ? v("N° du permis") : card.num
        let valide = v("Valable jusqu’au").isEmpty ? expText : v("Valable jusqu’au")
        return VStack(alignment: .leading, spacing: 0) {
            header("PERMIS DE CONDUIRE", "FRANCE")
            HStack(alignment: .top, spacing: 28) {
                VStack(spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.5))
                        Image(systemName: "person.fill").font(.system(size: 120)).foregroundStyle(ink.opacity(0.2))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Image(systemName: "person.fill").font(.system(size: 34)).foregroundStyle(ink.opacity(0.22))
                            .frame(width: 58, height: 70)
                            .background(Color.white.opacity(0.35), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(8)
                    }
                    .frame(width: 230, height: 290)
                    HStack(spacing: 6) {
                        Text("7.").font(.system(size: 16, weight: .heavy)).foregroundStyle(accent)
                        Rectangle().fill(ink.opacity(0.35)).frame(height: 1.5)
                    }
                    .frame(width: 230)
                }
                VStack(alignment: .leading, spacing: 11) {
                    line("1", nom, size: 34)
                    line("2", v("Prénom"), size: 30, weight: .semibold)
                    line("3", v("Naissance"), size: 25, weight: .semibold)
                    HStack(spacing: 24) {
                        line("4a", v("Délivré le"), size: 25, weight: .semibold)
                        line("4b", valide, size: 25, weight: .semibold)
                    }
                    line("4c", v("Autorité"), size: 22, weight: .medium)
                    if !v("N° administratif").isEmpty { line("4d", v("N° administratif"), size: 22, weight: .medium) }
                    line("5", numero, size: 30)
                }
            }
            .padding(.top, 20)
            Spacer(minLength: 0)
            footer
        }
        .padding(40)
    }

    private var categories: [String] {
        v("Catégories").uppercased()
            .split(whereSeparator: { " ,;/.".contains($0) }).map(String.init)
            .filter { !$0.isEmpty }
    }

    private var catRows: [(String, String, String)] {
        card.fields.filter { $0.label.hasPrefix("Cat. ") }.map { f in
            let parts = f.value.components(separatedBy: " → ")
            return (String(f.label.dropFirst(5)), parts.first ?? "", parts.count > 1 ? parts[1] : "")
        }
    }

    private var catTable: some View {
        VStack(spacing: 6) {
            HStack {
                Text("9").frame(width: 90, alignment: .leading)
                Text("10 · 1re délivrance").frame(maxWidth: .infinity, alignment: .leading)
                Text("11 · fin de validité").frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 14, weight: .heavy)).foregroundStyle(ink.opacity(0.5))
            ForEach(Array(catRows.prefix(7).enumerated()), id: \.offset) { _, r in
                HStack {
                    Text(r.0).font(.system(size: 26, weight: .heavy, design: .rounded)).frame(width: 90, alignment: .leading)
                    Text(r.1.isEmpty ? "—" : r.1).frame(maxWidth: .infinity, alignment: .leading)
                    Text(r.2.isEmpty ? "—" : r.2).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 22, weight: .semibold, design: .rounded)).foregroundStyle(ink)
            }
        }
    }

    private var permisBack: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("PERMIS DE CONDUIRE", "CATÉGORIES")
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Text("9").font(.system(size: 20, weight: .heavy)).foregroundStyle(accent)
                    Text("CATÉGORIES").font(.system(size: 15, weight: .semibold)).foregroundStyle(ink.opacity(0.55))
                }
                if !catRows.isEmpty {
                    catTable
                } else if categories.isEmpty {
                    Text("Catégories non renseignées").font(.system(size: 26, weight: .medium)).foregroundStyle(ink.opacity(0.5))
                } else {
                    let cols = [GridItem(.adaptive(minimum: 96), spacing: 14)]
                    LazyVGrid(columns: cols, alignment: .leading, spacing: 14) {
                        ForEach(categories, id: \.self) { c in
                            Text(c).font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(ink)
                                .frame(width: 96, height: 72)
                                .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
            }
            .padding(.top, 28)
            HStack(alignment: .top, spacing: 18) {
                row("5", "N° du permis", card.num.isEmpty ? v("N° du permis") : card.num, size: 26)
                row("4b", "Valable jusqu’au", v("Valable jusqu’au").isEmpty ? expText : v("Valable jusqu’au"), size: 26)
            }
            .padding(.top, 26)
            Text("10 · date de 1re délivrance de la catégorie     11 · date de fin de validité     12 · restrictions et mentions")
                .font(.system(size: 14, weight: .medium)).foregroundStyle(ink.opacity(0.5))
                .padding(.top, 20).lineLimit(2)
            Spacer(minLength: 0)
            footer
        }
        .padding(40)
    }

    // MARK: Carte grise

    private static let griseRecto: [String] = ["Immatriculation", "1re immatriculation", "Titulaire", "Adresse",
        "Marque", "Type", "Modèle", "N° de série (VIN)", "Date du certificat", "Catégorie", "N° de réception"]

    /// Case du certificat : filet fin, code et intitulé en petit, valeur en dessous.
    private func cell(_ code: String, _ label: String, _ value: String, size: CGFloat = 24, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Text(code).font(.system(size: 13, weight: .heavy)).foregroundStyle(accent)
                Text(label.uppercased()).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(ink.opacity(0.5)).lineLimit(1)
            }
            Text(value.isEmpty ? " " : value.uppercased())
                .font(.system(size: size, weight: .semibold, design: mono ? .monospaced : .default)).foregroundStyle(ink)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(Rectangle().stroke(ink.opacity(0.28), lineWidth: 1))
    }

    private var griseFront: some View {
        let immat = v("Immatriculation").isEmpty ? card.num : v("Immatriculation")
        let titulaire = v("Titulaire").isEmpty ? card.holder : v("Titulaire")
        return VStack(alignment: .leading, spacing: 0) {
            header("CERTIFICAT D’IMMATRICULATION", "CARTE GRISE")
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    cell("A", "Immatriculation", immat, size: 30, mono: true).frame(width: 300)
                    cell("B", "1re immatriculation", v("1re immatriculation"))
                }
                cell("C.1", "Titulaire", titulaire)
                if !v("Adresse").isEmpty { cell("C.3", "Adresse", v("Adresse"), size: 20) }
                HStack(spacing: 0) {
                    cell("D.1", "Marque", v("Marque"))
                    cell("D.2", "Type", v("Type"))
                    cell("D.3", "Modèle", v("Modèle"))
                }
                cell("E", "N° de série (VIN)", v("N° de série (VIN)"), size: 26, mono: true)
                HStack(spacing: 0) {
                    cell("I", "Date du certificat", v("Date du certificat"), size: 20)
                    cell("J", "Catégorie", v("Catégorie"), size: 20)
                    cell("K", "N° de réception", v("N° de réception"), size: 20)
                }
            }
            .padding(.top, 14)
            Spacer(minLength: 0)
            footer
        }
        .padding(34)
    }

    private func plate(_ text: String) -> some View {
        HStack(spacing: 0) {
            Text("F").font(.system(size: 22, weight: .heavy)).foregroundStyle(.white)
                .frame(width: 44, height: 92).background(accent)
            Text(text.isEmpty ? "AA-123-AA" : text.uppercased())
                .font(.system(size: 50, weight: .heavy, design: .monospaced)).foregroundStyle(Color.black.opacity(0.85))
                .lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity)
        }
        .frame(width: 380, height: 92)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.black.opacity(0.55), lineWidth: 3))
    }

    private var griseBack: some View {
        let known = Set(Self.griseRecto)
        let all = card.fields.filter { !known.contains($0.label) && !$0.value.isEmpty }
        let items = Array(all.prefix(24))
        let size: CGFloat = items.count <= 9 ? 23 : (items.count <= 15 ? 19 : 16)
        let rows = stride(from: 0, to: items.count, by: 3).map { Array(items[$0..<min($0 + 3, items.count)]) }
        return VStack(alignment: .leading, spacing: 0) {
            header("CERTIFICAT D’IMMATRICULATION", "CARACTÉRISTIQUES")
            VStack(spacing: 0) {
                if items.isEmpty {
                    Text("Scanne le verso ou ajoute des informations (puissance, énergie, poids…).")
                        .font(.system(size: 22, weight: .medium)).foregroundStyle(ink.opacity(0.5)).padding(.top, 10)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 0) {
                        ForEach(r) { f in cell(WalletOCR.griseCode(for: f.label), f.label, f.value, size: size) }
                        ForEach(0..<(3 - r.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
                    }
                }
            }
            .padding(.top, 14)
            if all.count > items.count {
                Text("+ \(all.count - items.count) autres informations dans l’app")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(ink.opacity(0.5)).padding(.top, 6)
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(34)
    }

    // MARK: Rendu image (export Wallet)

    @MainActor
    static func render(_ card: WalletCard, _ side: WalletSide) -> UIImage? {
        let r = ImageRenderer(content: WalletDocFace(card: card, side: side))
        r.scale = 2
        return r.uiImage
    }
}

/// Document mis à l'échelle de la largeur disponible.
struct WalletDocScaled: View {
    let card: WalletCard
    var side: WalletSide = .front

    var body: some View {
        let sz = WalletDocStyle.size(card.type)
        GeometryReader { g in
            let k = g.size.width / sz.width
            WalletDocFace(card: card, side: side)
                .frame(width: sz.width, height: sz.height)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: g.size.width, height: sz.height * k, alignment: .topLeading)
        }
        .aspectRatio(sz.width / sz.height, contentMode: .fit)
        .shadow(color: .black.opacity(0.3), radius: 10, y: 6)
    }
}

/// Carte à retourner au toucher : recto puis verso.
struct WalletFlipCard: View {
    let card: WalletCard
    @State private var flipped = false

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                WalletDocScaled(card: card, side: .front).opacity(flipped ? 0 : 1)
                WalletDocScaled(card: card, side: .back)
                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                    .opacity(flipped ? 1 : 0)
            }
            .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .onTapGesture {
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.spring(response: 0.65, dampingFraction: 0.82)) { flipped.toggle() }
            }
            Label(flipped ? "Verso · touche pour revenir au recto" : "Recto · touche pour voir le verso", systemImage: "arrow.triangle.2.circlepath")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
