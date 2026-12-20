import SwiftUI
import Charts

/// Fiabilité de l'estimation d'autonomie (même idée que la web app).
struct Reliability {
    var score: Int
    var label: String
    var err: Double?
    var band: Double
    var tip: String
}

extension Calibration {
    mutating func addResidual(_ e: Double) {
        var r = residuals ?? []
        r.append(min(1, max(0, e)))
        residuals = Array(r.suffix(12))
    }
}

extension AppStore {
    var reliability: Reliability {
        let trips = data.trips
        let km = trips.reduce(0.0) { $0 + $1.km }
        let res = Array((data.calib.residuals ?? []).suffix(6))
        let err: Double? = res.isEmpty ? nil : res.reduce(0, +) / Double(res.count)
        let ncal = data.calib.samples
        let cov = min(1.0, km / 250.0) * 35
        let cal = min(1.0, Double(ncal) / 5.0) * 30
        let acc = err == nil ? 8.0 : max(0.0, 1 - (err ?? 0) / 0.25) * 25
        let dq = 7.0
        let score = max(5, min(99, Int((cov + cal + acc + dq).rounded())))
        let band: Double = err != nil ? max(0.03, min(0.3, err ?? 0)) : max(0.06, 0.18 - 0.12 * Double(score) / 100)
        let tip: String
        if ncal == 0 {
            tip = "Fais un relevé de batterie juste après un trajet : c’est lui qui règle l’algorithme."
        } else if km < 100 {
            tip = "Encore ≈ \(f0(max(10, ((100 - km) / 10).rounded() * 10))) km de trajets suivis pour une bonne fiabilité."
        } else if let e = err, e > 0.15 {
            tip = "Les estimations s’écartent d’environ \(f0(e * 100)) % de la réalité : continue les relevés après trajet."
        } else {
            tip = "Données solides : l’autonomie est ajustée en continu."
        }
        let label = score < 35 ? "faible" : (score < 65 ? "moyenne" : "bonne")
        return Reliability(score: score, label: label, err: err, band: band, tip: tip)
    }
}

struct ReliabilityCard: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        let r = store.reliability
        let tint: Color = r.score < 35 ? .orange : (r.score < 65 ? .yellow : .green)
        GlassCard(title: "Fiabilité de l’estimation", subtitle: "\(r.score) %") {
            ProgressView(value: Double(r.score), total: 100).tint(tint)
            Text("Fiabilité \(r.label)" + (r.err.map { " · erreur moyenne ±\(f0($0 * 100)) %" } ?? "") +
                 " · \(store.data.calib.samples) ajustement\(store.data.calib.samples > 1 ? "s" : "")")
                .font(.footnote).foregroundStyle(.secondary)
            Text(r.tip).font(.footnote)
            if let res = store.data.calib.residuals, res.count >= 2 {
                Text("Erreur des derniers calages").font(.caption).foregroundStyle(.secondary)
                Chart(Array(res.enumerated()), id: \.offset) { item in
                    LineMark(x: .value("Calage", item.offset + 1), y: .value("Erreur %", item.element * 100))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(tint)
                    PointMark(x: .value("Calage", item.offset + 1), y: .value("Erreur %", item.element * 100))
                        .foregroundStyle(tint)
                }
                .chartYAxisLabel("%")
                .frame(height: 110)
                .chartReveal(.vertical)
            }
        }
    }
}
