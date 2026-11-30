import SwiftUI
import MediaPlayer
import AVFoundation
import Observation

/// Legge e imposta il volume del sistema (lo stesso dei tasti laterali).
/// iOS non permette di cambiarlo direttamente: si usa il cursore nascosto di MPVolumeView.
@MainActor
@Observable
final class VolumeController {
    private(set) var volume: Float = AVAudioSession.sharedInstance().outputVolume
    /// Aumenta quando il volume cambia dai tasti fisici dell'iPhone.
    private(set) var externalChanges = 0

    let volumeView = MPVolumeView(frame: CGRect(x: -100, y: -100, width: 2, height: 2))
    @ObservationIgnored private var observation: NSKeyValueObservation?
    @ObservationIgnored private var lastSetByApp: Date = .distantPast

    init() {
        volumeView.alpha = 0.01
        observation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { @Sendable [weak self] session, _ in
            let value = session.outputVolume
            Task { @MainActor in
                guard let self else { return }
                self.volume = value
                if Date().timeIntervalSince(self.lastSetByApp) > 0.4 {
                    self.externalChanges += 1
                }
            }
        }
    }

    func set(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        volume = clamped
        lastSetByApp = Date()
        guard let slider = volumeView.subviews.compactMap({ $0 as? UISlider }).first else { return }
        slider.setValue(clamped, animated: false)
        slider.sendActions(for: .valueChanged)
    }
}

/// Mette il cursore nascosto nella schermata. Finché è presente, iOS non mostra
/// la sua bolla del volume: la sostituisce la rotella di Re:Sound.
struct HiddenVolumeView: UIViewRepresentable {
    let controller: VolumeController

    func makeUIView(context: Context) -> UIView {
        let container = UIView(frame: .zero)
        container.isUserInteractionEnabled = false
        container.addSubview(controller.volumeView)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
