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
/// Sfondo del player: un pannello di piccoli LED quadrati (come un display a matrice).
/// Onde di luce con i colori della copertina ci scorrono sopra, più veloci nei brani veloci e intensi,
/// più lente in quelli tranquilli. Sempre fluide, mai a tempo col battito.
struct LiveBackground: View {
    var palette: AlbumPalette
    var bpm: Double
    var isPlaying: Bool
    /// Intensità della musica in questo istante (0…1).
    var energy: () -> Double = { 0.35 }

    @State private var clock = BackgroundClock()
    @State private var field = LEDField()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppSettings.Keys.animations) private var animationsEnabled = true

    var body: some View {
        // Lento e morbido: segue solo l'interruttore "Animazioni" dell'app,
        // non "Riduci movimento" di iOS (che altrimenti lo fermava del tutto).
        let animate = isPlaying && animationsEnabled
        let colors = palette.colors.map { LEDField.rgb($0) }
        TimelineView(.animation(minimumInterval: 1.0 / 40, paused: !animate)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let _ = clock.advance(to: time,
                                  targetSpeed: max(bpm, 60) / 120 * (0.35 + 0.5 * clock.level),
                                  targetLevel: animate ? energy() : 0.35)
            let phase = clock.phase
            let level = clock.level
            Canvas(opaque: true, rendersAsynchronously: true) { context, size in
                guard let image = field.render(size: size, time: phase, level: level, colors: colors) else { return }
                // I LED: un colore per quadratino, ingrandito senza sfumare.
                context.draw(Image(decorative: image, scale: 1).interpolation(.none),
                             in: CGRect(x: 0, y: 0, width: CGFloat(field.columns) * LEDField.pitch,
                                        height: CGFloat(field.rows) * LEDField.pitch))
                // Le fessure fra un LED e l'altro.
                let gap = LEDField.pitch - LEDField.square
                var gaps = Path()
                var x = LEDField.square
                while x < size.width {
                    gaps.addRect(CGRect(x: x, y: 0, width: gap, height: size.height))
                    x += LEDField.pitch
                }
                var y = LEDField.square
                while y < size.height {
                    gaps.addRect(CGRect(x: 0, y: y, width: size.width, height: gap))
                    y += LEDField.pitch
                }
                context.fill(gaps, with: .color(LEDField.panel))
                // In basso il pannello sfuma nel nero: i tasti restano leggibili.
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(stops: [
                        .init(color: LEDField.panel.opacity(0), location: 0.5),
                        .init(color: LEDField.panel.opacity(0.55), location: 0.75),
                        .init(color: LEDField.panel.opacity(0.92), location: 1)
                    ]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Calcola il colore di ogni LED (uno per quadratino) in una piccola immagine.
final class LEDField {
    /// Passo dei LED e lato del quadratino acceso (in punti).
    static let pitch: CGFloat = 4.5
    static let square: CGFloat = 3.2
    static let panel = Color(red: 13 / 255, green: 10 / 255, blue: 16 / 255)
    private static let off: (Float, Float, Float) = (28, 23, 32)

    private(set) var columns = 0
    private(set) var rows = 0
    private var buffer: [UInt8] = []

    static func rgb(_ color: Color) -> (Float, Float, Float) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Float(r * 255), Float(g * 255), Float(b * 255))
    }

    func render(size: CGSize, time: Double, level: Double, colors: [(Float, Float, Float)]) -> CGImage? {
        let cols = Int((size.width / Self.pitch).rounded(.up))
        let rws = Int((size.height / Self.pitch).rounded(.up))
        guard cols > 0, rws > 0, !colors.isEmpty else { return nil }
        if cols != columns || rws != rows {
            columns = cols
            rows = rws
            buffer = [UInt8](repeating: 255, count: cols * rws * 4)
        }
        let t = Float(time * 0.7)
        let boost = Float(0.6 + 0.7 * level)
        let palette = colors.count >= 4 ? Array(colors.prefix(4)) : colors + Array(repeating: colors[0], count: 4 - colors.count)
        // Un'unità di "onda" ogni 9 LED circa: onde più piccole, il movimento si vede meglio.
        let scale: Float = 1 / 9
        buffer.withUnsafeMutableBufferPointer { pixels in
            for row in 0..<rws {
                let y = Float(row) * scale
                let waveY = sinf(y * 1.1 - t * 0.8)
                for column in 0..<cols {
                    let x = Float(column) * scale
                    let dx = x - 3, dy = y - 5
                    let n = sinf(x * 1.3 + t) + waveY + sinf((x + y) * 0.7 + t * 0.6)
                        + sinf((dx * dx + dy * dy).squareRoot() * 1.2 - t)
                    // Più contrasto fra zone accese e spente, così le onde si leggono anche con colori simili.
                    var v = powf((n + 4) / 8, 2.3) * boost * 1.3
                    v = min(v * 1.15, 1)
                    // Colore: scorre lungo le 4 tinte della copertina.
                    var p = (n * 0.55 + t * 0.2).truncatingRemainder(dividingBy: 4)
                    if p < 0 { p += 4 }
                    let i = Int(p) % 4
                    let f = p - Float(Int(p))
                    let smooth = f * f * (3 - 2 * f)
                    let a = palette[i], b = palette[(i + 1) % 4]
                    let r = a.0 + (b.0 - a.0) * smooth
                    let g = a.1 + (b.1 - a.1) * smooth
                    let bl = a.2 + (b.2 - a.2) * smooth
                    let index = (row * cols + column) * 4
                    pixels[index] = UInt8(min(Self.off.0 + (r - Self.off.0) * v, 255))
                    pixels[index + 1] = UInt8(min(Self.off.1 + (g - Self.off.1) * v, 255))
                    pixels[index + 2] = UInt8(min(Self.off.2 + (bl - Self.off.2) * v, 255))
                }
            }
        }
        return buffer.withUnsafeMutableBytes { raw -> CGImage? in
            guard let context = CGContext(data: raw.baseAddress, width: cols, height: rws, bitsPerComponent: 8,
                                          bytesPerRow: cols * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            return context.makeImage()
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
