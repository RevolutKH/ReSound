import SwiftUI

// MARK: - Simboli vintage (stile lettore CD), disegnati su griglia 24×24

enum Glyph {
    case play, pause, previous, next, close, list, speaker

    func path(unit u: CGFloat) -> Path {
        var p = Path()
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            p.addRect(CGRect(x: x * u, y: y * u, width: w * u, height: h * u))
        }
        func tri(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) {
            p.move(to: CGPoint(x: a.x * u, y: a.y * u))
            p.addLine(to: CGPoint(x: b.x * u, y: b.y * u))
            p.addLine(to: CGPoint(x: c.x * u, y: c.y * u))
            p.closeSubpath()
        }
        switch self {
        case .play:
            tri(CGPoint(x: 6, y: 4), CGPoint(x: 6, y: 20), CGPoint(x: 20, y: 12))
        case .pause:
            r(5, 4, 5, 16); r(14, 4, 5, 16)
        case .previous:
            r(2, 5, 2.6, 14)
            tri(CGPoint(x: 12.6, y: 5), CGPoint(x: 12.6, y: 19), CGPoint(x: 5.2, y: 12))
            tri(CGPoint(x: 20.8, y: 5), CGPoint(x: 20.8, y: 19), CGPoint(x: 13.4, y: 12))
        case .next:
            r(19.4, 5, 2.6, 14)
            tri(CGPoint(x: 3.2, y: 5), CGPoint(x: 3.2, y: 19), CGPoint(x: 10.6, y: 12))
            tri(CGPoint(x: 11.4, y: 5), CGPoint(x: 11.4, y: 19), CGPoint(x: 18.8, y: 12))
        case .close:
            tri(CGPoint(x: 4, y: 7), CGPoint(x: 20, y: 7), CGPoint(x: 12, y: 17))
        case .list:
            r(3, 5, 3, 3); r(8, 5.5, 13, 2)
            r(3, 10.5, 3, 3); r(8, 11, 13, 2)
            r(3, 16, 3, 3); r(8, 16.5, 9, 2)
        case .speaker:
            p.move(to: CGPoint(x: 3 * u, y: 9 * u))
            p.addLine(to: CGPoint(x: 7 * u, y: 9 * u))
            p.addLine(to: CGPoint(x: 13 * u, y: 4 * u))
            p.addLine(to: CGPoint(x: 13 * u, y: 20 * u))
            p.addLine(to: CGPoint(x: 7 * u, y: 15 * u))
            p.addLine(to: CGPoint(x: 3 * u, y: 15 * u))
            p.closeSubpath()
            r(16, 9, 2.4, 6); r(19.6, 6.5, 2.4, 11)
        }
        return p
    }
}

struct GlyphShape: Shape {
    let glyph: Glyph
    func path(in rect: CGRect) -> Path {
        glyph.path(unit: min(rect.width, rect.height) / 24)
            .offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

struct GlyphView: View {
    let glyph: Glyph
    var size: CGFloat = 24

    var body: some View {
        GlyphShape(glyph: glyph)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Icone in pixel art, griglia 12×12

enum PixelArt {
    /// Note della puntata: un foglio con l'angolo piegato e le righe di testo, a pixel.
    static let info: [CGRect] = [
        .init(x: 2, y: 1, width: 5, height: 1),                                          // bordo alto
        .init(x: 2, y: 2, width: 1, height: 9),                                          // lato sinistro
        .init(x: 2, y: 10, width: 8, height: 1),                                         // bordo basso
        .init(x: 9, y: 4, width: 1, height: 6),                                          // lato destro
        .init(x: 7, y: 1, width: 1, height: 1), .init(x: 8, y: 2, width: 1, height: 1),  // piega
        .init(x: 6, y: 2, width: 1, height: 2), .init(x: 6, y: 3, width: 3, height: 1),  // angolo
        .init(x: 4, y: 5, width: 4, height: 1), .init(x: 4, y: 7, width: 4, height: 1), // righe
        .init(x: 4, y: 9, width: 2, height: 0.01)
    ]
    static let lyrics: [CGRect] = [
        .init(x: 2, y: 1, width: 8, height: 1), .init(x: 1, y: 2, width: 1, height: 6),
        .init(x: 10, y: 2, width: 1, height: 6), .init(x: 2, y: 8, width: 8, height: 1),
        .init(x: 3, y: 9, width: 2, height: 1), .init(x: 3, y: 10, width: 1, height: 1),
        .init(x: 3, y: 3.5, width: 6, height: 1), .init(x: 3, y: 5.5, width: 4, height: 1)
    ]
    static let airplay: [CGRect] = [
        .init(x: 1, y: 1, width: 10, height: 1), .init(x: 1, y: 2, width: 1, height: 6),
        .init(x: 10, y: 2, width: 1, height: 6), .init(x: 1, y: 8, width: 2, height: 1),
        .init(x: 9, y: 8, width: 2, height: 1), .init(x: 5, y: 7, width: 2, height: 1),
        .init(x: 4, y: 8, width: 4, height: 1), .init(x: 3, y: 9, width: 6, height: 1),
        .init(x: 2, y: 10, width: 8, height: 1)
    ]
    static let playlist: [CGRect] = [
        .init(x: 1, y: 2, width: 7, height: 1), .init(x: 1, y: 5, width: 7, height: 1),
        .init(x: 1, y: 8, width: 4, height: 1), .init(x: 10, y: 3, width: 1, height: 6),
        .init(x: 11, y: 3, width: 1, height: 1), .init(x: 8, y: 8, width: 2, height: 2)
    ]
    static let createPlaylist: [CGRect] = [
        .init(x: 2, y: 1, width: 6, height: 1), .init(x: 2, y: 2, width: 1, height: 9),
        .init(x: 2, y: 10, width: 4, height: 1), .init(x: 7, y: 2, width: 1, height: 3),
        .init(x: 4, y: 4, width: 2, height: 1), .init(x: 4, y: 6, width: 2, height: 1),
        .init(x: 9, y: 6, width: 1, height: 5), .init(x: 7, y: 8, width: 5, height: 1)
    ]
    static let addToPlaylist: [CGRect] = [
        .init(x: 5, y: 2, width: 6, height: 1), .init(x: 5, y: 5, width: 6, height: 1),
        .init(x: 5, y: 8, width: 6, height: 1), .init(x: 0, y: 5, width: 3, height: 1),
        .init(x: 2, y: 4, width: 1, height: 3), .init(x: 3, y: 5, width: 1, height: 1),
        .init(x: 1, y: 3, width: 1, height: 1), .init(x: 1, y: 7, width: 1, height: 1)
    ]
    static let queueTop: [CGRect] = [
        .init(x: 5, y: 2, width: 6, height: 1), .init(x: 5, y: 5, width: 6, height: 1),
        .init(x: 5, y: 8, width: 6, height: 1), .init(x: 2, y: 3, width: 1, height: 7),
        .init(x: 1, y: 3, width: 3, height: 1), .init(x: 2, y: 2, width: 1, height: 1)
    ]
    static let queueBottom: [CGRect] = [
        .init(x: 5, y: 2, width: 6, height: 1), .init(x: 5, y: 5, width: 6, height: 1),
        .init(x: 5, y: 8, width: 6, height: 1), .init(x: 2, y: 1, width: 1, height: 8),
        .init(x: 1, y: 8, width: 3, height: 1), .init(x: 2, y: 9, width: 1, height: 1)
    ]
}

struct PixelIcon: View {
    let rects: [CGRect]
    var size: CGFloat = 22

    var body: some View {
        Canvas { context, canvasSize in
            let u = canvasSize.width / 12
            for r in rects {
                context.fill(Path(CGRect(x: r.minX * u, y: r.minY * u, width: r.width * u, height: r.height * u)),
                             with: .foreground)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Icone della barra in basso (tratto)

enum DeckIcon {
    case library, radio, home, podcast, search
}

struct DeckIconView: View {
    let icon: DeckIcon
    var color: Color

    var body: some View {
        Canvas { context, size in
            let u = size.width / 24
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: y * u) }
            let stroke = StrokeStyle(lineWidth: 2 * u, lineCap: .square, lineJoin: .miter)
            var p = Path()
            switch icon {
            case .library:
                p.addEllipse(in: CGRect(x: 8.5 * u, y: 3.5 * u, width: 15 * u, height: 15 * u))
                context.stroke(p, with: .color(color), style: stroke)
                context.fill(Path(ellipseIn: CGRect(x: 15.2 * u, y: 10.2 * u, width: 1.6 * u, height: 1.6 * u)), with: .color(color))
                let sleeve = Path(roundedRect: CGRect(x: 1 * u, y: 2 * u, width: 12.5 * u, height: 18 * u), cornerRadius: u)
                context.fill(sleeve, with: .color(Theme.chassisTop))
                context.stroke(sleeve, with: .color(color), style: stroke)
                var lines = Path()
                lines.move(to: pt(4, 7)); lines.addLine(to: pt(10.5, 7))
                lines.move(to: pt(4, 10)); lines.addLine(to: pt(8, 10))
                context.stroke(lines, with: .color(color), style: stroke)
                return
            case .radio:
                p.move(to: pt(7, 7)); p.addLine(to: pt(17, 2))
                p.addRoundedRect(in: CGRect(x: 2 * u, y: 7 * u, width: 20 * u, height: 14 * u), cornerSize: CGSize(width: 2 * u, height: 2 * u))
                p.addEllipse(in: CGRect(x: 4.8 * u, y: 10.8 * u, width: 6.4 * u, height: 6.4 * u))
                p.move(to: pt(14, 11)); p.addLine(to: pt(19, 11))
                p.move(to: pt(14, 14)); p.addLine(to: pt(19, 14))
                p.move(to: pt(14, 17)); p.addLine(to: pt(17, 17))
            case .home:
                p.move(to: pt(3.5, 11)); p.addLine(to: pt(12, 3.5)); p.addLine(to: pt(20.5, 11))
                p.addLine(to: pt(20.5, 20.5)); p.addLine(to: pt(14.5, 20.5)); p.addLine(to: pt(14.5, 14.5))
                p.addLine(to: pt(9.5, 14.5)); p.addLine(to: pt(9.5, 20.5)); p.addLine(to: pt(3.5, 20.5))
                p.closeSubpath()
            case .podcast:
                p.addRoundedRect(in: CGRect(x: 8 * u, y: 2 * u, width: 8 * u, height: 12 * u), cornerSize: CGSize(width: 4 * u, height: 4 * u))
                p.move(to: pt(5, 11)); p.addCurve(to: pt(19, 11), control1: pt(5, 20.5), control2: pt(19, 20.5))
                p.move(to: pt(12, 18)); p.addLine(to: pt(12, 22))
                p.move(to: pt(8, 22)); p.addLine(to: pt(16, 22))
            case .search:
                p.addEllipse(in: CGRect(x: 4 * u, y: 4 * u, width: 13 * u, height: 13 * u))
                p.move(to: pt(16, 16)); p.addLine(to: pt(21, 21))
            }
            context.stroke(p, with: .color(color), style: stroke)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}
