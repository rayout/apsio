import SwiftUI

// The CLT distribution may lack the SwiftUI macro plug-in. Use the property wrapper directly.
typealias ViewState<Value> = SwiftUI.State<Value>

extension MotionOptions {
    func animation(_ effect: MotionEffect, reduceMotion: Bool) -> Animation? {
        let seconds = duration(effect, reduceMotion: reduceMotion)
        guard seconds > 0 else { return nil }
        // Give a full-width slide a readable start, then ease into the next page.
        if effect == .pages { return .timingCurve(0.24, 0.12, 0.25, 1, duration: seconds) }
        return .timingCurve(0.24, 0.80, 0.28, 1, duration: seconds)
    }
}

enum Theme {
    static func color(dark: Int, light: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let night = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(cgColor: ink(night ? dark : light))!
        })
    }

    static let base = color(dark: 0x15161D, light: 0xF9F8F5)
    static let panel = color(dark: 0x272730, light: 0xFFFEFC)
    static let text = color(dark: 0xF9F6F2, light: 0x201E29)
    static let muted = color(dark: 0xB6B7C6, light: 0x585666)
    static let surface = color(dark: 0xFFFFFF, light: 0x221E37)
    static let line = surface.opacity(0.12)
    static let input = color(dark: 0x121219, light: 0xF1EFF0)
    static let gold = color(dark: 0xFFD59C, light: 0x843E0A)
    static let upper = color(dark: 0x1B1B26, light: 0xFFF9F1)
    static let lower = color(dark: 0x101117, light: 0xF4F4FA)
    static let width: CGFloat = 912
    static let height: CGFloat = 638
    static let cell: CGFloat = 106
    static let row: CGFloat = 113
}

struct NightSky: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.upper, Theme.base, Theme.lower],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Theme.color(dark: 0xBA7955, light: 0xECAA62).opacity(0.18), .clear],
                           center: .init(x: 0.02, y: -0.02), startRadius: 2, endRadius: 400)
            RadialGradient(colors: [Theme.color(dark: 0x6C68B9, light: 0xA7A9F2).opacity(0.17), .clear],
                           center: .init(x: 0.91, y: 1.02), startRadius: 5, endRadius: 440)
            Canvas { context, size in
                for index in 0..<90 {
                    let x = CGFloat((index * 619) % 941) / 941 * size.width
                    let y = CGFloat((index * index * 31 + 39) % 757) / 757 * size.height
                    let r: CGFloat = index.isMultiple(of: 9) ? 1.6 : 1
                    let dot = Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r))
                    context.fill(dot, with: .color(Theme.surface.opacity(index.isMultiple(of: 9) ? 0.22 : 0.08)))
                }
                context.translateBy(x: size.width * 0.89, y: size.height * 1.42)
                context.rotate(by: .degrees(-23))
                for i in [0, 17, 61] {
                    let rect = CGRect(x: -660, y: -263, width: 1320, height: 526)
                        .insetBy(dx: CGFloat(-i), dy: CGFloat(-i))
                    context.stroke(Path(ellipseIn: rect), with: .color(Theme.surface.opacity(0.06)), lineWidth: 0.8)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct Press: ButtonStyle {
    var fill: Color = .clear
    var radius: CGFloat = 10
    var border: Color = .clear

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, style: self)
    }

    private struct Face: View {
        let configuration: Configuration
        let style: Press
        @ViewState private var hovered = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: style.radius, style: .continuous)
            configuration.label
                .contentShape(shape)
                .background(style.fill, in: shape)
                .overlay(shape.strokeBorder(style.border).allowsHitTesting(false))
                .overlay(shape.fill(Theme.surface.opacity(enabled && hovered ? 0.075 : 0))
                    .allowsHitTesting(false))
                .opacity(configuration.isPressed ? 0.66 : (enabled ? 1 : 0.4))
                .onHover { hovered = $0 }
        }
    }
}

@MainActor
enum Icons {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        // Enough for two maximum-size pages and the favorites strip.
        cache.countLimit = 144
        return cache
    }()

    static func image(_ app: Installed) -> NSImage {
        if let icon = cache.object(forKey: app.id as NSString) { return icon }
        let icon = NSWorkspace.shared.icon(forFile: app.url.path)
        icon.size = NSSize(width: 80, height: 80)
        cache.setObject(icon, forKey: app.id as NSString)
        return icon
    }

    static func clear() { cache.removeAllObjects() }
}


extension Accent {
    private static let palette = Dictionary(uniqueKeysWithValues: allCases.map {
        ($0, Theme.color(dark: $0.light, light: $0.deep))
    })
    var swatch: Color { Self.palette[self] ?? Theme.gold }
}

extension Session {
    var tint: Color { preferences.desktop.accent.swatch }
}

struct ColorChoices: View {
    @ObservedObject var session: Session
    @Binding var choice: Accent?

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Accent.allCases, id: \.self) { accent in
                Button { choice = accent } label: {
                    Circle().fill(accent == .lime ? Color(cgColor: ink(accent.light)) : accent.swatch)
                        .frame(width: 19, height: 19)
                        .overlay(Circle().strokeBorder(Theme.line, lineWidth: 0.6))
                        .padding(3)
                        .overlay(Circle().strokeBorder(choice == accent ? accent.swatch : .clear, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(session.t(Phrase(rawValue: accent.rawValue)!))
                .help(session.t(Phrase(rawValue: accent.rawValue)!))
                .accessibilityAddTraits(choice == accent ? .isSelected : [])
            }
        }
    }
}
