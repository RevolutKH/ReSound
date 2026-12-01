import Accelerate
import AVFoundation
import MediaToolbox
import os

// MARK: - Impostazioni (condivise col filtro audio)

/// Equalizzatore a 6 bande. Le regolazioni si leggono dal "filtro" che lavora dentro il lettore
/// mentre suona, quindi sono protette da un lucchetto.
final class EqualizerSettings: @unchecked Sendable {
    static let shared = EqualizerSettings()

    static let frequencies: [Double] = [60, 230, 910, 3600, 8000, 14000]
    static let labels = ["60", "230", "910", "3.6K", "8K", "14K"]
    static let range: ClosedRange<Float> = -12...12

    struct Preset: Identifiable, Hashable {
        let id: String
        let name: String
        let gains: [Float]
    }

    static let presets: [Preset] = [
        Preset(id: "flat", name: "PIATTO", gains: [0, 0, 0, 0, 0, 0]),
        Preset(id: "bass", name: "BASSI", gains: [6, 4, 0, -1, 0, 1]),
        Preset(id: "voice", name: "VOCE", gains: [-3, -1, 2, 4, 2, 0]),
        Preset(id: "treble", name: "ALTI", gains: [0, 0, 0, 1, 4, 6]),
        Preset(id: "loud", name: "LOUD", gains: [5, 2, -1, 0, 3, 5])
    ]

    struct State {
        var enabled: Bool
        var gains: [Float]
        var version: Int
    }

    private enum Keys {
        static let enabled = "eq.enabled"
        static let gains = "eq.gains"
    }

    private let state: OSAllocatedUnfairLock<State>

    private init() {
        let defaults = UserDefaults.standard
        let saved = (defaults.array(forKey: Keys.gains) as? [Double])?.map { Float($0) }
        let gains = saved?.count == Self.frequencies.count ? saved! : Array(repeating: 0, count: Self.frequencies.count)
        state = OSAllocatedUnfairLock(initialState: State(enabled: defaults.bool(forKey: Keys.enabled),
                                                          gains: gains, version: 1))
    }

    func snapshot() -> State {
        state.withLock { $0 }
    }

    func setEnabled(_ enabled: Bool) {
        state.withLock {
            $0.enabled = enabled
            $0.version += 1
        }
        UserDefaults.standard.set(enabled, forKey: Keys.enabled)
    }

    func setGains(_ gains: [Float]) {
        let clamped = gains.map { min(max($0, Self.range.lowerBound), Self.range.upperBound) }
        state.withLock {
            $0.gains = clamped
            $0.version += 1
        }
        UserDefaults.standard.set(clamped.map { Double($0) }, forKey: Keys.gains)
    }
}

// MARK: - Aggancio al lettore

/// Mette il filtro dell'equalizzatore su un brano (file nel buffer o streaming).
/// Il filtro resta sempre agganciato: acceso o spento si decide in tempo reale.
enum Equalizer {
    static func attach(to item: AVPlayerItem) {
        Task {
            guard let tracks = try? await item.asset.loadTracks(withMediaType: .audio),
                  let track = tracks.first,
                  let tap = makeTap() else { return }
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [parameters]
            let box = AudioMixBox(mix: mix)
            await MainActor.run { item.audioMix = box.mix }
        }
    }

    private static func makeTap() -> MTAudioProcessingTap? {
        let context = EQTapContext()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(context).toOpaque(),
            init: tapInit,
            finalize: tapFinalize,
            prepare: tapPrepare,
            unprepare: tapUnprepare,
            process: tapProcess)
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                                kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr else {
            Unmanaged.passUnretained(context).release()
            return nil
        }
        return tap
    }
}

/// Il mix si prepara fuori dal filo principale e si consegna al lettore su quello principale.
private struct AudioMixBox: @unchecked Sendable {
    let mix: AVAudioMix
}

// MARK: - Il filtro (lavora mentre l'audio suona)

private let tapInit: MTAudioProcessingTapInitCallback = { _, clientInfo, storageOut in
    storageOut.pointee = clientInfo
}

private let tapFinalize: MTAudioProcessingTapFinalizeCallback = { tap in
    Unmanaged<EQTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
}

private let tapPrepare: MTAudioProcessingTapPrepareCallback = { tap, _, format in
    let context = Unmanaged<EQTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    context.prepare(format.pointee)
}

private let tapUnprepare: MTAudioProcessingTapUnprepareCallback = { _ in }

private let tapProcess: MTAudioProcessingTapProcessCallback = { tap, frames, _, bufferList, framesOut, flagsOut in
    let status = MTAudioProcessingTapGetSourceAudio(tap, frames, bufferList, flagsOut, nil, framesOut)
    guard status == noErr else { return }
    let context = Unmanaged<EQTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    context.process(bufferList, frames: Int(framesOut.pointee))
}

/// Stato di un filtro: 6 filtri "biquad" in fila (uno per banda), una memoria per canale.
final class EQTapContext {
    private var sampleRate: Double = 44_100
    private var channels = 2
    private var interleaved = false
    private var isFloat = false
    private var version = 0
    private var setup: vDSP_biquad_Setup?
    private var delays: [UnsafeMutablePointer<Float>] = []
    private var preamp: Float = 1

    func prepare(_ format: AudioStreamBasicDescription) {
        sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 44_100
        channels = max(Int(format.mChannelsPerFrame), 1)
        isFloat = (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && format.mBitsPerChannel == 32
        interleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0 && channels > 1
        version = 0
    }

    func process(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        let settings = EqualizerSettings.shared.snapshot()
        guard settings.enabled, isFloat, frames > 0 else { return }
        if settings.version != version {
            rebuild(gains: settings.gains)
            version = settings.version
        }
        guard let setup else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        var gain = preamp
        if interleaved {
            guard let data = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
            for channel in 0..<min(channels, delays.count) {
                vDSP_biquad(setup, delays[channel], data + channel, vDSP_Stride(channels),
                            data + channel, vDSP_Stride(channels), vDSP_Length(frames))
            }
            vDSP_vsmul(data, 1, &gain, data, 1, vDSP_Length(frames * channels))
        } else {
            for (index, buffer) in buffers.enumerated() where index < delays.count {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                vDSP_biquad(setup, delays[index], data, 1, data, 1, vDSP_Length(frames))
                vDSP_vsmul(data, 1, &gain, data, 1, vDSP_Length(frames))
            }
        }
    }

    /// Ricalcola i filtri (formule classiche "Audio EQ Cookbook").
    private func rebuild(gains: [Float]) {
        if let setup { vDSP_biquad_DestroySetup(setup) }
        var coefficients: [Double] = []
        let frequencies = EqualizerSettings.frequencies
        for (index, frequency) in frequencies.enumerated() {
            let gain = Double(index < gains.count ? gains[index] : 0)
            let f = min(frequency, sampleRate * 0.45)
            let a = pow(10, gain / 40)
            let w0 = 2 * Double.pi * f / sampleRate
            let cosW = cos(w0), sinW = sin(w0)
            var b0, b1, b2, a0, a1, a2: Double
            if index == 0 {
                // Bassi: "mensola" sotto
                let alpha = sinW / 2 * sqrt(2)
                let s = 2 * sqrt(a) * alpha
                b0 = a * ((a + 1) - (a - 1) * cosW + s)
                b1 = 2 * a * ((a - 1) - (a + 1) * cosW)
                b2 = a * ((a + 1) - (a - 1) * cosW - s)
                a0 = (a + 1) + (a - 1) * cosW + s
                a1 = -2 * ((a - 1) + (a + 1) * cosW)
                a2 = (a + 1) + (a - 1) * cosW - s
            } else if index == frequencies.count - 1 {
                // Alti: "mensola" sopra
                let alpha = sinW / 2 * sqrt(2)
                let s = 2 * sqrt(a) * alpha
                b0 = a * ((a + 1) + (a - 1) * cosW + s)
                b1 = -2 * a * ((a - 1) + (a + 1) * cosW)
                b2 = a * ((a + 1) + (a - 1) * cosW - s)
                a0 = (a + 1) - (a - 1) * cosW + s
                a1 = 2 * ((a - 1) - (a + 1) * cosW)
                a2 = (a + 1) - (a - 1) * cosW - s
            } else {
                // Bande centrali: "campana"
                let alpha = sinW / (2 * 1.0)
                b0 = 1 + alpha * a
                b1 = -2 * cosW
                b2 = 1 - alpha * a
                a0 = 1 + alpha / a
                a1 = -2 * cosW
                a2 = 1 - alpha / a
            }
            coefficients += [b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0]
        }
        let sections = frequencies.count
        setup = vDSP_biquad_CreateSetup(coefficients, vDSP_Length(sections))

        let needed = max(channels, 2)
        if delays.count != needed {
            delays.forEach { $0.deallocate() }
            delays = (0..<needed).map { _ in
                let pointer = UnsafeMutablePointer<Float>.allocate(capacity: 2 * sections + 2)
                pointer.initialize(repeating: 0, count: 2 * sections + 2)
                return pointer
            }
        }
        // Abbassa un po' il volume generale quando si alzano le bande, così non distorce.
        let boost = max(gains.max() ?? 0, 0)
        preamp = pow(10, -boost * 0.6 / 20)
    }

    deinit {
        if let setup { vDSP_biquad_DestroySetup(setup) }
        delays.forEach { $0.deallocate() }
    }
}
