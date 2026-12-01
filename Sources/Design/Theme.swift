import SwiftUI
import UIKit

/// Colori e stili comuni di Re:Sound («Hardware vivo»).
enum Theme {
    // Telaio
    static let background = Color(hex: 0x120D14)
    static let chassisTop = Color(hex: 0x2D2935)
    static let chassisBottom = Color(hex: 0x1B1920)
    static let keyEdge = Color(hex: 0x08070A)
    static let wellTop = Color(hex: 0x0B080D)
    static let wellBottom = Color(hex: 0x16111A)

    // Colori
    static let ink = Color(hex: 0xF4EEF8)
    static let accent = Color(hex: 0xFF7A3D)
    static let purple = Color(hex: 0x7B2CBF)
    static let ledOff = Color(hex: 0x3A3340)
    // Linguaggio dei LED (uguale al logo):
    // rosso = in onda / sta suonando adesso · arancio = in coda, scelte e interruttori · verde = ascoltato, fatto, in uso.
    static let ledGreen = Color(hex: 0x4ADE80)
    static let ledRed = Color(hex: 0xFF3B3B)
    static let surface = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.10)
    static let textSecondary = Color(hex: 0xF4EEF8).opacity(0.62)
    static let textTertiary = Color(hex: 0xF4EEF8).opacity(0.40)

    static var backgroundGradient: LinearGradient {
        LinearGradient(colors: [Color(hex: 0x2A1A2E), background], startPoint: .top, endPoint: .bottom)
    }

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [Color(hex: 0xFF9A4D), Color(hex: 0xFF3D6E)], startPoint: .top, endPoint: .bottom)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - Font a puntini (Doto, licenza OFL)

extension Font {
    /// Il font unico dell'app. black = versione più spessa per titoli e numeri.
    static func doto(_ size: CGFloat, black: Bool = false) -> Font {
        .custom(black ? "Doto-Black" : "Doto-Bold", size: size)
    }
}

extension UIFont {
    static func doto(_ size: CGFloat, black: Bool = false) -> UIFont {
        UIFont(name: black ? "Doto-Black" : "Doto-Bold", size: size)
            ?? .systemFont(ofSize: size, weight: black ? .black : .bold)
    }
}

/// Applica il font a puntini anche ai pezzi di interfaccia disegnati da iOS
/// (titoli di navigazione, campo di ricerca, selettori).
enum AppearanceSetup {
    static func apply() {
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.largeTitleTextAttributes = [.font: UIFont.doto(32, black: true), .foregroundColor: UIColor(Theme.ink)]
        nav.titleTextAttributes = [.font: UIFont.doto(17, black: true), .foregroundColor: UIColor(Theme.ink)]
        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithDefaultBackground()
        scrolled.largeTitleTextAttributes = nav.largeTitleTextAttributes
        scrolled.titleTextAttributes = nav.titleTextAttributes
        UINavigationBar.appearance().standardAppearance = scrolled
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = scrolled

        let barButton = [NSAttributedString.Key.font: UIFont.doto(16, black: true)]
        UIBarButtonItem.appearance().setTitleTextAttributes(barButton, for: .normal)

        UITextField.appearance(whenContainedInInstancesOf: [UISearchBar.self]).font = .doto(16)

        UISegmentedControl.appearance().setTitleTextAttributes([.font: UIFont.doto(13, black: true)], for: .normal)
    }
}

/// Logo animato (onda sonora che "respira").
/// Il logo: i due punti di Re:Sound, due LED quadrati (verde sopra, arancio sotto).
struct LogoMark: View {
    var size: CGFloat = 64
    var breathing = true
    @State private var glow = false

    var body: some View {
        let side = size * 0.42
        VStack(spacing: size * 0.1) {
            led(Theme.ledGreen, side: side)
            led(Theme.accent, side: side)
        }
        .frame(width: size, height: size)
        .onAppear {
            guard breathing else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { glow = true }
        }
        .accessibilityLabel("Re:Sound")
    }

    private func led(_ color: Color, side: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
            .fill(color)
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: side * 0.08, style: .continuous)
                    .fill(.white.opacity(0.5))
                    .frame(width: side * 0.72, height: side * 0.16)
                    .padding(.top, side * 0.1)
            }
            .frame(width: side, height: side)
            .shadow(color: color.opacity(glow ? 0.9 : 0.55), radius: glow ? side * 0.45 : side * 0.25)
    }
}

/// Scritta "RE:SOUND" con i due punti fatti dai LED del logo.
struct Wordmark: View {
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: size * 0.18) {
            Text("RE").font(.doto(size, black: true))
            VStack(spacing: size * 0.16) {
                dot(Theme.ledGreen)
                dot(Theme.accent)
            }
            Text("SOUND").font(.doto(size, black: true))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Re:Sound")
    }

    private func dot(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: size * 0.06)
            .fill(color)
            .frame(width: size * 0.24, height: size * 0.24)
            .shadow(color: color, radius: size * 0.15)
    }
}
