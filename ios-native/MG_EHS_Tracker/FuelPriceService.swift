import Foundation
import CoreLocation

/// Prix des carburants : données publiques data.economie.gouv.fr (flux instantané).
enum FuelPriceService {
    enum FuelError: LocalizedError {
        case noLocation, network, empty
        var errorDescription: String? {
            switch self {
            case .noLocation: return "Position indisponible : autorise la localisation ou choisis un code postal."
            case .network: return "Prix indisponibles pour le moment."
            case .empty: return "Aucune station trouvée dans cette zone."
            }
        }
    }

    static let dataset = "prix-des-carburants-en-france-flux-instantane-v2"

    static func url(fuel: FuelKind, coordinate: CLLocationCoordinate2D?, postcode: String?, radiusKm: Int) -> URL? {
        let pf = fuel.rawValue + "_prix"
        let mj = fuel.rawValue + "_maj"
        var comps = URLComponents(string: "https://data.economie.gouv.fr/api/explore/v2.1/catalog/datasets/\(dataset)/records")
        var whereClause = "\(pf) is not null"
        if let cp = postcode, !cp.isEmpty {
            whereClause += " and cp=\"\(cp)\""
        } else if let c = coordinate {
            whereClause += " and within_distance(geom, geom'POINT(\(c.longitude) \(c.latitude))', \(radiusKm)km)"
        } else {
            return nil
        }
        comps?.queryItems = [
            URLQueryItem(name: "limit", value: "100"),
            URLQueryItem(name: "select", value: "adresse,ville,cp,geom,\(pf),\(mj)"),
            URLQueryItem(name: "where", value: whereClause)
        ]
        return comps?.url
    }

    static func parse(_ raw: Data, fuel: FuelKind, origin: CLLocationCoordinate2D?) -> [FuelStation] {
        guard let root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else { return [] }
        let pf = fuel.rawValue + "_prix"
        let mj = fuel.rawValue + "_maj"
        let limit = Date().addingTimeInterval(-21 * 86400)
        let iso = ISO8601DateFormatter()
        var out: [FuelStation] = []
        for r in results {
            guard let price = (r[pf] as? Double) ?? (r[pf] as? NSNumber)?.doubleValue, price > 0.8, price < 3.5 else { continue }
            var updated: Date? = nil
            if let m = r[mj] as? String { updated = iso.date(from: m) }
            if let u = updated, u < limit { continue }
            var lat: Double? = nil
            var lon: Double? = nil
            if let g = r["geom"] as? [String: Any] {
                lat = (g["lat"] as? Double) ?? (g["lat"] as? NSNumber)?.doubleValue
                lon = (g["lon"] as? Double) ?? (g["lon"] as? NSNumber)?.doubleValue
            }
            var dist: Double? = nil
            if let o = origin, let la = lat, let lo = lon {
                dist = CLLocation(latitude: o.latitude, longitude: o.longitude)
                    .distance(from: CLLocation(latitude: la, longitude: lo)) / 1000.0
            }
            out.append(FuelStation(price: price, address: (r["adresse"] as? String) ?? "",
                                   city: (r["ville"] as? String) ?? "", lat: lat, lon: lon, distKm: dist, updated: updated))
        }
        return out
    }

    static func fetch(fuel: FuelKind, coordinate: CLLocationCoordinate2D?, postcode: String?, radiusKm: Int,
                      completion: @escaping (Result<[FuelStation], FuelError>) -> Void) {
        guard let u = url(fuel: fuel, coordinate: coordinate, postcode: postcode, radiusKm: radiusKm) else {
            completion(.failure(.noLocation))
            return
        }
        var req = URLRequest(url: u)
        req.timeoutInterval = 12
        URLSession.shared.dataTask(with: req) { data, _, error in
            DispatchQueue.main.async {
                guard let d = data, error == nil else { completion(.failure(.network)); return }
                let list = parse(d, fuel: fuel, origin: coordinate)
                completion(list.isEmpty ? .failure(.empty) : .success(list))
            }
        }.resume()
    }

    static func median(_ v: [Double]) -> Double? {
        guard !v.isEmpty else { return nil }
        let s = v.sorted()
        let m = s.count / 2
        return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2
    }
}
