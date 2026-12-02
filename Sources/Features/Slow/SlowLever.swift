import CoreHaptics
import SwiftUI

/// La leva della sala d'ascolto: leva vintage in metallo su un tasto scuro,
/// con una striscia di LED a puntini che fa il giro. Su = SLOW (acceso), giù = HOME.
///
/// È dura come quelle vere: la trascini, la vibrazione cresce come una molla;
/// se molli prima del punto di scatto torna indietro, superato il punto scatta da sola.
struct SlowLever: View {
    /// true = leva su (SLOW), i LED sono accesi.
    let isUp: Bool
    var size: CGFloat = 80
    /// Chiamata quando la leva supera il punto di scatto.
    let onFlip: () -> Void

    @State private var progress: CGFloat = 0
    @State private var snapped = false
    @State private var lastTick = 0
    @State private var haptics = LeverHaptics()

    /// Distanza da trascinare per arrivare in fondo.
    private var travel: CGFloat { size * 0.9 }

    var body: some View {
        let shown = snapped ? 1 : progress
        // Angolo della leva: 150° = giù, 30° = su.
        let fromAngle: Double = isUp ? 30 : 150
        let toAngle: Double = isUp ? 150 : 30
        let angle = fromAngle + (toAngle - fromAngle) * Double(shown)
        let ledsOn = isUp != (shown > 0.5)

        LeverFace(size: size, ledsOn: ledsOn, leverAngle: angle)
            .contentShape(Rectangle().inset(by: -14))
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        guard !snapped else { return }
                        if progress == 0 { haptics.begin() }
                        // Su per alzare, giù per abbassare. La resistenza rende i primi millimetri duri.
                        let raw = (isUp ? value.translation.height : -value.translation.height) / travel
                        let clamped = min(max(raw, 0), 1)
                        progress = pow(clamped, 1.5)
                        haptics.update(progress: Double(progress))
                        let step = Int(progress * 8)
                        if step != lastTick {
                            lastTick = step
                            Haptics.play(.tick)
                        }
                        if progress >= 0.7 { snap() }
                    }
                    .onEnded { _ in
                        guard !snapped else { return }
                        haptics.end()
                        lastTick = 0
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { progress = 0 }
                        Haptics.play(.click)
                    }
            )
            .onChange(of: isUp) { _, _ in
                snapped = false
                progress = 0
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isUp ? "Leva su SLOW" : "Leva su HOME")
            .accessibilityHint(isUp ? "Abbassala per tornare alla Home" : "Alzala per entrare nella sala d'ascolto")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { snap() }
    }

    private func snap() {
        guard !snapped else { return }
        snapped = true
        haptics.end()
        Haptics.play(.heavy)
        withAnimation(.spring(response: 0.22, dampingFraction: 0.5)) { progress = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.3))
            onFlip()
        }
    }
}

/// Il disegno della leva (senza gesti): tasto scuro con spessore, LED a puntini, parte in metallo.
struct LeverFace: View {
    let size: CGFloat
    let ledsOn: Bool
    /// 30 = su, 150 = giù
    let leverAngle: Double

    var body: some View {
        let radius = size * 0.28
        let led = ledsOn ? Theme.accent : Theme.ledOff
        ZStack {
            // Fianco del tasto (lo spessore che si vede sotto).
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x141117), Color(hex: 0x050406)], startPoint: .top, endPoint: .bottom))
                .offset(y: size * 0.07)
                .shadow(color: .black.opacity(0.75), radius: size * 0.12, y: size * 0.07)
            // Faccia.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(RadialGradient(colors: [Color(hex: 0x38333F), Color(hex: 0x221E27), Color(hex: 0x17141B)],
                                     center: UnitPoint(x: 0.28, y: 0.18), startRadius: 0, endRadius: size * 0.95))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.18), .clear, .black.opacity(0.5)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                )
            // Striscia LED a puntini che fa il giro.
            RoundedRectangle(cornerRadius: radius * 0.72, style: .continuous)
                .strokeBorder(led, style: StrokeStyle(lineWidth: size * 0.032, lineCap: .round, dash: [0.1, size * 0.075]))
                .padding(size * 0.08)
                .shadow(color: ledsOn ? Theme.accent.opacity(0.9) : .clear, radius: size * 0.03)
                .shadow(color: ledsOn ? Theme.accent.opacity(0.5) : .clear, radius: size * 0.09)
                .animation(.easeOut(duration: 0.4), value: ledsOn)
            // Ombra della leva sulla faccia.
            Capsule()
                .fill(.black.opacity(0.5))
                .frame(width: size * 0.09, height: size * 0.36)
                .blur(radius: size * 0.02)
                .rotationEffect(.degrees(leverAngle < 90 ? 28 : -22))
                .offset(x: size * 0.09, y: leverAngle < 90 ? -size * 0.12 : size * 0.17)
            // Ghiera zigrinata, rosetta, foro.
            Circle()
                .fill(AngularGradient(colors: Array(repeating: [Color(hex: 0xB9B5BD), Color(hex: 0x5D5962)], count: 18).flatMap { $0 },
                                      center: .center))
                .frame(width: size * 0.34, height: size * 0.34)
                .shadow(color: .black.opacity(0.6), radius: 3, y: 3)
            Circle()
                .fill(RadialGradient(colors: [.white, Color(hex: 0xB9B5BD), Color(hex: 0x5D5962)],
                                     center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: size * 0.16))
                .frame(width: size * 0.26, height: size * 0.26)
            Circle()
                .fill(Color(hex: 0x050406))
                .frame(width: size * 0.085, height: size * 0.085)
            // La leva: asta conica e pallino, inclinata in 3D attorno al foro.
            LeverStick(size: size)
                .frame(width: size * 0.16, height: size * 0.4)
                .rotation3DEffect(.degrees(leverAngle), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.7)
                .offset(y: -size * 0.2)
        }
        .frame(width: size, height: size)
    }
}

private struct LeverStick: View {
    let size: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            // Asta: più larga alla base.
            ConeShape()
                .fill(LinearGradient(colors: [Color(hex: 0x5D5962), .white, Color(hex: 0xB9B5BD)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: size * 0.07)
                .padding(.top, size * 0.07)
            Circle()
                .fill(RadialGradient(colors: [.white, Color(hex: 0xB9B5BD), Color(hex: 0x5D5962)],
                                     center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: size * 0.09))
                .frame(width: size * 0.15, height: size * 0.15)
                .shadow(color: .black.opacity(0.5), radius: 2, y: 2)
        }
    }
}

private struct ConeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.width * 0.22, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.width * 0.78, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Vibrazione continua della leva: cresce mentre la trascini, come una molla che si carica.
@MainActor
final class LeverHaptics {
    private var engine: CHHapticEngine?
    private var player: CHHapticAdvancedPatternPlayer?

    func begin() {
        guard AppSettings.hapticLevel != .off, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            if engine == nil {
                let created = try CHHapticEngine()
                created.isAutoShutdownEnabled = true
                engine = created
            }
            try engine?.start()
            let event = CHHapticEvent(eventType: .hapticContinuous,
                                      parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                                                   CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.35)],
                                      relativeTime: 0, duration: 30)
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            player = try engine?.makeAdvancedPlayer(with: pattern)
            try player?.start(atTime: CHHapticTimeImmediate)
            update(progress: 0)
        } catch {
            player = nil
        }
    }

    func update(progress: Double) {
        let scale = Float(AppSettings.hapticLevel.scale)
        let value = Float(0.06 + 0.6 * progress) * scale
        let parameter = CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: value, relativeTime: 0)
        try? player?.sendParameters([parameter], atTime: CHHapticTimeImmediate)
    }

    func end() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }
}
