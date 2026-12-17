import SwiftUI
import UserNotifications

extension AppStore {
    /// Binding vers un réglage du véhicule.
    /// Heure (en minutes depuis minuit) ↔ Date pour un sélecteur d'heure précis.
    func planTime(_ kp: WritableKeyPath<VehicleSettings, Int>) -> Binding<Date> {
        Binding(
            get: {
                let m = self.data.settings[keyPath: kp]
                return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
            },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                self.data.settings[keyPath: kp] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }

    func bind<T>(_ kp: WritableKeyPath<VehicleSettings, T>) -> Binding<T> {
        Binding(get: { self.data.settings[keyPath: kp] }, set: { self.data.settings[keyPath: kp] = $0 })
    }
}

// MARK: - Notifications, sons et vibreur

struct NotificationSettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var status: UNAuthorizationStatus = .notDetermined
    @State private var testSent: NotifKind? = nil

    var body: some View {
        Form {
            statusSection
            ForEach(NotifKind.allCases) { kind in
                kindSection(kind)
            }
            vibrationSection
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refreshStatus() }
        .onChange(of: store.data.settings.soundMaint) { _, _ in store.refreshNotifications() }
        .onChange(of: store.data.settings.notifMaint) { _, _ in store.refreshNotifications() }
        .onChange(of: store.data.settings.notifPlan) { _, _ in store.refreshNotifications() }
        .onChange(of: store.data.settings.soundPlan) { _, _ in store.refreshNotifications() }
        .onChange(of: store.data.settings.planWhen) { _, _ in store.refreshNotifications() }
        .onChange(of: store.data.settings.planEveningMin) { _, _ in store.refreshNotifications() }
        .onChange(of: store.data.settings.planMorningMin) { _, _ in store.refreshNotifications() }
    }

    private func refreshStatus() {
        NotificationService.shared.status { status = $0 }
    }

    // MARK: Autorisation

    @ViewBuilder
    private var statusSection: some View {
        switch status {
        case .authorized, .provisional, .ephemeral:
            EmptyView()
        case .denied:
            Section {
                Label("Notifications refusées", systemImage: "bell.slash.fill").foregroundStyle(.red)
                Button("Ouvrir les réglages iOS") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } footer: {
                Text("Active-les dans Réglages > Notifications > MG EHS pour recevoir les alertes.")
            }
        default:
            Section {
                Button {
                    NotificationService.shared.requestAuthorization { _ in refreshStatus() }
                } label: {
                    Label("Autoriser les notifications", systemImage: "bell.badge.fill")
                }
            }
        }
    }

    // MARK: Un type de notification

    private func kindSection(_ kind: NotifKind) -> some View {
        let on = store.data.settings[keyPath: kind.enabled]
        let sound = store.data.settings[keyPath: kind.sound]
        return Section {
            Toggle(isOn: store.bind(kind.enabled)) {
                Label {
                    Text(kind.title)
                } icon: {
                    Image(systemName: kind.icon).foregroundStyle(kind.tint)
                }
            }
            if on {
                NavigationLink {
                    SoundPickerView(title: kind.title, selection: store.bind(kind.sound))
                } label: {
                    LabeledContent("Son") {
                        Label(sound.label, systemImage: sound.icon).labelStyle(.titleAndIcon).foregroundStyle(.secondary)
                    }
                }
                if kind == .plan {
                    Picker("Moment du rappel", selection: store.bind(\.planWhen)) {
                        Text("Soir").tag("evening")
                        Text("Matin").tag("morning")
                        Text("Matin + soir").tag("both")
                    }
                    .pickerStyle(.segmented)
                    if store.data.settings.planWhen != "morning" {
                        DatePicker("Rappel du soir", selection: store.planTime(\.planEveningMin), displayedComponents: .hourAndMinute)
                    }
                    if store.data.settings.planWhen != "evening" {
                        DatePicker("Rappel du matin", selection: store.planTime(\.planMorningMin), displayedComponents: .hourAndMinute)
                    }
                    Text("Le soir : « pense à brancher ». Le matin : un aperçu de la batterie prévue et de la recharge du soir. Les rappels suivent les jours de recharge choisis dans la prévision électrique, et seulement si la batterie prévue le justifie.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button {
                    sendTest(kind)
                } label: {
                    Label(testSent == kind ? "Notification envoyée… verrouille l’écran" : "Tester dans 3 secondes",
                          systemImage: "paperplane.fill")
                }
            }
        }
    }

    private func sendTest(_ kind: NotifKind) {
        let go = {
            NotificationService.shared.notifyNow(id: "test-" + kind.rawValue, title: kind.sampleTitle, body: kind.sampleBody,
                                                 sound: store.data.settings[keyPath: kind.sound], delay: 3)
            withAnimation { testSent = kind }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { withAnimation { testSent = nil } }
        }
        if status == .notDetermined {
            NotificationService.shared.requestAuthorization { _ in refreshStatus(); go() }
        } else {
            go()
        }
    }

    // MARK: Vibreur

    private var vibrationSection: some View {
        Section {
            Toggle(isOn: store.bind(\.notifVibrate)) {
                Label("Vibreur dans l’app", systemImage: "iphone.radiowaves.left.and.right")
            }
            if store.data.settings.notifVibrate {
                NavigationLink {
                    HapticPickerView(selection: store.bind(\.hapticPattern))
                } label: {
                    LabeledContent("Motif", value: store.data.settings.hapticPattern.label)
                }
            }
        } header: {
            Text("Vibreur")
        } footer: {
            Text("Quand l’app est ouverte, le motif choisi est joué par le Taptic Engine. App fermée, c’est iOS qui vibre, selon Réglages > Sons et vibrations. Pour vibrer sans bruit, choisis le son « Vibration seule ».")
        }
    }
}

// MARK: - Choix du son

struct SoundPickerView: View {
    let title: String
    @Binding var selection: NotifSound

    var body: some View {
        List {
            Section {
                ForEach(NotifSound.allCases) { s in
                    Button {
                        selection = s
                        SoundLibrary.preview(s)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: s.icon)
                                .frame(width: 28)
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.label).foregroundStyle(.primary)
                                Text(s.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selection == s {
                                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                            }
                        }
                    }
                }
            } footer: {
                Text("Touche un son pour l’écouter et le choisir.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

// MARK: - Choix du motif de vibration

struct HapticPickerView: View {
    @Binding var selection: HapticPattern

    var body: some View {
        List {
            Section {
                ForEach(HapticPattern.allCases) { p in
                    Button {
                        selection = p
                        p.play()
                    } label: {
                        HStack {
                            Text(p.label).foregroundStyle(.primary)
                            Spacer()
                            if selection == p {
                                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                            }
                        }
                    }
                }
            } footer: {
                Text("Touche un motif pour le ressentir.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Motif de vibration")
        .navigationBarTitleDisplayMode(.inline)
    }
}
