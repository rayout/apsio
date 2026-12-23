import SwiftUI

@MainActor
enum FolderImages {
    private static let marks: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 4 * 1024 * 1024
        return cache
    }()

    static func preset(_ icon: FolderIcon, accent: Accent) -> NSImage? {
        let key = (icon.rawValue + "-" + accent.rawValue) as NSString
        if let cached = marks.object(forKey: key) { return cached }
        let side = 192
        guard let rgb = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        canvas.translateBy(x: 0, y: CGFloat(side))
        canvas.scaleBy(x: 1, y: -1)
        FolderMark(c: canvas, accent: accent).draw(icon, side: CGFloat(side))
        guard let bitmap = canvas.makeImage() else { return nil }
        let image = NSImage(cgImage: bitmap, size: NSSize(width: side, height: side))
        marks.setObject(image, forKey: key, cost: canvas.bytesPerRow * side)
        return image
    }

    private static let pictures: NSCache<NSData, NSImage> = {
        let cache = NSCache<NSData, NSImage>()
        cache.totalCostLimit = 6 * 1024 * 1024
        return cache
    }()

    static func image(_ picture: FolderPicture) -> NSImage? {
        let key = picture.png as NSData
        if let cached = pictures.object(forKey: key) { return cached }
        guard let decoded = NSImage(data: picture.png) else { return nil }
        let bytes = FolderPicture.side * FolderPicture.side * 4 + key.length
        pictures.setObject(decoded, forKey: key, cost: bytes)
        return decoded
    }

    static func clear() {
        pictures.removeAllObjects()
        marks.removeAllObjects()
    }
}

struct FolderBadge: View {
    @ObservedObject var session: Session
    let style: FolderStyle
    let children: [String]
    let side: CGFloat

    var body: some View {
        ZStack {
            FolderFace(style: style, accent: session.preferences.desktop.accent)
            if style.isAutomatic && !children.isEmpty {
                VStack(spacing: 0) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<2, id: \.self) { column in
                                child(at: row * 2 + column).frame(width: 26, height: 26)
                            }
                        }
                    }
                }
            } else if style.isAutomatic {
                Image(systemName: "folder").font(.system(size: 27)).foregroundStyle(session.tint)
            }
        }
        .frame(width: 62, height: 62)
        .scaleEffect(side / 62)
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func child(at index: Int) -> some View {
        if !children.indices.contains(index) {
            Color.clear
        } else if let app = session.apps[children[index]] {
            Image(nsImage: Icons.image(app)).resizable().interpolation(.high)
        } else if let child = session.layout.styles?[children[index]], !child.isAutomatic {
            FolderFace(style: child, accent: session.preferences.desktop.accent)
                .frame(width: 62, height: 62).scaleEffect(22 / 62)
        } else {
            Image(systemName: "folder.fill").foregroundStyle(session.tint)
        }
    }
}

private struct FolderFace: View {
    let style: FolderStyle
    let accent: Accent
    private let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        ZStack {
            if !standalone {
                let color = style.color?.swatch ?? Theme.surface
                shape.fill(LinearGradient(colors: [color.opacity(style.color == nil ? 0.21 : 0.69),
                                                   color.opacity(style.color == nil ? 0.075 : 0.28)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.stroke(Theme.line)
            }
            switch style.artwork {
            case .preset(let icon):
                if let image = FolderImages.preset(icon, accent: style.resolvedAccent(accent)) {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                } else {
                    Image(systemName: "folder.fill").font(.system(size: 31)).foregroundStyle(accent.swatch)
                }
            case .picture(let picture):
                if let image = FolderImages.image(picture) {
                    if picture.fill {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                            .frame(width: 62, height: 62).clipShape(shape)
                            .overlay(shape.strokeBorder(style.color?.swatch ?? Theme.line,
                                                        lineWidth: style.color == nil ? 1 : 2))
                    } else {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                            .padding(standalone ? 0 : 5)
                    }
                }
            case nil:
                if !style.symbol.isEmpty {
                    Text(style.symbol).font(.system(size: 32, weight: .medium))
                }
            }
        }
    }

    private var standalone: Bool {
        if case .preset = style.artwork { return true }
        return style.artwork != nil && style.color == nil
    }
}
