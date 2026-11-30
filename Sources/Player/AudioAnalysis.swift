import Foundation
import AVFoundation
import MediaToolbox
import QuartzCore
import os

/// L'"orecchio" dell'app: ascolta l'audio mentre suona e riconosce i colpi
/// (cassa, rullante), il BPM e quanto è "pieno" il suono.
/// Lavora sul thread audio: tutto lo stato è protetto da un lucchetto leggero.
final class AudioAnalysis: @unchecked Sendable {
    struct Snapshot {
        let level: Float
        let lastBeat: CFTimeInterval
        let previousBeat: CFTimeInterval
        let bpm: Double
        let lastProcess: CFTimeInterval
    }

    private struct State {
        var sampleRate: Double = 44_100
        var isFloat = true
        var latency: Double = 0.1
        var level: Float = 0
        var lowpass: Float = 0
        var history: [Float] = []
        var intervals: [Double] = []
        var lastBeat: CFTimeInterval = 0
        var previousBeat: CFTimeInterval = 0
        var bpm: Double = 0
        var lastProcess: CFTimeInterval = 0
    }

    private let lock = OSAllocatedUnfairLock(initialState: State())

    /// Da chiamare quando cambia brano: si ricomincia ad ascoltare da zero.
    func reset() {
        let latency = Self.outputLatency()
        lock.withLock { state in
            let rate = state.sampleRate
            let isFloat = state.isFloat
            state = State()
            state.sampleRate = rate
            state.isFloat = isFloat
            state.latency = latency
        }
    }

    func snapshot() -> Snapshot {
        lock.withLock { s in
            Snapshot(level: s.level, lastBeat: s.lastBeat, previousBeat: s.previousBeat,
                     bpm: s.bpm, lastProcess: s.lastProcess)
        }
    }

    func configure(format: AudioStreamBasicDescription) {
        lock.withLock { s in
            s.sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 44_100
            s.isFloat = (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        }
    }

    var acceptsFloat: Bool { lock.withLock { $0.isFloat } }

    /// Analizza un pezzo di audio (chiamata dal thread audio).
    func process(samples: UnsafePointer<Float>, count: Int, stride: Int) {
        guard count > 0 else { return }
        let now = CACurrentMediaTime()
        lock.withLock { s in
            // Filtro passa-basso a ~150 Hz: isola cassa e basso, dove si sente il battito.
            let alpha = Float(1 - exp(-2 * Double.pi * 150 / s.sampleRate))
            var sumAll: Float = 0
            var sumBass: Float = 0
            var lp = s.lowpass
            var i = 0
            while i < count {
                let x = samples[i * stride]
                sumAll += x * x
                lp += alpha * (x - lp)
                sumBass += lp * lp
                i += 1
            }
            s.lowpass = lp

            let rms = (sumAll / Float(count)).squareRoot()
            s.level = s.level * 0.8 + min(rms * 2.5, 1) * 0.2

            let bass = sumBass / Float(count)
            let average = s.history.isEmpty ? bass : s.history.reduce(0, +) / Float(s.history.count)
            s.history.append(bass)
            if s.history.count > 43 { s.history.removeFirst() }

            // Il colpo si sente un po' dopo che lo analizziamo: si sposta avanti della latenza.
            let beatTime = now + s.latency
            if s.history.count > 10, bass > average * 1.45, bass > 1e-5, beatTime - s.lastBeat > 0.28 {
                if s.lastBeat > 0 {
                    let interval = beatTime - s.lastBeat
                    if interval < 2 {
                        s.intervals.append(interval)
                        if s.intervals.count > 16 { s.intervals.removeFirst() }
                    }
                }
                s.previousBeat = s.lastBeat
                s.lastBeat = beatTime
                if s.intervals.count >= 6 {
                    let sorted = s.intervals.sorted()
                    var bpm = 60 / sorted[sorted.count / 2]
                    while bpm < 70 { bpm *= 2 }
                    while bpm > 180 { bpm /= 2 }
                    s.bpm = bpm
                }
            }
            s.lastProcess = now
        }
    }

    private static func outputLatency() -> Double {
        let session = AVAudioSession.sharedInstance()
        return session.outputLatency + session.ioBufferDuration
    }
}

/// Collega l'"orecchio" a un brano in riproduzione (MTAudioProcessingTap).
enum AudioTap {
    static func audioMix(for asset: AVAsset, analysis: AudioAnalysis) async -> AVAudioMix? {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }

        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: UnsafeMutableRawPointer(Unmanaged.passRetained(analysis).toOpaque()),
            init: tapInit,
            finalize: tapFinalize,
            prepare: tapPrepare,
            unprepare: nil,
            process: tapProcess)

        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                                kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr, let tap else { return nil }

        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }
}

private let tapInit: MTAudioProcessingTapInitCallback = { _, clientInfo, storageOut in
    storageOut.pointee = clientInfo
}

private let tapFinalize: MTAudioProcessingTapFinalizeCallback = { tap in
    Unmanaged<AudioAnalysis>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
}

private let tapPrepare: MTAudioProcessingTapPrepareCallback = { tap, _, format in
    let analysis = Unmanaged<AudioAnalysis>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    analysis.configure(format: format.pointee)
}

private let tapProcess: MTAudioProcessingTapProcessCallback = { tap, numberFrames, _, bufferList, numberFramesOut, flagsOut in
    let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferList, flagsOut, nil, numberFramesOut)
    guard status == noErr else { return }
    let analysis = Unmanaged<AudioAnalysis>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    guard analysis.acceptsFloat else { return }
    let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
    guard let first = buffers.first, let data = first.mData else { return }
    let channels = max(Int(first.mNumberChannels), 1)
    let frames = Int(numberFramesOut.pointee)
    analysis.process(samples: data.assumingMemoryBound(to: Float.self), count: frames, stride: channels)
}
