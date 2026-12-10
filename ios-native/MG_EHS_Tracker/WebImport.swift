import Foundation

/// Import d'une sauvegarde JSON exportée par la web app MG EHS (« Sauvegarde » → fichier).
enum WebImport {
    enum ImportError: LocalizedError {
        case invalid
        var errorDescription: String? { "Fichier de sauvegarde non reconnu." }
    }

    static func parseDate(_ any: Any?) -> Date? {
        guard let s = any as? String, !s.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    private static func num(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let s = any as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    static func importBackup(_ raw: Data, into current: AppData) throws -> AppData {
        guard let root = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else { throw ImportError.invalid }
        let s = (root["data"] as? [String: Any]) ?? root
        guard s["soc"] != nil || s["fuel"] != nil || s["maint"] != nil || s["v"] != nil else { throw ImportError.invalid }
        var out = current

        if let v = s["v"] as? [String: Any] {
            if let o = num(v["odo"]) { out.settings.odo = o }
            if let r = parseDate(v["reg"]) { out.settings.regDate = r }
            if let p = v["plate"] as? String { out.settings.plate = p }
            if let n = v["name"] as? String, !n.isEmpty { out.settings.name = n }
            if let p = num(v["price"]), p > 0 { out.settings.fuelPrice = p }
        }
        if let arr = s["soc"] as? [[String: Any]] {
            var list: [SocReading] = []
            for e in arr {
                guard let d = parseDate(e["date"]), let soc = num(e["soc"]) else { continue }
                list.append(SocReading(date: d, soc: soc, mode: (e["mode"] as? String) ?? "Relevé", fuelKm: num(e["fuelKm"])))
            }
            out.readings = list
        }
        if let arr = s["fuel"] as? [[String: Any]] {
            var list: [FuelFill] = []
            for e in arr {
                guard let d = parseDate(e["date"]), let odo = num(e["odo"]), let l = num(e["liters"]) else { continue }
                list.append(FuelFill(date: d, odo: odo, liters: l, price: num(e["price"]) ?? out.settings.fuelPrice,
                                     full: (e["full"] as? Bool) ?? true))
            }
            out.fills = list
        }
        if let arr = s["maint"] as? [[String: Any]] {
            for e in arr {
                guard let id = e["id"] as? String else { continue }
                let done = (e["done"] as? Bool) ?? false
                let last = parseDate(e["lastDate"])
                let lastKm = num(e["lastKm"]) ?? 0
                if let i = out.maint.firstIndex(where: { $0.id == id }) {
                    out.maint[i].done = done && last != nil
                    out.maint[i].lastDate = last
                    out.maint[i].lastKm = lastKm
                } else if let name = e["name"] as? String {
                    let c = (e["c"] as? [Any]) ?? []
                    out.maint.append(MaintItem(id: id, name: name, important: (e["imp"] as? Bool) ?? false,
                                               intervalKm: num(e["km"]) ?? 0, intervalMonths: Int(num(e["mo"]) ?? 0),
                                               costLow: num(c.first) ?? 0, costHigh: num(c.last) ?? 0,
                                               detail: (e["d"] as? String) ?? "", done: done && last != nil,
                                               lastDate: last, lastKm: lastKm))
                }
            }
        }
        if let arr = s["trips"] as? [[String: Any]] {
            var list = out.trips
            for e in arr {
                guard let d = parseDate(e["date"]), let km = num(e["km"]), km > 0 else { continue }
                if list.contains(where: { abs($0.start.timeIntervalSince(d)) < 60 }) { continue }
                let dur = num(e["dur"]) ?? 0
                let bins = (e["bins"] as? [Any])?.compactMap { num($0) }
                list.append(TripRecord(start: d, end: d.addingTimeInterval(dur), km: km,
                                       socStart: num(e["soc0"]) ?? 0, socEnd: num(e["socEst"]) ?? 0,
                                       avgKmh: num(e["avg"]) ?? 0, maxKmh: num(e["max"]) ?? 0,
                                       bins: (bins?.count == 5) ? bins : nil, fuelL: num(e["fuelL"])))
            }
            out.trips = list.sorted { $0.start < $1.start }
        }
        if let t = s["tyres"] as? [String: Any] {
            var set = out.tyres
            if let tg = num(t["target"]), tg > 0 { set.target = tg }
            if let d = parseDate(t["ts"]) { set.ts = d }
            let info = t["info"] as? [String: Any]
            for p in TyrePos.allCases {
                var tyre = set.tyre(p)
                if let v = num(t[p.rawValue]), v > 0 { tyre.pressure = v }
                if let i = info?[p.rawValue] as? [String: Any] {
                    if let z = i["size"] as? String { tyre.size = z }
                    if let b = i["brand"] as? String { tyre.brand = b }
                    if let d = i["dot"] as? String { tyre.dot = d }
                    if let se = i["season"] as? String, let ss = TyreSeason(rawValue: se == "quatre" ? "quatre" : se) { tyre.season = ss }
                }
                set.wheels[p.rawValue] = tyre
            }
            out.tyres = set
        }
        return out
    }
}
