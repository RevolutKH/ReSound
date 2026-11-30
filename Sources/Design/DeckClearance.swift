import SwiftUI

/// Altezza del modulo in basso (mini-player + 5 tasti), misurata dal vivo.
private struct DeckInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var deckInset: CGFloat {
        get { self[DeckInsetKey.self] }
        set { self[DeckInsetKey.self] = newValue }
    }
}

/// Spazio vuoto in fondo a ogni lista: si può scorrere finché l'ultima fila sta sopra al modulo.
private struct DeckClearance: ViewModifier {
    @Environment(\.deckInset) private var inset

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: inset)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    /// Da mettere direttamente su ogni ScrollView o List delle schede.
    func deckClearance() -> some View {
        modifier(DeckClearance())
    }
}

/// Sotto l'ora e la batteria: fondo pieno e una sfumatura, così il contenuto che scorre non si sovrappone.
private struct StatusBarShield: ViewModifier {
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            Color.clear
                .frame(height: 0)
                .background(Theme.background.ignoresSafeArea(edges: .top))
                .overlay(alignment: .top) {
                    LinearGradient(colors: [Theme.background, Theme.background.opacity(0)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 18)
                }
                .allowsHitTesting(false)
        }
    }
}

extension View {
    func statusBarShield() -> some View {
        modifier(StatusBarShield())
    }
}
