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
        UserDefaults.standard.set(url.lastPathComponent, forKey: "backup_folder_name")
        folderName = url.lastPathComponent
        status = nil
        backupNow()
    }

    func forget() {
        UserDefaults.standard.removeObject(forKey: bmKey)
        UserDefaults.standard.removeObject(forKey: "backup_folder_name")
        folderName = nil
        status = nil
    }

    // MARK: Sauvegarde

    /// Appelé à chaque modification des données : sauvegarde différée de 25 s.
    func dataChanged() {
        guard auto, isConfigured else { return }
        pending = true
        work?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.backupNow() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: w)
    }

    /// Quand l'app passe en arrière-plan : on termine la sauvegarde en attente.
    func flush() {
        guard auto, isConfigured, pending else { return }
        work?.cancel()
        let id = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
        backupNow {
            if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
        }
    }

    func backupNow(done: (() -> Void)? = nil) {
        guard let folder = resolveFolder() else {
            status = "Aucun dossier choisi."
            done?()
            return
        }
        pending = false
        let src = AppStore.shared.storeFileURL
        queue.async { [weak self] in
            let access = folder.startAccessingSecurityScopedResource()
            defer { if access { folder.stopAccessingSecurityScopedResource() } }
            var okWrite = false
            if let raw = try? Data(contentsOf: src) {
                okWrite = BackupService.write(raw, to: folder.appendingPathComponent(BackupService.fileName))
                // une copie datée par jour, on garde les 7 dernières
                let f = DateFormatter()
                f.dateFormat = "yyyy-MM-dd"
                let dated = folder.appendingPathComponent("MG_EHS_Tracker_" + f.string(from: Date()) + ".json")
                if !FileManager.default.fileExists(atPath: dated.path) {
                    _ = BackupService.write(raw, to: dated)
                    BackupService.prune(folder)
                }
            }
            DispatchQueue.main.async {
                if okWrite {
                    let now = Date()
                    self?.lastBackup = now
                    UserDefaults.standard.set(now, forKey: "backup_last")
                    self?.status = nil
                } else {
                    self?.status = "Échec de la sauvegarde : vérifie que le dossier est toujours accessible."
                }
                done?()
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

    @discardableResult
    func restore() -> Bool {
        guard let r = readLatest() else {
            status = "Aucune sauvegarde trouvée dans ce dossier."
            return false
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let d = try? dec.decode(AppData.self, from: r.0) else {
            status = "Sauvegarde illisible."
            return false
        }
        AppStore.shared.data = d
        status = "Données restaurées (sauvegarde du \(r.1.formatted(date: .abbreviated, time: .shortened)))."
        return true
    }

    /// Au lancement : si l'app est vide et qu'une sauvegarde existe, on propose de la restaurer.
    func checkRestoreOffer() {
        guard isConfigured, restoreOffer == nil else { return }
        let d = AppStore.shared.data
        guard d.readings.isEmpty, d.fills.isEmpty, d.trips.isEmpty else { return }
        queue.async { [weak self] in
            if let r = self?.readLatest() {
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

    var body: some View {
        Form {
            Section {
                Label("Sauvegarde cloud", systemImage: "icloud.fill").font(.headline)
                Text("Choisis un dossier dans iCloud Drive (ou un autre dossier de l’app Fichiers) : l’app y enregistre automatiquement toutes tes données. Pour les retrouver sur un autre iPhone, ou après une réinstallation, choisis le même dossier puis « Restaurer ».")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Dossier") {
                if let n = backup.folderName {
                    LabeledContent("Dossier", value: n)
                    Button("Changer de dossier") { pick = true }
                } else {
                    Button { pick = true } label: { Label("Choisir un dossier iCloud Drive", systemImage: "icloud.and.arrow.up") }
                }
            }
            if backup.folderName != nil {
                Section {
                    Toggle("Sauvegarde automatique", isOn: $backup.auto)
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
        .confirmationDialog("Remplacer les données de l’app par la dernière sauvegarde ?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Restaurer", role: .destructive) { backup.restore() }
            Button("Annuler", role: .cancel) {}
        }
    }
}
