import Foundation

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
    private static let key = "mg_widget_snapshot_v1"

    static func load() -> WidgetSnapshot? {
        guard let d = UserDefaults(suiteName: group)?.data(forKey: key) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(WidgetSnapshot.self, from: d)
    }

    func save() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        guard let d = try? enc.encode(self) else { return }
        UserDefaults(suiteName: Self.group)?.set(d, forKey: Self.key)
    }
}
