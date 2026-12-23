import AppKit

struct Sequence {
    let stage = Stage()
    let screens: [String: CGImage]
    let marks = [5.86, 6.37, 6.86, 7.36]
    let studio = [9.71, 9.91, 10.08, 10.36, 10.53, 10.72]
    let search = [16.56, 16.79, 17.02, 17.25, 17.46]

    init() {
        let shots = ["start", "new", "ready", "created", "home", "found", "light"] +
            (0..<4).map { "mark\($0)" } + (1...6).map { "type\($0)" } + (1...5).map { "query\($0)" }
        screens = Dictionary(uniqueKeysWithValues: shots.map { name in
            let image = load(prefix + name + ".png")
            precondition(image.width == 1824 && image.height == 1276, "Use the default Retina window")
            return (name, image)
        })
    }

    // Camera positions are specified in the pixel coordinates of the original window.
    func framing(_ t: Double) -> CGRect {
        let row = glide(t, 4.38, 5.79)
        let editor = glide(t, 8.53, 9.48)
        let created = glide(t, 12.64, 13.72)
        let typing = glide(t, 14.37, 16.19)
        let reveal = glide(t, 20.48, 21.84)
        let home = glide(t, 22.71, 24.12)
        let end = glide(t, 27.01, 28.36)
        var s = mix(0.65, 0.716, glide(t, 2.71, 4.12))
        s = mix(s, 1.394 + 0.036 * glide(t, 5.79, 8.62), row)
        s = mix(s, 1.135 + 0.040 * glide(t, 9.5, 12.55), editor)
        s = mix(s, 1.716, created)
        s = mix(s, 1.30 - 0.042 * glide(t, 16.3, 20.48), typing)
        s = mix(s, 1.035, reveal)
        s = mix(s, 0.711 + 0.024 * glide(t, 24.12, 27.1), home)
        s *= 1 - 0.8 * end
        let cx = mix(912, 563, created)
        let cy = mix(mix(638, 715, row), 638, editor) + 60 * created
        let x = mix(960 - cx * s, 708 - 76 * reveal, typing)
        let y = mix(540 - cy * s, 152 + 84 * reveal, typing)
        return CGRect(x: mix(x, 960 - 912 * s, home), y: mix(y, 540 - 638 * s, home),
                      width: s * 1824, height: s * 1276)
    }

    func drawWindow(_ c: CGContext, _ t: Double, _ w: CGRect) {
        let count = marks.filter { t >= $0 }.count
        let letters = studio.filter { t >= $0 }.count
        let typed = search.filter { t >= $0 }.count
        let grid = count == 0 ? "start" : "mark\(count - 1)"
        let modal = t >= 11.33 ? "ready" : letters == 0 ? "new" : "type\(letters)"
        let name: String
        switch t {
        case ..<9.24: name = grid
        case ..<12.60: name = modal
        case ..<15.26: name = "created"
        case ..<20.68: name = typed == 0 ? "home" : "query\(typed)"
        case ..<23.55: name = "found"
        case ..<26.54: name = "home"
        default: name = "light"
        }
        let edge = shape(w, 0.027 * w.width)
        c.layer {
            c.setShadow(offset: CGSize(width: 0, height: -30), blur: 60, color: ink(0, 0.62))
            c.addPath(edge)
            c.setFillColor(ink(0x151519))
            c.fillPath()
        }
        c.layer {
            c.addPath(edge)
            c.clip()
            c.photo(screens[name]!, w)
            if t >= 8.78 && t < 9.24 { c.photo(screens[modal]!, w, alpha: ease(t, 8.78, 9.24)) }
            if t >= 12.60 && t < 13.00 { c.photo(screens[modal]!, w, alpha: 1 - ease(t, 12.60, 13.00)) }
            if t >= 20.68 && t < 21.12 {
                let v = ease(t, 20.68, 21.12)
                c.photo(screens["query5"]!, w, alpha: 1 - v)
            }
            if t >= 23.10 && t < 23.55 { c.photo(screens["home"]!, w, alpha: ease(t, 23.10, 23.55)) }
            if t >= 24.22 && t < 26.54 { lightPass(c, t, w) }
        }
        c.setStrokeColor(ink(white, 0.27))
        c.setLineWidth(1.7)
        c.addPath(edge)
        c.strokePath()
    }

    func lightPass(_ c: CGContext, _ t: Double, _ w: CGRect) {
        let v = glide(t, 24.22, 26.54)
        let x = w.minX - 240 + (w.width + 480) * v
        c.layer {
            c.move(to: point(0, 0))
            c.addLine(to: point(x + 190, 0))
            c.addLine(to: point(x - 190, 1080))
            c.addLine(to: point(0, 1080))
            c.closePath()
            c.clip()
            c.photo(screens["light"]!, w)
        }
        let edge = gradient([ink(lime, 0), ink(lime, 0.65), ink(white), ink(white, 0.14), ink(lime, 0)],
                            [0, 0.4, 0.5, 0.61, 1])
        c.drawLinearGradient(edge, start: point(x - 20, 533), end: point(x + 20, 547), options: [])
        let y = 110 + 830 * v
        let sx = x + (540 - y) * 380 / 1080
        c.shine(sx, y, 122, 0xFFFFCF, 0.77)
        c.star(sx, y, 48, 0xFFFFFF, v * .pi / 2)
    }

    func selection(_ c: CGContext, _ t: Double, _ w: CGRect) {
        let enter = glide(t, 4.75, 5.62)
        let exit = glide(t, 8.60, 9.04)
        let alpha = enter * (1 - exit)
        c.verticalShade(239, 363, 0.993 * alpha)
        c.verticalShade(851, 745, 0.983 * alpha)
        c.layer(alpha) {
            let y = 207 + 60 * (1 - enter) - 48 * exit
            let center = isRussian ? 1003.0 : 955.0
            c.words(isRussian ? "Соберите" : "Group", center - 16, y, isRussian ? 104 : 116,
                    .title, white, align: 1, tracking: -0.032)
            c.words(isRussian ? "в папку." : "apps.", center + 16, y, isRussian ? 108 : 121,
                    .italic, lime, align: 0, tracking: -0.035)
            let next = glide(t, 7.60, 8.09)
            let base = 900 + 58 * (1 - enter) + 40 * exit
            let press = glide(t, 8.43, 8.63) - glide(t, 8.75, 8.96)
            c.key("⌘", mix(805, 848, next), base, 106, press)
            if next < 1 {
                c.words(isRussian ? "+ клик" : "+ click", 932, base + 18 + next * 36, 54, .label, white,
                        align: 0, alpha: clamp(1 - next * 1.75))
            }
            if next > 0.45 {
                c.layer((next - 0.45) / 0.55) {
                    c.key("N", 968, base + 40 * (1 - next), 102, press)
                }
            }
        }
        let s = w.width / 1824
        var position = 0.0
        var bob = 0.0
        for tap in marks.dropFirst() {
            let f = glide(t, tap - 0.40, tap)
            position += f
            bob += sin(.pi * f) * 22
        }
        let move = glide(t, 4.94, marks[0])
        let mx = w.minX + s * (516 + 282.4 * position)
        let my = w.minY + 710 * s - bob
        c.mouse(mx + 248 * (1 - move), my + 307 * (1 - move), t, marks, enter * (1 - glide(t, 7.57, 8.08)))
    }

    func creation(_ c: CGContext, _ t: Double, _ w: CGRect) {
        let design = glide(t, 10.66, 11.33)
        let create = glide(t, 11.57, 12.49)
        let mx = mix(mix(991, 746, design), isRussian ? 1260 : 1271, create)
        let my = mix(mix(444, 716, design), 960, create) - 40 * sin(create * .pi)
        let a = glide(t, 10.6, 11.12) * (1 - glide(t, 12.73, 13.04))
        c.mouse(w.minX + w.width * mx / 1824, w.minY + w.height * my / 1276, t, [11.33, 12.60], a)
        if t >= 12.94 {
            let shine = sin(.pi * clamp((t - 12.94) / 1.46))
            let x = w.minX + 488 * w.width / 1824
            let y = w.minY + 681 * w.height / 1276
            c.star(x + 124, y - 116, 30 * shine, lime, t)
            c.star(x - 135, y - 61, 17 * shine, amber, -t)
        }
    }

    func finding(_ c: CGContext, _ t: Double) {
        func title(_ line1: String, _ line2: String, _ start: Double, _ stop: Double, _ y: Double, keys: Bool) {
            let quit = glide(t, stop - 0.52, stop)
            let one = glide(t, start, start + 0.77)
            let two = glide(t, start + 0.15, start + 0.97)
            let x = 89 - 32 * quit
            c.words(line1, x, y + 56 * (1 - one) - 34 * quit, isRussian ? 107 : 124,
                    .title, white, align: 0, tracking: -0.035, alpha: one * (1 - quit))
            c.words(line2, x - 4, y + 135 + 64 * (1 - two) - 24 * quit, isRussian ? 111 : 129,
                    .italic, lime, align: 0, tracking: -0.042, alpha: two * (1 - quit))
            if keys {
                let a = glide(t, start + 0.39, start + 1.11)
                let press = glide(t, 20.44, 20.67) - glide(t, 20.92, 21.25)
                let base = y + 281 + 34 * (1 - a)
                c.layer(a * (1 - quit)) {
                    c.key("⌘", x + 7, base, 103, press)
                    c.key("Return", x + 127, base, 206, press)
                }
            }
        }
        if t < 18.99 {
            title(isRussian ? "Поиск" : "Type to", isRussian ? "по имени." : "find it.", 15.43, 18.99, 491, keys: false)
        } else {
            title(isRussian ? "Показать" : "Jump to", isRussian ? "в сетке." : "its spot.", 18.99, 23.00, 420, keys: true)
        }
    }

    func render(_ c: CGContext, _ t: Double) {
        let w = framing(t)
        if !w.contains(bounds) || t < 4.42 || t >= 27 { stage.sky(c, t) }
        if t > 2.9 && t < 28.27 {
            let alpha = glide(t, 2.90, 3.95) * (1 - glide(t, 27.30, 28.27))
            if alpha < 1 {
                c.layer(alpha) {
                    c.beginTransparencyLayer(auxiliaryInfo: nil)
                    drawWindow(c, t, w)
                    c.endTransparencyLayer()
                }
            } else { drawWindow(c, t, w) }
        }
        if t < 4.28 { stage.intro(c, t, w) }
        if t > 4.75 && t < 9.04 { selection(c, t, w) }
        if t > 10.6 && t < 14.42 { creation(c, t, w) }
        if t > 15.43 && t < 23.01 { finding(c, t) }
        if t > 27.3 { stage.finale(c, t) }
    }
}
