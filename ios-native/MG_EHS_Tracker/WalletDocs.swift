import SwiftUI
import UIKit

// MARK: - Documents dématérialisés (recto / verso) pour le permis et la carte grise
// Copies personnelles : mise en page et couleurs inspirées des spécimens officiels, sans emblème, hologramme, code-barres,
// zone de lecture optique ni tampon, avec la mention « Copie personnelle · non officielle » sur chaque face.

enum WalletDocStyle {
    /// Permis : format carte ID-1 (85,6 × 54 mm). Carte grise : certificat portrait (≈ 0,64).
    static func size(_ t: WalletType) -> CGSize {
        t == .grise ? CGSize(width: 900, height: 1400) : CGSize(width: 1000, height: 630)
    }
    // Permis
    static let pInk = Color(red: 0.13, green: 0.12, blue: 0.20)
    static let pBlue = Color(red: 0.14, green: 0.22, blue: 0.58)
    // Carte grise
    static let gInk = Color(red: 0.17, green: 0.17, blue: 0.20)
}

private struct Guilloche: View {
    var tint: Color
    var opacity: Double = 0.09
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
                ctx.stroke(p, with: .color(tint.opacity(opacity)), lineWidth: 1.2)
            }
        }
    }
}

struct WalletDocFace: View {
    let card: WalletCard
    let side: WalletSide

    private func v(_ label: String) -> String {
        card.fields.first { $0.label == label }?.value.trimmingCharacters(in: .whitespaces) ?? ""
    }

    /// Valeur d'une rubrique de la carte grise par son code (ex. « D.1 »).
    private func g(_ code: String) -> String {
        guard let label = WalletOCR.griseOrder.first(where: { $0.0 == code })?.1 else { return "" }
        let val = v(label)
        if !val.isEmpty { return val }
        if code == "A" { return card.num }
        if code == "C.1" { return card.holder }
        return ""
    }

    private var expText: String {
        guard let e = card.exp else { return "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "dd.MM.yyyy"
        return f.string(from: e)
    }

    var body: some View {
        let sz = WalletDocStyle.size(card.type)
        let radius: CGFloat = card.type == .grise ? 16 : 40
        ZStack {
            background
            content
        }
        .frame(width: sz.width, height: sz.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.white.opacity(0.7), lineWidth: 3))
    }

    @ViewBuilder private var background: some View {
        if card.type == .grise {
            ZStack {
                LinearGradient(colors: [Color(red: 0.97, green: 0.96, blue: 0.92), Color(red: 0.96, green: 0.93, blue: 0.86)],
                               startPoint: .top, endPoint: .bottom)
                // Lavis pêche au centre, gris-bleu en haut à droite, comme le papier du certificat.
                RadialGradient(colors: [Color(red: 0.96, green: 0.80, blue: 0.56).opacity(0.75), Color.clear],
                               center: UnitPoint(x: 0.55, y: 0.45), startRadius: 20, endRadius: 560)
                RadialGradient(colors: [Color(red: 0.80, green: 0.84, blue: 0.88).opacity(0.7), Color.clear],
                               center: UnitPoint(x: 0.95, y: 0.1), startRadius: 10, endRadius: 380)
                RadialGradient(colors: [Color(red: 0.86, green: 0.88, blue: 0.90).opacity(0.6), Color.clear],
                               center: UnitPoint(x: 0.1, y: 0.95), startRadius: 10, endRadius: 360)
                Guilloche(tint: Color(red: 0.55, green: 0.45, blue: 0.30), opacity: 0.07)
            }
        } else {
            ZStack {
                LinearGradient(colors: [Color(red: 0.99, green: 0.93, blue: 0.95), Color(red: 0.95, green: 0.78, blue: 0.86),
                                        Color(red: 0.90, green: 0.84, blue: 0.94), Color(red: 0.82, green: 0.89, blue: 0.96)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color(red: 0.93, green: 0.55, blue: 0.72).opacity(0.45), Color.clear],
                               center: UnitPoint(x: 0.78, y: 0.55), startRadius: 10, endRadius: 300)
                Guilloche(tint: WalletDocStyle.pBlue, opacity: 0.07)
                RadialGradient(colors: [Color.white.opacity(0.6), Color.clear], center: .topLeading, startRadius: 10, endRadius: 600)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch (card.type, side) {
        case (.grise, .front): griseFront
        case (.grise, .back): griseBack
        case (_, .front): permisFront
        default: permisBack
        }
    }

    // MARK: Pied de page commun

    private func footer(_ ink: Color) -> some View {
        HStack {
            Text("Copie personnelle · non officielle")
                .font(.system(size: 16, weight: .medium)).foregroundStyle(ink.opacity(0.55))
            Spacer()
            Text(side == .front ? "RECTO" : "VERSO")
                .font(.system(size: 14, weight: .heavy)).tracking(2).foregroundStyle(ink.opacity(0.4))
        }
    }

    // MARK: Permis

    private var ink: Color { WalletDocStyle.pInk }
    private var blue: Color { WalletDocStyle.pBlue }

    private var permisHeader: some View {
        HStack(spacing: 16) {
            Text("F")
                .font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                .frame(width: 78, height: 54)
                .background(blue, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text("Permis de Conduire")
                .font(.system(size: 36, weight: .semibold)).foregroundStyle(blue)
            Spacer(minLength: 0)
            Text("FRANCE").font(.system(size: 20, weight: .semibold)).tracking(3).foregroundStyle(blue.opacity(0.8))
        }
    }

    /// Ligne numérotée façon permis : « 1. MARTIN ».
    private func line(_ code: String, _ value: String, size: CGFloat = 30, weight: Font.Weight = .regular) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(code + ".").font(.system(size: size * 0.7, weight: .regular)).foregroundStyle(ink.opacity(0.75))
            Text(value.isEmpty ? "—" : value).font(.system(size: size, weight: weight)).foregroundStyle(ink)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
    }

    private var categories: [String] {
        v("Catégories").uppercased()
            .split(whereSeparator: { " ,;/.".contains($0) }).map(String.init)
            .filter { !$0.isEmpty }
    }

    private var permisFront: some View {
        let nom = v("Nom").isEmpty ? card.holder.uppercased() : v("Nom")
        let numero = card.num.isEmpty ? v("N° du permis") : card.num
        let valide = v("Valable jusqu’au").isEmpty ? expText : v("Valable jusqu’au")
        return VStack(alignment: .leading, spacing: 0) {
            permisHeader
            HStack(alignment: .top, spacing: 26) {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.5))
                    Image(systemName: "person.fill").font(.system(size: 130)).foregroundStyle(ink.opacity(0.18))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Image(systemName: "person.fill").font(.system(size: 30)).foregroundStyle(ink.opacity(0.2))
                        .frame(width: 54, height: 66)
                        .background(Color.white.opacity(0.3), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .padding(8)
                }
                .frame(width: 250, height: 320)
                VStack(alignment: .leading, spacing: 12) {
                    line("1", nom, size: 38, weight: .medium)
                    line("2", v("Prénom"), size: 34)
                    line("3", v("Naissance"), size: 30)
                    HStack(spacing: 30) {
                        line("4a", v("Délivré le"), size: 30)
                        line("4c", v("Autorité"), size: 26)
                    }
                    line("4b", valide, size: 30)
                    if !v("N° administratif").isEmpty { line("4d", v("N° administratif"), size: 24) }
                    line("5", numero, size: 32, weight: .medium)
                    HStack(alignment: .bottom, spacing: 6) {
                        Text("7.").font(.system(size: 20)).foregroundStyle(ink.opacity(0.7))
                        Text("Signature").font(.custom("Snell Roundhand", size: 34)).foregroundStyle(ink.opacity(0.55))
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.top, 22)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Text("9").font(.system(size: 22)).foregroundStyle(ink.opacity(0.75))
                Text(categories.isEmpty ? "—" : categories.joined(separator: "/"))
                    .font(.system(size: 28, weight: .regular, design: .monospaced)).foregroundStyle(ink)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .padding(.bottom, 10)
            footer(ink)
        }
        .padding(36)
    }

    private static let allCategories = ["AM", "A1", "A2", "A", "B1", "B", "C1", "C", "D1", "D", "BE", "C1E", "CE", "D1E", "DE"]

    private func catIcon(_ c: String) -> String {
        if c.hasPrefix("AM") { return "scooter" }
        if c.hasPrefix("A") { return "figure.outdoor.cycle" }
        if c.hasPrefix("B") { return "car.fill" }
        if c.hasPrefix("C") { return "box.truck.fill" }
        return "bus.fill"
    }

    private var catRows: [String: (String, String)] {
        var out: [String: (String, String)] = [:]
        for f in card.fields where f.label.hasPrefix("Cat. ") {
            let parts = f.value.components(separatedBy: " → ")
            out[String(f.label.dropFirst(5))] = (parts.first ?? "", parts.count > 1 ? parts[1] : "")
        }
        return out
    }

    private func cellText(_ t: String, filled: Bool) -> some View {
        Text(t.isEmpty ? "- - - - - -" : t)
            .font(.system(size: 19, weight: filled ? .semibold : .regular, design: .monospaced))
            .foregroundStyle(filled ? ink : ink.opacity(0.35))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var permisBack: some View {
        let rows = catRows
        let held = Set(categories)
        return HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text("9.").frame(width: 130, alignment: .leading)
                    Text("10.").frame(maxWidth: .infinity, alignment: .leading)
                    Text("11.").frame(maxWidth: .infinity, alignment: .leading)
                    Text("12.").frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 20, weight: .regular)).foregroundStyle(ink.opacity(0.75))
                .padding(.bottom, 6)
                ForEach(Self.allCategories, id: \.self) { c in
                    let r = rows[c]
                    let has = r != nil || held.contains(c)
                    HStack(spacing: 0) {
                        HStack(spacing: 8) {
                            Text(c).font(.system(size: 19, weight: has ? .heavy : .medium)).foregroundStyle(has ? ink : ink.opacity(0.55))
                                .frame(width: 52, alignment: .leading)
                            Image(systemName: catIcon(c)).font(.system(size: 15)).foregroundStyle(ink.opacity(has ? 0.8 : 0.3))
                        }
                        .frame(width: 130, alignment: .leading)
                        cellText(r?.0 ?? "", filled: !(r?.0 ?? "").isEmpty)
                        cellText(r?.1 ?? "", filled: !(r?.1 ?? "").isEmpty)
                        cellText("", filled: false)
                    }
                    .frame(height: 27)
                    .overlay(alignment: .bottom) { Rectangle().fill(blue.opacity(0.18)).frame(height: 1) }
                }
                Spacer(minLength: 0)
                footer(ink)
            }
            Text("1. Nom  2. Prénom  3. Date et lieu de naissance  4a. Délivré le  4b. Expire le  4c. Délivré par  5. N° de permis  8. Depuis le  12. Codes")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(ink.opacity(0.7))
                .lineLimit(1).fixedSize()
                .rotationEffect(.degrees(-90))
                .frame(width: 22, height: 520)
        }
        .padding(.horizontal, 34).padding(.vertical, 28)
    }

    // MARK: Carte grise (certificat d'immatriculation)

    private var gInk: Color { WalletDocStyle.gInk }

    private func typed(_ s: String, _ size: CGFloat = 25) -> some View {
        Text(s.uppercased()).font(.system(size: size, weight: .regular, design: .monospaced)).foregroundStyle(gInk)
            .lineLimit(1).minimumScaleFactor(0.5)
    }

    /// Rubrique imprimée : code en italique gras puis valeur en police machine à écrire. Le code reste imprimé même sans valeur.
    private func item(_ code: String, key: String? = nil, labelWidth: CGFloat = 0) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(code).font(.system(size: 22, weight: .bold).italic()).foregroundStyle(gInk)
                .frame(width: labelWidth > 0 ? labelWidth : nil, alignment: .leading)
            typed(g(key ?? code))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func gridRow(_ codes: [String]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            ForEach(codes, id: \.self) { c in item(c) }
        }
    }

    private var addressLines: [String] {
        g("C.3").components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(4).map { $0 }
    }

    private var griseFront: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("CERTIFICAT D’IMMATRICULATION")
                .font(.system(size: 26, weight: .regular, design: .monospaced)).tracking(3).foregroundStyle(gInk)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 14)
            Rectangle().fill(gInk.opacity(0.35)).frame(height: 1)
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("N° Immatriculation").font(.system(size: 15, weight: .semibold)).foregroundStyle(gInk.opacity(0.8))
                        item("A.", key: "A")
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Date de 1ère immatriculation").font(.system(size: 15, weight: .semibold)).foregroundStyle(gInk.opacity(0.8))
                        item("B")
                    }
                }
                item("C.1")
                item("C.4a")
                item("C.4.1")
                VStack(alignment: .leading, spacing: 8) {
                    Text("C.3").font(.system(size: 22, weight: .bold).italic()).foregroundStyle(gInk)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(addressLines, id: \.self) { l in typed(l) }
                        if addressLines.isEmpty { typed(" ") }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(gInk.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [2, 3])))
                }
                item("D.1")
                item("D.2")
                item("D.2.1")
                HStack(alignment: .firstTextBaseline, spacing: 14) { item("D.3"); item("E") }
                gridRow(["F.1", "F.2", "F.3"])
                gridRow(["G", "G.1"])
                gridRow(["J", "J.1", "J.2", "J.3"])
                item("K")
                gridRow(["P.1", "P.2", "P.3", "P.6"])
                gridRow(["Q", "S.1", "S.2", "U.1"])
                gridRow(["U.2", "V.7", "V.9"])
                item("X.1")
                gridRow(["Y.1", "Y.2"])
                gridRow(["Y.3", "Y.4"])
                gridRow(["Y.5", "Y.6"])
                item("H")
                item("I")
                VStack(alignment: .leading, spacing: 4) { item("Z.1"); item("Z.2"); item("Z.3"); item("Z.4") }
            }
            .padding(.top, 14)
            Spacer(minLength: 0)
            footer(gInk)
        }
        .padding(.horizontal, 44).padding(.vertical, 34)
    }

    private static let griseRecto: Set<String> = [
        "A", "B", "C.1", "C.4a", "C.4.1", "C.3", "D.1", "D.2", "D.2.1", "D.3", "E", "F.1", "F.2", "F.3", "G", "G.1",
        "J", "J.1", "J.2", "J.3", "K", "P.1", "P.2", "P.3", "P.6", "Q", "S.1", "S.2", "U.1", "U.2", "V.7", "V.9",
        "X.1", "Y.1", "Y.2", "Y.3", "Y.4", "Y.5", "Y.6", "H", "I", "Z.1", "Z.2", "Z.3", "Z.4"
    ]

    private func cell(_ code: String, _ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(code).font(.system(size: 15, weight: .bold).italic()).foregroundStyle(gInk)
                Text(label.uppercased()).font(.system(size: 11, weight: .semibold)).foregroundStyle(gInk.opacity(0.55)).lineLimit(1)
            }
            typed(value, 22)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(Rectangle().stroke(gInk.opacity(0.25), lineWidth: 1))
    }

    private var griseBack: some View {
        let extra = WalletOCR.griseOrder.compactMap { (code, label) -> (String, String, String)? in
            guard !Self.griseRecto.contains(code) else { return nil }
            let val = v(label)
            return val.isEmpty ? nil : (code, label, val)
        }
        let unknown = card.fields.filter { f in
            !f.value.isEmpty && !f.label.hasPrefix("Cat. ") && !WalletOCR.griseOrder.contains(where: { $0.1 == f.label })
        }
        let rows = stride(from: 0, to: extra.count, by: 2).map { Array(extra[$0..<min($0 + 2, extra.count)]) }
        return VStack(alignment: .leading, spacing: 0) {
            Text("CERTIFICAT D’IMMATRICULATION")
                .font(.system(size: 26, weight: .regular, design: .monospaced)).tracking(3).foregroundStyle(gInk)
                .frame(maxWidth: .infinity).padding(.bottom, 14)
            Rectangle().fill(gInk.opacity(0.35)).frame(height: 1)
            Text("Autres rubriques").font(.system(size: 18, weight: .semibold)).foregroundStyle(gInk.opacity(0.7)).padding(.top, 16)
            VStack(spacing: 0) {
                if extra.isEmpty && unknown.isEmpty {
                    Text("Aucune autre rubrique lue.").font(.system(size: 20)).foregroundStyle(gInk.opacity(0.5)).padding(.top, 8)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 0) {
                        ForEach(r, id: \.0) { e in cell(e.0, e.1, e.2) }
                        if r.count == 1 { Color.clear.frame(maxWidth: .infinity) }
                    }
                }
                ForEach(unknown) { f in cell("·", f.label, f.value) }
            }
            .padding(.top, 10)
            Spacer(minLength: 20)
            // Coupon détachable : rappel des informations principales.
            VStack(alignment: .leading, spacing: 8) {
                Text("Certificat d’immatriculation").font(.system(size: 24, weight: .bold)).foregroundStyle(gInk.opacity(0.65))
                HStack(spacing: 26) { typed(g("A")); typed(g("I")) }
                typed(g("E"))
                typed(g("D.1"))
                typed(g("C.1"))
            }
            .padding(.bottom, 20)
            footer(gInk)
        }
        .padding(.horizontal, 44).padding(.vertical, 34)
    }

    // MARK: Rendu image (export Wallet)

    @MainActor
    static func render(_ card: WalletCard, _ side: WalletSide) -> UIImage? {
        let r = ImageRenderer(content: WalletDocFace(card: card, side: side))
        r.scale = 2
        return r.uiImage
    }
}

/// Document mis à l'échelle de la largeur disponible (et de la hauteur maximale si elle est donnée).
struct WalletDocScaled: View {
    let card: WalletCard
    var side: WalletSide = .front
    var maxHeight: CGFloat = .infinity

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
        .frame(maxHeight: maxHeight)
        .shadow(color: .black.opacity(0.3), radius: 10, y: 6)
    }
}

/// Carte à retourner au toucher : recto puis verso.
struct WalletFlipCard: View {
    let card: WalletCard
    @State private var flipped = false

    private var maxH: CGFloat { card.type == .grise ? 560 : .infinity }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                WalletDocScaled(card: card, side: .front, maxHeight: maxH).opacity(flipped ? 0 : 1)
                WalletDocScaled(card: card, side: .back, maxHeight: maxH)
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
