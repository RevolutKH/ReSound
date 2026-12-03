import SwiftUI
import QuartzCore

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

/// Sfondo del player: un pannello di piccoli LED quadrati (come un display a matrice).
/// Onde di luce con i colori della copertina ci scorrono sopra, più veloci nei brani veloci e intensi,
/// più lente in quelli tranquilli. Sempre fluide, mai a tempo col battito.
///
/// Lo disegna tutto la scheda grafica (shader `ledField`): il processore passa solo
/// il tempo, l'intensità e i quattro colori. Così resta liscio anche mentre il resto si muove.
struct LiveBackground: View {
    var palette: AlbumPalette
    var bpm: Double
    var isPlaying: Bool
    /// Intensità della musica in questo istante (0…1).
    var energy: () -> Double = { 0.35 }

    @State private var clock = BackgroundClock()
    /// Parte solo dopo che il player ha finito di aprirsi: così l'apertura resta liscia.
    @State private var started = false
    @Environment(\.displayScale) private var displayScale
    @AppStorage(AppSettings.Keys.animations) private var animationsEnabled = true
    @Environment(\.roomCovers) private var covered

    var body: some View {
        // Lento e morbido: segue solo l'interruttore "Animazioni" dell'app,
        // non "Riduci movimento" di iOS (che altrimenti lo fermava del tutto).
        let animate = started && isPlaying && animationsEnabled && !covered
        let colors = LEDField.four(palette.colors)
        let grid = LEDField.Grid(scale: displayScale)
        GeometryReader { geo in
            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !animate)) { timeline in
                    let _ = clock.advance(to: timeline.date.timeIntervalSinceReferenceDate,
                                          targetSpeed: max(bpm, 60) / 120 * (0.35 + 0.5 * clock.level),
                                          targetLevel: animate ? energy() : 0.35)
                    LEDPanel(grid: grid, phase: clock.phase, level: clock.level, colors: colors, size: geo.size)
                }
                // In basso il pannello sfuma nel nero: i tasti restano leggibili.
                LinearGradient(stops: [
                    .init(color: LEDField.panel.opacity(0), location: 0.5),
                    .init(color: LEDField.panel.opacity(0.55), location: 0.75),
                    .init(color: LEDField.panel.opacity(0.92), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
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

/// Il rettangolo colorato dallo shader. È una vista a parte: legge l'inclinazione del telefono,
/// così quando cambia si ridisegna solo lui.
private struct LEDPanel: View {
    let grid: LEDField.Grid
    let phase: Double
    let level: Double
    let colors: [Color]
    let size: CGSize

    var body: some View {
        let tilt = TiltSensor.shared
        Rectangle()
            .fill(LEDField.panel)
            .colorEffect(ShaderLibrary.ledField(
                .float(grid.scale), .float(grid.pitch), .float(grid.square),
                .float(phase), .float(level),
                .color(colors[0]), .color(colors[1]), .color(colors[2]), .color(colors[3]),
                .float2(size), .float2(tilt.x, tilt.y), .float(tilt.isActive ? 1 : 0)))
    }
}

/// Costanti del pannello LED.
enum LEDField {
    static let panel = Color(red: 13 / 255, green: 10 / 255, blue: 16 / 255)

    /// Misure dei LED in pixel reali dello schermo.
    /// Su iPhone a 3x: 13 pixel per LED (9 di luce + 4 di fessura).
    struct Grid {
        let scale: Double
        let pitch: Double
        let square: Double

        init(scale displayScale: CGFloat) {
            scale = max(Double(displayScale), 1)
            pitch = scale >= 3 ? 13 : 9
            square = scale >= 3 ? 9 : 6
        }
    }

    /// Sempre quattro colori: se la copertina ne ha meno, si ripete il primo.
    static func four(_ colors: [Color]) -> [Color] {
        guard let first = colors.first else { return [Theme.accent, Theme.accent, Theme.accent, Theme.accent] }
        return Array((colors + Array(repeating: first, count: 4)).prefix(4))
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
