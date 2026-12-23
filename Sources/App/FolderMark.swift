import CoreGraphics
import Foundation

/// A 100-point artboard, in the same top-left coordinate system as Orbit.
/// Cutouts reveal the graphite underneath. The colored parts use the live accent.
struct FolderMark {
    let c: CGContext
    let accent: Accent

    private enum Paint { case paper, silver, color, cut }
    private typealias Point = (CGFloat, CGFloat)
    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    func draw(_ icon: FolderIcon, side: CGFloat) {
        c.saveGState()
        defer { c.restoreGState() }
        c.scaleBy(x: side / 100, y: side / 100)
        tile()
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        switch icon {
        case .artWork: work()
        case .artCode: code()
        case .artDesign: design()
        case .artPhoto: photo()
        case .artGames: games()
        case .artMusic: music()
        case .artVideo: video()
        case .artChat: chat()
        case .artWeb: web()
        case .artTools: tools()
        case .artFinance: finance()
        case .artStudy: study()
        case .artFiles: files()
        case .artModeling: cube()
        case .artSecurity: security()
        case .artSpace: planet()
        }
        c.endTransparencyLayer()
    }

    private func tile() {
        let path = CGMutablePath()
        path.move(to: p(34, 1))
        path.addLine(to: p(66, 1))
        path.addCurve(to: p(99, 34), control1: p(90, 1), control2: p(99, 10))
        path.addLine(to: p(99, 66))
        path.addCurve(to: p(66, 99), control1: p(99, 90), control2: p(90, 99))
        path.addLine(to: p(34, 99))
        path.addCurve(to: p(1, 66), control1: p(10, 99), control2: p(1, 90))
        path.addLine(to: p(1, 34))
        path.addCurve(to: p(34, 1), control1: p(1, 10), control2: p(10, 1))
        path.closeSubpath()
        c.saveGState()
        c.addPath(path)
        c.clip()
        gradient([ink(0x414348), ink(0x23252A), ink(0x151619)], from: p(27, 0), to: p(72, 98))
        let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                              colors: [ink(accent.light, alpha: 0.14), ink(accent.light, alpha: 0)] as CFArray,
                              locations: nil)!
        c.drawRadialGradient(glow, startCenter: p(73, 110), startRadius: 0,
                             endCenter: p(73, 110), endRadius: 75, options: [])
        c.addPath(path)
        c.setLineWidth(3.2)
        c.replacePathWithStrokedPath()
        c.clip()
        gradient([ink(0xFFFFFF, alpha: 0.43), ink(0xFFFFFF, alpha: 0.10), ink(accent.light, alpha: 0.28)],
                 from: p(35, 0), to: p(69, 100))
        c.restoreGState()
    }

    private func gradient(_ colors: [CGColor], from start: CGPoint, to end: CGPoint) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: nil)!
        c.drawLinearGradient(g, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private func paint(_ path: CGPath, _ tone: Paint) {
        c.saveGState()
        defer { c.restoreGState() }
        c.addPath(path)
        if tone == .cut {
            c.setBlendMode(.clear)
            c.fillPath()
            return
        }
        c.clip()
        switch tone {
        case .paper: gradient([ink(0xFFFFFF), ink(0xD6D8DC)], from: p(34, 25), to: p(60, 81))
        case .silver: gradient([ink(0xCCCFD2), ink(0x91959C)], from: p(48, 30), to: p(64, 82))
        case .color: c.setFillColor(ink(accent.light)); c.fill(path.boundingBoxOfPath.insetBy(dx: -1, dy: -1))
        case .cut: break
        }
    }

    private func stroke(_ path: CGPath, _ width: CGFloat, _ tone: Paint) {
        paint(path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2), tone)
    }

    private func path(_ points: [Point]) -> CGMutablePath {
        let result = CGMutablePath()
        result.addLines(between: points.map { p($0.0, $0.1) })
        return result
    }

    private func shape(_ points: [Point], _ tone: Paint, rounding: CGFloat = 0) {
        let polygon = path(points)
        polygon.closeSubpath()
        paint(polygon, tone)
        if rounding > 0 { stroke(polygon, rounding, tone) }
    }

    private func line(_ points: [Point], _ width: CGFloat, _ tone: Paint) {
        stroke(path(points), width, tone)
    }

    private func disc(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ tone: Paint) {
        paint(CGPath(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2),
                     transform: nil), tone)
    }

    private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ tone: Paint) {
        paint(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r,
                     transform: nil), tone)
    }

    private func rotate(_ angle: CGFloat, around pivot: CGPoint = CGPoint(x: 50, y: 50), _ paint: () -> Void) {
        c.saveGState()
        c.translateBy(x: pivot.x, y: pivot.y)
        c.rotate(by: angle)
        c.translateBy(x: -pivot.x, y: -pivot.y)
        paint()
        c.restoreGState()
    }

    private func work() {
        rect(36, 22, 28, 19, 7, .color)
        rect(42, 28, 16, 11, 2, .cut)
        rect(19, 34, 62, 42, 9, .paper)
        rect(19, 34, 62, 20, 8, .color)
        line([(17, 47), (28, 53), (72, 53), (83, 47)], 4, .cut)
        rect(41, 46, 18, 17, 5, .cut)
        rect(45, 50, 10, 9, 2, .paper)
    }

    private func code() {
        line([(34, 33), (17, 50), (34, 67)], 8.5, .paper)
        line([(66, 33), (83, 50), (66, 67)], 8.5, .paper)
        line([(57, 23), (43, 77)], 9, .color)
    }

    private func design() {
        // The circular counter and the slit are knocked out of the pen nib.
        rotate(.pi / 4) {
            shape([(50, 13), (72, 49), (61, 65), (39, 65), (28, 49)], .paper, rounding: 3)
            disc(50, 43, 6.5, .cut)
            line([(50, 11), (50, 43)], 3.8, .cut)
            rect(33, 71, 34, 12, 4, .color)
        }
    }

    private func photo() {
        for i in 0..<6 {
            rotate(.pi / 3 * CGFloat(i)) {
                let blade = path([(44.5, 34.1), (52.5, 19)])
                blade.addCurve(to: p(76.5, 34.1), control1: p(62, 19.7), control2: p(72.5, 26))
                blade.closeSubpath()
                paint(blade, i == 0 || i == 5 ? .color : (i == 1 || i == 4 ? .paper : .silver))
            }
        }
    }

    private func games() {
        let pad = CGMutablePath()
        pad.move(to: p(39, 65))
        pad.addCurve(to: p(15, 62), control1: p(28, 82), control2: p(13, 77))
        pad.addLine(to: p(20, 41))
        pad.addCurve(to: p(36, 27), control1: p(22, 32), control2: p(27, 27))
        pad.addLine(to: p(64, 27))
        pad.addCurve(to: p(80, 41), control1: p(73, 27), control2: p(78, 32))
        pad.addLine(to: p(85, 62))
        pad.addCurve(to: p(61, 65), control1: p(87, 77), control2: p(72, 82))
        pad.closeSubpath()
        paint(pad, .paper)
        line([(26.5, 46), (41.5, 46)], 5.5, .cut)
        line([(34, 38.5), (34, 53.5)], 5.5, .cut)
        disc(65, 46, 13.5, .cut)
        disc(65, 46, 10, .color)
        disc(65, 46, 4, .cut)
    }

    private func music() {
        let heights: [CGFloat] = [20, 44, 66, 34, 52, 24]
        for (i, h) in heights.enumerated() {
            let x = CGFloat(i) * 11.6 + 21
            rect(x - 4.1, 50 - h / 2, 8.2, h, 4.1, i == 2 || i == 3 ? .color : .paper)
        }
    }

    private func video() {
        shape([(23, 26), (59, 50), (23, 74)], .color, rounding: 7)
        line([(48, 27), (82, 50), (48, 73)], 10, .paper)
    }

    private func chat() {
        rect(35, 38, 48, 35, 15, .color)
        shape([(60, 71), (77, 80), (76, 64)], .color, rounding: 3)
        rect(13, 19, 59, 49, 21, .cut)
        rect(17, 23, 51, 41, 17, .paper)
        shape([(24, 53), (21, 70), (39, 60)], .paper, rounding: 3)
        for x: CGFloat in [31, 42.5, 54] { disc(x, 43, 3.5, .cut) }
    }

    private func web() {
        rotate(-.pi / 8) {
            let outer = CGPath(ellipseIn: CGRect(x: 21, y: 21, width: 58, height: 58), transform: nil)
            stroke(outer, 5.7, .paper)
            let inner = CGPath(ellipseIn: CGRect(x: 38, y: 21, width: 24, height: 58), transform: nil)
            stroke(inner, 5.3, .paper)
            line([(15, 50), (85, 50)], 14, .cut)
            line([(18, 50), (82, 50)], 7.3, .color)
        }
    }

    private func tools() {
        rotate(.pi / 4) {
            rect(42, 31, 16, 58, 8, .color)
            disc(50, 32, 19.5, .paper)
            rect(42, 4, 16, 29, 2, .cut)
            line([(43, 31), (50, 35), (57, 31)], 3, .cut)
            line([(39, 53), (61, 53)], 4, .cut)
            disc(50, 80, 3.6, .cut)
        }
    }

    private func finance() {
        rect(21, 54, 15, 23, 4, .silver)
        rect(42.5, 39, 15, 38, 4, .paper)
        rect(64, 23, 15, 54, 4, .color)
    }

    private func study() {
        let pages = path([(18, 26)])
        pages.addQuadCurve(to: p(47.5, 33), control: p(34, 24))
        pages.addLine(to: p(47.5, 77))
        pages.addQuadCurve(to: p(18, 70), control: p(34, 68))
        pages.closeSubpath()
        paint(pages, .paper)
        c.saveGState()
        c.translateBy(x: 100, y: 0)
        c.scaleBy(x: -1, y: 1)
        paint(pages, .paper)
        c.restoreGState()
        shape([(59, 16), (77, 16), (77, 58), (68, 51), (59, 58)], .cut)
        shape([(62, 24), (74, 22), (74, 51), (68, 46), (62, 51)], .color, rounding: 1)
    }

    private func files() {
        rect(18, 31, 61, 43, 8, .color)
        rect(18, 24, 29, 21, 6, .color)
        shape([(46, 26), (58, 34), (45, 37)], .color)
        shape([(12, 72), (23, 38), (88, 38), (80, 80)], .cut)
        shape([(29, 47), (81, 47), (72, 72), (20, 72)], .paper, rounding: 8)
    }

    private func cube() {
        shape([(50, 17), (78, 32.5), (50, 48), (22, 32.5)], .paper, rounding: 2)
        shape([(20, 37), (47.5, 52.5), (47.5, 83), (20, 67)], .silver, rounding: 2)
        shape([(80, 37), (52.5, 52.5), (52.5, 83), (80, 67)], .color, rounding: 2)
    }

    private func security() {
        let shield = path([(50, 16), (78, 27), (78, 44)])
        shield.addCurve(to: p(50, 84), control1: p(78, 66), control2: p(62, 78))
        shield.addCurve(to: p(22, 44), control1: p(38, 78), control2: p(22, 66))
        shield.addLine(to: p(22, 27))
        shield.closeSubpath()
        paint(shield, .paper)
        c.saveGState()
        c.clip(to: CGRect(x: 50, y: 12, width: 38, height: 76))
        paint(shield, .color)
        c.restoreGState()
        disc(50, 44, 9, .cut)
        shape([(47, 45), (53, 45), (56, 63), (44, 63)], .cut, rounding: 1)
    }

    private func planet() {
        rotate(-0.45) {
            disc(50, 50, 25, .paper)
            let orbit = CGMutablePath()
            orbit.move(to: p(25, 41))
            orbit.addCurve(to: p(75, 41), control1: p(-26, 62), control2: p(126, 62))
            stroke(orbit, 14, .cut)
            stroke(orbit, 6.5, .color)
        }
        let star = CGMutablePath()
        star.move(to: p(78, 11))
        star.addQuadCurve(to: p(86, 19), control: p(78.5, 18.5))
        star.addQuadCurve(to: p(78, 27), control: p(78.5, 19.5))
        star.addQuadCurve(to: p(70, 19), control: p(77.5, 19.5))
        star.addQuadCurve(to: p(78, 11), control: p(77.5, 18.5))
        paint(star, .color)
    }
}
