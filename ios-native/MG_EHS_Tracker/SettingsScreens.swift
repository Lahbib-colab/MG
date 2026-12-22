import SwiftUI
import UniformTypeIdentifiers
import MapKit
import CoreLocation

/// Habillage commun des écrans de réglages.
private extension View {
    func settingsScreen(_ title: String) -> some View {
        self.scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Stationnement et trajet

struct ParkingTripScreen: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        ScrollView {
            AdaptiveColumns(spacing: 14) {
                parkingCard
                tripCard
                recentCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .settingsScreen("Stationnement et trajets")
    }

    private var parkingCard: some View {
        GlassCard(title: "Voiture garée", subtitle: store.data.parking.map { $0.date.formatted(date: .abbreviated, time: .shortened) }) {
            if let p = store.data.parking {
                let c = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)
                Map(initialPosition: .region(MKCoordinateRegion(center: c, latitudinalMeters: 300, longitudinalMeters: 300))) {
                    Marker("MG EHS", systemImage: "car.fill", coordinate: c)
                    if let a = p.accuracy, a > 3 { MapCircle(center: c, radius: a).foregroundStyle(.blue.opacity(0.15)).stroke(.blue.opacity(0.5), lineWidth: 1) }
                }
                .id(p.date)
                .frame(height: 170)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                HStack(alignment: .top, spacing: 10) {
                    IconBadge(icon: "mappin.and.ellipse", tint: .red, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.address ?? "Adresse non disponible").font(.subheadline.weight(.semibold))
                        if let acc = p.accuracy {
                            Text("Précision GPS ± \(f0(acc)) m").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                Button {
                    if let url = URL(string: "http://maps.apple.com/?ll=\(p.lat),\(p.lon)&q=MG%20EHS") {
                        UIApplication.shared.open(url)
                    }
                } label: { Label("Ouvrir dans Plans", systemImage: "map") }
                    .buttonStyle(SoftButtonStyle())
            } else {
                Text("Un geste quand tu te gares, un geste quand tu repars : l’app retient l’emplacement.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button {
                store.park()
            } label: {
                if store.parkingInProgress {
                    HStack { ProgressView(); Text("Localisation précise en cours…") }
                } else {
                    Label(store.data.parking == nil ? "Je me gare ici" : "Je me gare ici (mettre à jour)", systemImage: "mappin.and.ellipse")
                }
            }
            .buttonStyle(PrimaryButtonStyle(tint: .red))
            .disabled(store.parkingInProgress)
            if !store.location.isAuthorized {
                Button("Autoriser la localisation") { store.location.requestAuthorization() }
                    .font(.footnote.weight(.semibold))
            }
        }
    }

    private var tripCard: some View {
        GlassCard(title: "Trajet GPS", subtitle: store.trip == nil ? "à l’arrêt" : "en cours") {
            if let t = store.trip {
                StatStrip(items: [
                    .init(label: "Distance", value: f1(t.km), unit: "km"),
                    .init(label: "Vitesse", value: f0(store.location.speedKmh), unit: "km/h"),
                    .init(label: "Conso", value: "×" + f2(t.emaFactor))
                ])
                Button(role: .destructive) { store.park() } label: { Label("Je me gare (terminer le trajet)", systemImage: "flag.checkered") }
                    .buttonStyle(SoftButtonStyle())
            } else {
                Button { store.startTrip() } label: { Label("Démarrer un trajet", systemImage: "location.fill") }
                    .buttonStyle(PrimaryButtonStyle(tint: .cyan))
            }
        }
    }

    @ViewBuilder
    private var recentCard: some View {
        let recent = Array(store.data.trips.sorted { $0.start > $1.start }.prefix(5))
        if !recent.isEmpty {
            GlassCard(title: "Derniers trajets", subtitle: "\(store.data.trips.count)") {
                VStack(spacing: 0) {
                    ForEach(Array(recent.enumerated()), id: \.element.id) { idx, tr in
                        if idx > 0 { HairlineDivider() }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(tr.start.formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(f1(tr.km) + " km").font(.subheadline.weight(.semibold)).monospacedDigit()
                            }
                            Text("moy. \(f0(tr.avgKmh)) km/h · max \(f0(tr.maxKmh)) km/h · batterie \(f0(tr.socStart)) → \(f0(tr.socEnd)) %")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .swipeDelete("Supprimer ce trajet", message: "Les statistiques seront recalculées.") {
                            store.data.trips.removeAll { $0.id == tr.id }
                        }
                    }
                }
                NavigationLink { TripsView() } label: {
                    HStack {
                        Label("Tous les trajets suivis", systemImage: "road.lanes")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
        }
    }
}

// MARK: - Véhicule et énergie

struct VehicleSettingsScreen: View {
    @EnvironmentObject var store: AppStore
    @State private var askResetEV = false
    @State private var askResetHybrid = false

    var body: some View {
        Form {
            vehicleSection
            energySection
            hybridSection
            fuelSection
        }
        .keyboardDone()
        .settingsScreen("Véhicule et énergie")
    }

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

    private var energySection: some View {
        Section {
            numberRow("Prix du kWh (€)", bind(\.elecPrice), 3)
            numberRow("Autonomie électrique à 100 % (km)", bind(\.evKm100), 0)
            Stepper("Alerte batterie basse : \(store.settings.lowSocAlert) %", value: bind(\.lowSocAlert), in: 5...50, step: 5)
            LabeledContent("Coefficient autonomie", value: "×" + f2(store.data.calib.kRange))
            LabeledContent("Coefficient charge", value: "×" + f2(store.data.calib.kCharge))
            LabeledContent("Courbe d’autonomie", value: BatteryEstimator.rangeFit.map { "\(f2($0.a)) km/% · \($0.n) relevé(s)" } ?? "modèle de base")
            LabeledContent("Baisse du % par km", value: "×" + f2(store.data.calib.kDrain ?? 1.0))
            LabeledContent("Effet de la vitesse", value: "×" + f2(store.data.calib.kDyn ?? 1.0))
            if store.data.calib.samples > 0 || store.data.calib.kDrain != nil || store.data.calib.kDyn != nil || BatteryEstimator.rangeFit != nil {
                Button("Réinitialiser le calibrage électrique", role: .destructive) { askResetEV = true }
            }
        } header: {
            Text("Mode électrique")
        } footer: {
            Text("Utilisé en mode « Électrique » : autonomie, temps de charge et algorithme intelligent de charge.")
        }
        .confirmationDialog("Réinitialiser le calibrage électrique ?", isPresented: $askResetEV, titleVisibility: .visible) {
            Button("Réinitialiser", role: .destructive) { store.resetEVCalibration() }
            Button("Annuler", role: .cancel) {}
        } message: { Text("L’apprentissage hybride et carburant n’est pas touché.") }
    }

    private var fuelSection: some View {
        Section("Prix du carburant (stations proches)") {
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

    private var hybridSection: some View {
        Section {
            numberRow("Prix du litre (€)", bind(\.fuelPrice), 3)
            numberRow("Consommation thermique (L/100 km)", bind(\.fuelConsL100), 2)
            LabeledContent("Coefficient carburant", value: "×" + f2(store.data.calib.kFuel ?? 1.0))
            LabeledContent("Coefficient électrique hybride", value: "×" + f2(store.data.calib.kHyb ?? 1.0))
            if store.data.calib.kFuel != nil || store.data.calib.kHyb != nil {
                Button("Réinitialiser l’apprentissage hybride", role: .destructive) { askResetHybrid = true }
            }
        } header: {
            Text("Mode hybride et carburant")
        } footer: {
            Text("Appris de tes relevés carburant (onglet Conso) et de tes corrections de batterie pendant un trajet en mode « Hybride auto ».")
        }
        .confirmationDialog("Réinitialiser l’apprentissage hybride ?", isPresented: $askResetHybrid, titleVisibility: .visible) {
            Button("Réinitialiser", role: .destructive) { store.resetHybridCalibration() }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Le calibrage électrique n’est pas touché.") }
    }

    private func numberRow(_ label: String, _ b: Binding<Double>, _ digits: Int) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", value: b, format: .number.precision(.fractionLength(0...digits)))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
        }
    }

    private func bind<T>(_ kp: WritableKeyPath<VehicleSettings, T>) -> Binding<T> { store.bind(kp) }
}

// MARK: - Apparence

struct AppearanceScreen: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        Form { appearanceSection; animationSection }
        .keyboardDone()
            .settingsScreen("Apparence")
    }

    private var animationSection: some View {
        Section {
            Picker("Animations", selection: bind(\.animations)) {
                ForEach(AnimationMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Animations")
        } footer: {
            switch store.settings.animations {
            case .system: Text("Suit le réglage « Réduire les animations » de l'iPhone.")
            case .full: Text("Toujours activées dans l'app, même si l'iPhone réduit les animations.")
            case .reduced: Text("Voiture, logo, graphiques et flous restent fixes ; il ne reste qu'un fondu bref. Économise aussi un peu de batterie.")
            }
        }
    }

    private var appearanceSection: some View {
        Section("Apparence") {
            Picker("Thème", selection: bind(\.appearance)) {
                ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.menu)
            if store.settings.appearance == .deepBlack {
                Text("Fond noir pur : économise la batterie sur l'écran OLED de l'iPhone et accentue le contraste.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func bind<T>(_ kp: WritableKeyPath<VehicleSettings, T>) -> Binding<T> { store.bind(kp) }
}

// MARK: - Suggestions ChatGPT

struct ChatGPTSettingsScreen: View {
    @ObservedObject private var gpt = MGEHSSuggestionService.shared
    @State private var key = ""
    @State private var testing = false
    @State private var result: String? = nil
    @State private var ok = false
    @State private var showData = false

    var body: some View {
        Form {
            Section {
                Toggle("Suggestions ChatGPT", isOn: $gpt.enabled)
            } footer: {
                Text(gpt.enabled && !gpt.hasKey
                     ? "Ajoute une clé API pour activer ce mode. En attendant, les réponses sont calculées sur l'iPhone."
                     : "Facultatif. Hors ligne, en cas d'erreur ou si OpenAI tarde, l'app utilise les réponses calculées sur l'iPhone.")
            }
            Section {
                if gpt.hasKey {
                    LabeledContent("Clé API", value: "Enregistrée")
                    Button { runTest() } label: {
                        HStack { Text("Tester la connexion"); Spacer(); if testing { ProgressView() } }
                    }
                    .disabled(testing)
                    Button("Supprimer la clé", role: .destructive) { gpt.deleteKey(); result = nil }
                } else {
                    SecureField("sk-…", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Enregistrer la clé") {
                        ok = false
                        if gpt.saveKey(key) { key = ""; runTest() } else { result = "La clé n'a pas pu être enregistrée dans le Trousseau." }
                    }
                    .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let r = result {
                    Label(r, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(ok ? Color.green : Color.orange)
                }
            } header: {
                Text("Clé API OpenAI")
            } footer: {
                Text("Clé créée sur platform.openai.com, facturée à l'usage par OpenAI et distincte d'un abonnement ChatGPT. Elle reste dans le Trousseau de cet iPhone : elle n'est ni synchronisée, ni incluse dans les sauvegardes de l'app.")
            }
            Section {
                DisclosureGroup("Voir les données envoyées", isExpanded: $showData) {
                    if showData {
                        Text(MGEHSAssistantService.snapshot().anonymise.json(pretty: true))
                            .font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                    }
                }
            } header: {
                Text("Confidentialité")
            } footer: {
                Text("Quand ce mode est actif, ta question et ces mesures anonymes sont envoyées à OpenAI : batterie, autonomie, consommation, trajets (nombre, km, heures habituelles), charges et échéances d'entretien. Jamais envoyés : plaque, position, adresses, lieux, compteur, factures et documents. Évite d'écrire des informations personnelles dans tes questions.")
            }
        }
        .keyboardDone()
        .settingsScreen("Suggestions ChatGPT")
    }

    private func runTest() {
        testing = true; result = nil
        Task {
            let e = await gpt.test()
            ok = e == nil
            result = e ?? "Connexion réussie."
            testing = false
        }
    }
}

// MARK: - Données

struct DataScreen: View {
    @EnvironmentObject var store: AppStore
    @State private var showImport = false
    @State private var message: String? = nil
    @State private var confirmReset = false

    var body: some View {
        Form { dataSection; widgetSection }
        .keyboardDone()
            .settingsScreen("Sauvegarde et données")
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

    /// Diagnostic du widget : le partage de données (App Group) dépend de la signature faite par SideStore / AltStore.
    private var widgetSection: some View {
        let grp = WidgetSnapshot.groupAvailable
        let ok = grp || WidgetSnapshot.keychainAvailable
        return Section {
            Label(grp ? "Partage de données actif (App Group)" : ok ? "Partage de données actif (Trousseau)" : "Partage de données indisponible",
                  systemImage: ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? Color.green : Color.orange)
            Text(WidgetSnapshot.group).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            Button { store.publishWidget(force: true) } label: { Label("Mettre à jour le widget maintenant", systemImage: "arrow.clockwise") }
            Text(WidgetSnapshot.keychainDiagnostic + " · version " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"))
                .font(.caption).foregroundStyle(.secondary)
        } header: { Text("Widget") } footer: {
            Text(grp ? "Le widget lit ses données dans ce groupe partagé." : ok ? "Pas d'App Group avec ton installation : l'app et le widget échangent via un Trousseau partagé (même équipe). Appuie sur « Mettre à jour le widget maintenant »."
                    : "L'App Group n'a pas été accordé à l'installation : le widget ne peut pas lire les données. Réinstalle l'app avec SideStore / AltStore (compte avec App Groups) ou Sideloadly.")
        }
    }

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
                message = "Sauvegarde importée : \(store.data.readings.count) relevés, \(store.data.fills.count) pleins, \(store.data.trips.count) trajets." + WebImport.summary
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
