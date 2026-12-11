import WidgetKit
import SwiftUI
import ActivityKit

@main
struct MGWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ChargeLiveActivity()
    }
}

private func timerRange(_ end: Date) -> ClosedRange<Date> {
    let now = Date.now
    return now...max(end, now.addingTimeInterval(1))
}

private func progressRange(_ s: ChargeAttributes.ContentState) -> ClosedRange<Date> {
    s.start...max(s.end, s.start.addingTimeInterval(60))
}

private func fullAt(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "fr_FR")
    f.dateFormat = "HH:mm"
    return f.string(from: d)
}

struct ChargeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ChargeAttributes.self) { context in
            ChargeActivityView(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.green)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(String(format: "%.1f kW", context.state.kw), systemImage: "bolt.fill")
                        .foregroundStyle(.green)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("pleine \(fullAt(context.state.end))").font(.caption.weight(.semibold))
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(timerInterval: timerRange(context.state.end), countsDown: true)
                        .font(.title2.weight(.bold)).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(timerInterval: progressRange(context.state), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .tint(.green)
                }
            } compactLeading: {
                Image(systemName: "bolt.fill").foregroundStyle(.green)
            } compactTrailing: {
                Text(timerInterval: timerRange(context.state.end), countsDown: true)
                    .monospacedDigit().frame(width: 52)
            } minimal: {
                Image(systemName: "bolt.fill").foregroundStyle(.green)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

struct ChargeActivityView: View {
    let state: ChargeAttributes.ContentState
    @Environment(\.activityFamily) private var family

    var body: some View {
        if family == .small {
            // Tableau de bord CarPlay : lisible d'un coup d'œil.
            HStack(spacing: 10) {
                Image(systemName: "bolt.car.fill").font(.title2).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(timerInterval: timerRange(state.end), countsDown: true)
                        .font(.title3.weight(.bold)).monospacedDigit()
                    Text("pleine vers \(fullAt(state.end))").font(.caption)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Recharge MG EHS", systemImage: "bolt.car.fill").font(.headline).foregroundStyle(.green)
                    Spacer()
                    Text(String(format: "%.1f kW", state.kw)).font(.subheadline).foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(timerInterval: timerRange(state.end), countsDown: true)
                        .font(.system(size: 38, weight: .bold, design: .rounded)).monospacedDigit()
                    Spacer()
                    Text("pleine vers \(fullAt(state.end))").font(.subheadline.weight(.semibold))
                }
                ProgressView(timerInterval: progressRange(state), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(.green)
                Text("Départ \(Int(state.soc0)) %").font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
        }
    }
}
