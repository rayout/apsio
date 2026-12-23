import AppKit

// The opening satellites are the same six built-in apps as the corners of the first grid.
struct Satellite {
    let image: CGImage
    let x, y, size, angle, targetX, targetY: Double
    init(_ name: String, _ x: Double, _ y: Double, _ size: Double, _ angle: Double, _ col: Int, _ row: Int) {
        let path = name == "Safari" ? "/Applications/Safari.app" : "/System/Applications/\(name).app"
        let bundle = Bundle(path: path)!
        let iconName = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as! String
        let icon = NSImage(contentsOf: bundle.url(forResource: iconName, withExtension: "icns")!)!
        var rect = square(256, 256, 512)
        icon.size = rect.size
        image = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
        self.x = x
        self.y = y
        self.size = size
        self.angle = angle
        targetX = 206 + Double(col) * 282.4
        targetY = 382 + Double(row) * 300
    }
}

struct Stage {
    let satellites = [
        Satellite("Safari", 395, 230, 268, -0.21, 0, 0),
        Satellite("Photos", 1490, 182, 212, 0.18, 5, 0),
        Satellite("Music", 170, 606, 186, -0.08, 0, 1),
        Satellite("Maps", 1732, 495, 286, 0.21, 5, 1),
        Satellite("Reminders", 459, 870, 222, 0.13, 0, 2),
        Satellite("System Settings", 1488, 866, 204, -0.17, 5, 2)
    ]
    let backdrop: CGImage
    let logo = load("ProjectResume.iconset/icon_512x512@2x.png")

    init() {
        let c = canvas()
        c.setFillColor(ink(0x0F1014))
        c.fill(bounds)
        c.shine(1540, 45, 870, 0x9EBC3C, 0.23)
        c.shine(1890, 950, 930, 0x6747A7, 0.18)
        c.shine(125, 730, 805, 0xDB733D, 0.21)
        c.shine(390, -155, 625, 0x7967B9, 0.2)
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
        let t = seconds * 0.54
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
                c.setStrokeColor(ink(0xE2EABD, 0.24 - 0.07 * v))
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
        for (x,y,r,k) in [(1317.0,245.0,28.0,0.2), (575,795,18,0.9), (1781,721,13,1.3), (170,362,14,2.1)] {
            c.star(x + 13 * sin(t + k), y - 10 * cos(t + k), r * (0.92 + 0.22 * sin(t * 4 + k)),
                   k < 0.8 ? lime : amber, t * 0.38 + k)
        }
    }

    func intro(_ c: CGContext, _ seconds: Double, _ window: CGRect) {
        let t = seconds * 0.63
        let end = glide(t, 1.48, 1.98)
        c.layer(1 - end) {
            c.translateBy(x: 960, y: 540 + end * 40)
            let scale = 1 - end * 0.12 + t * 0.014
            c.scaleBy(x: scale, y: scale)
            let a = glide(t, -0.27, 0.44)
            let b = glide(t, 0.25, 0.86)
            c.words(isRussian ? "Всё на" : "Your apps.", 0, -32 + 68 * (1 - a), 168, .title, white, tracking: -0.032, alpha: a)
            c.words(isRussian ? "своём месте." : "Your layout.", -7, 152 + 72 * (1 - b), isRussian ? 151 : 170, .italic, lime, tracking: -0.047, alpha: b)
        }
        for (index, item) in satellites.enumerated() {
            let k = Double(index)
            let angle = -0.12 + 0.125 * t + 0.035 * sin(t + k)
            let initialX = item.x - 960
            let initialY = item.y - 540
            let appear = glide(t, -0.33 + 0.025 * k, 0.48 + 0.035 * k)
            let p = glide(t, 1.46 + 0.026 * k, 2.36 + 0.027 * k)
            let radius = 1.22 - 0.22 * appear
            let nx = 960 + radius * (initialX * cos(angle) - initialY * sin(angle))
            let ny = 540 + radius * (initialX * sin(angle) + initialY * cos(angle))
            let x = mix(nx, window.minX + item.targetX * window.width / 1824, p)
            let y = mix(ny, window.minY + item.targetY * window.width / 1824, p)
            let side = mix(item.size * (1 + sin(3 * t + k) * 0.03), 160 * window.width / 1824, p)
            c.layer(1 - ease(t, 2.38 + k * 0.026, 2.53 + k * 0.026)) {
                c.translateBy(x: x, y: y)
                c.rotate(by: (item.angle + 0.06 * sin(2 * t + k) + 0.45 * (1 - appear)) * (1 - p))
                c.setShadow(offset: CGSize(width: 0, height: -19), blur: 25, color: ink(0, 0.4 * (1 - p)))
                c.photo(item.image, square(0, 0, side))
            }
        }
    }

    func finale(_ c: CGContext, _ t: Double) {
        let arrive = glide(t, 27.3, 28.5)
        let expand = glide(t, 28.12, 29.37)
        let x = 960 - expand * 340
        let side = (383 + 3 * (t - 29)) * arrive
        let y = 511 + 47 * (1 - arrive)
        let label = glide(t, 28.84, 29.82)
        c.layer(expand) {
            c.clip(to: CGRect(x: x + 165, y: 310, width: 950, height: 450))
            c.words("Apsio", 821 - 450 * (1 - expand), 532, 213, .brand, white, align: 0, tracking: -0.045)
            c.words(isRussian ? "Лаунчер для Mac" : "App launcher for Mac", 835, 633 + (1 - label) * 35, 52, .label, white,
                    align: 0, tracking: -0.02, alpha: label)
        }
        c.layer(arrive) {
            c.shine(x, y, 352, 0xF7964D, 0.21)
            c.translateBy(x: x, y: y)
            c.rotate(by: 0.4 * (arrive - 1))
            c.setShadow(offset: CGSize(width: 0, height: -20), blur: 35, color: ink(0, 0.56))
            c.photo(logo, square(0, 0, side))
        }
        let sign = glide(t, 29.35, 30.13)
        let base = 887 + 32 * (1 - sign)
        let address = isRussian ? "rayout.github.io/apsio/ru/" : "rayout.github.io/apsio/"
        let len = c.words(address, 960, base, 50, .label, white, tracking: -0.018, alpha: sign)
        let dash = glide(t, 29.70, 30.42)
        c.addPath(shape(CGRect(x: 960 - len * 0.5, y: base + 26, width: dash * len, height: 4), 2))
        c.setFillColor(ink(lime))
        c.fillPath()
    }
}
