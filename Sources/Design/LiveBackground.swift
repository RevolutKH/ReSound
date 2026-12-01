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
///
/// Leggero: il processore calcola solo un colore per LED (una piccola immagine),
/// l'ingrandimento, le fessure fra i LED e le sfumature li fa la scheda grafica.
struct LiveBackground: View {
    var palette: AlbumPalette
    var bpm: Double
    var isPlaying: Bool
    /// Intensità della musica in questo istante (0…1).
    var energy: () -> Double = { 0.35 }

    @State private var clock = BackgroundClock()
    @State private var field = LEDField()
    /// Parte solo dopo che la tendina ha finito di salire: così l'apertura resta liscia.
    @State private var started = false
    @Environment(\.displayScale) private var displayScale
    @AppStorage(AppSettings.Keys.animations) private var animationsEnabled = true

    var body: some View {
        // Lento e morbido: segue solo l'interruttore "Animazioni" dell'app,
        // non "Riduci movimento" di iOS (che altrimenti lo fermava del tutto).
        let animate = started && isPlaying && animationsEnabled
        let colors = palette.colors.map { LEDField.rgb($0) }
        let grid = LEDGrid.cached(scale: displayScale)
        GeometryReader { geo in
            let columns = Int((geo.size.width / grid.pitch).rounded(.up))
            let rows = Int((geo.size.height / grid.pitch).rounded(.up))
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1.0 / 45, paused: !animate)) { timeline in
                    let _ = clock.advance(to: timeline.date.timeIntervalSinceReferenceDate,
                                          targetSpeed: max(bpm, 60) / 120 * (0.35 + 0.5 * clock.level),
                                          targetLevel: animate ? energy() : 0.35)
                    if let image = field.render(columns: columns, rows: rows, time: clock.phase,
                                                level: clock.level, colors: colors) {
                        Image(decorative: image, scale: 1)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: CGFloat(columns) * grid.pitch, height: CGFloat(rows) * grid.pitch)
                    }
                }
                // Fessure fra i LED: una piastrella ripetuta, disegnata una volta sola.
                Image(uiImage: grid.tile)
                    .resizable(resizingMode: .tile)
                    .frame(width: CGFloat(columns) * grid.pitch, height: CGFloat(rows) * grid.pitch)
                // In basso il pannello sfuma nel nero: i tasti restano leggibili.
                LinearGradient(stops: [
                    .init(color: LEDField.panel.opacity(0), location: 0.5),
                    .init(color: LEDField.panel.opacity(0.55), location: 0.75),
                    .init(color: LEDField.panel.opacity(0.92), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
        .background(LEDField.panel)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            started = true
        }
    }
}

/// Misure dei LED allineate ai pixel dello schermo, e la piastrella con la fessura.
struct LEDGrid {
    let pitch: CGFloat
    let tile: UIImage

    /// Creata una volta sola per ogni densità di schermo.
    @MainActor private static var cache: [CGFloat: LEDGrid] = [:]
    @MainActor static func cached(scale: CGFloat) -> LEDGrid {
        if let grid = cache[scale] { return grid }
        let grid = LEDGrid(scale: scale)
        cache[scale] = grid
        return grid
    }

    init(scale: CGFloat) {
        // Su iPhone a 3x: 13 pixel per LED (9 di luce + 4 di fessura).
        let pixelPitch: CGFloat = scale >= 3 ? 13 : 9
        let pixelSquare: CGFloat = scale >= 3 ? 9 : 6
        let s = max(scale, 1)
        pitch = pixelPitch / s
        let format = UIGraphicsImageRendererFormat()
        format.scale = s
        format.opaque = false
        let side = pixelPitch / s
        let square = pixelSquare / s
        let panel = UIColor(red: 13 / 255, green: 10 / 255, blue: 16 / 255, alpha: 1)
        tile = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            panel.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            context.cgContext.clear(CGRect(x: 0, y: 0, width: square, height: square))
        }
    }
}

/// Calcola il colore di ogni LED (uno per quadratino) in una piccola immagine.
/// Le onde sono somme di seni: i pezzi che dipendono solo dalla colonna o dalla riga
/// si calcolano una volta per colonna/riga, così per ogni LED restano poche moltiplicazioni.
final class LEDField {
    static let panel = Color(red: 13 / 255, green: 10 / 255, blue: 16 / 255)
    private static let off: (Float, Float, Float) = (28, 23, 32)

    private(set) var columns = 0
    private(set) var rows = 0
    private var buffer: [UInt8] = []
    private var radialSin: [Float] = []
    private var radialCos: [Float] = []
    private var rowSin: [Float] = []
    private var rowCos: [Float] = []
    private var colA: [Float] = []
    private var colS: [Float] = []
    private var colC: [Float] = []
    private var rowB: [Float] = []

    static func rgb(_ color: Color) -> (Float, Float, Float) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Float(r * 255), Float(g * 255), Float(b * 255))
    }

    /// Un'unità di "onda" ogni 9 LED circa.
    private let scale: Float = 1 / 9

    private func setup(columns cols: Int, rows rws: Int) {
        columns = cols
        rows = rws
        buffer = [UInt8](repeating: 255, count: cols * rws * 4)
        radialSin = []
        radialCos = []
        radialSin.reserveCapacity(cols * rws)
        radialCos.reserveCapacity(cols * rws)
        for row in 0..<rws {
            for column in 0..<cols {
                let dx = Float(column) * scale - 3, dy = Float(row) * scale - 5
                let r = (dx * dx + dy * dy).squareRoot() * 1.2
                radialSin.append(sinf(r))
                radialCos.append(cosf(r))
            }
        }
        rowSin = (0..<rws).map { sinf(Float($0) * scale * 0.7) }
        rowCos = (0..<rws).map { cosf(Float($0) * scale * 0.7) }
        colA = [Float](repeating: 0, count: cols)
        colS = [Float](repeating: 0, count: cols)
        colC = [Float](repeating: 0, count: cols)
        rowB = [Float](repeating: 0, count: rws)
    }

    func render(columns cols: Int, rows rws: Int, time: Double, level: Double,
                colors: [(Float, Float, Float)]) -> CGImage? {
        guard cols > 0, rws > 0, !colors.isEmpty else { return nil }
        if cols != columns || rws != rows { setup(columns: cols, rows: rws) }
        let t = Float(time * 0.7)
        let st = sinf(t), ct = cosf(t)
        for c in 0..<cols {
            let x = Float(c) * scale
            colA[c] = sinf(x * 1.3 + t)
            colS[c] = sinf(x * 0.7 + t * 0.6)
            colC[c] = cosf(x * 0.7 + t * 0.6)
        }
        for r in 0..<rws {
            rowB[r] = sinf(Float(r) * scale * 1.1 - t * 0.8)
        }
        let boost = Float(0.6 + 0.7 * level) * 1.3
        let palette = colors.count >= 4 ? Array(colors.prefix(4)) : colors + Array(repeating: colors[0], count: 4 - colors.count)
        let shift = t * 0.2
        let off = Self.off
        buffer.withUnsafeMutableBufferPointer { pixels in
            var cell = 0
            for row in 0..<rws {
                let b = rowB[row], rs = rowSin[row], rc = rowCos[row]
                for column in 0..<cols {
                    // sin(diagonale) = sin(a+b) = sin a cos b + cos a sin b
                    let diagonal = colS[column] * rc + colC[column] * rs
                    // sin(R - t) = sin R cos t - cos R sin t
                    let radial = radialSin[cell] * ct - radialCos[cell] * st
                    let n = colA[column] + b + diagonal + radial
                    let q = (n + 4) * 0.125
                    let v = min(q * q * (0.55 + 0.45 * q) * boost, 1)
                    var p = (n * 0.55 + shift).truncatingRemainder(dividingBy: 4)
                    if p < 0 { p += 4 }
                    let i = Int(p)
                    let f = p - Float(i)
                    let smooth = f * f * (3 - 2 * f)
                    let a0 = palette[i & 3], a1 = palette[(i + 1) & 3]
                    let index = cell * 4
                    pixels[index] = UInt8(min(off.0 + (a0.0 + (a1.0 - a0.0) * smooth - off.0) * v, 255))
                    pixels[index + 1] = UInt8(min(off.1 + (a0.1 + (a1.1 - a0.1) * smooth - off.1) * v, 255))
                    pixels[index + 2] = UInt8(min(off.2 + (a0.2 + (a1.2 - a0.2) * smooth - off.2) * v, 255))
                    cell += 1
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
