import WidgetKit
import SwiftUI
import ActivityKit

@main
struct MGWidgetsBundle: WidgetBundle {
    var body: some Widget {
        BatteryWidget()
        ChargeLiveActivity()
        DriveLiveActivity()
    }
}

private func timerRange(_ end: Date) -> ClosedRange<Date> {
    let now = Date.now
    return now...max(end, now.addingTimeInterval(1))
}

private func progressRange(_ s: ChargeAttributes.ContentState) -> ClosedRange<Date> {
    s.start...max(s.end, s.start.addingTimeInterval(60))
}

private func pctText(_ s: ChargeAttributes.ContentState) -> String {
    let v = s.soc >= 0 ? s.soc : s.soc0
    return "\(Int(v.rounded())) %"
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
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pctText(context.state))
                            .font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.green)
                            .lineLimit(1).fixedSize()
                        Text(String(format: "%.1f kW", context.state.kw))
                            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Pleine à").font(.caption2).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                        Text(fullAt(context.state.end))
                            .font(.title3.weight(.bold)).monospacedDigit().lineLimit(1).fixedSize()
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 0) {
                        Text(timerInterval: timerRange(context.state.end), countsDown: true)
                            .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                            .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(width: 130)
                        Text("restant").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(timerInterval: progressRange(context.state), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                            .tint(.green)
                        HStack {
                            Text("Départ \(Int(context.state.soc0)) %")
                            Spacer()
                            Text("niveau à \(fullAt(context.state.asOf))")
                            Spacer()
                            Text("100 %")
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                HStack(spacing: 2) {
                    Image(systemName: "bolt.fill").foregroundStyle(.green)
                    Text(pctText(context.state)).font(.caption2.weight(.semibold)).monospacedDigit()
                }
            } compactTrailing: {
                Text(timerInterval: timerRange(context.state.end), countsDown: true)
                    .font(.caption2.weight(.semibold)).monospacedDigit().multilineTextAlignment(.trailing).frame(width: 48)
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
                    Text("\(pctText(state)) · pleine vers \(fullAt(state.end))").font(.caption)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Recharge MG EHS", systemImage: "bolt.car.fill").font(.headline).foregroundStyle(.green)
                    Spacer()
                    Text(pctText(state)).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(.green)
                    Text(String(format: "· %.1f kW", state.kw)).font(.subheadline).foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(timerInterval: timerRange(state.end), countsDown: true)
                        .font(.system(size: 38, weight: .bold, design: .rounded)).monospacedDigit()
                    Spacer()
                    Text("pleine vers \(fullAt(state.end))").font(.subheadline.weight(.semibold))
                }
                ProgressView(timerInterval: progressRange(state), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(.green)
                Text("Départ \(Int(state.soc0)) % · niveau estimé à \(fullAt(state.asOf))").font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
        }
    }
}

struct DriveLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DriveAttributes.self) { context in
            DriveActivityView(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.cyan)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(String(format: "%.0f", context.state.kmh))
                            .font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).fixedSize()
                        Text("km/h").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(String(format: "%.0f %%", context.state.soc))
                            .font(.title3.weight(.bold)).monospacedDigit().lineLimit(1).fixedSize()
                        Text("batterie").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 0) {
                        Text(String(format: "%.0f km", context.state.rangeNowKm))
                            .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7).frame(width: 130)
                        Text("autonomie").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(value: min(1, max(0, context.state.soc / 100.0))).tint(.cyan)
                        HStack {
                            Text(String(format: "Moyenne %.0f km", context.state.rangeKm))
                            Spacer()
                            Text(String(format: "Trajet %.1f km", context.state.km))
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "car.fill").foregroundStyle(.cyan)
            } compactTrailing: {
                Text(String(format: "%.0f km", context.state.rangeNowKm)).monospacedDigit()
            } minimal: {
                Image(systemName: "car.fill").foregroundStyle(.cyan)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

struct DriveActivityView: View {
    let state: DriveAttributes.ContentState
    @Environment(\.activityFamily) private var family

    var body: some View {
        if family == .small {
            HStack(spacing: 10) {
                Image(systemName: "car.fill").font(.title2).foregroundStyle(.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "%.0f km", state.rangeNowKm)).font(.title3.weight(.bold)).monospacedDigit()
                    Text(String(format: "%.0f km/h · %.0f %%", state.kmh, state.soc)).font(.caption)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Trajet MG EHS", systemImage: "car.fill").font(.headline).foregroundStyle(.cyan)
                    Spacer()
                    Text(String(format: "%.1f km", state.km)).font(.subheadline).foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(String(format: "%.0f km", state.rangeNowKm))
                        .font(.system(size: 38, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("d'autonomie").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.0f km/h", state.kmh)).font(.title3.weight(.semibold)).monospacedDigit()
                }
                ProgressView(value: min(1, max(0, state.soc / 100.0))).tint(.cyan)
                Text(String(format: "Batterie %.0f %% · moyenne lissée %.0f km · conso ×%.2f", state.soc, state.rangeKm, state.factor))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
        }
    }
}
