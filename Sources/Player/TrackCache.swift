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

/// Forma d'onda del brano, calcolata dal file scaricato (120 barrette, da 0 a 1).
actor WaveformStore {
    static let shared = WaveformStore()
    private var memory: [String: [Float]] = [:]

    func waveform(for songId: String, file: URL, bins: Int = 120) async -> [Float]? {
        if let cached = memory[songId] { return cached }
        let result = await Task.detached(priority: .utility) {
            Self.compute(file: file, bins: bins)
        }.value
        if let result {
            if memory.count > 30 { memory.removeAll() }
            memory[songId] = result
        }
        return result
    }

    private static func compute(file: URL, bins: Int) -> [Float]? {
        let asset = AVURLAsset(url: file)
        guard let track = asset.tracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }

        // Audio ridotto a mono 8 kHz: basta per la forma d'onda ed è velocissimo.
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 8_000
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }

        var windows: [Float] = []
        var peak: Int32 = 0
        var counter = 0
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var samples = [Int16](repeating: 0, count: length / 2)
            let status = samples.withUnsafeMutableBytes { raw in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else { continue }
            for sample in samples {
                peak = max(peak, abs(Int32(sample)))
                counter += 1
                if counter == 400 {
                    windows.append(Float(peak))
                    peak = 0
                    counter = 0
                }
            }
        }
        if counter > 0 { windows.append(Float(peak)) }
        guard !windows.isEmpty else { return nil }

        var result = [Float](repeating: 0, count: bins)
        for (i, value) in windows.enumerated() {
            let bin = min(i * bins / windows.count, bins - 1)
            result[bin] = max(result[bin], value)
        }
        let top = result.max() ?? 1
        return result.map { top > 0 ? $0 / top : 0 }
    }
}
