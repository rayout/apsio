import CoreGraphics
import Foundation

func ink(_ hex: Int, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

extension Accent {
    var light: Int {
        switch self {
        case .honey: return 0xFFD397
        case .lilac: return 0xC2B3FF
        case .sea: return 0x80DFCC
        case .coral: return 0xFFA887
        case .sky: return 0x91CEFF
        case .rose: return 0xFFABD0
        case .lime: return 0xC9F745
        }
    }

    var deep: Int {
        switch self {
        case .honey: return 0xAE5C26
        case .lilac: return 0x56409D
        case .sea: return 0x136F65
        case .coral: return 0xAD422D
        case .sky: return 0x275EA1
        case .rose: return 0x993660
        case .lime: return 0x4B690D
        }
    }
}

/// Vector artwork shared by the window and Dock icon. Coordinates start at the upper left.
struct Orbit {
    let c: CGContext
    let tint: Accent

    func draw(size: CGFloat, icon: Bool = false) {
        c.saveGState()
        defer { c.restoreGState() }
        c.scaleBy(x: size / 240, y: size / 240)

        if icon {
            let frame = CGRect(x: 18, y: 18, width: 204, height: 204)
            let shape = CGPath(roundedRect: frame, cornerWidth: 47, cornerHeight: 47, transform: nil)
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: -3), blur: 6, color: ink(0, alpha: 0.4))
            c.addPath(shape)
            c.setFillColor(ink(0x171618))
            c.fillPath()
            c.restoreGState()
            c.addPath(shape)
            c.clip()
            glow(67, 45, 205, tint.deep, 0.48)
            c.addPath(shape)
            c.setStrokeColor(ink(0xFFFFFF, alpha: 0.2))
            c.setLineWidth(2.5)
            c.strokePath()
        }
        let index = Accent.allCases.firstIndex(of: tint) ?? 0
        c.translateBy(x: 120, y: 120)
        c.rotate(by: -0.5 + CGFloat(index) * 0.29)
        glow(0, -6, 117, tint.deep, icon ? 0.64 : 0.32)

        if !icon {
            for i in 0...2 {
                let r = CGFloat(74 + i * 18)
                c.setLineWidth(0.65)
                c.setStrokeColor(ink(tint.light, alpha: [0.24, 0.18, 0.13][i]))
                if i == 2 { c.setLineDash(phase: 0, lengths: [1, 4]) }
                c.strokeEllipse(in: circle(0, 0, r))
            }
            c.setLineDash(phase: 0, lengths: [])
            for (x, y, radius) in [(0, -74, 1.8), (-74, 55, 1.3), (0, 110, 1.8), (92, 0, 2)] {
                c.setFillColor(ink(tint.light, alpha: 0.88))
                c.fillEllipse(in: circle(CGFloat(x), CGFloat(y), radius))
            }
            star(-42, -87, 5)
            star(44, 80, 3.5)
        }

        let r: CGFloat = icon ? 57 : 49
        ring(front: false, icon: icon)
        sphere(0, 0, r, texture: !icon)
        ring(front: true, icon: icon)

        if !icon {
            sphere(-83, 30, 8, texture: false)
            glow(82, -41, 22, tint.light, 0.55)
            star(82, -41, 8)
            star(-58, -16, 3)
        } else {
            glow(69, -36, 36, tint.light, 0.5)
            star(69, -36, 18)
        }
    }

    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect {
        CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
    }

    private func gradient(_ colors: [CGColor], _ points: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                   colors: colors as CFArray, locations: points)!
    }

    private func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ hex: Int, _ alpha: CGFloat) {
        let point = CGPoint(x: x, y: y)
        let g = gradient([ink(hex, alpha: alpha), ink(hex, alpha: 0)], [0, 1])
        c.drawRadialGradient(g, startCenter: point, startRadius: 0,
                            endCenter: point, endRadius: radius, options: [])
    }

    private func sphere(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, texture: Bool) {
        c.saveGState()
        defer { c.restoreGState() }
        let bounds = circle(x, y, r)
        c.addEllipse(in: bounds)
        c.clip()
        let light = CGPoint(x: x + r * 0.20, y: y - r * 0.95)
        let g = gradient([ink(0xFFFEF3), ink(tint.light), ink(tint.deep), ink(0x231D23), ink(0x100F15)],
                         [0, 0.2, 0.49, 0.68, 0.88])
        c.drawRadialGradient(g, startCenter: light, startRadius: 0,
                            endCenter: light, endRadius: r * 2.1, options: [.drawsAfterEndLocation])
        if texture {
            // Fixed grain makes the planet look printed and stays still during SwiftUI redraws.
            var seed: UInt64 = 1729
            func next() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1
                return CGFloat(seed >> 40) / CGFloat(1 << 24)
            }
            c.setFillColor(ink(0xFFF9E6, alpha: 0.16))
            for _ in 0..<2900 {
                c.fill(CGRect(x: x - r + 2 * r * next(), y: y - r + 2 * r * next(),
                              width: 0.6, height: 0.6))
            }
        }
        c.setStrokeColor(ink(tint.light, alpha: 0.45))
        c.setLineWidth(1.2)
        c.strokeEllipse(in: bounds)
        glow(x - r * 0.55, y + r, r * 0.86, tint.deep, 0.65)
    }

    private func ring(front: Bool, icon: Bool) {
        let lines: [(CGFloat, CGFloat, CGFloat)] = icon
            ? [(95, 8, 1)] : [(81, 0.8, 0.6), (86, 2.8, 0.9), (90, 0.7, 0.7), (97, 0.7, 0.43)]
        for (r, width, opacity) in lines {
            c.saveGState()
            c.scaleBy(x: 1, y: 0.32)
            c.addArc(center: .zero, radius: r, startAngle: front ? 0 : .pi,
                     endAngle: front ? .pi : .pi * 2, clockwise: false)
            c.restoreGState()
            c.setStrokeColor(ink(tint.light, alpha: opacity * (front ? 1 : 0.72)))
            c.setLineWidth(width)
            c.strokePath()
        }
    }

    private func star(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.rotate(by: 0.35)
        c.move(to: CGPoint(x: 0, y: -radius))
        for _ in 0..<4 {
            c.addQuadCurve(to: CGPoint(x: radius, y: 0), control: CGPoint(x: 0, y: 0))
            c.rotate(by: .pi / 2)
        }
        c.setFillColor(ink(0xFFF8DE))
        c.fillPath()
        c.restoreGState()
    }
}
