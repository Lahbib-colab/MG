import Foundation
import WidgetKit

/// Publie l'instantané pour le widget (écran d'accueil, écran verrouillé et CarPlay) et recharge sa timeline.
enum WidgetBridge {
    private static var last = Date.distantPast
    private static var lastSnap: WidgetSnapshot?

    static func publish(_ snap: WidgetSnapshot, force: Bool = false) {
        let now = Date()
        let changed = lastSnap.map {
            $0.charging != snap.charging || $0.tripActive != snap.tripActive || abs($0.soc - snap.soc) >= 1
                || $0.parkDate != snap.parkDate || $0.maintDetail != snap.maintDetail
        } ?? true
        guard force || changed || now.timeIntervalSince(last) >= 300 else { return }
        last = now
        lastSnap = snap
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
