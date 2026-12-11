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
    }
    var name: String
}
