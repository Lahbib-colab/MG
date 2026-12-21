import SwiftUI
import Charts

// MARK: - Calculs de l'analyse de conduite (même logique que la web app)

enum DriveAnalysis {
    static let colors: [Color] = [
        Color(red: 0.10, green: 0.76, blue: 1.00),
        Color(red: 0.24, green: 0.86, blue: 0.52),
        Color(red: 1.00, green: 0.76, blue: 0.30),
        Color(red: 1.00, green: 0.48, blue: 0.00),
        Color(red: 1.00, green: 0.30, blue: 0.43)
    ]
    static let labels = ["< 30", "30–60", "60–90", "90–110", "> 110"]
    static let names = ["Ville", "Route lente", "Route", "Voie rapide", "Autoroute rapide"]
    static let mids: [Double] = [20, 45, 75, 100, 125]

    static func binIndex(_ kmh: Double) -> Int {
        if kmh < 30 { return 0 }
        if kmh < 60 { return 1 }
        if kmh < 90 { return 2 }
        if kmh < 110 { return 3 }
        return 4
    }

    /// Surconsommation relative à la vitesse (1,0 ≈ 75 km/h), interpolée.
    static func g(_ v: Double) -> Double {
        let p: [(Double, Double)] = [(0, 1.02), (30, 0.93), (50, 0.97), (70, 1.05), (90, 1.16), (110, 1.33), (130, 1.58), (150, 1.9)]
        if v <= p[0].0 { return p[0].1 }
        for i in 1..<p.count where v <= p[i].0 {
            let a = p[i - 1]
            let b = p[i]
            return a.1 + (b.1 - a.1) * (v - a.0) / (b.0 - a.0)
        }
        return p[p.count - 1].1
    }

    /// Part électrique d'un trajet (0…1) d'après le carburant brûlé.
    static func tripEv(km: Double, fuelL: Double) -> Double {
        if km <= 0 { return 1 }
        return max(0, min(1, 1 - fuelL / (km * 0.06)))
    }

    static func score(bins: [Double], ev: Double) -> Int? {
        let w: [Double] = [0, 0, 0.15, 0.5, 1]
        var tot = 0.0
        var p = 0.0
        for (i, x) in bins.enumerated() where i < 5 {
            tot += x
            p += x * w[i]
        }
        if tot <= 0 { return nil }
        let v = 0.7 * (100 * (1 - 0.9 * p / tot)) + 30 * ev
        return Int(max(0, min(100, v)).rounded())
    }

    static func grade(_ s: Int) -> (text: String, color: Color) {
        if s >= 85 { return ("Excellent", Color(red: 0.24, green: 0.86, blue: 0.52)) }
        if s >= 70 { return ("Très bien", Color(red: 0.10, green: 0.76, blue: 1.00)) }
        if s >= 55 { return ("Bien", Color(red: 1.00, green: 0.76, blue: 0.30)) }
        if s >= 40 { return ("À améliorer", Color(red: 1.00, green: 0.48, blue: 0.00)) }
        return ("Énergivore", Color(red: 1.00, green: 0.30, blue: 0.43))
    }

    static func tripScore(_ t: TripRecord) -> Int? {
        guard let b = t.bins else { return nil }
        return score(bins: b, ev: tripEv(km: t.km, fuelL: t.fuelL ?? 0))
    }

    // MARK: Agrégat

    struct Agg {
        var bins = [Double](repeating: 0, count: 5)
        var km = 0.0
        var hours = 0.0
        var fuelKm = 0.0
        var fuelL = 0.0
        var evKm = 0.0
        var maxKmh = 0.0
        var durS = 0.0
        var count = 0

        var total: Double { max(0.0001, bins.reduce(0, +)) }
        var avgKmh: Double? { hours > 0 ? km / hours : nil }
        var evShare: Double { km > 0 ? evKm / km : 1 }
        var score: Int { DriveAnalysis.score(bins: bins, ev: evShare) ?? 0 }
        var l100: Double? { fuelKm >= 10 ? fuelL / fuelKm * 100 : nil }
        var share: [Double] { bins.map { $0 / total } }
    }

    static func aggregate(_ trips: [TripRecord]) -> Agg {
        var a = Agg()
        for t in trips {
            guard let b = t.bins, b.count == 5 else { continue }
            a.count += 1
            a.km += t.km
            for i in 0..<5 { a.bins[i] += b[i] }
            if t.avgKmh > 0 { a.hours += t.km / t.avgKmh }
            let fl = t.fuelL ?? 0
            if fl > 0, t.km >= 5 {
                a.fuelKm += t.km
                a.fuelL += fl
            }
            a.evKm += t.km * tripEv(km: t.km, fuelL: fl)
            a.maxKmh = max(a.maxKmh, t.maxKmh)
            a.durS += max(0, t.end.timeIntervalSince(t.start))
        }
        return a
    }

    // MARK: Semaines

    struct Week: Identifiable {
        var id: Date { start }
        var start: Date
        var km: Double
        var count: Int
        var score: Int?
    }

    static func weeks(_ trips: [TripRecord], count: Int = 8) -> [Week] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        guard let cur = cal.dateInterval(of: .weekOfYear, for: Date())?.start else { return [] }
        var out: [Week] = []
        for i in stride(from: count - 1, through: 0, by: -1) {
            guard let st = cal.date(byAdding: .weekOfYear, value: -i, to: cur),
                  let en = cal.date(byAdding: .weekOfYear, value: 1, to: st) else { continue }
            let list = trips.filter { $0.start >= st && $0.start < en }
            let a = aggregate(list)
            out.append(Week(start: st, km: a.km, count: a.count, score: a.count > 0 ? a.score : nil))
        }
        return out
    }

    // MARK: Conseils

    static func tips(_ a: Agg, weeks: [Week]) -> [(color: Color, text: String)] {
        var t: [(color: Color, text: String)] = []
        let sh = a.share
        let hy = a.fuelKm >= 10 ? a.fuelL / a.fuelKm : 0
        if a.bins[4] >= 5, sh[4] >= 0.12 {
            let f = 1 - g(110) / g(130)
            let saved = hy * a.bins[4] * f
            var s = "≈ \(f0(sh[4] * 100)) % de tes km se font au-dessus de 110 km/h. Rouler à 110 plutôt qu’à 130 réduit la consommation d’environ \(f0(f * 100)) %"
            if saved >= 0.3 { s += " (≈ \(f1(saved)) L d’essence économisés sur ces \(f0(a.bins[4])) km)" }
            t.append((colors[4], s + "."))
        }
        if a.fuelKm >= 20, a.evShare < 0.65 {
            t.append((colors[3], "Seulement ≈ \(f0(a.evShare * 100)) % de tes km sont électriques. Branche la voiture avant de partir : un trajet démarré batterie pleine consomme nettement moins d’essence."))
        }
        if sh[0] >= 0.5 {
            t.append((colors[0], "Beaucoup de trajets lents : c’est là que le mode électrique est le plus économe."))
        }
        let scored = weeks.filter { $0.score != nil }
        if scored.count >= 2, let x = scored[scored.count - 1].score, let y = scored[scored.count - 2].score, abs(x - y) >= 3 {
            let up = x > y
            t.append((up ? colors[1] : colors[3], "Score \(up ? "en hausse" : "en baisse") de \(abs(x - y)) points par rapport à la semaine précédente."))
        }
        if a.score >= 85 {
            t.append((colors[1], "Conduite très économe : vitesses modérées et trajets surtout électriques. Continue ainsi."))
        }
        if t.isEmpty {
            t.append((colors[1], "Fais quelques trajets de plus : l’app affinera ton profil et tes conseils."))
        }
        return Array(t.prefix(3))
    }

    static func shareText(_ a: Agg) -> String {
        let gr = grade(a.score)
        var s = "MG EHS · bilan de conduite\nScore éco : \(a.score)/100 (\(gr.text))\n\(a.count) trajets · \(f0(a.km)) km"
        if let v = a.avgKmh { s += " · \(f0(v)) km/h de moyenne" }
        s += "\nKm électriques : ≈ \(f0(a.evShare * 100)) %\nVitesses : "
        s += (0..<5).map { labels[$0] + " " + f0(a.share[$0] * 100) + " %" }.joined(separator: " · ")
        return s
    }
}

// MARK: - Anneau

struct DriveRing: View {
    let share: [Double]
    let score: Int
    let selected: Int?

    private func start(_ i: Int) -> Double { share.prefix(i).reduce(0, +) }

    var body: some View {
        let gr = DriveAnalysis.grade(score)
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 16)
            ForEach(0..<5, id: \.self) { i in
                if share[i] > 0.001 {
                    let a = start(i)
                    let gap = share[i] > 0.03 ? 0.006 : 0.0
                    Circle()
                        .trim(from: a, to: max(a + 0.001, a + share[i] - gap))
                        .stroke(DriveAnalysis.colors[i], style: StrokeStyle(lineWidth: selected == i ? 22 : 16, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                        .opacity(selected == nil || selected == i ? 1 : 0.3)
                }
            }
            VStack(spacing: 0) {
                if let s = selected {
                    Text(f0(share[s] * 100) + " %")
                        .font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(DriveAnalysis.labels[s]).font(.footnote).foregroundStyle(.secondary)
                    Text("km/h").font(.caption.weight(.bold)).foregroundStyle(DriveAnalysis.colors[s])
                } else {
                    Text("\(score)")
                        .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("/ 100").font(.footnote).foregroundStyle(.secondary)
                    Text(gr.text).font(.caption.weight(.bold)).foregroundStyle(gr.color)
                }
            }
        }
        .frame(width: 168, height: 168)
        .padding(8)
        .animation(.easeInOut(duration: 0.25), value: selected)
    }
}

// MARK: - Écran

struct DriveView: View {
    @EnvironmentObject var store: AppStore
    @State private var sel: Int? = nil

    var body: some View {
        let trips = store.data.trips
        let a = DriveAnalysis.aggregate(trips)
        ScrollView {
            VStack(spacing: 14) {
                if a.count == 0 {
                    GlassCard(title: "Analyse de conduite") {
                        Text("Fais un trajet avec « Démarrer » sur l’accueil : l’app mesure ta vitesse, calcule ton score éco et ajuste l’autonomie. Tu peux aussi importer les trajets de la web app (Plus > Sauvegarde et données).")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    content(a)
                }
                ReliabilityCard()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(AppBackground())
        .navigationTitle("Analyse de conduite")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: sel)
    }

    @ViewBuilder
    private func content(_ a: DriveAnalysis.Agg) -> some View {
        let weeks = DriveAnalysis.weeks(store.data.trips)
        let st = a.avgKmh.map { v in v < 30 ? "Urbain" : (v < 55 ? "Mixte" : (v < 80 ? "Routier" : "Autoroute")) }
        GlassCard(title: "Score éco", subtitle: st) {
            HStack(spacing: 8) {
                DriveRing(share: a.share, score: a.score, selected: sel)
                VStack(spacing: 4) {
                    ForEach(0..<5, id: \.self) { i in
                        Button {
                            sel = (sel == i) ? nil : i
                        } label: {
                            HStack(spacing: 6) {
                                Circle().fill(DriveAnalysis.colors[i]).frame(width: 9, height: 9)
                                Text(DriveAnalysis.labels[i]).font(.caption).foregroundStyle(.primary)
                                Spacer(minLength: 2)
                                Text(f0(a.share[i] * 100) + " %").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.primary)
                            }
                            .padding(.vertical, 5).padding(.horizontal, 8)
                            .background(sel == i ? DriveAnalysis.colors[i].opacity(0.18) : Color.clear, in: Capsule())
                            .opacity(a.share[i] <= 0 ? 0.4 : 1)
                        }
                        .buttonStyle(TapStyle())
                    }
                }
            }
            detail(a)
        }
        GlassCard(title: "En chiffres") {
            HStack(spacing: 10) {
                StatTile(label: "Trajets", value: "\(a.count)", unit: f0(a.km) + " km")
                StatTile(label: "Vitesse moy.", value: a.avgKmh.map { f0($0) } ?? "–", unit: "km/h")
            }
            HStack(spacing: 10) {
                StatTile(label: "Hybride", value: a.l100.map { f1($0) } ?? "–", unit: "L/100 km")
                StatTile(label: "Km électriques", value: f0(a.evShare * 100), unit: "%")
            }
            HStack(spacing: 10) {
                StatTile(label: "Vitesse maxi", value: a.maxKmh > 0 ? f0(a.maxKmh) : "–", unit: "km/h")
                StatTile(label: "Au volant", value: a.durS > 0 ? hoursMinutes(a.durS / 60) : "–")
            }
        }
        GlassCard(title: "Par semaine", subtitle: "hauteur = km · couleur = score") {
            Chart(weeks) { w in
                BarMark(x: .value("Semaine", w.start, unit: .weekOfYear), y: .value("km", w.km))
                    .foregroundStyle(w.score.map { DriveAnalysis.grade($0).color } ?? Color.gray.opacity(0.3))
                    .cornerRadius(5)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .weekOfYear)) { _ in AxisValueLabel(format: .dateTime.day().month(.defaultDigits)) } }
            .frame(height: 150)
            .chartReveal(.vertical)
        }
        GlassCard(title: "Conseils") {
            ForEach(Array(DriveAnalysis.tips(a, weeks: weeks).enumerated()), id: \.offset) { _, tip in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(tip.color).frame(width: 9, height: 9).padding(.top, 5)
                    Text(tip.text).font(.subheadline)
                }
            }
        }
        HStack(spacing: 10) {
            NavigationLink { TripsView() } label: {
                Label("Trajets suivis (\(a.count))", systemImage: "road.lanes").frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftButtonStyle())
            ShareLink(item: DriveAnalysis.shareText(a)) {
                Label("Partager le bilan", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftButtonStyle())
        }
    }

    @ViewBuilder
    private func detail(_ a: DriveAnalysis.Agg) -> some View {
        if let s = sel {
            let rel = Int(((DriveAnalysis.g(DriveAnalysis.mids[s]) / DriveAnalysis.g(75) - 1) * 100).rounded())
            let km = a.bins[s]
            let txt: String = s == 2
                ? "Vitesse de référence pour la consommation."
                : "À cette allure, la consommation est environ \(rel >= 0 ? "+" : "−")\(abs(rel)) % par rapport à 75 km/h."
            VStack(alignment: .leading, spacing: 2) {
                Text("\(DriveAnalysis.names[s]) · \(DriveAnalysis.labels[s]) km/h").font(.subheadline.weight(.semibold))
                Text("\(f0(km)) km parcourus (\(f0(km / a.total * 100)) %). " + txt).font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let gr = DriveAnalysis.grade(a.score)
            VStack(alignment: .leading, spacing: 2) {
                Text("Score éco \(a.score) / 100 · \(gr.text)").font(.subheadline.weight(.semibold))
                Text("Il combine tes vitesses (moins d’autoroute rapide = mieux) et la part de km parcourus en électrique. Touche un segment pour le détail.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
