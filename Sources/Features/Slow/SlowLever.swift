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
            try? await Task.sleep(for: .seconds(0.35))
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
            // Rondella, dado esagonale e boccola filettata.
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0x1A181D), Color(hex: 0x1A181D), Color(hex: 0xE6E3EA), Color(hex: 0x8D8992), Color(hex: 0x4A4650)],
                                     center: .center, startRadius: 0, endRadius: size * 0.19))
                .frame(width: size * 0.38, height: size * 0.38)
                .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
            HexagonShape()
                .fill(AngularGradient(colors: [.white, Color(hex: 0x8D8992), Color(hex: 0x3A3740), Color(hex: 0xC9C5CD), .white, Color(hex: 0x5D5962), .white],
                                      center: .center, angle: .degrees(30)))
                .frame(width: size * 0.29, height: size * 0.29)
                .shadow(color: .black.opacity(0.6), radius: 3, y: 3)
            Circle()
                .fill(RadialGradient(stops: (0..<9).flatMap { i -> [Gradient.Stop] in
                    let f = CGFloat(i) / 9
                    return [.init(color: Color(hex: 0xE6E3EA), location: f), .init(color: Color(hex: 0x6F6B75), location: f + 0.06)]
                }, center: .center, startRadius: 0, endRadius: size * 0.08))
                .frame(width: size * 0.16, height: size * 0.16)
                .shadow(color: .black.opacity(0.6), radius: 2, y: 2)
            Circle()
                .fill(Color(hex: 0x050406))
                .frame(width: size * 0.075, height: size * 0.075)
            // La leva: un pezzo unico tornito che nasce al centro della boccola.
            LeverStick()
                .frame(width: size * 0.11, height: size * 0.48)
                .rotation3DEffect(.degrees(leverAngle), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.7)
                .offset(y: -size * 0.24)
            // Il tratto dentro il foro resta in ombra; l'orlo del foro le passa davanti.
            Circle()
                .fill(RadialGradient(colors: [.black.opacity(0.92), .black.opacity(0.55), .clear],
                                     center: .center, startRadius: 0, endRadius: size * 0.04))
                .frame(width: size * 0.08, height: size * 0.08)
            Circle()
                .strokeBorder(Color(hex: 0xE6E3EA).opacity(0.85), lineWidth: 1.2)
                .frame(width: size * 0.088, height: size * 0.088)
        }
        .frame(width: size, height: size)
    }
}

/// L'asta della leva: tonda, più sottile alla base e più larga in cima, punta arrotondata. Cromata.
private struct LeverStick: View {
    var body: some View {
        ZStack {
            RodShape()
                .fill(LinearGradient(stops: [
                    .init(color: Color(hex: 0x2B2930), location: 0),
                    .init(color: Color(hex: 0xD9D6DC), location: 0.13),
                    .init(color: .white, location: 0.22),
                    .init(color: Color(hex: 0x77737D), location: 0.38),
                    .init(color: Color(hex: 0x1C1A20), location: 0.5),
                    .init(color: Color(hex: 0x8F8B95), location: 0.64),
                    .init(color: Color(hex: 0xF4F2F6), location: 0.79),
                    .init(color: Color(hex: 0x4A4650), location: 1)
                ], startPoint: .leading, endPoint: .trailing))
            RodShape()
                .fill(LinearGradient(colors: [.clear, .clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom))
            GeometryReader { geo in
                Ellipse()
                    .fill(RadialGradient(colors: [.white.opacity(0.95), .white.opacity(0.2), .clear], center: .center, startRadius: 0, endRadius: geo.size.width * 0.3))
                    .frame(width: geo.size.width * 0.28, height: geo.size.width * 0.34)
                    .position(x: geo.size.width * 0.41, y: geo.size.width * 0.3)
            }
        }
        .shadow(color: .black.opacity(0.55), radius: 2.5, y: 3)
    }
}

/// Profilo dell'asta: base larga 30%, punta larga 50% e arrotondata (su un riquadro 40 × 100).
private struct RodShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: w * 0.35, y: h))
        path.addLine(to: CGPoint(x: w * 0.255, y: h * 0.13))
        path.addQuadCurve(to: CGPoint(x: w * 0.5, y: 0), control: CGPoint(x: w * 0.255, y: 0))
        path.addQuadCurve(to: CGPoint(x: w * 0.745, y: h * 0.13), control: CGPoint(x: w * 0.745, y: 0))
        path.addLine(to: CGPoint(x: w * 0.65, y: h))
        path.closeSubpath()
        return path
    }
}

private struct HexagonShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        for i in 0..<6 {
            let a = CGFloat(i) * .pi / 3
            let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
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
