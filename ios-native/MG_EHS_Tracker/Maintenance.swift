import Foundation

enum MaintState {
    case ok, soon, overdue, unknown
    var label: String {
        switch self {
        case .ok: return "À jour"
        case .soon: return "Bientôt"
        case .overdue: return "En retard"
        case .unknown: return "À renseigner"
        }
    }
}

struct MaintStatus {
    var dueDate: Date?
    var nextKm: Double?
    var remKm: Double?
    var remDays: Int?
    var state: MaintState
}

enum Maintenance {
    static func status(_ m: MaintItem, odo: Double, reg: Date?, now: Date = Date()) -> MaintStatus {
        let cal = Calendar.current
        var base: Date? = nil
        var baseKm = 0.0
        if m.done, let d = m.lastDate {
            base = d
            baseKm = m.lastKm
        } else if let r = reg {
            base = r
        }
        var due: Date? = nil
        var next: Double? = nil
        if let b = base {
            if m.id == "m10" {
                due = cal.date(byAdding: .month, value: m.done ? 24 : 48, to: b)
            } else if m.intervalMonths > 0 {
                due = cal.date(byAdding: .month, value: m.intervalMonths, to: b)
            }
            if m.intervalKm > 0 { next = baseKm + m.intervalKm }
        }
        let remKm = next.map { $0 - odo }
        let remDays = due.map { Int(($0.timeIntervalSince(now) / 86400).rounded()) }
        var state: MaintState = .ok
        if (remKm ?? 1) < 0 || (remDays ?? 1) < 0 {
            state = .overdue
        } else if (remKm ?? 1e9) < 1000 || (remDays ?? 1000) < 30 {
            state = .soon
        } else if !m.done && m.intervalMonths > 0 {
            state = .unknown
        }
        if base == nil { state = .unknown }
        return MaintStatus(dueDate: due, nextKm: next, remKm: remKm, remDays: remDays, state: state)
    }

    /// Budget estimé sur les 12 mois à venir (échéances datées ou kilométriques).
    static func yearBudget(_ items: [MaintItem], odo: Double, reg: Date?, kmPerYear: Double = 14600) -> (low: Double, high: Double) {
        var lo = 0.0, hi = 0.0
        for m in items {
            let s = status(m, odo: odo, reg: reg)
            let byDate = (s.remDays ?? 9999) <= 365
            let byKm = (s.remKm ?? 1e9) <= kmPerYear
            if byDate || byKm { lo += m.costLow; hi += m.costHigh }
        }
        return (lo, hi)
    }
}
