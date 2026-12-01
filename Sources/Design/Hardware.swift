import SwiftUI
import UIKit

// MARK: - Vibrazioni

/// Le vibrazioni dell'app: decise, "meccaniche", sempre le stesse per lo stesso tipo di gesto.
enum Haptics {
    enum Kind {
        case heavy    // play / pausa: colpo pieno con un piccolo rimbalzo ("ka-chunk")
        case medium   // avanti / indietro, mix
        case click    // tasti funzione
        case tick     // ogni tacca di barra e rotella
        case detent   // tacca grande (ogni 5)
        case limit    // fine corsa: 0 o 100
        case swipe    // cambio brano con un gesto
        case open     // si apre un pannello (rotella, player)
        case success  // fatto (playlist creata, aggiunta)
        case error    // qualcosa è andato storto
    }

    @MainActor private static let heavyGenerator = UIImpactFeedbackGenerator(style: .heavy)
    @MainActor private static let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    @MainActor private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    @MainActor private static let notifyGenerator = UINotificationFeedbackGenerator()

    @MainActor
    static func play(_ kind: Kind) {
        let level = AppSettings.hapticLevel
        guard level != .off else { return }
        // Tutte le intensità si scalano con la forza scelta nelle Impostazioni.
        let k = level.scale
        switch kind {
        case .heavy:
            heavyGenerator.impactOccurred(intensity: k)
            after(0.07) { rigidGenerator.impactOccurred(intensity: 0.75 * k) }
        case .medium:
            heavyGenerator.impactOccurred(intensity: 0.85 * k)
        case .click:
            rigidGenerator.impactOccurred(intensity: k)
        case .tick:
            rigidGenerator.impactOccurred(intensity: 0.8 * k)
        case .detent:
            heavyGenerator.impactOccurred(intensity: k)
        case .limit:
            heavyGenerator.impactOccurred(intensity: k)
            after(0.06) { heavyGenerator.impactOccurred(intensity: k) }
        case .swipe:
            heavyGenerator.impactOccurred(intensity: 0.9 * k)
            after(0.05) { rigidGenerator.impactOccurred(intensity: 0.5 * k) }
        case .open:
            mediumGenerator.impactOccurred(intensity: k)
        case .success:
            notifyGenerator.notificationOccurred(.success)
        case .error:
            notifyGenerator.notificationOccurred(.error)
        }
        // Tiene "sveglio" il motore delle vibrazioni: la prossima arriva senza ritardo.
        heavyGenerator.prepare()
        rigidGenerator.prepare()
    }

    /// Piccola sequenza per sentire la forza scelta: tasto, tre tacche, scatto, play.
    @MainActor
    static func demo() {
        play(.click)
        after(0.25) { play(.tick) }
        after(0.36) { play(.tick) }
        after(0.47) { play(.tick) }
        after(0.62) { play(.detent) }
        after(0.95) { play(.heavy) }
    }

    @MainActor
    private static func after(_ seconds: Double, _ action: @escaping @MainActor @Sendable () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            action()
        }
    }
}

/// Forza delle vibrazioni, scelta nelle Impostazioni.
enum HapticLevel: Int, CaseIterable, Identifiable {
    case off, light, medium, strong

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .off: return "OFF"
        case .light: return "LEGGERE"
        case .medium: return "MEDIE"
        case .strong: return "FORTI"
        }
    }

    /// Quanto si moltiplicano le intensità (FORTI = piene).
    var scale: CGFloat {
        switch self {
        case .off: return 0
        case .light: return 0.45
        case .medium: return 0.72
        case .strong: return 1
        }
    }
}

// MARK: - Colori del tasto principale

/// Colori del tasto "caldo" (play). Cambiano con la copertina.
struct KeyColors: Equatable {
    var top: Color
    var bottom: Color
    var edge: Color
    var glow: Color
    /// Colore di scritte e simboli sul tasto.
    var ink: Color = Color(hex: 0x1A0A10)

    static let standard = KeyColors(top: Color(hex: 0xFF9A4D),
                                    bottom: Color(hex: 0xFF3D6E),
                                    edge: Color(hex: 0x9E1F45),
                                    glow: Color(hex: 0xFF3D6E))
}

// MARK: - Tasto fisico

/// Stile dei tasti: faccia in rilievo, bordo solido sotto, affonda quando premuto.
struct HardKeyStyle: ButtonStyle {
    enum Kind { case dark, hot(KeyColors) }

    var kind: Kind = .dark
    var haptic: Haptics.Kind = .click
    var cornerRadius: CGFloat = 17
    /// Resta abbassato (es. scheda attiva, preset radio in onda).
    var latched = false

    func makeBody(configuration: Configuration) -> some View {
        KeyBody(configuration: configuration, kind: kind, haptic: haptic,
                cornerRadius: cornerRadius, latched: latched)
    }

    private struct KeyBody: View {
        let configuration: Configuration
        let kind: Kind
        let haptic: Haptics.Kind
        let cornerRadius: CGFloat
        let latched: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let down = configuration.isPressed || latched
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

            configuration.label
                .foregroundStyle(foreground)
                .shadow(color: engraveShadow, radius: 0, x: 0, y: -1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    ZStack {
                        shape.fill(edgeColor).offset(y: down ? 1 : 5)
                        shape.fill(faceGradient)
                        shape.strokeBorder(
                            LinearGradient(colors: [.white.opacity(highlight), .clear],
                                           startPoint: .top, endPoint: .center),
                            lineWidth: 1)
                    }
                    .shadow(color: shadowColor.opacity(down ? 0.25 : 0.45),
                            radius: down ? 3 : 9, y: down ? 2 : 8)
                }
                .overlay { KeySheen(cornerRadius: cornerRadius, strength: sheenStrength) }
                .offset(y: down ? 4 : 0)
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(shape)
                .animation(.spring(response: 0.16, dampingFraction: 0.7), value: down)
                .onChange(of: configuration.isPressed) { _, pressed in
                    if pressed { Haptics.play(haptic) }
                }
        }

        private var foreground: Color {
            switch kind {
            case .dark: return Theme.ink
            case .hot(let colors): return colors.ink
            }
        }

        private var engraveShadow: Color {
            switch kind {
            case .dark: return .black.opacity(0.75)
            case .hot: return .white.opacity(0.25)
            }
        }

        private var faceGradient: LinearGradient {
            switch kind {
            case .dark:
                return LinearGradient(colors: [Theme.chassisTop, Theme.chassisBottom], startPoint: .top, endPoint: .bottom)
            case .hot(let colors):
                return LinearGradient(colors: [colors.top, colors.bottom], startPoint: .top, endPoint: .bottom)
            }
        }

        private var edgeColor: Color {
            switch kind {
            case .dark: return Theme.keyEdge
            case .hot(let colors): return colors.edge
            }
        }

        private var shadowColor: Color {
            switch kind {
            case .dark: return .black
            case .hot(let colors): return colors.glow
            }
        }

        private var sheenStrength: Double {
            switch kind {
            case .dark: return 0.10
            case .hot: return 0.28
            }
        }

        private var highlight: Double {
            switch kind {
            case .dark: return 0.16
            case .hot: return 0.45
            }
        }
    }
}

/// Tasto quadrato standard (56×56): tutti i tasti hanno la stessa misura.
struct HardKey<Label: View>: View {
    var kind: HardKeyStyle.Kind = .dark
    var haptic: Haptics.Kind = .click
    var size: CGFloat = 56
    var latched = false
    let accessibilityLabel: String
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
        }
        .buttonStyle(HardKeyStyle(kind: kind, haptic: haptic, cornerRadius: size * 0.3, latched: latched))
        .frame(width: size, height: size)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - LED

struct LED: View {
    var on: Bool
    var color: Color = Theme.accent
    var size: CGFloat = 5

    var body: some View {
        Circle()
            .fill(on ? color : Theme.ledOff)
            .frame(width: size, height: size)
            .shadow(color: on ? color : .clear, radius: on ? 4 : 0)
            .animation(.easeOut(duration: 0.15), value: on)
    }
}

// MARK: - Pannelli

extension View {
    /// Pannello incassato (display, vaschette dei tasti).
    func recessed(cornerRadius: CGFloat = 20) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(LinearGradient(colors: [Theme.wellTop, Theme.wellBottom], startPoint: .top, endPoint: .bottom)
                    .shadow(.inner(color: .black.opacity(0.85), radius: 6, y: 2)))
        )
    }

    /// Telaio in rilievo (modulo in basso).
    func chassis(cornerRadius: CGFloat = 26) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x2A2430), Color(hex: 0x141117)], startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.14), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 16, y: -6)
        )
    }
}
