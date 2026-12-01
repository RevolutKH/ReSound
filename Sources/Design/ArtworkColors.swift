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
            // Copertina quasi in bianco e nero: si parte dalla tinta che c'è (anche se debole)
            // e si costruiscono sfumature vive attorno, così ogni copertina ha comunque i suoi colori.
            let base = samples.max(by: { $0.s < $1.s })?.h ?? 0.05
            let offsets: [CGFloat] = energetic ? [0, -0.07, 0.1, 0.5] : [0, 0.07, -0.06, 0.45]
            hsb = offsets.map { off in
                (h: (base + off + 1).truncatingRemainder(dividingBy: 1),
                 s: energetic ? 0.82 : 0.6,
                 b: energetic ? 0.98 : 0.8)
            }
        } else {
            // Tinte vere della copertina, solo rese un po' più vive (non si cambia il colore).
            hsb = samples.map { c in
                (h: c.h,
                 s: energetic ? max(c.s, 0.75) : min(max(c.s * 1.2, 0.5), 0.9),
                 b: energetic ? max(c.b, 0.88) : min(max(c.b * 1.15, 0.6), 0.95))
            }
            // Se le tinte sono meno di 4, si aggiungono varianti più chiare/scure delle stesse.
            var extra = 0
            while hsb.count < 4 {
                let source = hsb[extra % hsb.count]
                let shift: CGFloat = extra % 2 == 0 ? 0.04 : -0.04
                hsb.append((h: (source.h + shift + 1).truncatingRemainder(dividingBy: 1),
                            s: min(source.s * 0.85, 1),
                            b: min(source.b * (extra % 2 == 0 ? 0.75 : 1.1), 1)))
                extra += 1
            }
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

    /// Colori dominanti: la copertina viene rimpicciolita a 32×32 e i pixel colorati raggruppati per tinta.
    /// I pixel grigi, neri e bianchi non hanno una tinta vera e non contano (prima finivano tutti nel "rosso").
    static func dominantColors(of image: UIImage, count: Int) -> [(h: CGFloat, s: CGFloat, b: CGFloat)] {
        guard let cg = image.cgImage else { return [] }
        let side = 32
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let raw = ctx.data else { return [] }
        let data = Array(UnsafeBufferPointer(start: raw.bindMemory(to: UInt8.self, capacity: side * side * 4),
                                             count: side * side * 4))

        struct Bucket { var h: CGFloat = 0; var s: CGFloat = 0; var b: CGFloat = 0; var weight: CGFloat = 0 }
        let bucketCount = 18
        var buckets = [Bucket](repeating: Bucket(), count: bucketCount)
        var weakHue: (h: CGFloat, weight: CGFloat) = (0, 0)
        var fingerprint = 0
        for i in stride(from: 0, to: data.count, by: 4) {
            fingerprint = (fingerprint &* 31 &+ Int(data[i]) &+ Int(data[i + 1]) &* 7 &+ Int(data[i + 2]) &* 13) & 0xFFFFFF
            let color = UIColor(red: CGFloat(data[i]) / 255, green: CGFloat(data[i + 1]) / 255,
                                blue: CGFloat(data[i + 2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            if s < 0.18 || b < 0.15 {
                // Quasi grigio: si tiene solo come "tinta debole" di riserva.
                if s > 0.05, b > 0.1, s * b > weakHue.weight { weakHue = (h, s * b) }
                continue
            }
            let index = min(Int(h * CGFloat(bucketCount)), bucketCount - 1)
            let w = s * b
            buckets[index].h += h * w
            buckets[index].s += s * w
            buckets[index].b += b * w
            buckets[index].weight += w
        }
        let colored = buckets.filter { $0.weight > 0.4 }.sorted { $0.weight > $1.weight }
        if colored.isEmpty {
            // Copertina in bianco e nero: tinta debole se c'è, altrimenti una tinta "di firma" diversa per ogni copertina.
            let hue = weakHue.weight > 0 ? weakHue.h : CGFloat(fingerprint % 360) / 360
            return [(h: hue, s: 0.1, b: 0.6)]
        }
        // Tinte diverse tra loro: si saltano quelle troppo vicine a una già presa.
        var picked: [(h: CGFloat, s: CGFloat, b: CGFloat)] = []
        for bucket in colored {
            let color = (h: bucket.h / bucket.weight, s: bucket.s / bucket.weight, b: bucket.b / bucket.weight)
            let tooClose = picked.contains {
                let d = abs($0.h - color.h)
                return min(d, 1 - d) < 0.06
            }
            if !tooClose { picked.append(color) }
            if picked.count == count { break }
        }
        return picked
    }
}
