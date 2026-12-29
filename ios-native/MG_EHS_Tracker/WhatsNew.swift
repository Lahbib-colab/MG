import SwiftUI

/// Notes de version affichées dans l'app : « Nouveautés » (accessible depuis Plus) et feuille automatique après une mise à jour.
enum WhatsNew {
    struct Feature: Identifiable { let id = UUID(); let icon: String; let tint: Color; let title: String; let text: String }
    struct Release: Identifiable { let id: String; let title: String; let items: [String] }

    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    private static let key = "whatsnew.lastSeen"

    /// À la une : les nouveautés de cette version.
    static let headline: [Feature] = [
        .init(icon: "location.north.line.fill", tint: .cyan, title: "Batterie de demain, sans itinéraire",
              text: "L'app apprend tes km réels et estime la batterie de demain et de la semaine. Le suivi automatique détecte tes trajets, GPS éteint quand tu es garé."),
        .init(icon: "exclamationmark.triangle.fill", tint: .red, title: "Alerte sur le bon jour",
              text: "Hiver, marge de sécurité et nuits de recharge sont pris en compte. Tu es prévenu la veille au soir."),
        .init(icon: "chart.bar.fill", tint: .green, title: "Graphique et liste alignés",
              text: "Un jour, une barre, une ligne. Les jours sans trajet sont en pointillés."),
    ]

    /// Versions précédentes, regroupées par thème (la plus récente en premier).
    static let history: [Release] = [
        .init(id: "1.65", title: "Siri et suggestions ChatGPT", items: [
            "Siri répond sans ouvrir l'app : « Dois-je recharger », « Résume ma semaine »…",
            "Suggestions ChatGPT facultatives, animations au choix, temps annoncé par la voiture dans Corriger."]),
        .init(id: "1.62", title: "Assistant en conversation", items: [
            "Bulles, réponses en direct, actions à confirmer, calculs de trajet et de recharge.",
            "Point vocal et questions à Siri par sujet."]),
        .init(id: "1.56", title: "Pneus immersifs et logo animé", items: [
            "Touche une roue pour voir ton vrai pneu tourner, en trois vues.",
            "Badge MG en verre animé aux couleurs du thème."]),
        .init(id: "1.55", title: "Graphiques animés et boutons instantanés", items: [
            "Les courbes se dévoilent, les barres montent, à chaque affichage.",
            "Brancher, Démarrer et Corriger réagissent dès le toucher, sans attente du GPS.",
            "Cartes à format fixe : Conso et Économies ne changent plus de taille."]),
        .init(id: "1.52", title: "Accueil réinventé", items: [
            "La voiture entre en roulant, s'arrête avec un léger tangage, et ses roues tournent pendant un trajet.",
            "Brancher intégré à la carte batterie, Démarrer dans l'en-tête.",
            "Transitions floues entre onglets et sur les cartes."]),
        .init(id: "1.48", title: "Lieu de charge automatique", items: [
            "Le GPS choisit Domicile, Travail ou Autre, avec la puissance de chaque lieu.",
            "Enregistrement des relevés plus rapide."]),
        .init(id: "1.43", title: "Wallet et rappels", items: [
            "Permis et carte grise en recto verso, fidèles aux documents, avec scan complet des rubriques.",
            "Notification « Recharge prévue » le matin, le soir ou les deux, à la minute près."]),
        .init(id: "1.42", title: "Tutoriel pneus animé", items: [
            "Coupe du pneu annotée, carte de chaleur de l'usure et étapes animées."]),
        .init(id: "1.40", title: "Design premium harmonisé", items: [
            "Conso, Entretien, Stationnement, Trajets et Pneus partagent les mêmes composants épurés."]),
        .init(id: "1.39", title: "Autonomie électrique plus juste", items: [
            "L'autonomie est proportionnelle à la batterie : 42 % ≈ 21 km, comme sur la voiture.",
            "La courbe apprise repart de zéro pour oublier les anciens relevés faussés."]),
    ]

    /// Affiche la feuille une seule fois par version, et pas à la toute première installation.
    static func shouldShow(hasData: Bool) -> Bool {
        let last = UserDefaults.standard.string(forKey: key)
        if last == current { return false }
        return last != nil || hasData
    }
    static func markSeen() { UserDefaults.standard.set(current, forKey: key) }
}

struct WhatsNewView: View {
    @Environment(\.dismiss) private var dismiss
    var asSheet = false
    @State private var shown = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                hero
                ForEach(Array(WhatsNew.headline.enumerated()), id: \.element.id) { i, f in
                    featureRow(f)
                        .opacity(shown ? 1 : 0).blur(radius: shown ? 0 : 10).offset(y: shown ? 0 : 18)
                        .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.7).delay(0.15 + Double(i) * 0.12), value: shown)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("VERSIONS PRÉCÉDENTES").font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary).padding(.leading, 6)
                    VStack(spacing: 0) {
                        ForEach(Array(WhatsNew.history.enumerated()), id: \.element.id) { i, r in
                            if i > 0 { HairlineDivider().padding(.leading, 16) }
                            releaseRow(r)
                        }
                    }
                    .glass(radius: 26)
                }
                if asSheet {
                    Button("Continuer") { dismiss() }.buttonStyle(PrimaryButtonStyle(tint: .blue))
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 28)
        }
        .background(AppBackground())
        .navigationTitle("Nouveautés")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { shown = true }
    }

    private var hero: some View {
        VStack(spacing: 10) {
            AlgoLogo(size: 84)
            Text("Nouveautés").font(.system(size: 30, weight: .semibold))
            StatusPill(text: "Version " + WhatsNew.current, color: .blue)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }

    private func featureRow(_ f: WhatsNew.Feature) -> some View {
        HStack(alignment: .top, spacing: 14) {
            IconBadge(icon: f.icon, tint: f.tint, size: 46)
            VStack(alignment: .leading, spacing: 4) {
                Text(f.title).font(.headline)
                Text(f.text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 26)
    }

    private func releaseRow(_ r: WhatsNew.Release) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(r.title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(r.id).font(.caption.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
            }
            ForEach(r.items, id: \.self) { t in
                HStack(alignment: .top, spacing: 8) {
                    Circle().fill(Color.secondary.opacity(0.6)).frame(width: 4, height: 4).padding(.top, 7)
                    Text(t).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
