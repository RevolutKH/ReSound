import SwiftUI
import QuartzCore

/// Il "battito": dato il tempo e i BPM, restituisce un valore che salta a 1 sul colpo
/// e scende piano fino al colpo successivo.
enum BeatClock {
    static func pulse(at time: TimeInterval, bpm: Double) -> Double {
        guard bpm > 0 else { return 0 }
        let beat = 60 / bpm
        let phase = time.truncatingRemainder(dividingBy: beat) / beat
        return exp(-phase * 5)
    }

    /// BPM da usare: quello del file se c'è, altrimenti un passo medio.
    static func effectiveBPM(_ bpm: Int?) -> Double {
        if let bpm, bpm > 30 { return Double(bpm) }
        return 96
    }
}

/// Orologio interno dello sfondo: avanza più o meno veloce, ma senza mai saltare.
/// La velocità cambia piano (qualche secondo), così il movimento resta sempre fluido.
final class BackgroundClock {
    private(set) var phase: Double = 0
    private(set) var speed: Double = 1
    private(set) var level: Double = 0.35
    private var last: Double?

    func advance(to time: Double, targetSpeed: Double, targetLevel: Double) {
        let dt = last.map { min(max(time - $0, 0), 0.1) } ?? 0
        last = time
        let blend = min(dt * 0.6, 1)
        speed += (targetSpeed - speed) * blend
        level += (targetLevel - level) * blend
        phase += dt * speed
    }
}

/// Sfondo vivo: macchie di colore della copertina che scorrono lente.
/// Si muovono più veloci nei brani veloci e intensi, più calme in quelli tranquilli. Mai a scatti.
struct LiveBackground: View {
    var palette: AlbumPalette
    var bpm: Double
    var isPlaying: Bool
    /// Intensità della musica in questo istante (0…1).
    var energy: () -> Double = { 0.35 }

    @State private var clock = BackgroundClock()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppSettings.Keys.animations) private var animationsEnabled = true

    var body: some View {
        let animate = isPlaying && !reduceMotion && animationsEnabled
        TimelineView(.animation(paused: !animate)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let targetLevel = animate ? energy() : 0.35
            let _ = clock.advance(to: time,
                                  targetSpeed: (bpm / 120) * (0.5 + clock.level),
                                  targetLevel: targetLevel)
            let t = clock.phase
            let level = clock.level

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let m = motion(t: t)
                let breathA = CGFloat(1 + 0.08 * sin(t * 0.9) + level * 0.1)
                let breathB = CGFloat(1 + 0.08 * cos(t * 0.7) + level * 0.1)
                ZStack {
                    Theme.background
                    blob(palette.colors[safe: 0], size: w * 1.15, x: -w * 0.25 + m[0], y: -h * 0.05 + m[1], scale: breathA)
                    blob(palette.colors[safe: 1], size: w * 1.1, x: w * 0.55 + m[2], y: h * 0.18 + m[3], scale: breathB)
                    blob(palette.colors[safe: 2], size: w, x: w * 0.05 + m[4], y: h * 0.45 + m[5], scale: breathB)
                    blob(palette.colors[safe: 3], size: w * 1.2, x: w * 0.6 + m[6], y: h * 0.62 + m[7], scale: breathA)
                    LinearGradient(colors: [.clear, Theme.background.opacity(0.35 - level * 0.15), Theme.background.opacity(0.9)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .hueRotation(.degrees(sin(t / 6) * 14))
                .drawingGroup()
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: palette)
        .accessibilityHidden(true)
    }

    private func blob(_ color: Color?, size: CGFloat, x: CGFloat, y: CGFloat, scale: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color ?? Theme.accent, (color ?? Theme.accent).opacity(0)],
                                 center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
            .scaleEffect(scale)
            .position(x: x + size / 2, y: y + size / 2)
    }

    /// Spostamenti delle macchie (in punti).
    private func motion(t: Double) -> [CGFloat] {
        let values: [Double] = [
            sin(t * 0.70) * 70, cos(t * 0.50) * 60,
            cos(t * 0.45) * 80, sin(t * 0.60) * 70,
            sin(t * 0.38) * 80, cos(t * 0.42) * 70,
            cos(t * 0.33) * 70, sin(t * 0.35) * 80
        ]
        return values.map { CGFloat($0) }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
