import SwiftUI
import Vision
import VisionKit
import PDFKit
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Modèle

struct InvoiceRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var km: Double? = nil
    var total: Double? = nil
    var liters: Double? = nil
    var title: String
    var itemIds: [String] = []
    var text: String = ""
}

// MARK: - Lecture et analyse (tout reste sur l'iPhone : aucun envoi)

enum InvoiceScanner {
    struct Parsed {
        var date: Date?
        var km: Double?
        var total: Double?
        var liters: Double?
        var isFuel: Bool
        var itemIds: [String]
    }

    static func recognize(_ image: UIImage) async -> String {
        guard let cg = image.cgImage else { return "" }
        return await withCheckedContinuation { (cont: CheckedContinuation<String, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.recognitionLanguages = ["fr-FR", "en-US"]
                req.usesLanguageCorrection = true
                let handler = VNImageRequestHandler(cgImage: cg, options: [:])
                try? handler.perform([req])
                let results: [VNRecognizedTextObservation] = req.results ?? []
                let lines = results.compactMap { $0.topCandidates(1).first?.string }
                cont.resume(returning: lines.joined(separator: "\n"))
            }
        }
    }

    static func text(fromPDF url: URL) async -> String {
        guard let doc = PDFDocument(url: url) else { return "" }
        var out: [String] = []
        for i in 0..<min(doc.pageCount, 6) {
            guard let page = doc.page(at: i) else { continue }
            let t = page.string ?? ""
            if t.trimmingCharacters(in: .whitespacesAndNewlines).count > 20 {
                out.append(t)
            } else {
                let size = page.bounds(for: .mediaBox).size
                let scale = 1800 / max(1, max(size.width, size.height))
                let img = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
                out.append(await recognize(img))
            }
        }
        return out.joined(separator: "\n")
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    static func toDouble(_ raw: String) -> Double? {
        var s = raw.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
        if s.contains(",") && s.contains(".") {
            s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        } else {
            s = s.replacingOccurrences(of: ",", with: ".")
        }
        return Double(s)
    }

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }
    }

    private static let phrases: [String: [String]] = [
        "m1": ["vidange", "revision", "entretien constructeur"],
        "m10": ["controle technique"],
        "m4": ["controle des freins", "controle freins"],
        "m13": ["plaquette"],
        "m5": ["liquide de frein"],
        "m3": ["filtre a air"],
        "m7": ["refroidissement"],
        "m8": ["bougie"],
        "m2": ["filtre habitacle", "filtre d'habitacle", "pollen"],
        "m11": ["mise a jour logiciel"],
        "m6": ["permutation"],
        "m9": ["batterie 12", "controle batterie"],
        "m12": ["cable de recharge", "prise de recharge"]
    ]

    static func parse(_ text: String, maint: [MaintItem], odo: Double) -> Parsed {
        let folded = fold(text)
        let now = Date()
        let cal = Calendar.current

        // Date : première date plausible, jamais dans le futur.
        var date: Date? = nil
        for m in matches(#"(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})"#, in: text) {
            guard m.count >= 4, let d = Int(m[1]), let mo = Int(m[2]), var y = Int(m[3]) else { continue }
            if y < 100 { y += 2000 }
            var c = DateComponents()
            c.day = d; c.month = mo; c.year = y; c.hour = 12
            if let dt = cal.date(from: c), y >= 2015, dt <= now.addingTimeInterval(86400), mo >= 1, mo <= 12 {
                date = dt
                break
            }
        }

        // Kilométrage : valeur la plus proche du compteur actuel.
        var kms: [Double] = []
        for m in matches(#"(\d{1,3}(?:[ . ]\d{3})+|\d{3,6})\s?km"#, in: text) {
            if m.count > 1, let v = toDouble(m[1].replacingOccurrences(of: ".", with: "")), v >= 100, v < 600000 { kms.append(v) }
        }
        let km: Double? = odo > 0 ? kms.min(by: { abs($0 - odo) < abs($1 - odo) }) : kms.max()

        // Total TTC.
        var totals: [Double] = []
        for m in matches(#"(?:total\s*(?:ttc)?|montant\s*(?:ttc)?|net\s*à\s*payer|à\s*payer)[^0-9\n]{0,25}(\d[\d  .]*[.,]\d{2})"#, in: text) {
            if m.count > 1, let v = toDouble(m[1]) { totals.append(v) }
        }
        if totals.isEmpty {
            for m in matches(#"(\d[\d  .]*[.,]\d{2})\s?(?:€|eur)"#, in: text) {
                if m.count > 1, let v = toDouble(m[1]) { totals.append(v) }
            }
        }
        let total = totals.max()

        // Carburant.
        var liters: Double? = nil
        for m in matches(#"(\d{1,3}[.,]\d{1,3})\s?(?:l|litres?)\b"#, in: text) {
            if m.count > 1, let v = toDouble(m[1]), v >= 5, v <= 100 { liters = v; break }
        }
        let fuelWords = ["gazole", "sp95", "sp98", "e10", "e85", "carburant", "diesel", "essence"]
        let isFuel = liters != nil && fuelWords.contains { folded.contains($0) }

        // Prestations reconnues dans le carnet.
        var ids: [String] = []
        for it in maint {
            var keys = phrases[it.id] ?? []
            if keys.isEmpty { keys = [fold(it.name)] }
            if keys.contains(where: { folded.contains($0) }) { ids.append(it.id) }
        }
        return Parsed(date: date, km: km, total: total, liters: liters, isFuel: isFuel, itemIds: ids)
    }
}

// MARK: - Appareil photo (VisionKit)

struct DocumentCamera: UIViewControllerRepresentable {
    var onFinish: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let v = VNDocumentCameraViewController()
        v.delegate = context.coordinator
        return v
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([UIImage]) -> Void
        init(_ f: @escaping ([UIImage]) -> Void) { onFinish = f }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            var imgs: [UIImage] = []
            for i in 0..<scan.pageCount { imgs.append(scan.imageOfPage(at: i)) }
            onFinish(imgs)
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onFinish([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { onFinish([]) }
    }
}

// MARK: - Liste des factures

struct InvoicesView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        let list = store.data.invoices.sorted { $0.date > $1.date }
        let total = list.reduce(0.0) { $0 + ($1.total ?? 0) }
        ScrollView {
            VStack(spacing: 14) {
                NavigationLink { InvoiceScanView() } label: {
                    Label("Scanner une facture", systemImage: "doc.viewfinder").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                GlassCard(title: "Factures enregistrées", subtitle: list.isEmpty ? nil : "\(list.count) · \(f0(total)) €") {
                    if list.isEmpty {
                        Text("Scanne une facture d’entretien ou de carburant : l’app lit la date, le kilométrage et les prestations, puis met le carnet à jour. Tout reste sur ton iPhone.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(list) { inv in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(inv.title).font(.subheadline.weight(.semibold))
                                Spacer()
                                if let t = inv.total { Text(f2(t) + " €").font(.subheadline).monospacedDigit() }
                            }
                            Text(inv.date.formatted(date: .abbreviated, time: .omitted) +
                                 (inv.km.map { " · \(f0($0)) km" } ?? "") +
                                 (inv.liters.map { " · \(f1($0)) L" } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button(role: .destructive) {
                                store.data.invoices.removeAll { $0.id == inv.id }
                            } label: { Label("Supprimer", systemImage: "trash") }
                        }
                        .swipeDelete("Supprimer cette facture") {
                            store.data.invoices.removeAll { $0.id == inv.id }
                        }
                        Divider()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(AppBackground())
        .navigationTitle("Factures")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Scan

struct InvoiceScanView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var photo: PhotosPickerItem? = nil
    @State private var showCamera = false
    @State private var showPDF = false
    @State private var busy = false
    @State private var analyzed = false
    @State private var date = Date()
    @State private var kmText = ""
    @State private var totalText = ""
    @State private var litersText = ""
    @State private var isFuel = false
    @State private var fullTank = true
    @State private var selected: Set<String> = []
    @State private var message: String? = nil

    var body: some View {
        Form {
            Section {
                if VNDocumentCameraViewController.isSupported {
                    Button { showCamera = true } label: { Label("Scanner avec l’appareil photo", systemImage: "camera.viewfinder") }
                }
                PhotosPicker(selection: $photo, matching: .images) { Label("Choisir une photo", systemImage: "photo") }
                Button { showPDF = true } label: { Label("Importer un PDF", systemImage: "doc.fill") }
                Button { pasteText() } label: { Label("Coller le texte copié", systemImage: "doc.on.clipboard") }
            } header: {
                Text("Source")
            } footer: {
                Text("La lecture du texte est faite par l’iPhone (reconnaissance de texte iOS) : aucune IA externe, aucun envoi.")
            }
            if busy {
                Section { HStack { ProgressView(); Text("  Lecture du document…") } }
            }
            Section("Texte lu") {
                TextEditor(text: $text).frame(minHeight: 110).font(.footnote)
                Button("Analyser le texte") { analyze() }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if analyzed {
                Section("Résultat à vérifier") {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                    field("Kilométrage", $kmText, "km")
                    field("Total TTC", $totalText, "€")
                    Toggle("Plein de carburant", isOn: $isFuel)
                    if isFuel {
                        field("Litres", $litersText, "L")
                        Toggle("Plein complet", isOn: $fullTank)
                    }
                }
                Section("Prestations du carnet") {
                    ForEach(store.data.maint) { m in
                        Toggle(m.name, isOn: Binding(
                            get: { selected.contains(m.id) },
                            set: { on in if on { selected.insert(m.id) } else { selected.remove(m.id) } }))
                    }
                }
                Section {
                    Button { save() } label: { Label("Mettre à jour le carnet", systemImage: "checkmark.circle.fill") }
                }
            }
            if let m = message {
                Section { Text(m).foregroundStyle(.secondary) }
            }
        }
        .keyboardDone()
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Scanner une facture")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showCamera) {
            DocumentCamera { imgs in
                showCamera = false
                if !imgs.isEmpty { Task { await read(images: imgs) } }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showPDF, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { Task { await readPDF(url) } }
        }
        .onChange(of: photo) { _, new in
            guard let new = new else { return }
            Task {
                busy = true
                if let data = try? await new.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    await read(images: [img])
                } else {
                    busy = false
                    message = "Impossible de lire cette image."
                }
                photo = nil
            }
        }
    }

    private func field(_ label: String, _ b: Binding<String>, _ unit: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: b).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 100)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func read(images: [UIImage]) async {
        busy = true
        var parts: [String] = []
        for img in images { parts.append(await InvoiceScanner.recognize(img)) }
        text = parts.joined(separator: "\n")
        busy = false
        analyze()
    }

    private func readPDF(_ url: URL) async {
        busy = true
        let access = url.startAccessingSecurityScopedResource()
        let t = await InvoiceScanner.text(fromPDF: url)
        if access { url.stopAccessingSecurityScopedResource() }
        text = t
        busy = false
        analyze()
    }

    private func pasteText() {
        if let s = UIPasteboard.general.string, !s.isEmpty {
            text = s
            analyze()
        } else {
            message = "Le presse-papiers est vide."
        }
    }

    private func analyze() {
        let p = InvoiceScanner.parse(text, maint: store.data.maint, odo: store.settings.odo)
        date = p.date ?? Date()
        kmText = p.km.map { f0($0) } ?? ""
        totalText = p.total.map { f2($0).replacingOccurrences(of: ",", with: ".") } ?? ""
        litersText = p.liters.map { f1($0).replacingOccurrences(of: ",", with: ".") } ?? ""
        isFuel = p.isFuel
        selected = Set(p.itemIds)
        analyzed = true
        message = (p.date == nil && p.km == nil && p.total == nil)
            ? "Peu d’informations reconnues : corrige les champs à la main ou reprends une photo plus nette."
            : nil
    }

    private func num(_ s: String) -> Double? {
        InvoiceScanner.toDouble(s.trimmingCharacters(in: .whitespaces))
    }

    private func save() {
        let km = num(kmText)
        let total = num(totalText)
        let liters = num(litersText)
        var title = ""
        if isFuel, let l = liters, let k = km {
            let price = (total ?? 0) > 0 ? (total ?? 0) / l : store.settings.fuelPrice
            store.addFill(FuelFill(date: date, odo: k, liters: l, price: price, full: fullTank))
            title = "Plein de carburant"
        }
        for id in selected {
            store.markMaintDone(id, date: date, km: km ?? store.settings.odo)
        }
        let names = store.data.maint.filter { selected.contains($0.id) }.map { $0.name }
        if !names.isEmpty { title = names.prefix(2).joined(separator: ", ") + (names.count > 2 ? "…" : "") }
        if title.isEmpty { title = "Facture" }
        store.data.invoices.append(InvoiceRecord(date: date, km: km, total: total, liters: isFuel ? liters : nil,
                                                 title: title, itemIds: Array(selected), text: String(text.prefix(2000))))
        store.hapticOK += 1
        dismiss()
    }
}
