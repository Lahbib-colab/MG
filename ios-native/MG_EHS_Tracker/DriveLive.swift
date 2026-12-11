import Foundation
import ActivityKit

/// Démarre, met à jour (au plus toutes les 8 s) et termine l'activité en direct du trajet.
enum DriveLive {
    private static var lastUpdate = Date.distantPast

    static func sync(_ state: DriveAttributes.ContentState?, force: Bool = false) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard let state = state else {
            lastUpdate = .distantPast
            Task { for a in Activity<DriveAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        let now = Date()
        if !force && now.timeIntervalSince(lastUpdate) < 8 { return }
        lastUpdate = now
        Task {
            let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(180))
            let acts = Activity<DriveAttributes>.activities
            if let a = acts.first {
                await a.update(content)
            } else {
                _ = try? Activity.request(attributes: DriveAttributes(name: "MG EHS"), content: content, pushType: nil)
            }
        }
    }
}
