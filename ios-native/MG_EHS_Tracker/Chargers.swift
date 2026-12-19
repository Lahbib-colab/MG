import SwiftUI
import MapKit
import CoreLocation

// MARK: - Modèle et service (Apple Plans / MapKit)

struct Charger: Identifiable, Equatable {
    var id: String
    var name: String
    var address: String
    var phone: String
    var lat: Double
    var lon: Double
    var distM: Double
    var item: MKMapItem

    static func == (a: Charger, b: Charger) -> Bool { a.id == b.id && a.distM == b.distM }
}

enum ChargerService {
    private static func address(_ p: MKPlacemark) -> String {
        [p.subThoroughfare, p.thoroughfare, p.locality].compactMap { $0 }.joined(separator: " ")
    }

    static func fetch(lat: Double, lon: Double, radius: Int) async -> [Charger]? {
        let center = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        var items: [MKMapItem] = []
        var okAny = false

        // 1. Points d'intérêt « borne de recharge » d'Apple Plans.
        let poi = MKLocalPointsOfInterestRequest(center: center, radius: CLLocationDistance(radius))
        poi.pointOfInterestFilter = MKPointOfInterestFilter(including: [.evCharger])
        if let r = try? await MKLocalSearch(request: poi).start() {
            okAny = true
            items.append(contentsOf: r.mapItems)
        }

        // 2. Recherche par texte dans la zone, pour compléter.
        let q = MKLocalSearch.Request()
        q.naturalLanguageQuery = "borne de recharge véhicule électrique"
        q.region = MKCoordinateRegion(center: center, latitudinalMeters: Double(radius) * 2, longitudinalMeters: Double(radius) * 2)
        if let r = try? await MKLocalSearch(request: q).start() {
            okAny = true
            items.append(contentsOf: r.mapItems)
        }
        if !okAny { return nil }

        let me = CLLocation(latitude: lat, longitude: lon)
        var out: [Charger] = []
        for it in items {
            let c = it.placemark.coordinate
            let d = me.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
            if d > Double(radius) * 1.15 { continue }
            // doublons : même endroit à 25 m près
            if out.contains(where: { abs($0.lat - c.latitude) < 0.00025 && abs($0.lon - c.longitude) < 0.00025 }) { continue }
            out.append(Charger(
                id: String(format: "%.5f,%.5f", c.latitude, c.longitude),
                name: it.name ?? "Borne de recharge",
                address: address(it.placemark),
                phone: it.phoneNumber ?? "",
                lat: c.latitude, lon: c.longitude, distM: d, item: it))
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
    @State private var radius = 3000
    @State private var origin: CLLocationCoordinate2D? = nil
    @State private var originLabel = ""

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
                }
                if let o = origin, !list.isEmpty {
                    Map(initialPosition: .region(MKCoordinateRegion(center: o, latitudinalMeters: Double(radius) * 2.2, longitudinalMeters: Double(radius) * 2.2))) {
                        Marker(originLabel.isEmpty ? "Départ" : originLabel, systemImage: "car.fill", coordinate: o).tint(.blue)
                        ForEach(list.prefix(25)) { c in
                            Marker(c.name, systemImage: "bolt.fill", coordinate: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lon)).tint(.green)
                        }
                    }
                    .id(list.first?.id ?? "")
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                if loading {
                    HStack { ProgressView(); Text("  Recherche des bornes dans Plans…").foregroundStyle(.secondary) }.padding()
                } else if failed {
                    GlassCard {
                        Text("Recherche indisponible pour le moment (réseau ou localisation). Réessaie dans un instant.").foregroundStyle(.secondary)
                        Button("Réessayer") { load() }
                    }
                } else if origin != nil && list.isEmpty {
                    GlassCard { Text("Aucune borne trouvée dans ce rayon. Élargis la recherche.").foregroundStyle(.secondary) }
                }
                ForEach(list) { c in card(c) }
                Text("Source : Apple Plans. Plans ne fournit ni la puissance ni les tarifs : ouvre la borne dans Plans ou l’appli de l’opérateur pour les connaître.")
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).font(.headline).lineLimit(2)
                    if !c.address.isEmpty { Text(c.address).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Text(c.distM < 1000 ? "\(Int(c.distM)) m" : f1(c.distM / 1000) + " km")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            HStack(spacing: 14) {
                Button {
                    c.item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
                } label: { Label("Itinéraire dans Plans", systemImage: "arrow.triangle.turn.up.right.diamond.fill").font(.subheadline) }
                if !c.phone.isEmpty {
                    Button {
                        let digits = c.phone.filter { $0.isNumber || $0 == "+" }
                        if let u = URL(string: "tel:" + digits) { UIApplication.shared.open(u) }
                    } label: { Label("Appeler", systemImage: "phone.fill").font(.subheadline) }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 22)
        .cardMotion()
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
