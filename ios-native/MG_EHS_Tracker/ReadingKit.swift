import SwiftUI
import UIKit

// Éléments communs des formulaires de relevé (batterie, carburant).

/// Jauge horizontale en forme de capsule, avec dégradé et reflet.
struct LevelBar: View {
    var value: Double              // 0...1
    var colors: [Color]
    var icon: String
    var height: CGFloat = 46

    var body: some View {
        let v = min(1, max(0, value))
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(height, g.size.width * v))
                    .overlay(alignment: .top) {
                        Capsule().fill(.white.opacity(0.22)).frame(height: height * 0.34).padding(.horizontal, 8).padding(.top, 4)
                    }
                    .shadow(color: (colors.last ?? .green).opacity(0.45), radius: 10, y: 2)
                    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: v)
                HStack {
                    Image(systemName: icon).font(.subheadline.weight(.bold)).foregroundStyle(.white.opacity(0.95))
                        .padding(.leading, 14)
                    Spacer()
                }
            }
            .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Bouton rond − / + avec retour haptique.
struct RoundStepButton: View {
    let label: String
    let action: () -> Void
    var body: some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Text(label)
                .font(.headline.monospacedDigit())
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(TapStyle())
    }
}

/// Puce de sélection rapide ; la puce correspondant à la valeur courante est colorée.
struct QuickChip: View {
    let label: String
    var selected: Bool = false
    let action: () -> Void
    var body: some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(selected ? Color.white : Color.accentColor)
                .background(selected ? Color.accentColor : Color.accentColor.opacity(0.14), in: Capsule())
        }
        .buttonStyle(TapStyle())
    }
}

/// Ligne « libellé — valeur » des cartes de comparaison.
struct CompareRow: View {
    let title: String
    let value: String
    var emphasis: Color? = nil
    var body: some View {
        HStack {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(emphasis ?? .primary)
        }
    }
}

/// Écart coloré : vert si proche, orange sinon.
func deltaColor(_ d: Double, tolerance: Double) -> Color {
    abs(d) <= tolerance ? .green : (abs(d) <= tolerance * 3 ? .orange : .red)
}
