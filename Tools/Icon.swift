import CoreGraphics
import Foundation
import ImageIO

@main
struct Icon {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let size = points * scale
                let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.translateBy(x: 0, y: CGFloat(size))
                context.scaleBy(x: 1, y: -1)
                Orbit(c: context, tint: .honey).draw(size: CGFloat(size), icon: true)
                let suffix = scale == 1 ? "" : "@2x"
                let url = folder.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
                let out = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(out, context.makeImage()!, nil)
                guard CGImageDestinationFinalize(out) else { throw Issue("Не удалось создать значок.") }
            }
        }
    }
}
