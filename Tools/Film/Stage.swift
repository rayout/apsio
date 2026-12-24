import AppKit

// The same warm horizon, orbital paths and lime accent frame the website and both cuts.
struct Stage {
    let backdrop: CGImage
    let logo = load("ProjectResume.iconset/icon_512x512@2x.png")

    init() {
        let c = canvas()
        c.setFillColor(ink(0x0F1014))
        c.fill(bounds)
        c.shine(1540, 45, 870, 0xA7D244, 0.24)
        c.shine(1890, 950, 930, 0x5E4FA7, 0.19)
        c.shine(125, 730, 805, 0xCB7238, 0.17)
        c.shine(390, -155, 625, 0x7967B9, 0.14)
        // Static dither keeps the gradients smooth without flickering during compression.
        var seed: UInt64 = 12631
        let pixels = c.data!.assumingMemoryBound(to: UInt8.self)
        for i in stride(from: 0, to: height * width * 4, by: 4) {
            seed = seed &* 6364136223846793005 &+ 1
            let n = Int(seed >> 61) - 4
            for channel in 0..<3 { pixels[i+channel] = UInt8(Int(pixels[i+channel]) + n) }
        }
        backdrop = c.makeImage()!
    }

    func sky(_ c: CGContext, _ seconds: Double) {
        let t = seconds * 0.43
        c.photo(backdrop, bounds)
        for i in 1...96 {
            let k = Double(i)
            let x = cos(k * 10.245 + 0.009 * t) * 980 + 960
            let y = sin(k * 0.847 + 0.015 * t) * 566 + 540
            let a = 0.26 + 0.15 * sin(1.7 * t + k)
            c.setFillColor(ink(white, a))
            c.fillEllipse(in: square(x, y, 1.7 + cos(k) * 0.85))
        }
        let expand = ease(t, 0, 2.8) - ease(t, 15.14, 16.6)
        c.layer {
            c.translateBy(x: 960, y: 540)
            c.rotate(by: -0.32 - 0.05 * sin(t * 0.7))
            for i in 0..<3 {
                let v = Double(i)
                let rx = 840 + v * 120 + 78 * expand + 17 * sin(t + v)
                let ry = 406 + v * 94 + 98 * expand
                c.setLineWidth(1.6)
                c.setStrokeColor(ink(0xE2EABD, 0.22 - 0.065 * v))
                c.strokeEllipse(in: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry))
                for j in 0..<2 {
                    let phi = 0.31 + v * 1.94 + Double(j) * .pi + t * (0.32 - 0.06 * v)
                    let x = rx * cos(phi)
                    let y = ry * sin(phi)
                    let color = j == 0 ? lime : amber
                    c.shine(x, y, 44 - 7 * v, color, 0.31)
                    c.setFillColor(ink(color))
                    c.fillEllipse(in: square(x, y, 11 - 3 * v))
                }
            }
        }
        for (x,y,r,k) in [(1317.0,245.0,28.0,0.2), (575,795,18,0.9), (1781,721,13,1.3), (671,192,14,2.1)] {
            c.star(x + 13 * sin(t + k), y - 10 * cos(t + k), r * (0.92 + 0.22 * sin(t * 4 + k)),
                   k < 0.8 ? lime : amber, t * 0.38 + k)
        }
    }

    func heading(_ c: CGContext, _ t: Double, _ start: Double, _ end: Double,
                 _ tag: String, _ first: String, _ second: String, size: Double,
                 x: Double = 108, y: Double = 505) {
        let appear = out(t, start, start + 0.64)
        let accent = out(t, start + 0.19, start + 0.93)
        let leave = glide(t, end - 0.41, end)
        let alpha = appear * (1 - leave)
        c.layer(alpha) {
            let base = y + 23 * (1 - appear) - leave * 12
            c.star(x + 13, base - size - 26, 13, lime, t * 0.41)
            c.words(tag.uppercased(), x + 44, base - size - 17, 26, .label, lime, align: 0, tracking: 0.118)
            c.words(first, x, base, size, .title, white, align: 0, tracking: -0.042)
            c.words(second, x - 1, base + 1.075 * size + 22 * (1 - accent), size * 1.06, .italic,
                    lime, align: 0, tracking: -0.05, alpha: accent)
        }
    }

    func opening(_ c: CGContext, _ t: Double) {
        let end = glide(t, 3.60, 4.41)
        let accent = out(t, 0.54, 1.53)
        let y = 535 - end * 24
        c.layer(1 - end) {
            c.photo(logo, square(141, y - 215, 91))
            c.words("Apsio", 193, y - 196, 54, .brand, white, align: 0)
            let one = out(t, 0, 0.84)
            c.words(isRussian ? "Всё своё" : "One key.", 101, y + 28 * (1 - one),
                    isRussian ? 126 : 128, .title, white, align: 0, tracking: -0.049, alpha: 0.7 + 0.3 * one)
            c.words(isRussian ? "под рукой." : "Your space.", 105, y + 137 + 39 * (1 - accent),
                    isRussian ? 117 : 116, .italic, lime, align: 0, tracking: -0.056, alpha: accent)
            let show = glide(t, 1.1, 1.81)
            c.layer(show) {
                c.star(125, y + 232, 15, lime, t * 0.43)
                c.words(isRussian ? "Лаунчер для Mac" : "App launcher for Mac", 160, y + 244, 36,
                        .label, 0xD4D4D1, align: 0, tracking: -0.019)
            }
        }
    }

    func banner(_ c: CGContext, _ t: Double, _ start: Double, _ end: Double,
                _ first: String, _ last: String, _ size: Double = 88) {
        let a = out(t, start, start + 0.76)
        let leave = glide(t, end - 0.44, end)
        let amount = a * (1 - leave)
        c.layer(amount) {
            c.verticalShade(182, 253, 1)
            let line = (first as NSString).size(withAttributes: [.font: Face.title.font(size), .kern: -0.049 * size]).width
            let tail = (last as NSString).size(withAttributes: [.font: Face.italic.font(size * 1.04), .kern: -0.048 * size]).width
            let left = (1920 - line - tail - size * 0.25) / 2
            let y = 146 + (1 - a) * 28 - leave * 15
            c.star(left - 54, y - 31, 19, lime, t * 0.4)
            let len = c.words(first, left, y, size, .title, white, align: 0, tracking: -0.049)
            c.words(last, left + len + size * 0.25, y, size * 1.04, .italic, lime, align: 0, tracking: -0.048)
        }
    }

    func finale(_ c: CGContext, _ t: Double) {
        let enter = ease(t, 34.14, 35.05)
        let settle = ease(t, 34.78, 35.97)
        let x = 960 - 316 * settle
        let lift = 1 - enter
        let y = 479 + 93 * lift
        c.layer(enter) {
            let side = 347 - 188 * lift + 6 * sin((t - 35) * 1.03)
            c.shine(x, y, 397, 0xF7964D, 0.23)
            c.layer {
                c.translateBy(x: x, y: y)
                c.rotate(by: -lift * 0.35)
                c.setShadow(offset: CGSize(width: 0, height: -19), blur: 39, color: ink(0, 0.55))
                c.photo(logo, square(0, 0, side))
            }
            c.layer(settle) {
                c.clip(to: CGRect(x: x + 148, y: 272, width: 774, height: 420))
                c.words("Apsio", 832 - 429 * (1 - settle), 533, 205, .brand, white, align: 0, tracking: -0.049)
            }
        }
        let sign = out(t, 35.83, 36.68)
        let url = isRussian ? "rayout.github.io/apsio/ru/" : "rayout.github.io/apsio/"
        c.layer(sign) {
            let base = 760 + (1 - sign) * 29
            let length = c.words(url, 960, base, 48, .label, white, tracking: -0.019)
            let progress = ease(t, 36.04, 37.03)
            let edge = 960 - length / 2
            c.setFillColor(ink(lime))
            c.addPath(shape(CGRect(x: edge, y: base + 25, width: length * progress, height: 4), 2))
            c.fillPath()
            let shine = 1 - glide(t, 36.81, 37.41)
            c.star(edge + progress * length, base + 27, 16 * shine, lime, t * 2.4)
        }
    }
}
