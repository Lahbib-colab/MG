import SwiftUI
import UniformTypeIdentifiers

/// Sauvegarde automatique dans un dossier du Fichiers d'Apple (iCloud Drive, ou tout autre dossier).
/// Aucun compte ni serveur : le dossier choisi est synchronisé par iCloud Drive si tu l'y places.
final class BackupService: ObservableObject {
    static let shared = BackupService()
    static let fileName = "MG_EHS_Tracker_sauvegarde.json"

    @Published var folderName: String? = nil
    @Published var lastBackup: Date? = nil
    @Published var status: String? = nil
    @Published var restoreOffer: Date? = nil
    @Published var keychainDate: Date? = nil
    @Published var keychainBytes: Int = 0
    @Published var includeWallet: Bool = true {
        didSet { UserDefaults.standard.set(includeWallet, forKey: "backup_wallet") }
    }
    @Published var auto: Bool = true {
        didSet { UserDefaults.standard.set(auto, forKey: "backup_auto") }
    }

    private let bmKey = "backup_bookmark"
    private var work: DispatchWorkItem?
    private var pending = false
    private let queue = DispatchQueue(label: "mgehs.backup", qos: .utility)

    private init() {
        let d = UserDefaults.standard
        if let a = d.object(forKey: "backup_auto") as? Bool { auto = a }
        if let w = d.object(forKey: "backup_wallet") as? Bool { includeWallet = w }
        // Après une réinstallation : le signet du dossier est retrouvé dans le Trousseau (il survit à la désinstallation).
        if d.data(forKey: "backup_bookmark") == nil, let bm = CloudKeychain.loadBookmark() {
            d.set(bm, forKey: "backup_bookmark")
        }
        if let m = CloudKeychain.meta() { keychainDate = m.date; keychainBytes = m.bytes }
        lastBackup = d.object(forKey: "backup_last") as? Date
        folderName = d.string(forKey: "backup_folder_name")
    }

    var isConfigured: Bool { UserDefaults.standard.data(forKey: bmKey) != nil }

    // MARK: Dossier

    private func resolveFolder() -> URL? {
        guard let bm = UserDefaults.standard.data(forKey: bmKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bm, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale {
            let ok = url.startAccessingSecurityScopedResource()
            if let nb = try? url.bookmarkData() { UserDefaults.standard.set(nb, forKey: bmKey) }
            if ok { url.stopAccessingSecurityScopedResource() }
        }
        return url
    }

    func setFolder(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let bm = try? url.bookmarkData() else {
            status = "Impossible de mémoriser ce dossier."
            return
        }
        UserDefaults.standard.set(bm, forKey: bmKey)
        CloudKeychain.saveBookmark(bm)
        UserDefaults.standard.set(url.lastPathComponent, forKey: "backup_folder_name")
        folderName = url.lastPathComponent
        status = nil
        backupNow()
    }

    func forget() {
        UserDefaults.standard.removeObject(forKey: bmKey)
        CloudKeychain.deleteBookmark()
        UserDefaults.standard.removeObject(forKey: "backup_folder_name")
        folderName = nil
        status = nil
    }

    // MARK: Sauvegarde

    /// Appelé à chaque modification des données : sauvegarde différée de 25 s.
    func dataChanged() {
        guard auto else { return }
        pending = true
        work?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.backupNow() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: w)
    }

    /// Quand l'app passe en arrière-plan : on termine la sauvegarde en attente.
    func flush() {
        guard auto, pending else { return }
        work?.cancel()
        let id = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
        backupNow {
            if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
        }
    }

    func backupNow(done: (() -> Void)? = nil) {
        pending = false
        let src = AppStore.shared.storeFileURL
        let folder = resolveFolder()
        let withWallet = includeWallet
        let prefs = BackupService.collectPrefs()
        queue.async { [weak self] in
            // 1. Trousseau iCloud : toujours, sans réglage.
            let raw = try? Data(contentsOf: src)
            var kcOK = false
            if let raw { kcOK = CloudKeychain.save(raw) }
            let meta = CloudKeychain.meta()
            // 2. Dossier iCloud Drive (si choisi) : données, copie datée, cartes du Wallet, préférences.
            var folderOK: Bool? = nil
            if let folder, let raw {
                let access = folder.startAccessingSecurityScopedResource()
                defer { if access { folder.stopAccessingSecurityScopedResource() } }
                var ok = BackupService.write(raw, to: folder.appendingPathComponent(BackupService.fileName))
                let f = DateFormatter()
                f.dateFormat = "yyyy-MM-dd"
                let dated = folder.appendingPathComponent("MG_EHS_Tracker_" + f.string(from: Date()) + ".json")
                if !FileManager.default.fileExists(atPath: dated.path) {
                    _ = BackupService.write(raw, to: dated)
                    BackupService.prune(folder)
                }
                if let p = try? JSONSerialization.data(withJSONObject: prefs, options: [.sortedKeys]) {
                    _ = BackupService.write(p, to: folder.appendingPathComponent(BackupService.prefsName))
                }
                if withWallet { BackupService.syncWallet(to: folder.appendingPathComponent(BackupService.walletDir, isDirectory: true)) }
                if raw.isEmpty { ok = false }
                folderOK = ok
            }
            DispatchQueue.main.async {
                if kcOK || folderOK == true {
                    let now = Date()
                    self?.lastBackup = now
                    UserDefaults.standard.set(now, forKey: "backup_last")
                }
                if let m = meta { self?.keychainDate = m.date; self?.keychainBytes = m.bytes }
                var msgs: [String] = []
                if !kcOK { msgs.append("Trousseau iCloud : échec (taille ou accès).") }
                if folderOK == false { msgs.append("Dossier : vérifie qu'il est toujours accessible.") }
                self?.status = msgs.isEmpty ? nil : msgs.joined(separator: " ")
                done?()
            }
        }
    }

    static let prefsName = "MG_EHS_Tracker_prefs.json"
    static let walletDir = "MG_EHS_Tracker_Wallet"
    private static let prefKeys = ["rt_scenario"]

    private static func collectPrefs() -> [String: Any] {
        var o: [String: Any] = [:]
        for k in prefKeys { if let v = UserDefaults.standard.object(forKey: k) { o[k] = v } }
        return o
    }

    /// Copie les images du Wallet vers le dossier (uniquement ce qui a changé) et retire celles supprimées.
    private static func syncWallet(to dst: URL) {
        let fm = FileManager.default
        let src = WalletImages.dir
        guard let names = try? fm.contentsOfDirectory(atPath: src.path) else { return }
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: dst, options: [], error: &err) { u in
            try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        }
        for n in names where n.hasSuffix(".jpg") {
            let s = src.appendingPathComponent(n), d = dst.appendingPathComponent(n)
            let sv = try? s.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let dv = try? d.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            if let dv, dv.fileSize == sv?.fileSize, let dm = dv.contentModificationDate, let sm = sv?.contentModificationDate, dm >= sm { continue }
            guard let data = try? Data(contentsOf: s) else { continue }      // verrouillé : on réessaiera
            _ = write(data, to: d)
        }
        if let old = try? fm.contentsOfDirectory(atPath: dst.path) {
            for n in old where n.hasSuffix(".jpg") && !names.contains(n) {
                var e: NSError?
                NSFileCoordinator().coordinate(writingItemAt: dst.appendingPathComponent(n), options: .forDeleting, error: &e) { url in
                    try? fm.removeItem(at: url)
                }
            }
        }
    }

    /// Remet les images du Wallet et les préférences depuis le dossier de sauvegarde.
    private static func restoreExtras(from folder: URL) {
        let fm = FileManager.default
        let wd = folder.appendingPathComponent(walletDir, isDirectory: true)
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: wd, options: [], error: &err) { u in
            guard let names = try? fm.contentsOfDirectory(atPath: u.path) else { return }
            for n in names where n.hasSuffix(".jpg") {
                if let d = try? Data(contentsOf: u.appendingPathComponent(n)) {
                    try? d.write(to: WalletImages.dir.appendingPathComponent(n), options: [.atomic, .completeFileProtection])
                }
            }
        }
        let pf = folder.appendingPathComponent(prefsName)
        NSFileCoordinator().coordinate(readingItemAt: pf, options: [], error: &err) { u in
            if let d = try? Data(contentsOf: u), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                for (k, v) in o where prefKeys.contains(k) { UserDefaults.standard.set(v, forKey: k) }
            }
        }
    }

    private static func write(_ raw: Data, to url: URL) -> Bool {
        var err: NSError?
        var ok = false
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in
            do {
                try raw.write(to: u, options: .atomic)
                ok = true
            } catch {
                ok = false
            }
        }
        return ok
    }

    private static func prune(_ folder: URL) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        let dated = names.filter { $0.hasPrefix("MG_EHS_Tracker_20") && $0.hasSuffix(".json") }.sorted(by: >)
        for n in dated.dropFirst(7) {
            let u = folder.appendingPathComponent(n)
            var err: NSError?
            NSFileCoordinator().coordinate(writingItemAt: u, options: .forDeleting, error: &err) { url in
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    // MARK: Restauration

    private func readLatest() -> (Data, Date)? {
        guard let folder = resolveFolder() else { return nil }
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let target = folder.appendingPathComponent(BackupService.fileName)
        var err: NSError?
        var out: Data? = nil
        var mod: Date? = nil
        NSFileCoordinator().coordinate(readingItemAt: target, options: [], error: &err) { url in
            out = try? Data(contentsOf: url)
            mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }
        if let d = out { return (d, mod ?? Date()) }
        return nil
    }

    /// Meilleure sauvegarde disponible : la plus récente entre le dossier iCloud Drive et le Trousseau iCloud.
    private func bestSnapshot() -> (Data, Date, fromFolder: Bool)? {
        let f = readLatest()
        let k = CloudKeychain.load()
        switch (f, k) {
        case let (f?, k?): return f.1 >= k.1 ? (f.0, f.1, true) : (k.0, k.1, false)
        case let (f?, nil): return (f.0, f.1, true)
        case let (nil, k?): return (k.0, k.1, false)
        default: return nil
        }
    }

    @discardableResult
    func restore() -> Bool {
        guard let r = bestSnapshot() else {
            status = "Aucune sauvegarde trouvée (dossier ou Trousseau iCloud)."
            return false
        }
        return apply(r.0, date: r.1, folder: r.fromFolder)
    }

    /// Restaure uniquement depuis le Trousseau iCloud.
    @discardableResult
    func restoreFromKeychain() -> Bool {
        guard let k = CloudKeychain.load() else {
            status = "Aucune sauvegarde dans le Trousseau iCloud."
            return false
        }
        return apply(k.0, date: k.1, folder: false)
    }

    private func apply(_ raw: Data, date: Date, folder: Bool) -> Bool {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let d = try? dec.decode(AppData.self, from: raw) else {
            status = "Sauvegarde illisible."
            return false
        }
        AppStore.shared.data = d
        if let fo = resolveFolder() {
            let access = fo.startAccessingSecurityScopedResource()
            BackupService.restoreExtras(from: fo)
            if access { fo.stopAccessingSecurityScopedResource() }
        }
        status = "Données restaurées (sauvegarde du \(date.formatted(date: .abbreviated, time: .shortened)))."
        return true
    }

    /// Au lancement : si l'app est vide et qu'une sauvegarde existe (dossier ou Trousseau), on propose de la restaurer.
    func checkRestoreOffer() {
        guard restoreOffer == nil else { return }
        let d = AppStore.shared.data
        guard d.readings.isEmpty, d.fills.isEmpty, d.trips.isEmpty else { return }
        queue.async { [weak self] in
            if let r = self?.bestSnapshot() {
                DispatchQueue.main.async { self?.restoreOffer = r.1 }
            }
        }
    }
}

// MARK: - Écran

struct BackupView: View {
    @ObservedObject private var backup = BackupService.shared
    @State private var pick = false
    @State private var confirmRestore = false
    @State private var confirmKeychain = false

    var body: some View {
        Form {
            Section {
                Label("Sauvegarde cloud", systemImage: "icloud.fill").font(.headline)
                Text("Deux sauvegardes automatiques : le Trousseau iCloud (sans réglage) et un dossier iCloud Drive de ton choix (données, copies datées, cartes du Wallet). Après une désinstallation, l’app propose de restaurer au premier lancement.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Dernière sauvegarde",
                               value: backup.keychainDate.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Aucune")
                if backup.keychainBytes > 0 {
                    LabeledContent("Taille", value: ByteCountFormatter.string(fromByteCount: Int64(backup.keychainBytes), countStyle: .file))
                }
                Button { backup.backupNow() } label: { Label("Sauvegarder maintenant", systemImage: "arrow.up.circle.fill") }
                Button { confirmKeychain = true } label: { Label("Restaurer depuis le Trousseau iCloud", systemImage: "arrow.down.circle.fill") }
            } header: { Text("Trousseau iCloud (automatique)") } footer: {
                Text("Conservé après une désinstallation si tu réinstalles avec le même identifiant Apple et le même identifiant d’app (garde le même identifiant d’app dans Sideloadly). Le Trousseau iCloud doit être activé dans Réglages > [ton nom] > iCloud > Mots de passe et Trousseau. Les images du Wallet ne sont pas dans le Trousseau : elles vont dans le dossier.")
            }
            Section {
                if let n = backup.folderName {
                    LabeledContent("Dossier", value: n)
                    Button("Changer de dossier") { pick = true }
                } else {
                    Button { pick = true } label: { Label("Choisir un dossier iCloud Drive", systemImage: "icloud.and.arrow.up") }
                }
            } header: { Text("Dossier iCloud Drive (optionnel)") }
            if backup.folderName != nil {
                Section {
                    Toggle("Sauvegarde automatique", isOn: $backup.auto)
                    Toggle("Inclure les cartes du Wallet (images)", isOn: $backup.includeWallet)
                    LabeledContent("Dernière sauvegarde",
                                   value: backup.lastBackup.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Aucune")
                    Button { backup.backupNow() } label: { Label("Sauvegarder maintenant", systemImage: "arrow.up.circle.fill") }
                    Button { confirmRestore = true } label: { Label("Restaurer la dernière sauvegarde", systemImage: "arrow.down.circle.fill") }
                    Button("Ne plus utiliser ce dossier", role: .destructive) { backup.forget() }
                } footer: {
                    Text("Sauvegarde 25 s après chaque modification et à la fermeture de l’app. Une copie datée par jour est conservée (7 jours) à côté du fichier principal.")
                }
            }
            if let s = backup.status {
                Section { Text(s).foregroundStyle(.secondary) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Sauvegarde cloud")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $pick, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { backup.setFolder(url) }
        }
        .confirmationDialog("Remplacer les données de l’app par le Trousseau iCloud ?", isPresented: $confirmKeychain, titleVisibility: .visible) {
            Button("Restaurer", role: .destructive) { backup.restoreFromKeychain() }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Remplacer les données de l’app par la dernière sauvegarde ?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Restaurer", role: .destructive) { backup.restore() }
            Button("Annuler", role: .cancel) {}
        }
    }
}
