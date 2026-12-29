import Foundation

/// Sujets traités par l'assistant (les 6 cartes). Chaque réponse est calculée en Swift à partir du snapshot.
enum AssistantTopic: Equatable {
    case semaine, conso, entretien, recharge, habitudes
    case trajet(km: Double)
}

/// Relances proposées sous une réponse, traitées par calcul comme les cartes.
enum AssistantFollowUp: CaseIterable {
    case details, resume, action
    var label: String {
        switch self {
        case .details: return "Plus de détails"
        case .resume: return "Résume en une phrase"
        case .action: return "Que dois-je faire ?"
        }
    }
    static func detect(_ q: String) -> AssistantFollowUp? {
        let n = MGEHSAssistantService.normalize(q)
        guard n.split(separator: " ").count <= 6 else { return nil }
        if n.contains("plus de detail") || n.hasPrefix("detaille") || n.hasPrefix("explique") { return .details }
        if n.hasPrefix("resume") && !n.contains("semaine") { return .resume }
        if n.hasPrefix("que dois-je faire") || n.hasPrefix("que faire") || n.hasPrefix("je fais quoi") { return .action }
        return nil
    }
}

/// Photo minimale et anonyme de la voiture : uniquement des mesures. Jamais de plaque, nom, adresse, position GPS,
/// date de mise en circulation, facture ni document.
struct MGEHSSnapshot: Codable, Equatable {
    struct Batterie: Codable, Equatable {
        var socPct: Int?
        var enCharge: Bool
        var minutesJusquAPlein: Int?
        var seuilAlertePct: Int
        var releveIlYAJours: Int?
    }
    struct Autonomie: Codable, Equatable {
        var mode: String
        var electriqueKm: Int?
        var carburantKm: Int?
        var totaleKm: Int?
    }
    struct Consommation: Codable, Equatable {
        var moyenneLitresAux100: Double?
        var dernierPleinLitresAux100: Double?
        var moteurSeulLitresAux100: Double
        var coutEurosAux100: Double?
    }
    struct Periode: Codable, Equatable {
        var trajets: Int
        var km: Int
        var vitesseMoyenneKmh: Int?
        var carburantLitres: Double?
        var charges: Int
        var energieKwh: Double?
        var coutChargesEuros: Double?
    }
    struct Trajets: Codable, Equatable {
        var septJours: Periode
        var septJoursPrecedents: Periode
        var trenteJours: Periode
        var partKmPlusDe110Pct: Int?
        var trajetsCourtsAvecCarburant: Int
        var kmPrevus: Int?
        var kmPrevusPour: String
    }
    struct Habitudes: Codable, Equatable {
        var trajetsEnregistres: Int
        var kmMoyenParTrajet: Double?
        var trajetsParSemaine: Double?
        var jourLePlusActif: String?
        var heureDepartFrequente: Int?
        var chargesEnregistrees: Int
        var socMoyenAuBranchementPct: Int?
        var kwhMoyenParCharge: Double?
        var heureBranchementFrequente: Int?
        var prixMoyenKwhEuros: Double?
        /// Local uniquement (domicile, travail ou autre) : retiré avant tout envoi.
        var lieuPrincipal: String?
    }
    struct Echeance: Codable, Equatable {
        var nom: String
        var etat: String            // « en retard », « bientôt », « à jour »
        var dansKm: Int?
        var dansJours: Int?
    }

    var batterie: Batterie
    var autonomie: Autonomie
    var consommation: Consommation
    var trajets: Trajets
    var habitudes: Habitudes
    var entretien: [Echeance]
    var entretiensARenseigner: Int
    var pneus: String
    /// Local uniquement : retiré avant tout envoi.
    var compteurKm: Int?

    /// Version envoyée à ChatGPT : sans compteur ni lieu, et sans les noms d'entretien saisis à la main.
    var anonymise: MGEHSSnapshot {
        var s = self
        s.compteurKm = nil
        s.habitudes.lieuPrincipal = nil
        let connus = Set(MaintenanceProfile.items.map(\.name))
        s.entretien = entretien.map { e in
            var e = e
            if !connus.contains(e.nom) { e.nom = "Entretien personnalisé" }
            return e
        }
        return s
    }

    /// JSON compact à clés stables (les valeurs absentes sont omises).
    func json(pretty: Bool = false) -> String {
        let enc = JSONEncoder()
        enc.keyEncodingStrategy = .convertToSnakeCase
        enc.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        guard let d = try? enc.encode(self) else { return "{}" }
        return String(decoding: d, as: UTF8.self)
    }
}

/// Logique métier de l'assistant, sans SwiftUI : utilisable par l'écran, par Siri et en arrière-plan.
enum MGEHSAssistantService {

    // MARK: Snapshot

    @MainActor static func snapshot(_ store: AppStore = .shared, now: Date = Date()) -> MGEHSSnapshot {
        let data = store.data, set = data.settings
        let soc = store.socNow(now)
        let cons = store.consumption()

        func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
        func int(_ v: Double?) -> Int? { v.map { Int($0.rounded()) } }

        func periode(_ from: Double, _ to: Double) -> MGEHSSnapshot.Periode {
            func inside(_ d: Date) -> Bool { let a = now.timeIntervalSince(d); return a >= from * 86400 && a < to * 86400 }
            let ts = data.trips.filter { inside($0.end) }
            let cs = data.chargeLog.filter { inside($0.end) }
            let km = ts.map(\.km).reduce(0, +)
            let hours = ts.map { $0.avgKmh > 0 ? $0.km / $0.avgKmh : 0 }.reduce(0, +)
            let fuel = ts.compactMap(\.fuelL).reduce(0, +)
            return .init(trajets: ts.count, km: Int(km.rounded()),
                         vitesseMoyenneKmh: hours > 0 ? Int((km / hours).rounded()) : nil,
                         carburantLitres: fuel > 0.05 ? r1(fuel) : nil,
                         charges: cs.count,
                         energieKwh: cs.isEmpty ? nil : r1(cs.map(\.kWh).reduce(0, +)),
                         coutChargesEuros: cs.isEmpty ? nil : r1(cs.map(\.cost).reduce(0, +)))
        }

        // Trente derniers jours : part des km à plus de 110 km/h et petits trajets faits avec du carburant.
        let recent = data.trips.filter { now.timeIntervalSince($0.end) < 30 * 86400 }
        var bins = [Double](repeating: 0, count: 5)
        for t in recent { for (i, v) in (t.bins ?? []).prefix(5).enumerated() { bins[i] += v } }
        let binKm = bins.reduce(0, +)
        let courts = recent.filter { $0.km <= set.evKm100 * 0.6 && ($0.fuelL ?? 0) > 0.1 }.count

        // Prochain besoin : aujourd'hui le matin, demain l'après-midi (itinéraires enregistrés, sinon habitudes).
        let matin = Calendar.current.component(.hour, from: now) < 12
        let fc = store.weekForecast(scenario: .nightly)
        let idx = matin ? 0 : 1
        // Le profil par défaut n'est pas une donnée réelle : l'assistant n'en parle pas.
        let prevu: Int? = fc.days.indices.contains(idx) && fc.days[idx].source != .profile ? Int(fc.days[idx].kmLeft.rounded()) : nil

        // Entretien : du plus urgent au moins urgent.
        var echeances: [(rank: Double, e: MGEHSSnapshot.Echeance)] = []
        var aRenseigner = 0
        for m in data.maint {
            let st = Maintenance.status(m, odo: set.odo, reg: set.regDate, now: now)
            let etat: String
            var rank: Double
            switch st.state {
            case .unknown: aRenseigner += 1; continue
            case .overdue: etat = "en retard"; rank = 0
            case .soon: etat = "bientôt"; rank = 10_000
            case .ok: etat = "à jour"; rank = 20_000
            }
            // 40 km par jour en moyenne pour comparer kilomètres et jours.
            let parKm = st.remKm.map { $0 / 40 } ?? 9_000
            let parJours = st.remDays.map(Double.init) ?? 9_000
            rank += min(9_000, max(-9_000, min(parKm, parJours)))
            echeances.append((rank, .init(nom: m.name, etat: etat, dansKm: int(st.remKm), dansJours: st.remDays)))
        }
        echeances.sort { $0.rank < $1.rank }

        return MGEHSSnapshot(
            batterie: .init(socPct: int(soc), enCharge: data.charge != nil,
                            minutesJusquAPlein: soc.map { $0 >= 99.5 ? 0 : Int(store.chargeMinutes(from: $0, to: 100, kw: data.charge?.powerKW).rounded()) },
                            seuilAlertePct: set.lowSocAlert,
                            releveIlYAJours: data.charge != nil || store.trip != nil ? 0
                                : store.latestReading.map { max(0, Int(now.timeIntervalSince($0.date) / 86400)) }),
            autonomie: .init(mode: set.driveMode == .hybrid ? "hybride" : "électrique",
                             electriqueKm: int(store.electricKm(now)), carburantKm: int(store.fuelKm), totaleKm: int(store.combinedKm)),
            consommation: .init(moyenneLitresAux100: cons.avg.map(r1), dernierPleinLitresAux100: cons.rows.last.map { r1($0.cons) },
                                moteurSeulLitresAux100: r1(set.fuelConsL100), coutEurosAux100: cons.cost100.map(r1)),
            trajets: .init(septJours: periode(0, 7), septJoursPrecedents: periode(7, 14), trenteJours: periode(0, 30),
                           partKmPlusDe110Pct: binKm > 5 ? Int((bins[4] / binKm * 100).rounded()) : nil,
                           trajetsCourtsAvecCarburant: courts,
                           kmPrevus: prevu, kmPrevusPour: matin ? "aujourd'hui" : "demain"),
            habitudes: habitudes(store, now: now),
            entretien: echeances.prefix(6).map(\.e),
            entretiensARenseigner: aRenseigner,
            pneus: store.tyreSummary,
            compteurKm: Int(set.odo.rounded()))
    }

    @MainActor private static func habitudes(_ store: AppStore, now: Date) -> MGEHSSnapshot.Habitudes {
        var cal = Calendar.current
        cal.locale = Locale(identifier: "fr_FR")
        let ts = store.data.trips, cs = store.data.chargeLog
        func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
        /// Valeur la plus fréquente ; à égalité, la plus petite (résultat stable d'un appel à l'autre).
        func mode(_ v: [Int]) -> Int? {
            let c = Dictionary(grouping: v, by: { $0 }).mapValues(\.count)
            return c.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key
        }
        var h = MGEHSSnapshot.Habitudes(trajetsEnregistres: ts.count, chargesEnregistrees: cs.count)
        if !ts.isEmpty {
            h.kmMoyenParTrajet = r1(ts.map(\.km).reduce(0, +) / Double(ts.count))
            if let first = ts.map(\.start).min() {
                h.trajetsParSemaine = r1(Double(ts.count) / max(1, now.timeIntervalSince(first) / (7 * 86400)))
            }
            h.jourLePlusActif = mode(ts.map { cal.component(.weekday, from: $0.start) }).map { cal.weekdaySymbols[$0 - 1] }
            h.heureDepartFrequente = mode(ts.map { cal.component(.hour, from: $0.start) })
        }
        if !cs.isEmpty {
            h.socMoyenAuBranchementPct = Int((cs.map(\.soc0).reduce(0, +) / Double(cs.count)).rounded())
            h.kwhMoyenParCharge = r1(cs.map(\.kWh).reduce(0, +) / Double(cs.count))
            h.heureBranchementFrequente = mode(cs.map { cal.component(.hour, from: $0.start) })
            h.prixMoyenKwhEuros = store.avgPricePerKWh.map { ($0 * 100).rounded() / 100 }
            let lieux = Dictionary(grouping: cs.map { $0.place.isEmpty ? "Autre" : $0.place }, by: { $0 }).mapValues(\.count)
            h.lieuPrincipal = lieux.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        }
        return h
    }

    // MARK: Réponses calculées (texte simple, lisible à l'écran et par Siri)

    /// `court` : version vocale, limitée à l'essentiel.
    static func answer(_ topic: AssistantTopic, _ s: MGEHSSnapshot, court: Bool = false) -> String {
        switch topic {
        case .semaine: return semaine(s, court)
        case .conso: return conso(s, court)
        case .entretien: return entretien(s, court)
        case .recharge: return recharge(s, court)
        case .habitudes: return habitudes(s, court)
        case .trajet(let km): return trajet(s, km)
        }
    }

    private static func pl(_ n: Int, _ mot: String) -> String { "\(n) \(mot)\(n > 1 ? "s" : "")" }

    private static func duree(_ m: Int) -> String {
        if m < 60 { return pl(m, "minute") }
        return m % 60 == 0 ? pl(m / 60, "heure") : "\(pl(m / 60, "heure")) \(m % 60)"
    }

    private static func fraicheur(_ s: MGEHSSnapshot) -> String? {
        guard let j = s.batterie.releveIlYAJours, j >= 3 else { return nil }
        return "Attention, le dernier relevé de batterie date de \(j) jours."
    }

    private static func trajet(_ s: MGEHSSnapshot, _ kmD: Double) -> String {
        guard kmD.isFinite, kmD >= 1, kmD <= 2000 else { return "Donne-moi une distance entre 1 et 2000 km." }
        let km = Int(kmD.rounded())
        guard let ev = s.autonomie.electriqueKm else {
            guard let f = s.autonomie.carburantKm else { return "Je n'ai pas encore de relevé de batterie ni de carburant. Fais un relevé dans l'app." }
            return (f >= km ? "Oui avec le carburant : il en reste pour environ \(f) km." : "Non sans faire le plein : le carburant couvre environ \(f) km sur \(km).")
                + " Je n'ai pas de relevé de batterie."
        }
        var l: [String] = []
        if Double(ev) >= Double(km) * 1.1 {
            l.append("Oui, \(km) km passent en électrique : il te reste environ \(ev) km, soit \(ev - km) km de marge.")
        } else if ev >= km {
            l.append("Oui, mais c'est juste en électrique : il te reste environ \(ev) km pour \(km) km. Recharge avant ou prévois un peu de carburant.")
        } else {
            let reste = km - ev
            let litres = f1(Double(reste) * s.consommation.moteurSeulLitresAux100 / 100)
            let detail = "environ \(ev) km sur la batterie, puis \(reste) km au carburant, soit près de \(litres) litres"
            if let f = s.autonomie.carburantKm {
                l.append(f >= reste
                         ? "Oui en hybride, mais pas entièrement en électrique : \(detail). Le carburant suffit, il en reste pour environ \(f) km."
                         : "Pas sans faire le plein : \(detail). Il ne reste du carburant que pour environ \(f) km.")
            } else {
                l.append("Pas entièrement en électrique : \(detail). Je ne connais pas ton niveau de carburant.")
            }
        }
        if let f = fraicheur(s) { l.append(f) }
        return l.joined(separator: " ")
    }

    private static func recharge(_ s: MGEHSSnapshot, _ court: Bool) -> String {
        guard let soc = s.batterie.socPct else { return "Je n'ai pas encore de relevé de batterie. Fais un relevé dans l'app." }
        let plein = s.batterie.minutesJusquAPlein ?? 0
        if s.batterie.enCharge {
            return "La voiture est déjà en charge : \(soc) %" + (plein > 0 ? ", pleine dans environ \(duree(plein))." : ", charge terminée.")
        }
        let ev = s.autonomie.electriqueKm ?? 0
        let etat = "la batterie est à \(soc) %, soit environ \(ev) km en électrique"
        var l: [String] = []
        let besoin = s.trajets.kmPrevus
        let quand = s.trajets.kmPrevusPour
        var oui = true
        if soc <= s.batterie.seuilAlertePct {
            l.append("Oui, recharge : \(etat).")
        } else if let b = besoin, b > 0, Double(ev) < Double(b) * 1.15 {
            l.append("Oui, recharge : \(etat), et tu devrais faire environ \(b) km \(quand).")
        } else if soc >= 90 {
            oui = false
            l.append("Non, pas besoin : \(etat).")
        } else if let b = besoin {
            oui = false
            l.append("Pas indispensable : \(etat)" + (b > 0 ? ", assez pour les \(b) km prévus \(quand)." : ", et aucun trajet n'est prévu \(quand)."))
        } else if soc < 50 {
            l.append("C'est conseillé : \(etat). Je n'ai pas assez de trajets enregistrés pour estimer ton besoin.")
        } else {
            oui = false
            l.append("Pas indispensable : \(etat).")
        }
        if plein > 0, oui || !court { l.append("Une charge complète prendrait environ \(duree(plein)).") }
        if let f = fraicheur(s) { l.append(f) }
        return l.joined(separator: " ")
    }

    private static func semaine(_ s: MGEHSSnapshot, _ court: Bool) -> String {
        let w = s.trajets.septJours, p = s.trajets.septJoursPrecedents
        var l: [String] = []
        if w.trajets == 0 {
            l.append("Aucun trajet enregistré sur les 7 derniers jours.")
        } else {
            var t = "Sur 7 jours : \(pl(w.trajets, "trajet")), \(w.km) km"
            if p.km > 0 {
                let d = Int((Double(w.km - p.km) / Double(p.km) * 100).rounded())
                t += d == 0 ? ", autant que la semaine d'avant" : ", \(abs(d)) % de \(d > 0 ? "plus" : "moins") que la semaine d'avant"
            }
            l.append(t + ".")
            if !court, let v = w.vitesseMoyenneKmh { l.append("Vitesse moyenne : \(v) km/h.") }
            if let f = w.carburantLitres { l.append("Carburant estimé : \(f1(f)) litres.") }
        }
        if w.charges > 0, let k = w.energieKwh {
            l.append("\(pl(w.charges, "recharge").capitalizedFirst) pour \(f1(k)) kWh" + ((w.coutChargesEuros ?? 0) > 0 ? ", environ \(f1(w.coutChargesEuros ?? 0)) euros." : "."))
        }
        if let soc = s.batterie.socPct { l.append("Batterie à \(soc) %" + (s.autonomie.electriqueKm.map { ", environ \($0) km en électrique." } ?? ".")) }
        let retard = s.entretien.filter { $0.etat == "en retard" }.count
        if retard > 0 { l.append("À surveiller : \(pl(retard, "entretien")) en retard.") }
        else if !court, let e = s.entretien.first(where: { $0.etat == "bientôt" }) { l.append("À prévoir : \(e.nom).") }
        return l.joined(separator: " ")
    }

    private static func entretien(_ s: MGEHSSnapshot, _ court: Bool) -> String {
        func quand(_ e: MGEHSSnapshot.Echeance) -> String {
            var p: [String] = []
            if let k = e.dansKm { p.append(k < 0 ? "dépassé de \(-k) km" : "dans \(k) km") }
            if let j = e.dansJours { p.append(j < 0 ? "dépassé de \(pl(-j, "jour"))" : "dans \(pl(j, "jour"))") }
            // En retard : on ne garde que ce qui est dépassé.
            if e.etat == "en retard" { p = p.filter { $0.hasPrefix("dépassé") } }
            return p.joined(separator: " ou ")
        }
        func ligne(_ e: MGEHSSnapshot.Echeance) -> String { let q = quand(e); return q.isEmpty ? e.nom : "\(e.nom), \(q)" }
        var l: [String] = []
        let retard = s.entretien.filter { $0.etat == "en retard" }
        let bientot = s.entretien.filter { $0.etat == "bientôt" }
        let n = court ? 2 : 4
        if !retard.isEmpty { l.append("En retard : " + retard.prefix(n).map(ligne).joined(separator: " ; ") + ".") }
        if !bientot.isEmpty { l.append("Bientôt : " + bientot.prefix(n).map(ligne).joined(separator: " ; ") + ".") }
        if retard.isEmpty && bientot.isEmpty {
            if let e = s.entretien.first { l.append("Rien d'urgent. Prochaine échéance : \(ligne(e)).") }
            else { l.append("Aucune échéance connue pour l'instant.") }
        }
        if !court && s.entretiensARenseigner > 0 { l.append("\(pl(s.entretiensARenseigner, "entretien").capitalizedFirst) sans date connue, à renseigner dans l'onglet Entretien.") }
        if !court { l.append("Pneus : \(s.pneus.lowercasedFirst).") }
        if !retard.isEmpty { l.append("En cas de doute sur les freins ou les pneus, fais contrôler la voiture.") }
        return l.joined(separator: " ")
    }

    private static func conso(_ s: MGEHSSnapshot, _ court: Bool) -> String {
        var l: [String] = []
        if let a = s.consommation.moyenneLitresAux100 {
            var t = "Ta consommation moyenne est de \(f1(a)) litres aux 100"
            if !court, let c = s.consommation.coutEurosAux100 { t += ", soit \(f1(c)) euros aux 100" }
            l.append(t + ".")
            if !court, let d = s.consommation.dernierPleinLitresAux100, abs(d - a) >= 0.3 {
                l.append("Ton dernier plein est \(d > a ? "au-dessus" : "en dessous") : \(f1(d)) litres aux 100.")
            }
        } else if !court {
            l.append("Il faut au moins deux pleins complets enregistrés pour mesurer ta consommation.")
        }
        // Conseils : d'abord ceux que tes données justifient.
        var c: [String] = []
        let t30 = s.trajets.trenteJours
        if s.trajets.trajetsCourtsAvecCarburant > 0 {
            c.append("\(pl(s.trajets.trajetsCourtsAvecCarburant, "trajet court").replacingOccurrences(of: "trajet courts", with: "trajets courts")) en 30 jours \(s.trajets.trajetsCourtsAvecCarburant > 1 ? "ont" : "a") consommé du carburant alors que la batterie pleine suffisait : branche avant de partir")
        }
        if let v = s.trajets.partKmPlusDe110Pct, v >= 20 {
            c.append("\(v) % de tes km sont faits à plus de 110 km/h : lever un peu le pied est le gain le plus net")
        }
        if let b = s.habitudes.socMoyenAuBranchementPct, b >= 60 {
            c.append("tu branches en moyenne à \(b) %, continue ainsi pour rouler surtout en électrique")
        } else if t30.trajets >= 4, t30.charges * 3 < t30.trajets {
            c.append("\(pl(t30.charges, "recharge")) pour \(pl(t30.trajets, "trajet")) en 30 jours : branche plus souvent")
        }
        if s.pneus != "Tout est bon" { c.append("contrôle la pression des pneus, un pneu sous-gonflé fait consommer plus") }
        for g in ["anticipe les freinages pour récupérer de l'énergie", "préchauffe l'habitacle pendant que la voiture est branchée"] where c.count < (court ? 2 : 3) { c.append(g) }
        l.append(contentsOf: c.prefix(court ? 2 : 4).map { $0.capitalizedFirst + "." })
        return l.joined(separator: " ")
    }

    private static func habitudes(_ s: MGEHSSnapshot, _ court: Bool) -> String {
        let h = s.habitudes
        var l: [String] = []
        if h.trajetsEnregistres == 0 { l.append("Pas encore de trajets enregistrés.") } else {
            var t = pl(h.trajetsEnregistres, "trajet").capitalizedFirst + " enregistré\(h.trajetsEnregistres > 1 ? "s" : "")"
            if let k = h.kmMoyenParTrajet { t += ", \(f1(k)) km en moyenne" }
            if let w = h.trajetsParSemaine { t += ", environ \(f1(w)) par semaine" }
            l.append(t + ".")
            if let j = h.jourLePlusActif, let d = h.heureDepartFrequente { l.append("Tu roules surtout le \(j), avec un départ le plus souvent vers \(d) h.") }
        }
        if h.chargesEnregistrees == 0 { l.append("Pas encore de charges enregistrées.") } else {
            var t = pl(h.chargesEnregistrees, "charge").capitalizedFirst + " enregistrée\(h.chargesEnregistrees > 1 ? "s" : "")"
            if let b = h.socMoyenAuBranchementPct { t += ", branchée en moyenne à \(b) %" }
            if let d = h.heureBranchementFrequente { t += ", surtout vers \(d) h" }
            l.append(t + ".")
            if !court {
                if let p = h.lieuPrincipal { l.append("Lieu de charge principal : \(p.lowercased()).") }
                if let p = h.prixMoyenKwhEuros { l.append("Prix moyen du kWh : \(String(format: "%.2f", p).replacingOccurrences(of: ".", with: ",")) euro.") }
            }
        }
        return l.joined(separator: " ")
    }

    // MARK: Relances

    static func followUp(_ f: AssistantFollowUp, _ topic: AssistantTopic, _ s: MGEHSSnapshot, now: Date = Date()) -> String {
        switch f {
        case .details: return details(topic, s, now)
        case .resume: return enUnePhrase(topic, s)
        case .action: return aFaire(topic, s)
        }
    }

    private static func ligne(_ e: MGEHSSnapshot.Echeance) -> String {
        var p: [String] = []
        if let k = e.dansKm { p.append(k < 0 ? "dépassé de \(-k) km" : "dans \(k) km") }
        if let j = e.dansJours { p.append(j < 0 ? "dépassé de \(pl(-j, "jour"))" : "dans \(pl(j, "jour"))") }
        return "\(e.nom) (\(e.etat))" + (p.isEmpty ? "" : " : " + p.joined(separator: " ou "))
    }

    private static func details(_ topic: AssistantTopic, _ s: MGEHSSnapshot, _ now: Date) -> String {
        let b = s.batterie, a = s.autonomie, t30 = s.trajets.trenteJours
        var l: [String] = []
        switch topic {
        case .recharge:
            if let soc = b.socPct { l.append("Batterie : \(soc) %" + (a.electriqueKm.map { ", environ \($0) km en électrique." } ?? ".")) }
            if let m = b.minutesJusquAPlein, m > 0 {
                let fin = now.addingTimeInterval(Double(m) * 60).formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "fr_FR")))
                l.append(b.enCharge ? "Charge en cours : pleine vers \(fin), dans \(duree(m))." : "Charge complète : \(duree(m)), soit vers \(fin) si tu branches maintenant.")
            }
            if let k = s.trajets.kmPrevus { l.append("Besoin prévu \(s.trajets.kmPrevusPour) : environ \(k) km.") }
            if let f = a.carburantKm { l.append("Carburant : encore environ \(f) km.") }
            if let p = s.habitudes.socMoyenAuBranchementPct { l.append("D'habitude, tu branches vers \(p) %.") }
        case .semaine:
            let w = s.trajets.septJours, p = s.trajets.septJoursPrecedents
            l.append("7 derniers jours : \(pl(w.trajets, "trajet")), \(w.km) km, \(pl(w.charges, "recharge")).")
            l.append("Semaine d'avant : \(pl(p.trajets, "trajet")), \(p.km) km, \(pl(p.charges, "recharge")).")
            l.append("30 derniers jours : \(pl(t30.trajets, "trajet")), \(t30.km) km, \(pl(t30.charges, "recharge")).")
            if let v = w.vitesseMoyenneKmh { l.append("Vitesse moyenne de la semaine : \(v) km/h.") }
            if let f = w.carburantLitres { l.append("Carburant estimé : \(f1(f)) litres.") }
            if let k = w.energieKwh { l.append("Énergie rechargée : \(f1(k)) kWh" + ((w.coutChargesEuros ?? 0) > 0 ? ", environ \(f1(w.coutChargesEuros ?? 0)) euros." : ".")) }
        case .conso:
            let c = s.consommation
            if let m = c.moyenneLitresAux100 { l.append("Moyenne : \(f1(m)) litres aux 100.") }
            if let d = c.dernierPleinLitresAux100 { l.append("Dernier plein : \(f1(d)) litres aux 100.") }
            if let e = c.coutEurosAux100 { l.append("Coût du carburant : \(f1(e)) euros aux 100.") }
            if let v = s.trajets.partKmPlusDe110Pct { l.append("Km à plus de 110 km/h : \(v) %.") }
            l.append("Sur 30 jours : \(pl(t30.trajets, "trajet")) pour \(pl(t30.charges, "recharge")).")
            l.append("Pneus : \(s.pneus.lowercasedFirst).")
        case .entretien:
            l = s.entretien.map { ligne($0) + "." }
            if s.entretiensARenseigner > 0 { l.append("\(s.entretiensARenseigner) sans date connue, à renseigner dans l'onglet Entretien.") }
            l.append("Pneus : \(s.pneus.lowercasedFirst).")
        case .habitudes:
            l.append(habitudes(s, false))
            l.append("30 derniers jours : \(pl(t30.trajets, "trajet")), \(t30.km) km, \(pl(t30.charges, "recharge")).")
        case .trajet(let km):
            l.append(trajet(s, km))
            if let e = a.electriqueKm, let soc = b.socPct, soc >= 5 {
                let plein = Int((Double(e) / Double(soc) * 100).rounded())
                l.append("Batterie pleine : environ \(plein) km en électrique" + (Double(plein) >= km ? ", assez pour ce trajet." : ", pas assez pour ce trajet seul."))
            }
            if let m = b.minutesJusquAPlein, m > 0 { l.append("Charge complète : \(duree(m)).") }
        }
        return l.isEmpty ? answer(topic, s) : l.joined(separator: "\n")
    }

    private static func enUnePhrase(_ topic: AssistantTopic, _ s: MGEHSSnapshot) -> String {
        let t = answer(topic, s, court: true)
        // Première phrase : fin de phrase suivie d'une espace (« 7.1 » ou « km/h » ne coupent pas).
        guard let r = t.range(of: ". ") else { return t }
        return String(t[..<r.lowerBound]) + "."
    }

    private static func aFaire(_ topic: AssistantTopic, _ s: MGEHSSnapshot) -> String {
        let urgent = s.entretien.first { $0.etat != "à jour" }
        switch topic {
        case .recharge, .trajet:
            if s.batterie.enCharge { return "Rien de plus : laisse la voiture branchée" + ((s.batterie.minutesJusquAPlein ?? 0) > 0 ? " encore \(duree(s.batterie.minutesJusquAPlein ?? 0)) pour une charge complète." : ", la charge est terminée.") }
            if case .trajet(let km) = topic, let e = s.autonomie.electriqueKm, Double(e) < km * 1.1 {
                return "Branche la voiture avant de partir pour rouler le plus possible en électrique" + ((s.batterie.minutesJusquAPlein ?? 0) > 0 ? " (charge complète : \(duree(s.batterie.minutesJusquAPlein ?? 0)))." : ".")
            }
            return recharge(s, true)
        case .entretien:
            guard let e = urgent else { return "Rien à faire pour l'instant, aucun entretien n'est urgent." }
            return "Prends rendez-vous en priorité pour : \(ligne(e))."
        case .semaine:
            return recharge(s, true) + (urgent.map { " Côté entretien, prévois : \(ligne($0))." } ?? " Aucun entretien urgent.")
        case .conso, .habitudes:
            return conso(s, true)
        }
    }

    // MARK: Contexte et contrôle des modèles de langage

    /// Le snapshot en phrases simples. Le modèle embarqué d'Apple recopie parfois un JSON au lieu de répondre.
    static func faits(_ s: MGEHSSnapshot) -> String {
        let b = s.batterie, a = s.autonomie, c = s.consommation
        func periode(_ n: String, _ p: MGEHSSnapshot.Periode) -> String { "\(n) : \(pl(p.trajets, "trajet")), \(p.km) km, \(pl(p.charges, "recharge"))." }
        var l: [String] = []
        l.append(b.socPct.map { "Batterie à \($0) %, \(b.enCharge ? "en charge" : "pas en charge")." } ?? "Niveau de batterie inconnu.")
        if let m = b.minutesJusquAPlein, m > 0 { l.append("Temps pour atteindre 100 % : \(duree(m)).") }
        if let e = a.electriqueKm { l.append("Autonomie électrique : \(e) km.") }
        if let f = a.carburantKm { l.append("Autonomie carburant : \(f) km.") }
        l.append("Mode de conduite : \(a.mode).")
        if let m = c.moyenneLitresAux100 { l.append("Consommation moyenne : \(f1(m)) litres aux 100 km.") }
        if let e = c.coutEurosAux100 { l.append("Coût du carburant : \(f1(e)) euros aux 100 km.") }
        l.append(periode("7 derniers jours", s.trajets.septJours))
        l.append(periode("7 jours précédents", s.trajets.septJoursPrecedents))
        l.append(periode("30 derniers jours", s.trajets.trenteJours))
        if let k = s.trajets.kmPrevus { l.append("Trajets prévus \(s.trajets.kmPrevusPour) : \(k) km.") }
        l.append("Entretien : " + (s.entretien.isEmpty ? "aucune échéance connue" : s.entretien.prefix(4).map(ligne).joined(separator: " ; ")) + ".")
        l.append("Pneus : \(s.pneus.lowercasedFirst).")
        if let k = s.compteurKm { l.append("Compteur : \(k) km.") }
        return l.joined(separator: "\n")
    }

    /// Vrai si un modèle a recopié des données brutes ou un nom technique au lieu de répondre.
    static func estIllisible(_ t: String) -> Bool {
        t.range(of: #"\{\s*"|"\s*:\s*["{\[0-9]|\b[a-z0-9]+_[a-z0-9_]+"#, options: .regularExpression) != nil
    }

    // MARK: Compréhension simple, sans modèle

    static func normalize(_ q: String) -> String {
        q.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "’", with: "'")
    }

    /// Reconnaît une question proche d'une des cartes.
    static func topic(for question: String) -> AssistantTopic? {
        let q = normalize(question)
        func has(_ w: String...) -> Bool { w.contains { q.contains($0) } }
        if has("faire", "aller", "rouler", "trajet", "suffi", "assez", "atteindre", "tenir"), !has("conso", "cout", "aux 100"),
           let r = q.range(of: #"\d+\s*(km|kilom)"#, options: .regularExpression),
           let km = Double(q[r].prefix { $0.isNumber }) {
            return .trajet(km: km)
        }
        if has("entretien", "revision", "vidange", "controle technique") { return .entretien }
        if has("recharger", "recharge ", "dois-je charger", "dois je charger", "dois-je brancher", "faut-il brancher") { return .recharge }
        if has("habitude") { return .habitudes }
        if has("ma semaine", "la semaine", "cette semaine") { return .semaine }
        if has("reduire", "economiser", "moins consommer", "conseil de conduite") { return .conso }
        return nil
    }

    /// Réponse locale à une question libre, ou nil si elle n'est pas reconnue.
    @MainActor static func localAnswer(_ question: String, store: AppStore = .shared, court: Bool = false) -> String? {
        if let t = topic(for: question) { return answer(t, snapshot(store), court: court) }
        let q = normalize(question)
        let mots: [(String, InfoTopic)] = [
            ("alerte", .alertes), ("pneu", .pneus), ("temps de charge", .tempsDeCharge), ("dernier trajet", .dernierTrajet),
            ("cout", .cout), ("conso", .consommation), ("carburant", .carburant), ("essence", .carburant),
            ("autonomie", .autonomie), ("batterie", .batterie), ("kilometrage", .kilometrage), ("compteur", .kilometrage),
        ]
        return mots.first { q.contains($0.0) }.map { store.voiceAnswer($0.1) }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
