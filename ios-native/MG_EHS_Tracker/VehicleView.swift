import SwiftUI
import UniformTypeIdentifiers
import MapKit
import CoreLocation
import UserNotifications

struct VehicleView: View {
    @EnvironmentObject var store: AppStore
    @State private var showImport = false
    @State private var message: String? = nil
    @State private var confirmReset = false
    @State private var notifStatus: UNAuthorizationStatus = .notDetermined

    var body: some View {
        NavigationStack {
            Form {
                parkingSection
                tripSection
                historySection
                vehicleSection
                energySection
                fuelSection
                notificationSection
                appearanceSection
                dataSection
                Section {
                    HStack {
                        Text("MG EHS Tracker")
                        Spacer()
                        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Véhicule")
            .fileImporter(isPresented: $showImport, allowedContentTypes: [.json]) { result in
                importFile(result)
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .confirmationDialog("Effacer toutes les données ?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Tout effacer", role: .destructive) { store.data = AppData() }
                Button("Annuler", role: .cancel) {}
            }
        }
    }

    // MARK: Stationnement

    private var parkingSection: some View {
        Section("Voiture garée") {
            if let p = store.data.parking {
                let c = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)
                Map(initialPosition: .region(MKCoordinateRegion(center: c, latitudinalMeters: 500, longitudinalMeters: 500))) {
                    Marker("MG EHS", systemImage: "car.fill", coordinate: c)
                }
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                Text("Garée le \(p.date.formatted(date: .abbreviated, time: .shortened))")
                Button("Ouvrir dans Plans") {
                    if let url = URL(string: "http://maps.apple.com/?ll=\(p.lat),\(p.lon)&q=MG%20EHS") {
                        UIApplication.shared.open(url)
                    }
                }
            } else {
                Text("Un geste quand tu te gares, un geste quand tu repars : l’app retient l’emplacement.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button {
                store.parkHere()
            } label: {
                Label("Je me gare ici", systemImage: "mappin.and.ellipse")
            }
            if !store.location.isAuthorized {
                Button("Autoriser la localisation") { store.location.requestAuthorization() }
            }
        }
    }

    // MARK: Trajet

    private var tripSection: some View {
        Section("Trajet GPS") {
            if let t = store.trip {
                LabeledContent("Distance", value: f1(t.km) + " km")
                LabeledContent("Vitesse", value: f0(store.location.speedKmh) + " km/h")
                LabeledContent("Facteur de consommation", value: "×" + f2(t.emaFactor))
                Button("Je me gare (terminer le trajet)", role: .destructive) { store.stopTrip() }
            } else {
                Button { store.startTrip() } label: { Label("Démarrer un trajet", systemImage: "location.fill") }
            }
            ForEach(store.data.trips.sorted { $0.start > $1.start }.prefix(5)) { tr in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(tr.start.formatted(date: .abbreviated, time: .shortened)) · \(f1(tr.km)) km")
                        .font(.subheadline.weight(.semibold))
                    Text("moy. \(f0(tr.avgKmh)) km/h · max \(f0(tr.maxKmh)) km/h · batterie \(f0(tr.socStart)) → \(f0(tr.socEnd)) %")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Historiques

    private var historySection: some View {
        Section("Historiques") {
            NavigationLink { TripsView() } label: { Label("Trajets et conduite", systemImage: "road.lanes") }
            NavigationLink { ChargeLogView() } label: { Label("Historique des recharges", systemImage: "bolt.batteryblock.fill") }
        }
    }

    // MARK: Prix du carburant

    private var fuelSection: some View {
        Section("Prix du carburant") {
            Picker("Carburant", selection: Binding(get: { store.settings.fuelKind }, set: { store.setFuelKind($0) })) {
                ForEach(FuelKind.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Zone par code postal", isOn: bind(\.fuelByPostcode))
            if store.settings.fuelByPostcode {
                TextField("Code postal", text: bind(\.fuelPostcode))
                    .keyboardType(.numberPad)
            } else {
                Stepper("Rayon : \(store.settings.fuelRadiusKm) km", value: bind(\.fuelRadiusKm), in: 5...30, step: 5)
            }
        }
    }

    // MARK: Notifications

    private var notificationSection: some View {
        Section {
            Toggle("Fin de charge", isOn: bind(\.notifCharge))
            Toggle("Batterie basse", isOn: bind(\.notifLowSoc))
            Toggle("Réserve de carburant", isOn: bind(\.notifFuel))
            Toggle("Rappels d’entretien", isOn: bind(\.notifMaint))
            if notifStatus == .denied {
                Text("Les notifications sont refusées : active-les dans Réglages > Notifications > MG EHS.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if notifStatus == .notDetermined {
                Button("Autoriser les notifications") {
                    NotificationService.shared.requestAuthorization { _ in
                        NotificationService.shared.status { notifStatus = $0 }
                    }
                }
            }
        } header: {
            Text("Notifications")
        } footer: {
            Text("Notifications locales, sans serveur : la fin de charge est calculée d’après l’estimation et recalée à chaque relevé.")
        }
        .onAppear { NotificationService.shared.status { notifStatus = $0 } }
        .onChange(of: store.settings.notifMaint) { _, _ in store.refreshNotifications() }
    }

    // MARK: Véhicule

    private var vehicleSection: some View {
        Section("Véhicule") {
            TextField("Nom", text: bind(\.name))
            TextField("Immatriculation", text: bind(\.plate))
            DatePicker("Mise en circulation", selection: Binding(
                get: { store.data.settings.regDate ?? Date() },
                set: { store.data.settings.regDate = $0 }), displayedComponents: .date)
            HStack {
                Text("Kilométrage")
                Spacer()
                TextField("km", value: bind(\.odo), format: .number.precision(.fractionLength(0)))
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing)
            }
        }
    }

    // MARK: Énergie

    private var energySection: some View {
        Section("Énergie et autonomie") {
            numberRow("Prix du litre (€)", bind(\.fuelPrice), 3)
            numberRow("Prix du kWh (€)", bind(\.elecPrice), 3)
            numberRow("Autonomie électrique à 100 % (km)", bind(\.evKm100), 0)
            numberRow("Consommation thermique (L/100 km)", bind(\.fuelConsL100), 2)
            Stepper("Alerte batterie basse : \(store.settings.lowSocAlert) %", value: bind(\.lowSocAlert), in: 5...50, step: 5)
            LabeledContent("Coefficient autonomie", value: "×" + f2(store.data.calib.kRange))
            LabeledContent("Coefficient charge", value: "×" + f2(store.data.calib.kCharge))
            if store.data.calib.samples > 0 {
                Button("Réinitialiser le calibrage", role: .destructive) { store.resetCalibration() }
            }
        }
    }

    private func numberRow(_ label: String, _ b: Binding<Double>, _ digits: Int) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", value: b, format: .number.precision(.fractionLength(0...digits)))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
        }
    }

    // MARK: Apparence

    private var appearanceSection: some View {
        Section("Apparence") {
            Picker("Thème", selection: bind(\.appearance)) {
                ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: Données

    private var dataSection: some View {
        Section("Sauvegarde et données") {
            if let url = store.exportURL() {
                ShareLink(item: url) { Label("Exporter les données (JSON)", systemImage: "square.and.arrow.up") }
            }
            ShareLink(items: store.exportCSVFiles()) { Label("Exporter en CSV (Excel)", systemImage: "tablecells") }
            Button { showImport = true } label: { Label("Importer une sauvegarde de la web app", systemImage: "square.and.arrow.down") }
            Button("Tout effacer", role: .destructive) { confirmReset = true }
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let e):
            message = e.localizedDescription
        case .success(let url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let raw = try Data(contentsOf: url)
                store.data = try WebImport.importBackup(raw, into: store.data)
                message = "Sauvegarde importée : \(store.data.readings.count) relevés, \(store.data.fills.count) pleins."
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func bind<T>(_ kp: WritableKeyPath<VehicleSettings, T>) -> Binding<T> {
        Binding(get: { store.data.settings[keyPath: kp] }, set: { store.data.settings[keyPath: kp] = $0 })
    }
}
