import SwiftUI

/// Schermata di prova: serve solo a verificare che la compilazione
/// e l'installazione funzionino. Verrà sostituita dal login.
struct RootView: View {
    @State private var glow = false

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "versione \(v) (\(b))"
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.35, green: 0.12, blue: 0.55),
                         Color(red: 0.05, green: 0.05, blue: 0.09)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "waveform")
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundStyle(.white)
                    .scaleEffect(glow ? 1.08 : 0.95)
                    .shadow(color: .purple.opacity(0.8), radius: glow ? 24 : 8)

                Text("Re:Sound")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text("Compilazione riuscita")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.7))

                Text(version)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                glow = true
            }
        }
    }
}
