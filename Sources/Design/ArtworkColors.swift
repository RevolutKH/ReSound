import SwiftUI
import UIKit
import CoreImage

/// I colori "vivi" presi dalla copertina del brano in ascolto.
struct AlbumPalette: Equatable {
    /// 4 sfumature per lo sfondo animato.
    var colors: [Color]
    /// Colore principale (LED, testo acceso, barra).
    var accent: Color
    /// Colori del tasto play.
    var key: KeyColors

    static let standard = AlbumPalette(
        colors: [Color(hex: 0xFF6A2B), Color(hex: 0xFF2D78), Color(hex: 0xFFC93C), Color(hex: 0x8B2CF5)],
        accent: Theme.accent,
        key: .standard)

    /// Crea la tavolozza dalla copertina.
    /// energetic = brano veloce/energico: anche con copertina scura usa colori vivi.
    static func make(from image: UIImage, energetic: Bool) -> AlbumPalette {
        let samples = ArtworkColors.dominantColors(of: image, count: 4)
        guard !samples.isEmpty else { return .standard }

        let averageSaturation = samples.map(\.s).reduce(0, +) / CGFloat(samples.count)
        var hsb: [(h: CGFloat, s: CGFloat, b: CGFloat)]

        if averageSaturation < 0.22 {
            // Copertina scura o grigia: si parte dalla tinta più colorata che c'è
            // (o da un arancio caldo se è proprio in bianco e nero) e si costruiscono sfumature vive.
            let base = samples.max(by: { $0.s < $1.s }).map { $0.s > 0.08 ? $0.h : 0.05 } ?? 0.05
            let offsets: [CGFloat] = energetic ? [0, -0.06, 0.09, 0.72] : [0, 0.06, -0.05, 0.5]
            hsb = offsets.map { off in
                (h: (base + off + 1).truncatingRemainder(dividingBy: 1),
                 s: energetic ? 0.82 : 0.55,
                 b: energetic ? 0.98 : 0.72)
            }
        } else {
            hsb = samples.map { c in
                (h: c.h,
                 s: energetic ? max(c.s, 0.75) : min(max(c.s, 0.45), 0.7),
                 b: energetic ? max(c.b, 0.88) : min(max(c.b, 0.55), 0.8))
            }
            while hsb.count < 4 { hsb.append(hsb[hsb.count % max(hsb.count, 1)]) }
        }

        let colors = hsb.map { Color(hue: Double($0.h), saturation: Double($0.s), brightness: Double($0.b)) }
        // Accento: la sfumatura più luminosa e satura.
        let best = hsb.max(by: { $0.s * $0.b < $1.s * $1.b }) ?? hsb[0]
        let second = hsb.first(where: { abs($0.h - best.h) > 0.03 }) ?? best
        let accent = Color(hue: Double(best.h), saturation: Double(min(best.s, 0.85)), brightness: 1)
        let key = KeyColors(
            top: Color(hue: Double(best.h), saturation: Double(best.s * 0.75), brightness: 1),
            bottom: Color(hue: Double(second.h), saturation: Double(max(second.s, 0.7)), brightness: Double(max(second.b, 0.85))),
            edge: Color(hue: Double(second.h), saturation: Double(max(second.s, 0.7)), brightness: 0.45),
            glow: Color(hue: Double(second.h), saturation: Double(second.s), brightness: Double(second.b)))
        return AlbumPalette(colors: colors, accent: accent, key: key)
    }
}

enum ArtworkColors {
    private static let context = CIContext(options: [.workingColorSpace: NSNull()])

    /// Colore medio "da sfondo" (usato nelle pagine album e playlist).
    static func backgroundColor(from image: UIImage) -> Color? {
        guard let c = dominantColors(of: image, count: 1).first else { return nil }
        return Color(hue: Double(c.h), saturation: Double(min(max(c.s * 1.25, 0.25), 0.85)),
                     brightness: Double(min(max(c.b, 0.30), 0.55)))
    }

    /// Colori dominanti: la copertina viene rimpicciolita a 24×24 e i pixel raggruppati per tinta.
    static func dominantColors(of image: UIImage, count: Int) -> [(h: CGFloat, s: CGFloat, b: CGFloat)] {
        guard let cg = image.cgImage else { return [] }
        let side = 24
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let raw = ctx.data else { return [] }
        let data = Array(UnsafeBufferPointer(start: raw.bindMemory(to: UInt8.self, capacity: side * side * 4),
                                             count: side * side * 4))

        struct Bucket { var h: CGFloat = 0; var s: CGFloat = 0; var b: CGFloat = 0; var weight: CGFloat = 0; var n: CGFloat = 0 }
        var buckets = [Bucket](repeating: Bucket(), count: 12)
        for i in stride(from: 0, to: data.count, by: 4) {
            let color = UIColor(red: CGFloat(data[i]) / 255, green: CGFloat(data[i + 1]) / 255,
                                blue: CGFloat(data[i + 2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            let index = min(Int(h * 12), 11)
            let w = 0.15 + s * b
            buckets[index].h += h * w
            buckets[index].s += s * w
            buckets[index].b += b * w
            buckets[index].weight += w
            buckets[index].n += 1
        }
        return buckets
            .filter { $0.weight > 0 }
            .sorted { $0.weight > $1.weight }
            .prefix(count)
            .map { (h: $0.h / $0.weight, s: $0.s / $0.weight, b: $0.b / $0.weight) }
    }
}
