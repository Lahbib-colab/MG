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
        .description("Batterie, autonomies, boutons Démarrer et Je me gare, stationnement et entretien. Petit format compatible CarPlay.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct BatteryWidgetView: View {
    let entry: BatteryEntry
    @Environment(\.widgetFamily) private var family

    private func tint(_ s: WidgetSnapshot) -> Color {
        if s.charging { return .green }
        if s.soc < 15 { return .red }
        if s.soc < 30 { return .orange }
        return .cyan
    }

    var body: some View {
        if let s = entry.snap {
            switch family {
            case .systemMedium: medium(s)
            case .systemLarge: large(s)
            default: small(s)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "car.fill").font(.title2).foregroundStyle(.cyan)
                if WidgetSnapshot.sharingAvailable {
                    Text("Ouvre MG EHS").font(.caption.weight(.semibold)).foregroundStyle(.white)
                    Text("pour afficher la batterie").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                } else {
                    Text("Données non partagées").font(.caption.weight(.semibold)).foregroundStyle(.orange)
                    Text("App Group indisponible : réinstalle l'app").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
        }
    }

    // MARK: Composants

    private func ring(_ s: WidgetSnapshot, size: CGFloat, line: CGFloat, font: CGFloat) -> some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.14), lineWidth: line)
            Circle().trim(from: 0, to: CGFloat(min(1, max(0.01, s.soc / 100))))
                .stroke(tint(s), style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: -2) {
                Text("\(Int(s.soc.rounded()))").font(.system(size: font, weight: .semibold, design: .rounded)).monospacedDigit()
                if s.charging { Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.green) }
                else { Text("%").font(.caption2).foregroundStyle(.secondary) }
            }
            .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }

    private func ranges(_ s: WidgetSnapshot) -> some View {
        HStack(spacing: 8) {
            Label("\(Int(s.evKm.rounded()))", systemImage: "bolt.fill").foregroundStyle(.cyan)
            Label("\(Int(s.fuelKm.rounded()))", systemImage: "fuelpump.fill").foregroundStyle(.orange)
        }
        .font(.caption2.weight(.semibold)).labelStyle(.titleAndIcon)
    }

    @ViewBuilder
    private func status(_ s: WidgetSnapshot) -> some View {
        if s.charging, let end = s.chargeEnd, end > Date() {
            HStack(spacing: 4) {
                Image(systemName: "bolt.fill").foregroundStyle(.green)
                Text(timerInterval: Date()...end, countsDown: true).monospacedDigit().foregroundStyle(.green)
            }
            .font(.subheadline.weight(.semibold))
        } else if s.tripActive == true {
            Label("Trajet en cours", systemImage: "location.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.cyan)
        } else {
            Text("Total \(Int((s.evKm + s.fuelKm).rounded())) km").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
        }
    }

    private func actionButtons(_ s: WidgetSnapshot) -> some View {
        HStack(spacing: 8) {
            Link(destination: URL(string: "mgehs://start")!) {
                Label(s.tripActive == true ? "En route" : "Démarrer", systemImage: "location.fill")
                    .font(.caption.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 34)
                    .background(Color.cyan.opacity(0.9), in: Capsule()).foregroundStyle(.black)
            }
            Link(destination: URL(string: "mgehs://park")!) {
                Label("Je me gare", systemImage: "parkingsign")
                    .font(.caption.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 34)
                    .background(Color.white.opacity(0.16), in: Capsule()).foregroundStyle(.white)
            }
        }
    }

    private func parkLine(_ s: WidgetSnapshot) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "parkingsign.circle.fill").foregroundStyle(.indigo).font(.title3)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.parkAddress ?? "Position enregistrée").font(.caption.weight(.semibold)).lineLimit(1)
                if let d = s.parkDate {
                    Text("Garée " + d.formatted(.relative(presentation: .named))).font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("Aucune position").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
    }

    private func maintLine(_ s: WidgetSnapshot) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "wrench.and.screwdriver.fill").foregroundStyle(s.maintUrgent == true ? .orange : .teal).font(.callout)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.maintTitle ?? "Entretien").font(.caption.weight(.semibold)).lineLimit(1)
                Text(s.maintDetail ?? "Rien d'urgent").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
    }

    private func tile(_ label: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(label, systemImage: icon).font(.caption2).foregroundStyle(color)
            Text(value).font(.system(.headline, design: .rounded).weight(.semibold)).monospacedDigit().foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Formats

    private func small(_ s: WidgetSnapshot) -> some View {
        VStack(spacing: 6) {
            ring(s, size: 78, line: 9, font: 30)
            if s.charging, let end = s.chargeEnd, end > Date() {
                Text(timerInterval: Date()...end, countsDown: true)
                    .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.green)
            } else {
                ranges(s)
            }
        }
    }

    private func medium(_ s: WidgetSnapshot) -> some View {
        HStack(spacing: 14) {
            VStack(spacing: 6) {
                ring(s, size: 86, line: 10, font: 32)
                ranges(s)
            }
            VStack(alignment: .leading, spacing: 8) {
                status(s)
                parkLine(s)
                actionButtons(s)
            }
        }
    }

    private func large(_ s: WidgetSnapshot) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                ring(s, size: 104, line: 12, font: 38)
                VStack(alignment: .leading, spacing: 6) {
                    status(s)
                    Text("Électrique \(Int(s.evKm.rounded())) km").font(.caption).foregroundStyle(.cyan)
                    Text("Carburant \(Int(s.fuelKm.rounded())) km").font(.caption).foregroundStyle(.orange)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                tile("Carburant", s.fuelLiters.map { String(format: "%.0f L", $0) } ?? "–", "fuelpump.fill", .orange)
                tile("Compteur", s.odo.map { "\(Int($0)) km" } ?? "–", "gauge.with.dots.needle.67percent", .teal)
                tile("Total", "\(Int((s.evKm + s.fuelKm).rounded())) km", "road.lanes", .cyan)
            }
            parkLine(s)
            maintLine(s)
            Spacer(minLength: 0)
            actionButtons(s)
            Text("Mis à jour " + s.updated.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 9)).foregroundStyle(.secondary)
        }
    }
}
