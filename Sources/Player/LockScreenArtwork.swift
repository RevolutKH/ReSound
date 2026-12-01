import AVFoundation
import CoreImage
import MediaPlayer
import UIKit
import Observation

/// Copertina animata per la schermata di blocco (iOS 26 e successivi).
/// L'app crea un breve video 3:4 che si ripete senza stacchi: copertina ferma al centro
/// con i bordi sfumati, dietro la copertina sfocata e macchie di colore del brano che si muovono.
/// Il video si crea solo quando iOS lo chiede (cioè quando guardi la schermata di blocco)
/// e si tiene in cache: i brani dello stesso album lo riusano.
enum LockScreenArtwork {
    static let width = 720
    static let height = 960
    static let fps: Int32 = 24
    /// Durata del giro completo: tutti i movimenti tornano al punto di partenza.
    static let loopSeconds: Double = 10
    private static let version = "v3"

    /// Annota cosa succede (si vede in Impostazioni › INFO), per capire se iOS usa la copertina animata.
    static func note(_ text: String) {
        let time = Date()
        Task { @MainActor in LockArtworkStatus.shared.add(text, at: time) }
    }

    struct Input: @unchecked Sendable {
        let artworkID: String
        let cover: UIImage
        let colors: [UIColor]
    }

    static func artworkID(key: String, energetic: Bool) -> String {
        "resound-\(version)-\(key)-\(energetic ? "e" : "c")"
    }

    /// Logo della radio su una targhetta chiara quadrata (i loghi sono spesso scuri o trasparenti).
    static func logoPlate(_ logo: UIImage) -> UIImage {
        let side: CGFloat = 640
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            UIColor(red: 0xF4 / 255, green: 0xEE / 255, blue: 0xF8 / 255, alpha: 1).setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: side, height: side))
            let box = side * 0.72
            let ratio = min(box / max(logo.size.width, 1), box / max(logo.size.height, 1))
            let size = CGSize(width: logo.size.width * ratio, height: logo.size.height * ratio)
            logo.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                 width: size.width, height: size.height))
        }
    }

    // MARK: Anteprima (primo fotogramma)

    static func preview(for input: Input) -> UIImage? {
        guard let renderer = FrameRenderer(input: input) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            let cg = context.cgContext
            // UIKit ha l'origine in alto: si gira per disegnare come nel video.
            cg.translateBy(x: 0, y: CGFloat(height))
            cg.scaleBy(x: 1, y: -1)
            renderer.draw(in: cg, time: 0)
        }
        return image
    }

    // MARK: Video

    private static let folder: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let folder = caches.appendingPathComponent("LockArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    private static func fileURL(for artworkID: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let safe = String(artworkID.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }.suffix(120))
        return folder.appendingPathComponent(safe + ".mp4")
    }

    /// Indirizzo del video sul telefono: se c'è già lo riusa, altrimenti lo crea.
    static func videoURL(for input: Input) async -> URL? {
        let url = fileURL(for: input.artworkID)
        if FileManager.default.fileExists(atPath: url.path) { return url }
        // Un solo video per copertina: se si sta già creando, si aspetta quello.
        let job = await LockVideoJobs.shared.start(artworkID: input.artworkID) {
            await Task.detached(priority: .userInitiated) { () -> URL? in
                let start = Date()
                guard render(input, to: url) else {
                    note("Errore nella creazione del video")
                    return nil
                }
                prune()
                note(String(format: "Video pronto (%.1f s)", Date().timeIntervalSince(start)))
                return url
            }.value
        }
        let result = await job.value
        await LockVideoJobs.shared.finish(artworkID: input.artworkID)
        return result
    }

    /// Il video c'è già?
    static func isReady(_ input: Input) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: input.artworkID).path)
    }

    private static func render(_ input: Input, to url: URL) -> Bool {
        guard let renderer = FrameRenderer(input: input) else { return false }
        let temp = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".mp4")
        guard let writer = try? AVAssetWriter(outputURL: temp, fileType: .mp4) else { return false }

        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        videoInput.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        guard writer.canAdd(videoInput) else { return false }
        writer.add(videoInput)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)

        let total = Int(loopSeconds * Double(fps))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        for frame in 0..<total {
            while !videoInput.isReadyForMoreMediaData { usleep(2_000) }
            guard let pool = adaptor.pixelBufferPool else { break }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { break }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer),
                                       width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: colorSpace,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                renderer.draw(in: context, time: Double(frame) / Double(fps))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps))
        }
        videoInput.markAsFinished()

        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: temp)
            return false
        }
        try? FileManager.default.removeItem(at: url)
        do {
            try FileManager.default.moveItem(at: temp, to: url)
            return true
        } catch {
            return false
        }
    }

    /// Tiene solo gli ultimi 40 video.
    private static func prune() {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        let sorted = files.sorted {
            let a = (try? $0.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
            return a > b
        }
        for file in sorted.dropFirst(40) { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: Disegno di un fotogramma

    /// Stesso stile del player: pannello di LED quadrati con i colori del brano, che si muove a onde,
    /// e sopra la copertina ferma con angoli arrotondati e ombra.
    /// Il pannello si calcola a bassa risoluzione (un valore per LED) ed è velocissimo.
    final class FrameRenderer {
        /// Tutto ciò che non si muove (fessure, ombre, copertina) in un'unica immagine trasparente.
        private var overlay: CGImage?
        private let colors: [(Float, Float, Float)]
        private let size = CGSize(width: LockScreenArtwork.width, height: LockScreenArtwork.height)
        private let columns = 54
        private let rows = 72
        private var buffer: [UInt8]
        private let panel = CGColor(red: 13 / 255, green: 10 / 255, blue: 16 / 255, alpha: 1)
        private static let off: (Float, Float, Float) = (28, 23, 32)

        init?(input: Input) {
            guard let source = input.cover.cgImage else { return nil }
            let w = CGFloat(LockScreenArtwork.width), h = CGFloat(LockScreenArtwork.height)
            let side = w * 0.74
            let rect = CGRect(x: (w - side) / 2, y: (h - side) / 2 + h * 0.03, width: side, height: side)
            // Copertina con ombra, preparata una volta sola (l'ombra è la parte lenta).
            let pad: CGFloat = 60
            let layerSize = CGSize(width: side + pad * 2, height: side + pad * 2)
            guard let ctx = CGContext(data: nil, width: Int(layerSize.width), height: Int(layerSize.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let inner = CGRect(x: pad, y: pad, width: side, height: side)
            let path = CGPath(roundedRect: inner, cornerWidth: 34, cornerHeight: 34, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: CGColor(gray: 0, alpha: 0.75))
            ctx.addPath(path)
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.interpolationQuality = .high
            ctx.draw(source, in: inner)
            ctx.restoreGState()
            // Filo di luce sul bordo, come i tasti dell'app.
            ctx.addPath(path)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.16))
            ctx.setLineWidth(2)
            ctx.strokePath()
            guard let layer = ctx.makeImage() else { return nil }
            let coverRect = rect.insetBy(dx: -pad, dy: -pad)

            let palette = input.colors.isEmpty
                ? [UIColor.orange, .systemPink, .yellow, .purple]
                : input.colors
            colors = palette.map { color in
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                color.getRed(&r, green: &g, blue: &b, alpha: &a)
                return (Float(r * 255), Float(g * 255), Float(b * 255))
            }
            buffer = [UInt8](repeating: 255, count: columns * rows * 4)

            // Strato fisso: fessure fra i LED, ombre in alto e in basso, copertina.
            if let top = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                let pitchX = w / CGFloat(columns), pitchY = h / CGFloat(rows)
                let gap: CGFloat = pitchX * 0.29
                top.setFillColor(CGColor(red: 13 / 255, green: 10 / 255, blue: 16 / 255, alpha: 1))
                for c in 1...columns { top.fill(CGRect(x: CGFloat(c) * pitchX - gap, y: 0, width: gap, height: h)) }
                for r in 1...rows { top.fill(CGRect(x: 0, y: CGFloat(r) * pitchY - gap, width: w, height: gap)) }
                let shade = [CGColor(gray: 0, alpha: 0.55), CGColor(gray: 0, alpha: 0),
                             CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.6)] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shade, locations: [0, 0.22, 0.72, 1]) {
                    top.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: h), options: [])
                }
                top.interpolationQuality = .high
                top.draw(layer, in: coverRect)
                overlay = top.makeImage()
            }
        }

        /// time in secondi; tutto si ripete ogni `loopSeconds`, senza stacchi.
        func draw(in context: CGContext, time: Double) {
            let w = size.width, h = size.height
            let loop = Float(time / LockScreenArtwork.loopSeconds)
            let tp = loop * 2 * Float.pi
            let palette = colors.count >= 4 ? Array(colors.prefix(4)) : colors + Array(repeating: colors[0], count: 4 - colors.count)
            let scale: Float = 1 / 9
            let off = Self.off
            buffer.withUnsafeMutableBufferPointer { pixels in
                for row in 0..<rows {
                    let y = Float(row) * scale
                    let waveY = sinf(y * 1.1 - tp)
                    for column in 0..<columns {
                        let x = Float(column) * scale
                        let dx = x - 3, dy = y - 4
                        let n = sinf(x * 1.3 + tp) + waveY + sinf((x + y) * 0.7 + 2 * tp)
                            + sinf((dx * dx + dy * dy).squareRoot() * 1.2 - tp)
                        let v = min(powf((n + 4) / 8, 2.3) * 1.25, 1)
                        var p = (n * 0.55 + loop * 4).truncatingRemainder(dividingBy: 4)
                        if p < 0 { p += 4 }
                        let i = Int(p) % 4
                        let f = p - Float(Int(p))
                        let smooth = f * f * (3 - 2 * f)
                        let a = palette[i], b = palette[(i + 1) % 4]
                        let index = (row * columns + column) * 4
                        pixels[index] = UInt8(min(off.0 + (a.0 + (b.0 - a.0) * smooth - off.0) * v, 255))
                        pixels[index + 1] = UInt8(min(off.1 + (a.1 + (b.1 - a.1) * smooth - off.1) * v, 255))
                        pixels[index + 2] = UInt8(min(off.2 + (a.2 + (b.2 - a.2) * smooth - off.2) * v, 255))
                    }
                }
            }
            let ledImage: CGImage? = buffer.withUnsafeMutableBytes { raw in
                guard let small = CGContext(data: raw.baseAddress, width: columns, height: rows, bitsPerComponent: 8,
                                            bytesPerRow: columns * 4, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
                return small.makeImage()
            }
            context.setFillColor(panel)
            context.fill(CGRect(origin: .zero, size: size))
            if let ledImage {
                context.interpolationQuality = .none
                context.draw(ledImage, in: CGRect(origin: .zero, size: size))
            }
            if let overlay {
                context.interpolationQuality = .none
                context.draw(overlay, in: CGRect(origin: .zero, size: size))
            }
        }
    }
}

/// Ultimi passaggi della copertina animata, con l'orario (per la riga in Impostazioni).
@MainActor
@Observable
final class LockArtworkStatus {
    static let shared = LockArtworkStatus()
    private(set) var lines: [String] = []
    var supported = "?"
    var text: String { lines.isEmpty ? "Non ancora usata" : lines.joined(separator: "\n") }

    func add(_ text: String, at date: Date) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        lines.insert("\(formatter.string(from: date)) \(text)", at: 0)
        lines = Array(lines.prefix(4))
    }
}

/// Un solo video alla volta per copertina: chi arriva dopo aspetta quello in corso.
actor LockVideoJobs {
    static let shared = LockVideoJobs()
    private var jobs: [String: Task<URL?, Never>] = [:]

    func running(artworkID: String) -> Task<URL?, Never>? { jobs[artworkID] }

    func start(artworkID: String, _ work: @escaping @Sendable () async -> URL?) -> Task<URL?, Never> {
        if let job = jobs[artworkID] { return job }
        let job = Task { await work() }
        jobs[artworkID] = job
        return job
    }

    func finish(artworkID: String) { jobs[artworkID] = nil }
}
