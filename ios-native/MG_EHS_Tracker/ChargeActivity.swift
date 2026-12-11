import Foundation
import ActivityKit

/// Données de l'activité en direct « Recharge » (écran verrouillé, Dynamic Island et tableau de bord CarPlay).
/// Ce fichier est compilé dans l'app ET dans l'extension MG_EHS_Widgets.
struct ChargeAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var soc0: Double
        var start: Date
        var end: Date
        var kw: Double
        var soc: Double = -1   // niveau estimé à `asOf` (%)
        var asOf: Date = Date()
    }
    var name: String
}

/// Données de l'activité en direct « Trajet » : autonomie calculée selon la vitesse (écran verrouillé, Dynamic Island, CarPlay).
struct DriveAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var kmh: Double        // vitesse actuelle
        var soc: Double        // batterie estimée (%)
        var rangeKm: Double    // autonomie électrique avec la conso lissée
        var rangeNowKm: Double // autonomie si tu gardes la vitesse actuelle
        var factor: Double     // facteur de consommation lissé
        var km: Double         // distance du trajet
    }
    var name: String
}
