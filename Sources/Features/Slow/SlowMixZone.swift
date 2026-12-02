import SwiftUI

/// La zona dei MIX in Home, che si può far scorrere a sinistra.
/// Sul bordo destro ci sono tre vitine: le tocchi (o scorri a sinistra) e al posto dei MIX
/// arriva una zona con lo sfondo a pixel della parte alta, con la leva al centro.
/// Se non alzi la leva resta lì; per richiuderla tocchi le viti o scorri a destra.
struct SlowMixZone<Content: View>: View {
    @Binding var revealed: Bool
    /// Cambia quando si esce dalla sala: la leva torna giù, pronta.
    var leverKey: Bool = false
    /// Leva alzata. Riceve l'altezza (sullo schermo) dove la Home si divide in due.
    let onEnter: (CGFloat) -> Void
    @ViewBuilder let content: () -> Content

    @State private var width: CGFloat = 390
    @State private var midY: CGFloat = 460

    var body: some View {
        content()
            .padding(.horizontal, 20)
            .frame(width: width)
            // La zona con la leva sta subito a destra, alta quanto i MIX.
            .overlay {
                leverPanel
                    .frame(width: width)
                    .offset(x: width)
            }
            .offset(x: revealed ? -width : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midY } action: { midY = $0 }
        .overlay(alignment: .trailing) { screws }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    let dx = value.translation.width
                    guard abs(dx) > abs(value.translation.height) * 1.5, abs(dx) > 60 else { return }
                    if dx < 0 && !revealed { setRevealed(true) }
                    if dx > 0 && revealed { setRevealed(false) }
                }
        )
        .animation(.spring(response: 0.95, dampingFraction: 0.88), value: revealed)
    }

    private func setRevealed(_ value: Bool) {
        Haptics.play(.swipe)
        revealed = value
    }

    /// Tre vitine sul bordo destro.
    private var screws: some View {
        Button {
            setRevealed(!revealed)
        } label: {
            VStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle()
                        .fill(RadialGradient(colors: [.white, Color(hex: 0xB9B5BD), Color(hex: 0x5D5962)],
                                             center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: 3))
                        .frame(width: 5, height: 5)
                        .shadow(color: .black.opacity(0.8), radius: 0.5, y: 1)
                }
            }
            .frame(width: 44, height: 80, alignment: .trailing)
            .padding(.trailing, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(revealed ? "Riporta i MIX" : "Scopri la leva della sala d'ascolto")
    }

    /// Zona con lo sfondo a pixel e la leva al centro.
    private var leverPanel: some View {
        ZStack {
            PixelField()
            VStack(spacing: 18) {
                SlowLever(isUp: false, size: 80) { onEnter(midY) }
                    .id(leverKey)
                Text("SALA D'ASCOLTO")
                    .font(.doto(10, black: true))
                    .tracking(3)
                    .foregroundStyle(Theme.ink.opacity(0.3))
            }
        }
    }
}

/// Fondo a pixel, come il pannello LED in alto: puntini caldi e un leggero bagliore al centro.
struct PixelField: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 4.5
            let dot = Path(ellipseIn: CGRect(x: 0, y: 0, width: 2.2, height: 2.2))
            var y: CGFloat = 1
            while y < size.height {
                var x: CGFloat = 1
                while x < size.width {
                    context.fill(dot.offsetBy(dx: x, dy: y), with: .color(Color(red: 0.84, green: 0.73, blue: 0.47).opacity(0.16)))
                    x += step
                }
                y += step
            }
        }
        .background(
            RadialGradient(colors: [Theme.accent.opacity(0.10), .clear], center: .center, startRadius: 0, endRadius: 200)
        )
        .allowsHitTesting(false)
    }
}
