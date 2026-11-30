import Foundation
import AVFoundation

/// Buffer dei brani: scarica in anticipo il brano attuale e i 3 successivi
/// in una cartella temporanea, che si svuota da sola.
/// Così in galleria o senza campo la musica non si ferma.
actor TrackCache {
    static let shared = TrackCache()

    nonisolated let folder: URL
    private var downloads: [String: Task<URL?, Never>] = [:]

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        folder = caches.appendingPathComponent("Tracks", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Estensione del file salvato: i formati che iPhone non legge arrivano già convertiti in MP3.
    static func fileExtension(for song: Song) -> String {
        if SubsonicClient.transcodeBitRate(for: song) != nil { return "mp3" }
        let suffix = (song.suffix ?? "mp3").lowercased()
        let playable: Set<String> = ["mp3", "m4a", "aac", "flac", "wav", "aif", "aiff", "caf", "mp4"]
        if suffix == "alac" { return "m4a" }
        return playable.contains(suffix) ? suffix : "mp3"
    }

    nonisolated func fileURL(for song: Song) -> URL {
        folder.appendingPathComponent(Self.safeName(song.id)).appendingPathExtension(Self.fileExtension(for: song))
    }

    /// Il file del brano, se è già stato scaricato tutto.
    nonisolated func cachedURL(for song: Song) -> URL? {
        let url = fileURL(for: song)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Scarica il brano (se non c'è già) e restituisce il file.
    func ensure(_ song: Song, from remote: URL) async -> URL? {
        if let cached = cachedURL(for: song) { return cached }
        if let running = downloads[song.id] { return await running.value }

        let destination = fileURL(for: song)
        let task = Task<URL?, Never> {
            do {
                let (temporary, response) = try await URLSession.shared.download(from: remote)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    try? FileManager.default.removeItem(at: temporary)
                    return nil
                }
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: temporary, to: destination)
                return destination
            } catch {
                return nil
            }
        }
        downloads[song.id] = task
        let result = await task.value
        downloads[song.id] = nil
        return result
    }

    /// Spazio occupato dal buffer, in byte.
    func totalSize() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return files.reduce(Int64(0)) { sum, file in
            sum + Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    /// Svuota tutto il buffer.
    func clear() {
        trim(keeping: [])
    }

    /// Tiene solo i brani che servono (attuale, precedente, 3 successivi) e cancella il resto.
    func trim(keeping ids: Set<String>) {
        let keep = Set(ids.map(Self.safeName))
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files where !keep.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func safeName(_ id: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return String(id.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
    }
}

/// Risultato dell'analisi di un brano (fatta sul file intero, come i programmi da DJ).
struct TrackAnalysis: Sendable, Equatable {
    let songId: String
    /// Forma d'onda: 160 valori da 0 a 1 (volume medio di ogni pezzo del brano).
    let waveform: [Float]
    /// Posizione di ogni colpo, in secondi dall'inizio del brano.
    let beats: [Double]
    /// Forza della cassa su ogni colpo (0 = nessuna cassa lì, 1 = colpo pieno).
    let beatStrength: [Float]
    /// Il brano ha una cassa chiara? Se no, la copertina resta ferma.
    let hasBeat: Bool
    /// BPM trovato.
    let bpm: Double
    /// Intensità del suono, 10 valori al secondo, da 0 a 1.
    let energy: [Float]

    func energy(at time: Double) -> Double {
        guard !energy.isEmpty else { return 0.5 }
        let index = min(max(Int(time * 10), 0), energy.count - 1)
        return Double(energy[index])
    }

    /// Valore del battito in quell'istante: sale solo sui colpi di cassa veri,
    /// poi scende. Dove la cassa non c'è (intro, pause, brani senza batteria) resta a 0.
    func pulse(at time: Double) -> Double {
        guard hasBeat, !beats.isEmpty, bpm > 0, time >= beats[0] else { return 0 }
        // Ricerca binaria dell'ultimo colpo prima di "time"
        var low = 0
        var high = beats.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if beats[mid] <= time { low = mid } else { high = mid - 1 }
        }
        let dt = time - beats[low]
        guard dt < 60 / bpm * 1.6 else { return 0 }
        let strength = low < beatStrength.count ? Double(beatStrength[low]) : 0
        return exp(-dt * 7) * strength
    }
}

actor AnalysisStore {
    static let shared = AnalysisStore()
    private var memory: [String: TrackAnalysis] = [:]

    func analysis(for songId: String, file: URL) async -> TrackAnalysis? {
        if let cached = memory[songId] { return cached }
        let result = await Task.detached(priority: .utility) {
            await Self.analyze(songId: songId, file: file)
        }.value
        if let result {
            if memory.count > 20 { memory.removeAll() }
            memory[songId] = result
        }
        return result
    }

    // MARK: - Analisi

    /// Legge il file e restituisce l'audio in mono a circa 8 kHz.
    /// Si fa decodificare a iOS il formato originale (il modo più compatibile)
    /// e si riduce poi a mano: media dei canali e dei campioni.
    private static func decodeMono8k(file: URL) async -> [Float]? {
        let asset = AVURLAsset(url: file)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }

        var result: [Float] = []
        result.reserveCapacity(8_000 * 300)
        var accumulator: Float = 0
        var accumulated = 0
        var factor = 0
        var channels = 2

        while let buffer = output.copyNextSampleBuffer() {
            if factor == 0, let description = CMSampleBufferGetFormatDescription(buffer),
               let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
                channels = max(Int(asbd.mChannelsPerFrame), 1)
                factor = max(Int((asbd.mSampleRate / 8_000).rounded()), 1)
            }
            if factor == 0 { factor = 6 }
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / 4)
            let status = chunk.withUnsafeMutableBytes { raw in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else { continue }
            var i = 0
            while i + channels <= chunk.count {
                var mono: Float = 0
                for c in 0..<channels { mono += chunk[i + c] }
                accumulator += mono / Float(channels)
                accumulated += 1
                if accumulated == factor {
                    result.append(accumulator / Float(factor))
                    accumulator = 0
                    accumulated = 0
                }
                i += channels
            }
        }
        return result.isEmpty ? nil : result
    }

    private static func analyze(songId: String, file: URL) async -> TrackAnalysis? {
        guard let samples = await decodeMono8k(file: file) else { return nil }
        let hop = 80                       // 10 ms a 8 kHz → 100 valori al secondo
        let frames = samples.count / hop
        guard frames > 200 else { return nil }

        // Energia totale e dei bassi (passa-basso ~150 Hz) per ogni pezzetto da 10 ms
        let alpha = Float(1 - exp(-2 * Double.pi * 150 / 8_000))
        var lowpass: Float = 0
        var full = [Float](repeating: 0, count: frames)
        var bass = [Float](repeating: 0, count: frames)
        for f in 0..<frames {
            var sumFull: Float = 0
            var sumBass: Float = 0
            let start = f * hop
            for i in start..<(start + hop) {
                let x = samples[i]
                lowpass += alpha * (x - lowpass)
                sumFull += x * x
                sumBass += lowpass * lowpass
            }
            full[f] = sumFull / Float(hop)
            bass[f] = sumBass / Float(hop)
        }

        // "Forza degli attacchi": quanto sale l'energia da un pezzetto al successivo.
        // bassOnset guarda solo i bassi: è lì che si sente la cassa.
        var onset = [Float](repeating: 0, count: frames)
        var bassOnset = [Float](repeating: 0, count: frames)
        for f in 1..<frames {
            let b = log(bass[f] + 1e-7) - log(bass[f - 1] + 1e-7)
            let a = log(full[f] + 1e-7) - log(full[f - 1] + 1e-7)
            onset[f] = max(0, b) + 0.4 * max(0, a)
            bassOnset[f] = max(0, b)
        }
        let mean = onset.reduce(0, +) / Float(frames)
        let centered = onset.map { $0 - mean }

        // BPM: autocorrelazione tra 70 e 180 BPM, con preferenza intorno a 120
        let minLag = 33, maxLag = 86
        var correlation = [Float](repeating: 0, count: maxLag + 2)
        for lag in (minLag - 1)...(maxLag + 1) {
            var sum: Float = 0
            var i = 0
            while i + lag < frames {
                sum += centered[i] * centered[i + lag]
                i += 1
            }
            let bpm = 6_000 / Double(lag)
            let preference = exp(-0.5 * pow(log2(bpm / 120) / 0.9, 2))
            correlation[lag] = sum / Float(frames) * Float(preference)
        }
        var bestLag = minLag
        for lag in minLag...maxLag where correlation[lag] > correlation[bestLag] { bestLag = lag }
        let left = correlation[bestLag - 1], center = correlation[bestLag], right = correlation[bestLag + 1]
        let denominator = left - 2 * center + right
        let offset = abs(denominator) > 1e-9 ? 0.5 * (left - right) / denominator : 0
        let period = Double(bestLag) + Double(max(min(offset, 0.5), -0.5))
        let bpm = 6_000 / period

        // Fase: dove cadono i colpi sulla griglia
        var bestPhase = 0
        var bestScore: Float = -1
        for phase in 0..<bestLag {
            var score: Float = 0
            var position = Double(phase)
            while Int(position) < frames {
                score += onset[Int(position)]
                position += period
            }
            if score > bestScore { bestScore = score; bestPhase = phase }
        }

        // Colpi: si segue la griglia, aggiustando ogni colpo sull'attacco più vicino (±30 ms).
        // Per ogni colpo si misura anche quanto è forte la cassa in quel punto.
        var beats: [Double] = []
        var rawStrength: [Float] = []
        var predicted = Double(bestPhase)
        while Int(predicted) < frames {
            let p = Int(predicted)
            var bestFrame = p
            var bestValue: Float = 0
            for f in max(p - 3, 0)...min(p + 3, frames - 1) where onset[f] > bestValue {
                bestValue = onset[f]
                bestFrame = f
            }
            let beatFrame = bestValue > mean * 1.5 ? bestFrame : p
            var kick: Float = 0
            for f in max(beatFrame - 2, 0)...min(beatFrame + 2, frames - 1) {
                kick = max(kick, bassOnset[f] * bass[f].squareRoot())
            }
            beats.append(Double(beatFrame) / 100)
            rawStrength.append(kick)
            predicted = Double(beatFrame) + period
        }

        // Forza della cassa da 0 a 1 (rispetto ai colpi più forti del brano).
        let sortedKicks = rawStrength.sorted()
        let strongKick = max(sortedKicks[Int(Double(max(sortedKicks.count - 1, 0)) * 0.9)], 1e-9)
        let beatStrength = rawStrength.map { value -> Float in
            let normalized = min(value / strongKick, 1)
            return normalized < 0.35 ? 0 : normalized
        }
        // Il brano "ha la cassa" se almeno metà dei colpi della griglia cade su una cassa vera.
        let kicks = beatStrength.filter { $0 > 0 }.count
        let hasBeat = !beats.isEmpty && Double(kicks) / Double(beats.count) >= 0.5 && bpm >= 70

        // Intensità a 10 valori al secondo
        var energy: [Float] = []
        var cursor = 0
        while cursor < frames {
            let end = min(cursor + 10, frames)
            let avg = full[cursor..<end].reduce(0, +) / Float(end - cursor)
            energy.append(avg.squareRoot())
            cursor = end
        }
        let sortedEnergy = energy.sorted()
        let high = max(sortedEnergy[Int(Double(sortedEnergy.count - 1) * 0.95)], 1e-6)
        energy = energy.map { min($0 / high, 1) }

        // Forma d'onda: volume medio per pezzo, con contrasto per far vedere strofe, ritornelli, pause
        let bins = 160
        var wave = [Float](repeating: 0, count: bins)
        for b in 0..<bins {
            let start = b * frames / bins
            let end = max((b + 1) * frames / bins, start + 1)
            let slice = full[start..<min(end, frames)]
            wave[b] = (slice.reduce(0, +) / Float(max(slice.count, 1))).squareRoot()
        }
        let sortedWave = wave.sorted()
        let low = sortedWave[Int(Double(bins - 1) * 0.05)] * 0.6
        let top = max(sortedWave[Int(Double(bins - 1) * 0.97)], low + 1e-6)
        wave = wave.map { value in
            let normalized = min(max((value - low) / (top - low), 0), 1)
            return max(0.06, pow(normalized, 1.6))
        }

        return TrackAnalysis(songId: songId, waveform: wave, beats: beats, beatStrength: beatStrength,
                             hasBeat: hasBeat, bpm: bpm, energy: energy)
    }
}
