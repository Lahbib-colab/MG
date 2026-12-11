import Foundation
import ActivityKit

/// Démarre, met à jour et termine l'activité en direct de recharge.
enum ChargeLive {
    static func sync(session c: ChargeSession?, end: Date?, soc: Double = -1) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        Task {
            let acts = Activity<ChargeAttributes>.activities
            guard let c = c, let end = end else {
                for a in acts { await a.end(nil, dismissalPolicy: .immediate) }
                return
            }
            let safeEnd = max(end, c.start.addingTimeInterval(60))
            let state = ChargeAttributes.ContentState(soc0: c.soc0, start: c.start, end: safeEnd, kw: c.powerKW, soc: soc, asOf: Date())
            let content = ActivityContent(state: state, staleDate: safeEnd.addingTimeInterval(900))
            if let a = acts.first {
                await a.update(content)
                for extra in acts.dropFirst() { await extra.end(nil, dismissalPolicy: .immediate) }
            } else {
                _ = try? Activity.request(attributes: ChargeAttributes(name: "MG EHS"), content: content, pushType: nil)
            }
        }
    }
}
