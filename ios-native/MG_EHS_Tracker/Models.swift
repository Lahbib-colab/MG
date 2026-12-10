import Foundation

// MARK: - Réglages

enum PlugType: String, Codable, CaseIterable, Identifiable {
    case domestic, reinforced, station
    var id: String { rawValue }
    var label: String {
        switch self {
        case .domestic: return "Domestique"
        case .reinforced: return "Renforcée 16 A"
        case .station: return "Borne AC"
        }
    }
}

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case dark, light, system
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dark: return "MG Nuit"
        case .light: return "MG Jour"
        case .system: return "Système"
        }
    }
}

struct VehicleSettings: Codable, Equatable {
    var name: String = "MG EHS"
    var plate: String = ""
    var regDate: Date? = nil
    var odo: Double = 0
    var fuelPrice: Double = 1.85
    var elecPrice: Double = 0.25
    var tankL: Double = 37
    /// Autonomie électrique théorique à 100 % (WLTP 52 km × 0,75).
    var evKm100: Double = 39
    /// Consommation thermique pratique : 37 L pour 520 km.
    var fuelConsL100: Double = 37.0 / 520.0 * 100.0
    /// Énergie utile de la batterie 16,6 kWh × 0,898.
    var usableKWh: Double = 16.6 * 0.898
    var vehicleAcMaxKW: Double = 3.7
    var plug: PlugType = .reinforced
    var domesticAmps: Int = 10
    var cableGreenUp: Bool = true
    var stationKW: Double = 3.7
    var appearance: AppearanceMode = .dark
    var lowSocAlert: Int = 20
}

// MARK: - Données

struct SocReading: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var soc: Double
    var mode: String
    var rangeKm: Double? = nil
    var fuelKm: Double? = nil
    var estimated: Bool = false
    var fromSoc: Double? = nil
}

struct FuelFill: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var odo: Double
    var liters: Double
    var price: Double
    var full: Bool
}

struct MaintItem: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var important: Bool
    var intervalKm: Double
    var intervalMonths: Int
    var costLow: Double
    var costHigh: Double
    var detail: String
    var done: Bool = false
    var lastDate: Date? = nil
    var lastKm: Double = 0
}

struct ChargeSession: Codable, Equatable {
    var start: Date
    var soc0: Double
    var powerKW: Double
    var efficiency: Double
    var kCharge: Double
    var place: String = ""
}

struct TripRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var end: Date
    var km: Double
    var socStart: Double
    var socEnd: Double
    var avgKmh: Double
    var maxKmh: Double
}

struct ParkingSpot: Codable, Equatable {
    var lat: Double
    var lon: Double
    var date: Date
}

struct Calibration: Codable, Equatable {
    var kRange: Double = 1.0
    var kCharge: Double = 1.0
    var samples: Int = 0
}

struct AppData: Codable, Equatable {
    var settings = VehicleSettings()
    var readings: [SocReading] = []
    var fills: [FuelFill] = []
    var maint: [MaintItem] = MaintenanceProfile.items
    var trips: [TripRecord] = []
    var charge: ChargeSession? = nil
    var calib = Calibration()
    var parking: ParkingSpot? = nil
    /// Litres brûlés en mode hybride depuis le dernier plein / relevé carburant.
    var fuelBurned: Double = 0
}

// MARK: - Trajet en cours (non persistant)

struct TripState: Equatable {
    var start: Date
    var socStart: Double
    var socEst: Double
    var km: Double = 0
    var emaFactor: Double = 1.0
    var litersUsed: Double = 0
    var maxKmh: Double = 0
}

// MARK: - Formats

func f0(_ v: Double) -> String { String(format: "%.0f", v) }
func f1(_ v: Double) -> String { String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") }
func f2(_ v: Double) -> String { String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") }

func hoursMinutes(_ minutes: Double) -> String {
    let m = Int(minutes.rounded())
    return "\(m / 60) h \(String(format: "%02d", m % 60))"
}
