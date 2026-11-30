import SwiftUI

/// Colori e stili comuni di Re:Sound.
enum Theme {
    static let background = Color(red: 0.055, green: 0.047, blue: 0.09)
    static let purple = Color(red: 0.36, green: 0.12, blue: 0.55)
    static let accent = Color(red: 0.922, green: 0.275, blue: 0.47)
    static let surface = Color.white.opacity(0.07)
    static let stroke = Color.white.opacity(0.10)
    static let textSecondary = Color.white.opacity(0.6)
    static let textTertiary = Color.white.opacity(0.38)

    static var backgroundGradient: LinearGradient {
        LinearGradient(colors: [purple, background],
                       startPoint: .topLeading,
                       endPoint: .bottomTrailing)
    }

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, purple],
                       startPoint: .leading,
                       endPoint: .trailing)
    }
}

/// Logo animato (onda sonora che "respira").
struct LogoMark: View {
    var size: CGFloat = 64
    @State private var pulse = false

    var body: some View {
        Image(systemName: "waveform")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.white)
            .scaleEffect(pulse ? 1.06 : 0.96)
            .shadow(color: Theme.accent.opacity(0.7), radius: pulse ? 22 : 8)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
    }
}
