import AVFoundation
import CoreImage
import MediaPlayer
import UIKit

/// Copertina animata per la schermata di blocco (iOS 26 e successivi).
/// L'app crea un breve video 3:4 che si ripete senza stacchi: copertina ferma al centro
/// con i bordi sfumati, dietro la copertina sfocata e macchie di colore del brano che si muovono.
/// Il video si crea solo quando iOS lo chiede (cioè quando guardi la schermata di blocco)
/// e si tiene in cache: i brani dello stesso album lo riusano.
enum LockScreenArtwork {
    static let width = 720
    static let height = 960
    static let fps: Int32 = 30
    /// Durata del giro completo: tutti i movimenti tornano al punto di partenza.
    static let loopSeconds: Double = 12
    private static let version = "v1"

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
        return await Task.detached(priority: .userInitiated) {
            guard render(input, to: url) else { return nil }
            prune()
            return url
        }.value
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

    /// Prepara una volta sola gli strati fissi (sfondo sfocato, copertina con bordi sfumati),
    /// poi disegna ogni fotogramma muovendo sfondo e macchie di colore.
    final class FrameRenderer {
        private let background: CGImage
        private let cover: CGImage
        private let colors: [CGColor]
        private let base = UIColor(red: 0x12 / 255, green: 0x0D / 255, blue: 0x14 / 255, alpha: 1).cgColor
        private let size = CGSize(width: LockScreenArtwork.width, height: LockScreenArtwork.height)

        init?(input: Input) {
            guard let source = input.cover.cgImage else { return nil }
            let context = CIContext(options: [.workingColorSpace: NSNull()])
            let image = CIImage(cgImage: source)
            let extent = image.extent

            // Sfondo: copertina molto sfocata, colori un po' più vivi e scura.
            let blurred = image.clampedToExtent()
                .applyingGaussianBlur(sigma: Double(max(extent.width, extent.height)) * 0.06)
                .cropped(to: extent)
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 1.35, kCIInputBrightnessKey: -0.18, kCIInputContrastKey: 1.05
                ])
            guard let background = context.createCGImage(blurred, from: extent) else { return nil }

            // Copertina con i bordi che sfumano nello sfondo.
            let inset = extent.width * 0.07
            let maskShape = CIImage(color: .white).cropped(to: extent.insetBy(dx: inset, dy: inset))
                .composited(over: CIImage(color: .black).cropped(to: extent))
                .applyingGaussianBlur(sigma: Double(inset) * 0.55)
                .cropped(to: extent)
            let feathered = image.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: extent),
                kCIInputMaskImageKey: maskShape
            ])
            guard let cover = context.createCGImage(feathered, from: extent) else { return nil }

            self.background = background
            self.cover = cover
            let palette = input.colors.isEmpty ? [UIColor.orange, .systemPink, .yellow, .purple] : input.colors
            self.colors = palette.map { $0.cgColor }
        }

        /// time in secondi; tutto si ripete ogni `loopSeconds`, senza stacchi.
        func draw(in context: CGContext, time: Double) {
            let w = size.width, h = size.height
            let phase = 2 * Double.pi * time / LockScreenArtwork.loopSeconds

            context.setFillColor(base)
            context.fill(CGRect(origin: .zero, size: size))

            // Sfondo sfocato che scorre piano.
            let scale: CGFloat = 1.35 + 0.05 * CGFloat(sin(phase))
            let side = max(w, h) * scale
            let bgRect = CGRect(x: (w - side) / 2 + CGFloat(sin(phase)) * 40,
                                y: (h - side) / 2 + CGFloat(cos(phase)) * 50,
                                width: side, height: side)
            context.interpolationQuality = .medium
            context.draw(background, in: bgRect)

            // Macchie di colore del brano.
            context.saveGState()
            context.setBlendMode(.screen)
            let paths: [(CGFloat, CGFloat, Double, Double)] = [
                (0.25, 0.75, 1, 0), (0.78, 0.62, 2, 1.3), (0.30, 0.25, 1, 2.6), (0.72, 0.18, 2, 4.0)
            ]
            for (index, path) in paths.enumerated() {
                let color = colors[index % colors.count]
                let x = w * path.0 + CGFloat(sin(phase * path.2 + path.3)) * w * 0.18
                let y = h * path.1 + CGFloat(cos(phase * path.2 + path.3 * 0.7)) * h * 0.12
                let radius = w * (0.55 + 0.08 * CGFloat(sin(phase + path.3)))
                let colorsArray = [color.copy(alpha: 0.55) ?? color, color.copy(alpha: 0) ?? color] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colorsArray, locations: [0, 1]) {
                    context.drawRadialGradient(gradient, startCenter: CGPoint(x: x, y: y), startRadius: 0,
                                               endCenter: CGPoint(x: x, y: y), endRadius: radius, options: [])
                }
            }
            context.restoreGState()

            // Più scuro in alto (orologio) e in basso (comandi), così si leggono bene.
            let shade = [UIColor.black.withAlphaComponent(0.45).cgColor, UIColor.black.withAlphaComponent(0).cgColor,
                         UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.withAlphaComponent(0.55).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shade, locations: [0, 0.25, 0.7, 1]) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: h), options: [])
            }

            // Copertina ferma al centro, con i bordi sfumati.
            let coverSide = w * 0.86
            let coverRect = CGRect(x: (w - coverSide) / 2, y: (h - coverSide) / 2, width: coverSide, height: coverSide)
            context.interpolationQuality = .high
            context.draw(cover, in: coverRect)
        }
    }
}
