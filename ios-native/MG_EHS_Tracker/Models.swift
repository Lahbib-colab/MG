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
    case dark, light, system, deepBlack
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dark: return "MG Nuit"
        case .light: return "MG Jour"
        case .system: return "Système"
        case .deepBlack: return "Noir profond"
        }
    }
}

/// Animations de l'app : suivre le réglage d'accessibilité de l'iPhone, toujours activées, ou réduites.
enum AnimationMode: String, Codable, CaseIterable, Identifiable {
    case system, full, reduced
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "Système"
        case .full: return "Activées"
        case .reduced: return "Réduites"
        }
    }
}

/// Mode de conduite : tout électrique d'abord, ou hybride (moteur thermique + batterie en même temps).
enum DriveMode: String, Codable, CaseIterable, Identifiable {
    case ev, hybrid
    var id: String { rawValue }
    var label: String { self == .ev ? "Électrique" : "Hybride auto" }
    var icon: String { self == .ev ? "bolt.fill" : "fuelpump.fill" }
}

enum PlaceKind: String, Codable, CaseIterable, Identifiable {
    case home, work, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .home: return "Domicile"
        case .work: return "Travail"
        case .other: return "Autre"
        }
    }
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .work: return "building.2.fill"
        case .other: return "mappin"
        }
    }
}

struct PlugPreset: Codable, Equatable {
    var plug: PlugType
    var domesticAmps: Int
    var cableGreenUp: Bool
    var stationKW: Double
}

enum FuelKind: String, Codable, CaseIterable, Identifiable {
    case e10, sp98, gazole, e85
    var id: String { rawValue }
    var label: String {
        switch self {
        case .e10: return "SP95-E10"
        case .sp98: return "SP98"
        case .gazole: return "Gazole"
        case .e85: return "E85"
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
    /// Autonomie électrique à 100 % : 50 km.
    var evKm100: Double = 50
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
    var animations: AnimationMode = .system
    var driveMode: DriveMode = .ev
    var lowSocAlert: Int = 20
    var place: PlaceKind = .home
    var autoPlace = true            // lieu de charge choisi automatiquement par GPS
    var placeRadius = 150.0         // rayon (m) autour du domicile / du travail
    var homeLat: Double? = nil
    var homeLon: Double? = nil
    var workLat: Double? = nil
    var workLon: Double? = nil
    var homePreset = PlugPreset(plug: .domestic, domesticAmps: 10, cableGreenUp: true, stationKW: 3.7)
    var workPreset = PlugPreset(plug: .reinforced, domesticAmps: 10, cableGreenUp: true, stationKW: 3.7)
    var notifCharge = true
    var notifLowSoc = true
    var notifMaint = true
    var notifFuel = true
    var notifTyres = true
    var notifPlan = true
    var soundPlan: NotifSound = .carillon
    var planHour = 18
    var planWhen = "evening"        // "evening", "morning" ou "both"
    var planEveningMin = 18 * 60 + 30
    var planMorningMin = 7 * 60 + 30
    var soundTyres: NotifSound = .pulsation
    var tyreDays = 30
    var soundCharge: NotifSound = .carillon
    var soundLowSoc: NotifSound = .alerte
    var soundFuel: NotifSound = .radar
    var soundMaint: NotifSound = .cristal
    var notifVibrate = true
    var hapticPattern: HapticPattern = .double
    var fuelKind: FuelKind = .e10
    var fuelByPostcode = false
    var fuelPostcode = ""
    var fuelRadiusKm = 10
    // Prévision de batterie et suivi automatique
    var forecastNatural = false     // estimation naturelle même s'il existe des itinéraires
    var winterPct = 20.0            // perte d'autonomie de novembre à mars (%)
    var safetyPct = 10.0            // marge de sécurité sur la consommation (%)
    var profileWeekKm = 25.0        // km par jour supposés sans historique
    var profileWeekendKm = 15.0
    var autoTrack = false
    var autoTrackSince: Date? = nil // les jours sans trajet valent 0 km à partir de cette date

    init() {}

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? name
        plate = (try? c.decodeIfPresent(String.self, forKey: .plate)) ?? plate
        regDate = (try? c.decodeIfPresent(Date.self, forKey: .regDate)) ?? regDate
        odo = (try? c.decodeIfPresent(Double.self, forKey: .odo)) ?? odo
        fuelPrice = (try? c.decodeIfPresent(Double.self, forKey: .fuelPrice)) ?? fuelPrice
        elecPrice = (try? c.decodeIfPresent(Double.self, forKey: .elecPrice)) ?? elecPrice
        tankL = (try? c.decodeIfPresent(Double.self, forKey: .tankL)) ?? tankL
        evKm100 = (try? c.decodeIfPresent(Double.self, forKey: .evKm100)) ?? evKm100
        fuelConsL100 = (try? c.decodeIfPresent(Double.self, forKey: .fuelConsL100)) ?? fuelConsL100
        usableKWh = (try? c.decodeIfPresent(Double.self, forKey: .usableKWh)) ?? usableKWh
        vehicleAcMaxKW = (try? c.decodeIfPresent(Double.self, forKey: .vehicleAcMaxKW)) ?? vehicleAcMaxKW
        plug = (try? c.decodeIfPresent(PlugType.self, forKey: .plug)) ?? plug
        domesticAmps = (try? c.decodeIfPresent(Int.self, forKey: .domesticAmps)) ?? domesticAmps
        cableGreenUp = (try? c.decodeIfPresent(Bool.self, forKey: .cableGreenUp)) ?? cableGreenUp
        stationKW = (try? c.decodeIfPresent(Double.self, forKey: .stationKW)) ?? stationKW
        appearance = (try? c.decodeIfPresent(AppearanceMode.self, forKey: .appearance)) ?? appearance
        animations = (try? c.decodeIfPresent(AnimationMode.self, forKey: .animations)) ?? animations
        driveMode = (try? c.decodeIfPresent(DriveMode.self, forKey: .driveMode)) ?? driveMode
        lowSocAlert = (try? c.decodeIfPresent(Int.self, forKey: .lowSocAlert)) ?? lowSocAlert
        place = (try? c.decodeIfPresent(PlaceKind.self, forKey: .place)) ?? place
        autoPlace = (try? c.decodeIfPresent(Bool.self, forKey: .autoPlace)) ?? autoPlace
        placeRadius = (try? c.decodeIfPresent(Double.self, forKey: .placeRadius)) ?? placeRadius
        homeLat = try? c.decodeIfPresent(Double.self, forKey: .homeLat)
        homeLon = try? c.decodeIfPresent(Double.self, forKey: .homeLon)
        workLat = try? c.decodeIfPresent(Double.self, forKey: .workLat)
        workLon = try? c.decodeIfPresent(Double.self, forKey: .workLon)
        homePreset = (try? c.decodeIfPresent(PlugPreset.self, forKey: .homePreset)) ?? homePreset
        workPreset = (try? c.decodeIfPresent(PlugPreset.self, forKey: .workPreset)) ?? workPreset
        notifCharge = (try? c.decodeIfPresent(Bool.self, forKey: .notifCharge)) ?? notifCharge
        notifLowSoc = (try? c.decodeIfPresent(Bool.self, forKey: .notifLowSoc)) ?? notifLowSoc
        notifMaint = (try? c.decodeIfPresent(Bool.self, forKey: .notifMaint)) ?? notifMaint
        notifFuel = (try? c.decodeIfPresent(Bool.self, forKey: .notifFuel)) ?? notifFuel
        notifTyres = (try? c.decodeIfPresent(Bool.self, forKey: .notifTyres)) ?? notifTyres
        notifPlan = (try? c.decodeIfPresent(Bool.self, forKey: .notifPlan)) ?? notifPlan
        soundPlan = (try? c.decodeIfPresent(NotifSound.self, forKey: .soundPlan)) ?? soundPlan
        planHour = (try? c.decodeIfPresent(Int.self, forKey: .planHour)) ?? planHour
        planWhen = (try? c.decodeIfPresent(String.self, forKey: .planWhen)) ?? planWhen
        planEveningMin = (try? c.decodeIfPresent(Int.self, forKey: .planEveningMin)) ?? (planHour * 60)
        planMorningMin = (try? c.decodeIfPresent(Int.self, forKey: .planMorningMin)) ?? planMorningMin
        soundTyres = (try? c.decodeIfPresent(NotifSound.self, forKey: .soundTyres)) ?? soundTyres
        tyreDays = (try? c.decodeIfPresent(Int.self, forKey: .tyreDays)) ?? tyreDays
        soundCharge = (try? c.decodeIfPresent(NotifSound.self, forKey: .soundCharge)) ?? soundCharge
        soundLowSoc = (try? c.decodeIfPresent(NotifSound.self, forKey: .soundLowSoc)) ?? soundLowSoc
        soundFuel = (try? c.decodeIfPresent(NotifSound.self, forKey: .soundFuel)) ?? soundFuel
        soundMaint = (try? c.decodeIfPresent(NotifSound.self, forKey: .soundMaint)) ?? soundMaint
        notifVibrate = (try? c.decodeIfPresent(Bool.self, forKey: .notifVibrate)) ?? notifVibrate
        hapticPattern = (try? c.decodeIfPresent(HapticPattern.self, forKey: .hapticPattern)) ?? hapticPattern
        fuelKind = (try? c.decodeIfPresent(FuelKind.self, forKey: .fuelKind)) ?? fuelKind
        fuelByPostcode = (try? c.decodeIfPresent(Bool.self, forKey: .fuelByPostcode)) ?? fuelByPostcode
        fuelPostcode = (try? c.decodeIfPresent(String.self, forKey: .fuelPostcode)) ?? fuelPostcode
        fuelRadiusKm = (try? c.decodeIfPresent(Int.self, forKey: .fuelRadiusKm)) ?? fuelRadiusKm
        forecastNatural = (try? c.decodeIfPresent(Bool.self, forKey: .forecastNatural)) ?? forecastNatural
        winterPct = (try? c.decodeIfPresent(Double.self, forKey: .winterPct)) ?? winterPct
        safetyPct = (try? c.decodeIfPresent(Double.self, forKey: .safetyPct)) ?? safetyPct
        profileWeekKm = (try? c.decodeIfPresent(Double.self, forKey: .profileWeekKm)) ?? profileWeekKm
        profileWeekendKm = (try? c.decodeIfPresent(Double.self, forKey: .profileWeekendKm)) ?? profileWeekendKm
        autoTrack = (try? c.decodeIfPresent(Bool.self, forKey: .autoTrack)) ?? autoTrack
        autoTrackSince = try? c.decodeIfPresent(Date.self, forKey: .autoTrackSince)
    }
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
    /// Relevé fait à l'arrêt (ni en trajet ni en charge) : seuls ceux-là servent à la courbe d'autonomie.
    var atRest: Bool? = nil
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
    /// Km parcourus par tranche de vitesse : < 30, 30–60, 60–90, 90–110, > 110 km/h.
    var bins: [Double]? = nil
    /// Carburant estimé consommé pendant le trajet (L).
    var fuelL: Double? = nil
    /// Trajet détecté automatiquement.
    var auto: Bool? = nil
}

struct ParkingSpot: Codable, Equatable {
    var lat: Double
    var lon: Double
    var date: Date
    /// Précision horizontale du GPS au moment de l'enregistrement (m).
    var accuracy: Double? = nil
    var address: String? = nil
}

struct Calibration: Codable, Equatable {
    var kRange: Double = 1.0
    var kCharge: Double = 1.0
    var samples: Int = 0
    /// Écarts relatifs des derniers calages (fiabilité de l'estimation).
    var residuals: [Double]? = nil
    /// Coefficient personnel de consommation thermique (appris des relevés carburant).
    var kFuel: Double? = nil
    /// Coefficient personnel de consommation électrique en mode hybride auto (appris de tes corrections de batterie pendant un trajet).
    var kHyb: Double? = nil
    /// Vitesse de baisse du % de batterie par km en mode électrique (1,0 = modèle de base ; appris de tes corrections pendant et après un trajet).
    var kDrain: Double? = nil
    /// Les relevés d'autonomie antérieurs à cette date sont ignorés par la courbe apprise (après une réinitialisation).
    var fitSince: Date? = nil
    /// Poids de l'effet de la vitesse sur l'autonomie électrique affichée (1,0 = modèle de base ; appris des autonomies relevées en roulant).
    var kDyn: Double? = nil
    /// Charges de référence (mesurées ou annoncées par la voiture) pour l'algorithme intelligent du temps de charge.
    var refs: [ChargeRef]? = nil
}

/// Une charge de référence : de s0 % à s1 % en `minutes`, à la puissance `kw`.
struct ChargeRef: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var kw: Double
    var s0: Double
    var s1: Double
    var minutes: Double
    /// "mesure" (charge réelle chronométrée) ou "voiture" (temps annoncé par la voiture, pondéré à moitié).
    var source: String
}

struct ChargeLogEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var end: Date
    var soc0: Double
    var soc1: Double
    var kWh: Double
    var cost: Double
    var kw: Double
    var place: String
}

struct FuelStation: Codable, Identifiable, Equatable {
    var id = UUID()
    var price: Double
    var address: String
    var city: String
    var lat: Double?
    var lon: Double?
    var distKm: Double?
    var updated: Date?
}

struct PricePoint: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var price: Double
    var fuel: FuelKind
}

struct FuelPriceState: Codable, Equatable {
    var stations: [FuelStation] = []
    var median: Double? = nil
    var cheapest: Double? = nil
    var updatedAt: Date? = nil
    var history: [PricePoint] = []
    var error: String? = nil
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
    var chargeLog: [ChargeLogEntry] = []
    var fuelPrices = FuelPriceState()
    /// Clés des notifications déjà envoyées (évite les doublons).
    var notified: [String] = []
    var tyres = TyreSet()
    var invoices: [InvoiceRecord] = []
    var routes: [SavedRoute] = []
    var wallet: [WalletCard] = []

    init() {}

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        settings = (try? c.decodeIfPresent(VehicleSettings.self, forKey: .settings)) ?? settings
        readings = (try? c.decodeIfPresent([SocReading].self, forKey: .readings)) ?? readings
        fills = (try? c.decodeIfPresent([FuelFill].self, forKey: .fills)) ?? fills
        maint = (try? c.decodeIfPresent([MaintItem].self, forKey: .maint)) ?? maint
        trips = (try? c.decodeIfPresent([TripRecord].self, forKey: .trips)) ?? trips
        charge = (try? c.decodeIfPresent(ChargeSession.self, forKey: .charge)) ?? charge
        calib = (try? c.decodeIfPresent(Calibration.self, forKey: .calib)) ?? calib
        parking = (try? c.decodeIfPresent(ParkingSpot.self, forKey: .parking)) ?? parking
        fuelBurned = (try? c.decodeIfPresent(Double.self, forKey: .fuelBurned)) ?? fuelBurned
        chargeLog = (try? c.decodeIfPresent([ChargeLogEntry].self, forKey: .chargeLog)) ?? chargeLog
        fuelPrices = (try? c.decodeIfPresent(FuelPriceState.self, forKey: .fuelPrices)) ?? fuelPrices
        notified = (try? c.decodeIfPresent([String].self, forKey: .notified)) ?? notified
        tyres = (try? c.decodeIfPresent(TyreSet.self, forKey: .tyres)) ?? tyres
        invoices = (try? c.decodeIfPresent([InvoiceRecord].self, forKey: .invoices)) ?? invoices
        routes = (try? c.decodeIfPresent([SavedRoute].self, forKey: .routes)) ?? routes
        wallet = (try? c.decodeIfPresent([WalletCard].self, forKey: .wallet)) ?? wallet
    }
}

// MARK: - Trajet en cours (non persistant)

struct TripState: Equatable, Codable {
    var start: Date
    var socStart: Double
    var socEst: Double
    var socCal: Double? = nil       // niveau de départ du dernier calage (corrections manuelles)
    var km: Double = 0
    var emaFactor: Double = 1.0
    var emaKmh: Double = 0          // vitesse GPS lissée (EMA)
    var liveKWh100: Double = 0
    var liveL100: Double = 0
    var liveElecShare: Double = 1
    var litersUsed: Double = 0
    var maxKmh: Double = 0
    var bins: [Double] = [0, 0, 0, 0, 0]
}

// MARK: - Formats

func f0(_ v: Double) -> String { String(format: "%.0f", v) }
func f1(_ v: Double) -> String { String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") }
func f2(_ v: Double) -> String { String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") }

func hoursMinutes(_ minutes: Double) -> String {
    let m = Int(minutes.rounded())
    return "\(m / 60) h \(String(format: "%02d", m % 60))"
}
