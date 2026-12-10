import SwiftUI
import CoreLocation

// MARK: - Modèle et service (données OpenStreetMap, comme la web app)

struct Charger: Identifiable, Equatable {
    var id: String
    var name: String
    var op: String
    var kw: Double?
    var sockets: [String]
    var points: Int?
    var fee: String
    var charge: String
    var hours: String
    var lat: Double
    var lon: Double
    var distM: Double
}

enum ChargerService {
    private static let endpoints = [
        "https://overpass-api.de/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter"
    ]

    static func fetch(lat: Double, lon: Double, radius: Int) async -> [Charger]? {
        let q = "[out:json][timeout:25];nwr[\"amenity\"=\"charging_station\"](around:\(radius),\(lat),\(lon));out center tags 120;"
        for ep in endpoints {
            guard var comps = URLComponents(string: ep) else { continue }
            comps.queryItems = [URLQueryItem(name: "data", value: q)]
            guard let url = comps.url else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let list = parse(data, lat: lat, lon: lon) {
                return list
            }
        }
        return nil
    }

    private static func power(_ tags: [String: String]) -> Double? {
        var best: Double? = nil
        for (k, v) in tags where k == "charging_station:output" || (k.hasPrefix("socket:") && k.hasSuffix(":output")) {
            let cleaned = v.lowercased()
            guard let re = try? NSRegularExpression(pattern: #"([\d.,]+)\s*(kw|w)?"#),
                  let m = re.firstMatch(in: cleaned, range: NSRange(location: 0, length: (cleaned as NSString).length)) else { continue }
            let ns = cleaned as NSString
            guard var x = Double(ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: ".")) else { continue }
            if m.range(at: 2).location != NSNotFound, ns.substring(with: m.range(at: 2)) == "w" { x /= 1000 }
            if x > 0, x <= 1000, best == nil || x > (best ?? 0) { best = x }
        }
        return best
    }

    private static func sockets(_ tags: [String: String]) -> [String] {
        let map: [(String, String)] = [("type2", "Type 2"), ("type2_combo", "CCS"), ("ccs", "CCS"), ("chademo", "CHAdeMO"),
                                       ("type1", "Type 1"), ("tesla_supercharger", "Tesla"), ("schuko", "Prise domestique")]
        var out: [String] = []
        for (k, label) in map {
            if let c = tags["socket:" + k], c != "no", !out.contains(label) { out.append(label) }
        }
        return out
    }

    private static func parse(_ data: Data, lat: Double, lon: Double) -> [Charger]? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let els = root["elements"] as? [[String: Any]] else { return nil }
        let me = CLLocation(latitude: lat, longitude: lon)
        var seen = Set<String>()
        var out: [Charger] = []
        for e in els {
            var la = e["lat"] as? Double
            var lo = e["lon"] as? Double
            if la == nil, let c = e["center"] as? [String: Any] {
                la = c["lat"] as? Double
                lo = c["lon"] as? Double
            }
            guard let a = la, let b = lo else { continue }
            let key = String(format: "%.5f,%.5f", a, b)
            if seen.contains(key) { continue }
            seen.insert(key)
            let t = (e["tags"] as? [String: String]) ?? [:]
            let idNum = (e["id"] as? Int).map { String($0) } ?? key
            out.append(Charger(
                id: idNum,
                name: t["name"] ?? t["brand"] ?? t["operator"] ?? "Borne de recharge",
                op: t["operator"] ?? t["network"] ?? t["brand"] ?? "",
                kw: power(t),
                sockets: sockets(t),
                points: Int(t["capacity"] ?? ""),
                fee: t["fee"] ?? "",
                charge: t["charge"] ?? "",
                hours: t["opening_hours"] ?? "",
                lat: a, lon: b,
                distM: me.distance(from: CLLocation(latitude: a, longitude: b))))
        }
        out.sort { $0.distM < $1.distM }
        return Array(out.prefix(40))
    }
}

// MARK: - Écran

struct ChargersView: View {
    @EnvironmentObject var store: AppStore
    @State private var list: [Charger] = []
    @State private var loading = false
    @State private var failed = false
    @State private var filter = 0
    @State private var radius = 3000
    @State private var origin: CLLocationCoordinate2D? = nil
    @State private var originLabel = ""

    private var shown: [Charger] {
        switch filter {
        case 1: return list.filter { ($0.kw ?? 0) >= 40 }
        case 2: return list.filter { ($0.kw ?? 0) > 0 && ($0.kw ?? 0) < 40 }
        default: return list
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                GlassCard(title: "Autour de", subtitle: originLabel) {
                    HStack(spacing: 10) {
                        Button { useCar() } label: { Label("Ma voiture", systemImage: "car.fill").frame(maxWidth: .infinity) }
                            .buttonStyle(SoftButtonStyle())
                            .disabled(store.data.parking == nil)
                        Button { useMe() } label: { Label("Ma position", systemImage: "location.fill").frame(maxWidth: .infinity) }
                            .buttonStyle(SoftButtonStyle())
                    }
                    Picker("Rayon", selection: $radius) {
                        Text("1 km").tag(1000)
                        Text("3 km").tag(3000)
                        Text("6 km").tag(6000)
                        Text("12 km").tag(12000)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: radius) { _, _ in load() }
                    Picker("Filtre", selection: $filter) {
                        Text("Toutes").tag(0)
                        Text("Rapides ≥ 40 kW").tag(1)
                        Text("Normales").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                if loading {
                    HStack { ProgressView(); Text("  Recherche des bornes…").foregroundStyle(.secondary) }.padding()
                } else if failed {
                    GlassCard { Text("Bornes indisponibles pour le moment (réseau ou serveur). Réessaie dans un instant.").foregroundStyle(.secondary)
                        Button("Réessayer") { load() } }
                } else if origin != nil && shown.isEmpty {
                    GlassCard { Text("Aucune borne trouvée dans ce rayon. Élargis la recherche.").foregroundStyle(.secondary) }
                }
                ForEach(shown) { c in card(c) }
                Text("Données OpenStreetMap : les tarifs ne sont indiqués que lorsqu’ils sont renseignés. Vérifie le prix sur la borne ou l’appli de l’opérateur.")
                    .font(.caption).foregroundStyle(.tertiary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(AppBackground())
        .navigationTitle("Bornes de recharge")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if origin == nil {
                if store.data.parking != nil { useCar() } else { useMe() }
            }
        }
    }

    private func card(_ c: Charger) -> some View {
        let fast = (c.kw ?? 0) >= 40
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).font(.headline).lineLimit(2)
                    if !c.op.isEmpty && c.op != c.name { Text(c.op).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Text(c.distM < 1000 ? "\(Int(c.distM)) m" : f1(c.distM / 1000) + " km")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            HStack(spacing: 6) {
                if let kw = c.kw { chip(f0(kw) + " kW", fast ? .orange : .cyan) }
                ForEach(c.sockets, id: \.self) { chip($0, .gray) }
                if let n = c.points { chip("\(n) point\(n > 1 ? "s" : "")", .gray) }
            }
            HStack(spacing: 6) {
                if c.fee == "no" { chip("Gratuit", .green) }
                else if c.fee == "yes" { chip("Payant", .orange) }
                if !c.charge.isEmpty { chip(c.charge, .orange) }
                if !c.hours.isEmpty { Text(c.hours).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Button {
                let q = c.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                if let u = URL(string: "http://maps.apple.com/?daddr=\(c.lat),\(c.lon)&q=\(q)&dirflg=d") { UIApplication.shared.open(u) }
            } label: { Label("Itinéraire", systemImage: "arrow.triangle.turn.up.right.diamond.fill").font(.subheadline) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 22)
    }

    private func chip(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(c.opacity(0.2), in: Capsule())
            .foregroundStyle(c == .gray ? Color.secondary : c)
    }

    private func useCar() {
        guard let p = store.data.parking else { return }
        origin = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)
        originLabel = "voiture garée"
        load()
    }

    private func useMe() {
        if let l = store.location.lastLocation {
            origin = l.coordinate
            originLabel = "ma position"
            load()
        } else {
            store.location.requestOnce()
            loading = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                loading = false
                if let l = store.location.lastLocation {
                    origin = l.coordinate
                    originLabel = "ma position"
                    load()
                } else {
                    failed = true
                }
            }
        }
    }

    private func load() {
        guard let o = origin else { return }
        loading = true
        failed = false
        Task {
            let r = await ChargerService.fetch(lat: o.latitude, lon: o.longitude, radius: radius)
            await MainActor.run {
                loading = false
                if let r = r { list = r } else { failed = true }
            }
        }
    }
}
