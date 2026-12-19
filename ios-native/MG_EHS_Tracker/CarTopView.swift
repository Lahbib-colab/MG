import SwiftUI

/// Voiture vue de dessus (PNG détouré, sans fond) affichée à l'accueil.
struct CarTopView: View {
    var body: some View {
        Image("CarTop")
            .resizable().scaledToFit()
            .shadow(color: .black.opacity(0.28), radius: 14, y: 10)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("MG EHS vue de dessus")
    }
}
