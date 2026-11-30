import SwiftUI
import UIKit
import CoreImage

/// Estrae dalla copertina un colore "bello" da usare come sfondo.
enum ArtworkColors {
    private static let context = CIContext(options: [.workingColorSpace: NSNull()])

    /// Colore medio della copertina, reso un po' più saturo e scuro
    /// così il testo bianco resta leggibile.
    static func backgroundColor(from image: UIImage) -> Color? {
        guard let average = averageColor(of: image) else { return nil }

        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        average.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let saturation = min(max(s * 1.25, 0.25), 0.85)
        let brightness = min(max(b, 0.30), 0.55)
        return Color(hue: Double(h), saturation: Double(saturation), brightness: Double(brightness))
    }

    private static func averageColor(of image: UIImage) -> UIColor? {
        guard let input = CIImage(image: image) else { return nil }
        let extent = input.extent
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: input,
            kCIInputExtentKey: CIVector(cgRect: extent)
        ]), let output = filter.outputImage else { return nil }

        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(output,
                       toBitmap: &pixel,
                       rowBytes: 4,
                       bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8,
                       colorSpace: nil)
        return UIColor(red: CGFloat(pixel[0]) / 255,
                       green: CGFloat(pixel[1]) / 255,
                       blue: CGFloat(pixel[2]) / 255,
                       alpha: 1)
    }
}
