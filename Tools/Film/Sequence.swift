import AppKit

// The camera works in original Retina pixels. Only the camera, chapter titles and
// pointer are animated here. All UI states, including the drag, come from Apsio.
private struct Camera {
    var x, y, scale: Double
    init(_ x: Double, _ y: Double, _ scale: Double) {
        self.x = x
        self.y = y
        self.scale = scale
    }
    var rect: CGRect { CGRect(x: x, y: y, width: 1824 * scale, height: 1276 * scale) }
    func map(_ p: CGPoint) -> CGPoint { point(x + p.x * scale, y + p.y * scale) }
    mutating func move(_ goal: Camera, _ t: Double, _ start: Double, _ stop: Double) {
        let v = ease(t, start, stop)
        x = mix(x, goal.x, v)
        y = mix(y, goal.y, v)
        scale = mix(scale, goal.scale, v)
    }
}

final class Sequence {
    let stage = Stage()
    private var cache = [String: CGImage]()
    private let path: [CGPoint]
    private let noteLength = (isRussian ? "Выбрать обложку" : "Choose cover art").count
    private let dragStart = 12.0
    private let accents = [5.06, 8.44, 12.0, 12.8, 15.94, 18.94, 29.06]

    init() {
        let text = try! String(contentsOf: file(prefix + "drag.txt"), encoding: .utf8)
        path = text.split(separator: "\n").map { line in
            let values = line.split(separator: " ").compactMap { Double($0) }
            return point(values[0], values[1])
        }
        precondition(path.count == 49)
    }

    private func image(_ name: String) -> CGImage {
        if let shot = cache[name] { return shot }
        let shot = load(prefix + name + ".png")
        precondition(shot.width == 1824 && shot.height == 1276, "Use a standard Retina capture")
        // Decoding every full-size drag frame in advance takes hundreds of megabytes.
        if cache.count >= 5 { cache.removeAll(keepingCapacity: true) }
        cache[name] = shot
        return shot
    }

    private func framing(_ t: Double) -> Camera {
        let come = out(t, 0, 1.77)
        var w = Camera(809 - 59 * come, 209 - 54 * come, 0.53 + 0.06 * come + 0.008 * glide(t, 1, 4))
        w.move(Camera(264, 52, 0.764), t, 3.40, 4.93)
        w.move(Camera(159, -208, 1.175), t, 4.97, 5.94)
        w.move(Camera(147, -218, 1.19), t, 5.94, 8.46)
        w.move(Camera(237, 34, 0.792), t, 8.46, 9.52)
        w.move(Camera(-6, -468, 1.244), t, 9.89, 11.32)
        w.move(Camera(-13, -478, 1.26), t, 11.33, 14.19)
        w.move(Camera(154, -222, 1.198), t, 14.23, 15.42)
        w.move(Camera(142, -230, 1.212), t, 15.44, 18.96)
        w.move(Camera(242, 40, 0.786), t, 18.97, 19.98)
        w.move(Camera(563, 205, 1.047), t, 20.48, 21.88)
        w.move(Camera(544, 194, 1.067), t, 21.89, 24.22)
        w.move(Camera(245, 40, 0.784), t, 24.15, 25.16)
        w.move(Camera(388, -61, 0.94), t, 25.30, 26.35)
        w.move(Camera(370, -72, 0.96), t, 26.36, 29.06)
        w.move(Camera(-7, -527, 1.249), t, 29.08, 30.15)
        w.move(Camera(274, 59, 0.752), t, 31.06, 32.40)
        w.move(Camera(291, 71, 0.734), t, 32.40, 34.04)
        w.move(Camera(638, 318, 0.354), t, 34.03, 35.10)
        return w
    }

    private func dragIndex(_ t: Double) -> Int {
        max(0, min(path.count - 1, Int(round((t - dragStart) * Double(fps)))))
    }

    private func picture(_ c: CGContext, _ t: Double, _ rect: CGRect) {
        func cut(_ name: String) { c.photo(image(name), rect) }
        func dissolve(_ a: String, _ b: String, _ start: Double, _ end: Double) {
            cut(a)
            c.photo(image(b), rect, alpha: glide(t, start, end))
        }
        switch t {
        case ..<5.06: cut("start")
        case ..<5.47: dissolve("start", "note0", 5.06, 5.47)
        case ..<8.44:
            let taps = [5.91, 6.04, 6.14, 6.24, 6.34, 6.45, 6.61, 6.72,
                        6.83, 6.94, 7.04, 7.22, 7.33, 7.43, 7.53, 7.64]
            cut("note\(min(noteLength, taps.prefix { t >= $0 }.count))")
        case ..<8.86: dissolve("note\(noteLength)", "noted", 8.44, 8.86)
        case ..<dragStart: cut("noted")
        case ..<12.81: cut("drag\(dragIndex(t))")
        case ..<14.53: cut("group")
        case ..<15.01: dissolve("group", "site0", 14.53, 15.01)
        case ..<15.32: cut("site0")
        case ..<15.94: cut("site1")
        case ..<18.94:
            let taps = [16.15, 16.27, 16.43, 16.54, 16.67, 16.79, 16.91, 17.04]
            cut("title\(taps.prefix { t >= $0 }.count)")
        case ..<19.37: dissolve("title8", "added", 18.94, 19.37)
        case ..<20.66: cut("added")
        case ..<21.04: dissolve("added", "home", 20.66, 21.04)
        case ..<21.25: cut("home")
        case ..<24.13:
            let taps = [21.25, 21.41, 21.57, 21.71, 21.83, 21.99, 22.11, 22.24]
            cut("query\(taps.prefix { t >= $0 }.count)")
        case ..<24.54: dissolve("query8", "located", 24.13, 24.54)
        case ..<25.43: cut("located")
        case ..<25.88: dissolve("located", "manual", 25.43, 25.88)
        case ..<26.84: cut("manual")
        case ..<27.17: dissolve("manual", "order", 26.84, 27.17)
        case ..<29.06: cut("order")
        case ..<29.48: dissolve("order", "frequent", 29.06, 29.48)
        case ..<31.96: cut("frequent")
        case ..<33.36:
            cut("frequent")
            let x = rect.minX - 164 + (rect.width + 328) * glide(t, 31.96, 33.36)
            c.layer {
                c.move(to: point(0, 0))
                c.addLine(to: point(x + 156, 0))
                c.addLine(to: point(x - 156, 1080))
                c.addLine(to: point(0, 1080))
                c.closePath()
                c.clip()
                cut("morning")
            }
            c.drawLinearGradient(gradient([ink(lime, 0), ink(white, 0.9), ink(lime, 0)]),
                                 start: point(x - 25, 532.8), end: point(x + 25, 547.2), options: [])
        default: cut("morning")
        }
    }

    private func window(_ c: CGContext, _ t: Double, _ w: Camera) {
        let amount = 1 - glide(t, 34.06, 34.83)
        guard amount > 0 else { return }
        let rect = w.rect
        let edge = shape(rect, 0.026 * rect.width)
        c.layer(amount) {
            if amount < 1 { c.beginTransparencyLayer(auxiliaryInfo: nil) }
            c.layer {
                c.setShadow(offset: CGSize(width: 0, height: -30), blur: 55, color: ink(0, 0.55))
                c.addPath(edge)
                c.setFillColor(ink(0x17181B))
                c.fillPath()
            }
            c.layer {
                c.addPath(edge)
                c.clip()
                picture(c, t, rect)
            }
            c.setStrokeColor(ink(white, 0.26))
            c.setLineWidth(1.7)
            c.addPath(edge)
            c.strokePath()
            if amount < 1 { c.endTransparencyLayer() }
        }
    }

    private func pointer(_ c: CGContext, _ t: Double, _ w: Camera) {
        func travel(_ a: CGPoint, _ b: CGPoint, _ start: Double, _ end: Double, arc: Double = 33) -> CGPoint {
            let v = ease(t, start, end)
            return point(mix(a.x, b.x, v), mix(a.y, b.y, v) - arc * sin(v * .pi))
        }
        func cursor(_ p: CGPoint, _ start: Double, _ end: Double) {
            let mapped = w.map(p)
            let alpha = glide(t, start, start + 0.21) * (1 - glide(t, end - 0.29, end))
            c.mouse(mapped.x, mapped.y, t, accents, alpha)
        }
        switch t {
        case 3.89...5.43:
            cursor(travel(point(1189, 757), point(1564, 420), 3.96, 4.99), 3.89, 5.43)
        case 7.24...8.85:
            cursor(travel(point(1050, 710), point(isRussian ? 1212 : 1251, 847), 7.33, 8.33), 7.24, 8.85)
        case 10.77...13.91:
            let p = t < dragStart ? travel(point(805, 927), path[0], 10.82, 11.84, arc: 6) :
                t <= 12.8 ? path[dragIndex(t)] : travel(path.last!, point(1135, 849), 12.97, 13.86, arc: 15)
            cursor(p, 10.77, 13.91)
        case 15.36...16.26:
            cursor(travel(point(1254, 716), point(932, 643), 15.36, 15.90), 15.36, 16.26)
        case 17.66...19.32:
            cursor(travel(point(988, 699), point(isRussian ? 1209 : 1248, 804), 17.73, 18.81), 17.66, 19.32)
        case 28...29.44:
            cursor(travel(point(1080, 842), point(1291, 1050), 28.01, 28.98), 28, 29.44)
        default: break
        }
    }

    private func chapters(_ c: CGContext, _ t: Double, _ w: Camera) {
        let dim = glide(t, 5.04, 5.61) - glide(t, 8.49, 8.95)
            + glide(t, 14.54, 15.16) - glide(t, 18.91, 19.49)
            + glide(t, 25.40, 26.08) - glide(t, 29.08, 29.56)
        if dim > 0 {
            let wash = gradient([ink(0x101014), ink(0x101014, 0.98), ink(0x101014, 0)],
                                [0, 0.79, 1])
            c.layer(dim) {
                c.drawLinearGradient(wash, start: .zero, end: point(t > 25 ? 737 : 683, 0), options: [])
                c.shine(109, 583, 580, 0x996145, 0.13)
            }
        }
        if t < 4.5 {
            stage.opening(c, t)
        } else if t < 9 {
            stage.heading(c, t, 5.24, 8.82, isRussian ? "Виджеты" : "Widgets",
                          isRussian ? "Заметка" : "A note", isRussian ? "на день." : "for today.",
                          size: isRussian ? 108 : 111)
        } else if t < 15 {
            stage.banner(c, t, 10.56, 14.65, isRussian ? "Перетащите" : "Drag into",
                         isRussian ? "в группу." : "a group.")
        } else if t < 19.61 {
            stage.heading(c, t, 14.98, 19.19, isRussian ? "Ссылки" : "Shortcuts",
                          isRussian ? "Добавьте" : "Add a", isRussian ? "сайт." : "website.",
                          size: isRussian ? 101 : 116)
        } else if t < 25 {
            stage.heading(c, t, 21.26, 24.59, isRussian ? "Поиск" : "Search",
                          isRussian ? "Сразу" : "Jump to", isRussian ? "к группе." : "the group.",
                          size: isRussian ? 91 : 88, x: 82, y: 465)
            let keys = glide(t, 22.26, 22.79) - glide(t, 24.26, 24.59)
            c.layer(keys) {
                let v = glide(t, 23.89, 24.13) - glide(t, 24.25, 24.47)
                c.key("⌘", 91, 700 + 16 * (1 - keys), 100, v)
                c.key("↩", 207, 700 + 16 * (1 - keys), 120, v)
            }
        } else if t < 29.5 {
            stage.heading(c, t, 25.67, 29.31, isRussian ? "7, 14 или 30 дней" : "7, 14 or 30 days",
                          isRussian ? "Сортировка" : "Most used", isRussian ? "по частоте." : "first.",
                          size: isRussian ? 87 : 104)
            let v = glide(t, 26.35, 26.86) - glide(t, 28.30, 28.82)
            c.layer(v) {
                let rect = CGRect(x: w.x + 426 * w.scale, y: w.y + 727 * w.scale,
                                  width: 973 * w.scale, height: 113 * w.scale)
                c.addPath(shape(rect, 18))
                c.setLineWidth(2.6)
                c.setStrokeColor(ink(lime, 0.87))
                c.strokePath()
            }
        } else if t < 31.96 {
            stage.banner(c, t, 29.69, 31.61, isRussian ? "Запуски за" : "Launches over",
                         isRussian ? "7 дней." : "7 days.", 83)
        }
    }

    func render(_ c: CGContext, _ t: Double) {
        stage.sky(c, t)
        if t < 34.84 {
            let w = framing(t)
            window(c, t, w)
            chapters(c, t, w)
            pointer(c, t, w)
        }
        if t >= 34.14 { stage.finale(c, t) }
    }

    func proof() {
        let times = [0.0, 2.8, 4.88, 6.62, 8.37, 9.69, 11.76, 12.53, 14.10, 15.64, 17.81, 19.85,
                     21.57, 22.94, 24.93, 26.53, 28.14, 30.65, 32.40, 33.25, 33.98, 34.77, 35.92, 38.71]
        let contact = canvas(4 * 480, 6 * 270)
        for (i, time) in times.enumerated() {
            autoreleasepool {
                let c = canvas()
                render(c, time)
                let still = c.makeImage()!
                save(still, to: file(prefix + "check\(i).jpg"))
                contact.photo(still, CGRect(x: i % 4 * 480, y: i / 4 * 270, width: 480, height: 270))
            }
        }
        save(contact.makeImage()!, to: file(prefix + "proof.jpg"))
    }
}
