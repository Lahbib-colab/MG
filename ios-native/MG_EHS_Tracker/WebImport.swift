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
        importExtras(s, images: (root["images"] as? [String: String]) ?? [:], into: &out)
        return out
    }

    /// Résumé du dernier import (affiché dans Sauvegarde et données).
    static var summary = ""

    private static func ms(_ any: Any?) -> Date? {
        if let n = num(any), n > 1e11 { return Date(timeIntervalSince1970: n / 1000) }
        return parseDate(any)
    }

    /// Données de la web app au-delà des relevés / pleins / entretien / trajets / pneus.
    private static func importExtras(_ s: [String: Any], images: [String: String], into out: inout AppData) {
        var parts: [String] = []
        let st = out.settings

        // Réglages véhicule et préférences
        if let v = s["v"] as? [String: Any] {
            if let e = num(v["elecPrice"]), e > 0 { out.settings.elecPrice = e }
            // Autonomie électrique à 100 % : même valeur que la web app (« réelle, batterie pleine »).
            if let ev = num(v["ev100"]), ev >= 15, ev <= 150 { out.settings.evKm100 = ev }
            if let fc = num(v["fuelCons"]), fc > 0.5, fc < 15 { out.settings.fuelConsL100 = fc }
            if let t = num(v["tank"]), t > 0, t <= 80 { out.settings.tankL = t }
            if let p = v["plug"] as? [String: Any] {
                switch p["type"] as? String {
                case "standard": out.settings.plug = .domestic
                case "greenup": out.settings.plug = .reinforced
                case "custom": out.settings.plug = .station
                default: break
                }
                if let c = p["cableGreenUp"] as? Bool { out.settings.cableGreenUp = c }
            }
            if let kw = num(v["chgKw"]), kw > 0 { out.settings.stationKW = min(kw, 22) }
        }
        if let pr = s["prefs"] as? [String: Any] {
            if let x = num(pr["socLow"]), x > 0, x <= 90 { out.settings.lowSocAlert = Int(x) }
            if let x = num(pr["tyreDays"]), x > 0 { out.settings.tyreDays = Int(x) }
        }

        // Recharges réelles mesurées
        if let arr = s["chgReal"] as? [[String: Any]] {
            var n = 0
            for e in arr {
                guard let t0 = parseDate(e["t0"]), let s0 = num(e["s0"]), let s1 = num(e["s1"]), s1 > s0 else { continue }
                let t1 = parseDate(e["t1"]) ?? t0
                if out.chargeLog.contains(where: { abs($0.start.timeIntervalSince(t0)) < 60 }) { continue }
                let kw = num(e["kw"]) ?? out.settings.stationKW
                // Référence pour l'algorithme intelligent du temps de charge
                let mins = t1.timeIntervalSince(t0) / 60
                if mins >= 10 && mins <= 1440 && s1 - s0 >= 8 {
                    var refs = out.calib.refs ?? []
                    if !refs.contains(where: { abs($0.date.timeIntervalSince(t0)) < 120 && $0.source == "mesure" }) {
                        refs.append(ChargeRef(date: t0, kw: kw, s0: s0, s1: s1, minutes: mins, source: "mesure"))
                        out.calib.refs = Array(refs.sorted { $0.date < $1.date }.suffix(16))
                    }
                }
                let kwh = (s1 - s0) / 100.0 * out.settings.usableKWh / 0.85
                out.chargeLog.append(ChargeLogEntry(start: t0, end: t1, soc0: s0, soc1: s1, kWh: kwh,
                                                    cost: kwh * out.settings.elecPrice, kw: kw, place: ""))
                n += 1
            }
            out.chargeLog.sort { $0.start < $1.start }
            if n > 0 { parts.append("\(n) recharge" + (n > 1 ? "s" : "")) }
        }

        // Historique du prix du carburant
        if let arr = s["priceHist"] as? [[String: Any]] {
            var n = 0
            let cal = Calendar.current
            for e in arr {
                guard let d = ms(e["t"]), let v = num(e["v"]), v > 0 else { continue }
                let kind = FuelKind(rawValue: (e["f"] as? String) ?? "e10") ?? .e10
                if out.fuelPrices.history.contains(where: { $0.fuel == kind && cal.isDate($0.date, inSameDayAs: d) }) { continue }
                out.fuelPrices.history.append(PricePoint(date: d, price: v, fuel: kind))
                n += 1
            }
            out.fuelPrices.history.sort { $0.date < $1.date }
            if n > 0 { parts.append("\(n) prix") }
        }

        // Position de la voiture
        if let p = s["park"] as? [String: Any], let la = num(p["lat"]), let lo = num(p["lon"]) {
            let d = ms(p["ts"]) ?? Date()
            if out.parking == nil || d > (out.parking?.date ?? .distantPast) {
                out.parking = ParkingSpot(lat: la, lon: lo, date: d)
                parts.append("position de la voiture")
            }
        }

        // Calibration de l'estimation
        if let c = s["cal"] as? [String: Any] {
            // Web : cal.ev multiplie la consommation (autonomie = valeur / cal.ev). Natif : kRange multiplie l'autonomie.
            if let ev = num(c["ev"]), ev >= 0.5, ev <= 1.6 { out.calib.kRange = min(1.5, max(0.5, 1.0 / ev)) }
            if let f = num(c["fuel"]), f >= 0.5, f <= 1.6 { out.calib.kFuel = f }
            if let n = num(c["n"]) { out.calib.samples = max(out.calib.samples, Int(n)) }
            if let res = c["res"] as? [[String: Any]] {
                let r = res.compactMap { num($0["e"]) }
                if !r.isEmpty { out.calib.residuals = Array(r.suffix(12)) }
            }
            parts.append("calibration")
        }

        // Factures
        if let arr = s["invoices"] as? [[String: Any]] {
            var n = 0
            for e in arr {
                guard let d = parseDate(e["date"]) else { continue }
                let km = num(e["km"]); let total = num(e["total"])
                if out.invoices.contains(where: { abs($0.date.timeIntervalSince(d)) < 86400 && $0.total == total && $0.km == km }) { continue }
                let lines = (e["lines"] as? [[String: Any]]) ?? []
                let ids = lines.compactMap { $0["item"] as? String }
                let text = lines.map { l -> String in
                    let lab = (l["label"] as? String) ?? ""
                    if let a = num(l["amount"]) { return lab + " : " + f2(a) + " €" }
                    return lab
                }.joined(separator: "\n")
                let garage = (e["garage"] as? String) ?? ""
                out.invoices.append(InvoiceRecord(date: d, km: km, total: total, liters: nil,
                                                  title: garage.isEmpty ? ((lines.first?["label"] as? String) ?? "Facture") : garage,
                                                  itemIds: Array(Set(ids)), text: text))
                n += 1
            }
            out.invoices.sort { $0.date > $1.date }
            if n > 0 { parts.append("\(n) facture" + (n > 1 ? "s" : "")) }
        }

        // Itinéraires récurrents (les trajets ponctuels datés ne sont pas repris)
        if let arr = s["routes"] as? [[String: Any]] {
            var n = 0
            for e in arr {
                if (e["kind"] as? String) == "date" { continue }
                guard let name = e["name"] as? String else { continue }
                let legs = ((e["legs"] as? [Any]) ?? []).compactMap { num($0) }
                let go = legs.reduce(0, +)
                if go <= 0 { continue }
                let back = num(e["backKm"]) ?? go
                let days = ((e["days"] as? [Any]) ?? []).compactMap { num($0) }.map { $0 == 0 ? 7 : Int($0) }
                let pts = (e["pts"] as? [[String: Any]]) ?? []
                if out.routes.contains(where: { $0.name == name && abs($0.goKm - go) < 0.05 }) { continue }
                out.routes.append(SavedRoute(name: name, from: (pts.first?["label"] as? String) ?? "",
                                             to: (pts.last?["label"] as? String) ?? "",
                                             goKm: go, backKm: back > 0 ? back : go, days: days))
                n += 1
            }
            if n > 0 { parts.append("\(n) itinéraire" + (n > 1 ? "s" : "")) }
        }
        _ = st

        // Wallet : cartes et images (clés « mg-w-<id>-front|back » de la sauvegarde web 6.45+)
        if let w = s["wallet"] as? [String: Any], let cards = w["cards"] as? [[String: Any]] {
            var n = 0, nimg = 0
            for e in cards {
                guard let id = e["id"] as? String else { continue }
                let type = WalletType(rawValue: (e["type"] as? String) ?? "autre") ?? .autre
                var c = out.wallet.first(where: { $0.id == id }) ?? WalletCard()
                let isNew = !out.wallet.contains(where: { $0.id == id })
                c.id = id
                c.type = type
                c.title = (e["title"] as? String) ?? type.label
                if let h = e["holder"] as? String, !h.isEmpty { c.holder = h }
                if let nm = e["num"] as? String, !nm.isEmpty { c.num = nm }
                if let ex = parseDate(e["exp"]) { c.exp = ex }
                if let nt = e["note"] as? String, !nt.isEmpty { c.note = nt }
                if let gd = e["gd"] as? [String: Any] {
                    if c.num.isEmpty, let im = gd["immat"] as? String { c.num = im }
                    if c.holder.isEmpty {
                        let name = [(gd["d1"] as? String) ?? "", (gd["d3"] as? String) ?? ""].joined(separator: " ").trimmingCharacters(in: .whitespaces)
                        if !name.isEmpty { c.holder = name }
                    }
                }
                if isNew { out.wallet.append(c) } else if let k = out.wallet.firstIndex(where: { $0.id == id }) { out.wallet[k] = c }
                for side in [WalletSide.front, .back] {
                    if let url = images["mg-w-" + id + "-" + side.rawValue], let comma = url.firstIndex(of: ","),
                       let d = Data(base64Encoded: String(url[url.index(after: comma)...])) {
                        WalletImages.saveData(d, id, side)
                        nimg += 1
                    }
                }
                n += 1
            }
            if n > 0 { parts.append("\(n) carte" + (n > 1 ? "s" : "") + " Wallet" + (nimg > 0 ? " (\(nimg) scan" + (nimg > 1 ? "s" : "") + ")" : "")) }
        }
        summary = parts.isEmpty ? "" : " Aussi importés : " + parts.joined(separator: ", ") + "."
    }
}
