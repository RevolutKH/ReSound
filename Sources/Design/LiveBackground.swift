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

/// Sfondo vivo: macchie di colore della copertina che si muovono e pulsano a tempo.
struct LiveBackground: View {
    var palette: AlbumPalette
    var bpm: Double
    var isPlaying: Bool
    /// Valore del battito in questo istante (0…1), letto a ogni fotogramma.
    var pulse: () -> Double = { 0 }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppSettings.Keys.animations) private var animationsEnabled = true

    var body: some View {
        let animate = isPlaying && !reduceMotion && animationsEnabled
        let energetic = bpm >= 115
        TimelineView(.animation(paused: !animate)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let speed = bpm / 120
            let beat = animate ? pulse() : 0
            let amp = energetic ? 0.12 : 0.05

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let m = motion(t: t, speed: speed)
                let pulse = CGFloat(1 + beat * amp)
                ZStack {
                    Theme.background
                    blob(palette.colors[safe: 0], size: w * 1.15, x: -w * 0.25 + m[0], y: -h * 0.05 + m[1], scale: pulse)
                    blob(palette.colors[safe: 1], size: w * 1.1, x: w * 0.55 + m[2], y: h * 0.18 + m[3], scale: 1)
                    blob(palette.colors[safe: 2], size: w, x: w * 0.05 + m[4], y: h * 0.45 + m[5], scale: pulse)
                    blob(palette.colors[safe: 3], size: w * 1.2, x: w * 0.6 + m[6], y: h * 0.62 + m[7], scale: 1)
                    LinearGradient(colors: [.clear, Theme.background.opacity(0.55), Theme.background],
                                   startPoint: .top, endPoint: .bottom)
                }
                .hueRotation(.degrees(animate ? sin(t / 9) * 14 : 0))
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

    /// Spostamenti lenti delle macchie (in punti).
    private func motion(t: Double, speed: Double) -> [CGFloat] {
        let values: [Double] = [
            sin(t * 0.70 * speed) * 40, cos(t * 0.50 * speed) * 34,
            cos(t * 0.45 * speed) * 46, sin(t * 0.60 * speed) * 40,
            sin(t * 0.38 * speed) * 46, cos(t * 0.42 * speed) * 40,
            cos(t * 0.33 * speed) * 40, sin(t * 0.35 * speed) * 46
        ]
        return values.map { CGFloat($0) }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
