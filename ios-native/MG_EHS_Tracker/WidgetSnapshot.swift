import Foundation
import Security

/// Instantané des données partagé entre l'app et le widget (compilé dans l'app ET dans l'extension).
/// Transmis via un App Group ; si le groupe est indisponible (installation sans App Group), le widget affiche « Ouvre l'app ».
struct WidgetSnapshot: Codable, Equatable {
    var soc: Double            // batterie estimée (%)
    var evKm: Double           // autonomie électrique
    var fuelKm: Double         // autonomie carburant
    var charging: Bool
    var chargeEnd: Date?       // heure de fin de charge estimée
    var updated: Date
    var tripActive: Bool? = nil
    var fuelLiters: Double? = nil
    var odo: Double? = nil
    var parkAddress: String? = nil
    var parkDate: Date? = nil
    var maintTitle: String? = nil      // prochain entretien
    var maintDetail: String? = nil     // « dans 850 km · 3 mois »
    var maintUrgent: Bool? = nil

    static let defaultGroup = "group.com.lahbib.mgehstracker"
    /// SideStore / AltStore re-signent l'app avec un identifiant de groupe réécrit (group.<équipe>.…) et le publient dans
    /// la clé Info.plist « ALTAppGroups » : on lit donc cet identifiant en priorité.
    static var group: String {
        (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String])?.first ?? defaultGroup
    }
    /// Vrai si le groupe est réellement accessible (installation signée avec l'App Group).
    static var groupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
    }

    // MARK: Repli Trousseau partagé (sans App Group)
    // Un compte Apple gratuit n'accorde pas toujours l'App Group, mais ses profils portent en général le groupe de trousseau
    // « ÉQUIPE.* » : l'app et le widget (même équipe) peuvent alors partager un élément de Trousseau.
    private static let kcService = "mgehs.widget.snapshot"

    /// Groupe de trousseau partagé « ÉQUIPE.mgehs.shared », déduit du groupe d'accès par défaut de ce processus.
    private static var sharedKeychainGroup: String? {
        let probe: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "mgehs.probe",
                                    kSecAttrAccount as String: "probe",
                                    kSecReturnAttributes as String: true]
        var out: AnyObject?
        var st = SecItemCopyMatching(probe as CFDictionary, &out)
        if st == errSecItemNotFound {
            var add = probe; add.removeValue(forKey: kSecReturnAttributes as String)
            add[kSecValueData as String] = Data([1])
            _ = SecItemAdd(add as CFDictionary, nil)
            st = SecItemCopyMatching(probe as CFDictionary, &out)
        }
        guard st == errSecSuccess, let a = out as? [String: Any], let g = a[kSecAttrAccessGroup as String] as? String,
              let team = g.split(separator: ".").first, !team.isEmpty else { return nil }
        return String(team) + ".mgehs.shared"
    }

    private static func kcQuery() -> [String: Any]? {
        guard let g = sharedKeychainGroup else { return nil }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: kcService,
                kSecAttrAccount as String: "snapshot",
                kSecAttrAccessGroup as String: g]
    }

    private static func kcSave(_ d: Data) -> Bool {
        guard var q = kcQuery() else { return false }
        SecItemDelete(q as CFDictionary)
        q[kSecValueData as String] = d
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    private static func kcLoad() -> Data? {
        guard var q = kcQuery() else { return nil }
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    /// Vrai si le Trousseau partagé est utilisable (écriture puis relecture).
    static var keychainAvailable: Bool {
        let d: Data = kcLoad() ?? Data("{}".utf8)
        return kcSave(d)
    }

    /// Détail technique du Trousseau partagé, affiché dans le diagnostic (groupe tenté et code d'erreur).
    static var keychainDiagnostic: String {
        guard let g = sharedKeychainGroup else { return "Trousseau : groupe d'accès introuvable." }
        guard var q = kcQuery() else { return "Trousseau : requête impossible." }
        SecItemDelete(q as CFDictionary)
        q[kSecValueData as String] = Data("test".utf8)
        let st = SecItemAdd(q as CFDictionary, nil)
        SecItemDelete(kcQuery()! as CFDictionary)
        let team = g.split(separator: ".").first.map(String.init) ?? "?"
        return "Trousseau : équipe \(team), code \(st)" + (st == errSecSuccess ? " (OK)" : st == -34018 ? " (droit manquant : installation sans Trousseau partagé)" : "")
    }

    /// Mode de partage réellement utilisé.
    static var sharingAvailable: Bool { groupAvailable || keychainAvailable }
    private static let key = "mg_widget_snapshot_v1"

    static func load() -> WidgetSnapshot? {
        guard let d = UserDefaults(suiteName: group)?.data(forKey: key) ?? kcLoad() else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(WidgetSnapshot.self, from: d)
    }

    func save() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        guard let d = try? enc.encode(self) else { return }
        UserDefaults(suiteName: Self.group)?.set(d, forKey: Self.key)
        if !Self.groupAvailable { _ = Self.kcSave(d) }
    }
}
