import SwiftUI
import CoreMotion

/// Quanto è inclinato il telefono rispetto a come lo tieni di solito (−1…1 su ogni asse).
/// Serve ai riflessi su tasti e pannello LED: la luce scivola quando muovi il telefono.
///
/// Leggero: legge il giroscopio 30 volte al secondo solo con l'app aperta e l'opzione attiva,
/// e avvisa le viste solo quando il movimento è visibile. Non chiede permessi.
@MainActor
@Observable
final class TiltSensor {
    static let shared = TiltSensor()

    private(set) var x: Double = 0
    private(set) var y: Double = 0
    private(set) var isActive = false

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var restX: Double?
    @ObservationIgnored private var restY: Double = 0
    @ObservationIgnored private var smoothX: Double = 0
    @ObservationIgnored private var smoothY: Double = 0

    func update(enabled: Bool) {
        if enabled, !manager.isDeviceMotionActive, manager.isDeviceMotionAvailable {
            restX = nil
            manager.deviceMotionUpdateInterval = 1.0 / 30
            manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let gravity = motion?.gravity else { return }
                let gx = gravity.x, gy = gravity.y
                MainActor.assumeIsolated { self?.ingest(gx, gy) }
            }
            isActive = true
        } else if !enabled, manager.isDeviceMotionActive || isActive {
            manager.stopDeviceMotionUpdates()
            isActive = false
            x = 0
            y = 0
        }
    }

    private func ingest(_ gx: Double, _ gy: Double) {
        // La posizione "di riposo" si adatta piano: conta solo il movimento, non l'angolo a cui tieni il telefono.
        guard let rx = restX else {
            restX = gx
            restY = gy
            return
        }
        restX = rx + (gx - rx) * 0.015
        restY += (gy - restY) * 0.015
        let targetX = max(-1, min(1, (gx - rx) * 3.2))
        let targetY = max(-1, min(1, (gy - restY) * 3.2))
        smoothX += (targetX - smoothX) * 0.3
        smoothY += (targetY - smoothY) * 0.3
        // Si ridisegna solo se lo spostamento si vede.
        if abs(smoothX - x) > 0.012 || abs(smoothY - y) > 0.012 {
            x = smoothX
            y = smoothY
        }
    }
}

/// Riflesso morbido sulla faccia di un tasto: si sposta con l'inclinazione del telefono.
/// È una vista a parte, così quando il telefono si muove si ridisegna solo lei (non l'ombra del tasto).
struct KeySheen: View {
    var cornerRadius: CGFloat
    var strength: Double

    var body: some View {
        let tilt = TiltSensor.shared
        if tilt.isActive {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(RadialGradient(colors: [.white.opacity(strength), .white.opacity(0)],
                                     center: UnitPoint(x: 0.5 - tilt.x * 0.7, y: 0.12 - tilt.y * 0.6),
                                     startRadius: 0, endRadius: 46))
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
