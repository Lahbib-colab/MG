import WidgetKit
import SwiftUI

struct BatteryEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct BatteryProvider: TimelineProvider {
    func placeholder(in context: Context) -> BatteryEntry {
        BatteryEntry(date: .now, snap: WidgetSnapshot(soc: 80, evKm: 40, fuelKm: 400, charging: false, chargeEnd: nil, updated: .now))
    }
    func getSnapshot(in context: Context, completion: @escaping (BatteryEntry) -> Void) {
        completion(BatteryEntry(date: .now, snap: WidgetSnapshot.load() ?? placeholder(in: context).snap))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryEntry>) -> Void) {
        let e = BatteryEntry(date: .now, snap: WidgetSnapshot.load())
        completion(Timeline(entries: [e], policy: .after(Date().addingTimeInterval(15 * 60))))
    }
}

struct BatteryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MGBatteryWidget", provider: BatteryProvider()) { entry in
            BatteryWidgetView(entry: entry)
                .containerBackground(Color.black, for: .widget)
        }
        .configurationDisplayName("Batterie MG EHS")
        .description("Niveau de batterie, autonomie électrique et totale. Compatible CarPlay.")
        .supportedFamilies([.systemSmall])
    }
}

struct BatteryWidgetView: View {
    let entry: BatteryEntry

    private func tint(_ s: WidgetSnapshot) -> Color {
        if s.charging { return .green }
        if s.soc < 15 { return .red }
        if s.soc < 30 { return .orange }
        return .cyan
    }

    var body: some View {
        if let s = entry.snap {
            VStack(spacing: 6) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.14), lineWidth: 9)
                    Circle().trim(from: 0, to: CGFloat(min(1, max(0.01, s.soc / 100))))
                        .stroke(tint(s), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: -2) {
                        Text("\(Int(s.soc.rounded()))").font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                        if s.charging { Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.green) }
                        else { Text("%").font(.caption2).foregroundStyle(.secondary) }
                    }
                    .foregroundStyle(.white)
                }
                .frame(width: 78, height: 78)
                if s.charging, let end = s.chargeEnd, end > Date() {
                    Text(timerInterval: Date()...end, countsDown: true)
                        .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.green)
                } else {
                    HStack(spacing: 8) {
                        Label("\(Int(s.evKm.rounded()))", systemImage: "bolt.fill").foregroundStyle(.cyan)
                        Label("\(Int(s.fuelKm.rounded()))", systemImage: "fuelpump.fill").foregroundStyle(.orange)
                    }
                    .font(.caption2.weight(.semibold)).labelStyle(.titleAndIcon)
                }
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "car.fill").font(.title2).foregroundStyle(.cyan)
                Text("Ouvre MG EHS").font(.caption.weight(.semibold)).foregroundStyle(.white)
                Text("pour afficher la batterie").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }
}
