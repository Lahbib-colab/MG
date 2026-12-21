import SwiftUI
import PhotosUI
import LocalAuthentication
import UIKit

// MARK: - Modèle

enum WalletType: String, Codable, CaseIterable, Identifiable {
    case permis, grise, autre
    var id: String { rawValue }
    var label: String {
        switch self {
        case .permis: return "Permis de conduire"
        case .grise: return "Carte grise"
        case .autre: return "Document"
        }
    }
    var colors: [Color] {
        switch self {
        case .permis: return [Color(red: 0.07, green: 0.25, blue: 0.48), Color(red: 0.18, green: 0.53, blue: 0.90)]
        case .grise: return [Color(red: 0.11, green: 0.13, blue: 0.25), Color(red: 0.24, green: 0.29, blue: 0.53)]
        case .autre: return [Color(red: 0.17, green: 0.14, blue: 0.22), Color(red: 0.35, green: 0.28, blue: 0.45)]
        }
    }
    var icon: String {
        switch self {
        case .permis: return "person.text.rectangle.fill"
        case .grise: return "car.side.fill"
        case .autre: return "doc.text.fill"
        }
    }
}

struct WalletCard: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var type: WalletType = .autre
    var title: String = ""
    var holder: String = ""
    var num: String = ""
    var exp: Date? = nil
    var note: String = ""
    var fields: [WalletField] = []

    var displayTitle: String { type == .autre && !title.isEmpty ? title : type.label }

    init() {}
    init(type: WalletType) { self.type = type; self.title = type.label }

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? id
        type = (try? c.decodeIfPresent(WalletType.self, forKey: .type)) ?? type
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? title
        holder = (try? c.decodeIfPresent(String.self, forKey: .holder)) ?? holder
        num = (try? c.decodeIfPresent(String.self, forKey: .num)) ?? num
        exp = (try? c.decodeIfPresent(Date.self, forKey: .exp)) ?? exp
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? note
        fields = (try? c.decodeIfPresent([WalletField].self, forKey: .fields)) ?? fields
    }

    var daysLeft: Int? {
        guard let e = exp else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()),
                                               to: Calendar.current.startOfDay(for: e)).day
    }

    var validity: String {
        guard let d = daysLeft, let e = exp else { return "" }
        if d < 0 { return "Expiré" }
        if d <= 90 { return "Expire dans \(d) j" }
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateStyle = .medium
        return "Valide jusqu’au " + f.string(from: e)
    }

    var hasContent: Bool {
        !holder.isEmpty || !num.isEmpty || exp != nil || !fields.isEmpty || WalletImages.has(id, .front) || WalletImages.has(id, .back)
    }

    var masked: String {
        let n = num.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { return "" }
        return n.count > 4 ? "•••• " + n.suffix(4) : "••••"
    }
}

// MARK: - Images (fichiers protégés sur l'iPhone)

enum WalletSide: String { case front, back }

enum WalletImages {
    static var dir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Wallet", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private static func url(_ id: String, _ s: WalletSide) -> URL {
        let safe = id.replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent(safe + "-" + s.rawValue + ".jpg")
    }
    static func has(_ id: String, _ s: WalletSide) -> Bool { FileManager.default.fileExists(atPath: url(id, s).path) }
    static func load(_ id: String, _ s: WalletSide) -> UIImage? { UIImage(contentsOfFile: url(id, s).path) }

    static func save(_ img: UIImage, _ id: String, _ s: WalletSide) {
        let maxSide: CGFloat = 1800
        let k = min(1, maxSide / max(img.size.width, img.size.height))
        var out = img
        if k < 1 {
            let size = CGSize(width: img.size.width * k, height: img.size.height * k)
            out = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        }
        if let d = out.jpegData(compressionQuality: 0.75) {
            try? d.write(to: url(id, s), options: [.atomic, .completeFileProtection])
        }
    }

    static func saveData(_ data: Data, _ id: String, _ s: WalletSide) {
        try? data.write(to: url(id, s), options: [.atomic, .completeFileProtection])
    }

    static func delete(_ id: String, _ s: WalletSide) { try? FileManager.default.removeItem(at: url(id, s)) }
}

enum BiometricGate {
    static func unlock(reason: String, _ done: @escaping (Bool) -> Void) {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { done(true); return }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async { done(ok) }
        }
    }
}

// MARK: - Carte façon Apple Wallet

struct WalletCardFace: View {
    let card: WalletCard

    var body: some View {
        let bad = (card.daysLeft ?? 999) <= 90
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: card.type.icon)
                Text(card.displayTitle.uppercased()).font(.caption.weight(.heavy)).tracking(1.2).lineLimit(1)
                Spacer()
                if bad { Text(card.validity).font(.caption2.weight(.bold)).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Color.red.opacity(0.9))) }
            }
            Spacer()
            Text(card.holder.isEmpty ? (card.type == .grise ? "MG EHS" : "Nom Prénom") : card.holder.uppercased())
                .font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
            if !card.note.isEmpty { Text(card.note).font(.caption).opacity(0.8).lineLimit(1) }
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Numéro").font(.system(size: 9)).opacity(0.7)
                    Text(card.masked.isEmpty ? "••••" : card.masked).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("Validité").font(.system(size: 9)).opacity(0.7)
                    Text(validityShort).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .aspectRatio(1.586, contentMode: .fit)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(colors: card.type.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
    }

    private var validityShort: String {
        guard let e = card.exp else { return "—" }
        let f = DateFormatter(); f.dateFormat = "MM/yyyy"
        return f.string(from: e)
    }
}

// MARK: - Liste

struct WalletView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if store.data.wallet.isEmpty {
                    GlassCard(title: "Wallet", subtitle: "Permis, carte grise et autres documents") {
                        Text("Ajoute tes documents : ils restent sur cet iPhone, protégés, et les scans ne s’affichent qu’après Face ID.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(store.data.wallet) { c in
                    NavigationLink { WalletDetailView(cardId: c.id) } label: {
                        if c.type == .autre { WalletCardFace(card: c) } else { WalletDocScaled(card: c, maxHeight: c.type == .grise ? 380 : .infinity) }
                    }
                        .buttonStyle(TapStyle())
                }
                Text("Les scans sont enregistrés uniquement sur l’iPhone (chiffrés tant qu’il est verrouillé) et ne sont pas inclus dans la sauvegarde cloud.")
                    .font(.caption).foregroundStyle(.tertiary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .padding(.top, 8)
        }
        .background(AppBackground())
        .navigationTitle("Wallet")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(WalletType.allCases) { t in
                        Button { store.data.wallet.append(WalletCard(type: t)) } label: { Label(t.label, systemImage: t.icon) }
                    }
                } label: { Image(systemName: "plus.circle.fill") }
            }
        }
        .onAppear {
            if store.data.wallet.isEmpty {
                store.data.wallet = [WalletCard(type: .permis), WalletCard(type: .grise)]
            }
        }
    }
}

// MARK: - Détail

struct WalletDetailView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let cardId: String
    @State private var unlocked = false
    @State private var showScan: WalletSide? = nil
    @State private var photoSide: WalletSide = .front
    @State private var photo: PhotosPickerItem? = nil
    @State private var tick = 0
    @State private var confirmDelete = false
    @State private var readInfo: String? = nil
    @State private var exportImg: UIImage? = nil
    @State private var exportBack: UIImage? = nil
    @Environment(\.openURL) private var openURL

    private var idx: Int? { store.data.wallet.firstIndex(where: { $0.id == cardId }) }

    var body: some View {
        Group {
            if let i = idx {
                let card = store.data.wallet[i]
                Form {
                    Section {
                        Group {
                            if card.type == .autre { WalletCardFace(card: card) } else { WalletFlipCard(card: card) }
                        }
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    }
                    Section("Informations") {
                        if card.type == .autre {
                            TextField("Nom du document", text: bind(i, \.title))
                        }
                        TextField("Titulaire", text: bind(i, \.holder))
                        TextField("Numéro", text: bind(i, \.num))
                        Toggle("Date de validité", isOn: Binding(
                            get: { store.data.wallet[i].exp != nil },
                            set: { store.data.wallet[i].exp = $0 ? (store.data.wallet[i].exp ?? Calendar.current.date(byAdding: .year, value: 5, to: Date())) : nil }))
                        if store.data.wallet[i].exp != nil {
                            DatePicker("Valide jusqu’au", selection: Binding(
                                get: { store.data.wallet[i].exp ?? Date() },
                                set: { store.data.wallet[i].exp = $0 }), displayedComponents: .date)
                        }
                        TextField("Note", text: bind(i, \.note))
                    }
                    Section {
                        ForEach($store.data.wallet[i].fields) { $f in
                            HStack {
                                TextField("Intitulé", text: $f.label).foregroundStyle(.secondary).frame(maxWidth: 150)
                                TextField("Valeur", text: $f.value).multilineTextAlignment(.trailing)
                            }
                        }
                        .onDelete { store.data.wallet[i].fields.remove(atOffsets: $0) }
                        Button { store.data.wallet[i].fields.append(WalletField(label: "", value: "")) } label: { Label("Ajouter une information", systemImage: "plus") }
                    } header: { Text("Autres informations") } footer: {
                        if let r = readInfo { Text(r) }
                    }
                    Section("Scans") {
                        scanRow("Recto", .front)
                        scanRow("Verso", .back)
                        if WalletImages.has(cardId, .front) || WalletImages.has(cardId, .back) {
                            Button { readScans() } label: { Label("Lire les données des scans", systemImage: "text.viewfinder") }
                        }
                    }
                    Section {
                        if let img = exportImg {
                            Image(uiImage: img).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 14))
                                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                            ShareLink(item: Image(uiImage: img), preview: SharePreview(card.displayTitle, image: Image(uiImage: img))) {
                                Label("Partager / enregistrer l’image", systemImage: "square.and.arrow.up")
                            }
                            if let b = exportBack {
                                Image(uiImage: b).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 14))
                                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                                ShareLink(item: Image(uiImage: b), preview: SharePreview(card.displayTitle + " (verso)", image: Image(uiImage: b))) {
                                    Label("Partager le verso", systemImage: "square.and.arrow.up")
                                }
                            }
                            Button {
                                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                                if let b = exportBack { UIImageWriteToSavedPhotosAlbum(b, nil, nil, nil) }
                                readInfo = exportBack == nil ? "Image enregistrée dans Photos." : "Recto et verso enregistrés dans Photos."
                            } label: {
                                Label(exportBack == nil ? "Enregistrer dans Photos" : "Enregistrer recto et verso dans Photos", systemImage: "photo.badge.plus")
                            }
                            Button { if let u = URL(string: "shoebox://") { openURL(u) } } label: { Label("Ouvrir Wallet", systemImage: "wallet.pass") }
                        } else {
                            Button {
                                BiometricGate.unlock(reason: "Préparer la carte pour Wallet") { ok in
                                    if ok {
                                        let c = store.data.wallet[i]
                                        if c.type == .autre {
                                            exportImg = WalletExportFace.render(c)
                                        } else {
                                            exportImg = WalletDocFace.render(c, .front)
                                            exportBack = WalletDocFace.render(c, .back)
                                        }
                                    }
                                }
                            } label: { Label("Préparer la carte pour Wallet", systemImage: "wallet.pass.fill") }
                        }
                    } header: { Text("Apple Wallet") } footer: {
                        Text("Le recto et le verso sont préparés au format du document (permis : format carte). Dans Wallet : + > Créer un pass > choisis l’image du recto, puis ajoute le verso comme seconde image ou garde-le dans Photos. Copie personnelle : elle ne remplace pas le document officiel.")
                    }
                    Section {
                        Button("Supprimer cette carte", role: .destructive) { confirmDelete = true }
                    }
                }
        .keyboardDone()
                .scrollContentBackground(.hidden)
                .navigationTitle(card.displayTitle)
            } else {
                Text("Carte introuvable").foregroundStyle(.secondary)
            }
        }
        .background(AppBackground())
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: store.data.wallet) { _, _ in exportImg = nil; exportBack = nil }
        .confirmationDialog("Supprimer cette carte et ses scans ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                WalletImages.delete(cardId, .front); WalletImages.delete(cardId, .back)
                store.data.wallet.removeAll { $0.id == cardId }
                dismiss()
            }
        }
        .sheet(item: Binding(get: { showScan.map { SideBox(side: $0) } }, set: { showScan = $0?.side })) { box in
            DocumentCamera { imgs in
                if let first = imgs.first { WalletImages.save(first, cardId, box.side); tick += 1; exportImg = nil; exportBack = nil; readScans() }
                showScan = nil
            }
            .ignoresSafeArea()
        }
        .onChange(of: photo) { _, item in
            guard let item = item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) {
                    await MainActor.run { WalletImages.save(img, cardId, photoSide); tick += 1; photo = nil }
                }
            }
        }
    }

    /// Lit les données (texte) des scans de cette carte et remplit les champs.
    private func readScans() {
        guard let i = idx else { return }
        let type = store.data.wallet[i].type
        let id = cardId
        readInfo = "Lecture en cours…"
        Task {
            var parsed = WalletOCR.Parsed()
            for side in [WalletSide.front, .back] {
                guard let img = WalletImages.load(id, side) else { continue }
                let p = WalletOCR.parse(await WalletOCR.lines(from: img), type: type)
                if parsed.holder == nil { parsed.holder = p.holder }
                if parsed.num == nil { parsed.num = p.num }
                if parsed.exp == nil { parsed.exp = p.exp }
                for f in p.fields where !parsed.fields.contains(where: { $0.label == f.label }) { parsed.fields.append(f) }
            }
            await MainActor.run {
                guard let k = store.data.wallet.firstIndex(where: { $0.id == id }) else { return }
                var c = store.data.wallet[k]
                let n = WalletOCR.apply(parsed, to: &c)
                store.data.wallet[k] = c
                exportImg = nil; exportBack = nil
                readInfo = n == 0 ? "Aucune donnée reconnue : vérifie que le scan est net et à plat, ou saisis les informations à la main."
                                  : "\(n) information(s) lue(s) : vérifie-les, la lecture n’est pas toujours exacte."
            }
        }
    }

    private struct SideBox: Identifiable { var side: WalletSide; var id: String { side.rawValue } }

    private func bind(_ i: Int, _ kp: WritableKeyPath<WalletCard, String>) -> Binding<String> {
        Binding(get: { store.data.wallet.indices.contains(i) ? store.data.wallet[i][keyPath: kp] : "" },
                set: { if store.data.wallet.indices.contains(i) { store.data.wallet[i][keyPath: kp] = $0 } })
    }

    @ViewBuilder
    private func scanRow(_ label: String, _ side: WalletSide) -> some View {
        let has = WalletImages.has(cardId, side)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(label).font(.headline)
                Spacer()
                if has { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green) }
            }
            if has {
                if unlocked, let img = WalletImages.load(cardId, side) {
                    Image(uiImage: img).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                        .id(tick)
                } else {
                    Button {
                        BiometricGate.unlock(reason: "Afficher tes documents") { ok in if ok { unlocked = true } }
                    } label: { Label("Afficher avec Face ID", systemImage: "faceid").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
            } else {
                Text("Aucun scan").font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button { showScan = side } label: { Label("Scanner", systemImage: "doc.viewfinder").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                PhotosPicker(selection: Binding(get: { photo }, set: { photoSide = side; photo = $0 }), matching: .images) {
                    Label("Photo", systemImage: "photo").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                if has {
                    Button(role: .destructive) { WalletImages.delete(cardId, side); tick += 1 } label: { Image(systemName: "trash") }
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
