import Foundation
import ImageIO
import UniformTypeIdentifiers

struct FolderStyle: Equatable, Codable {
    var color: Accent?
    var symbol = ""
    var artwork: FolderArtwork?

    var valid: Bool { symbol.count <= 1 && (symbol.isEmpty || artwork == nil) }
    var isAutomatic: Bool { symbol.isEmpty && artwork == nil }
    func resolvedAccent(_ global: Accent) -> Accent { color ?? global }
}

enum FolderArtwork: Equatable, Codable {
    case preset(FolderIcon)
    case picture(FolderPicture)
}

enum FolderIcon: String, CaseIterable, Codable {
    case artWork, artCode, artDesign, artPhoto
    case artGames, artMusic, artVideo, artChat
    case artWeb, artTools, artFinance, artStudy
    case artFiles, artModeling, artSecurity, artSpace

    var title: Phrase { Phrase(rawValue: rawValue)! }
}

// Only a small, re-rendered bitmap goes into the layout. No file path or bookmark is needed.
struct FolderPicture: Equatable, Codable, Sendable {
    static let formats: [UTType] = [.png, .jpeg, .heic, .heif, .tiff, .webP, .gif]
    static let side = 192
    private static let maxBytes = 32_000_000
    private static let maxBitmapBytes = 160_000
    let png: Data
    var fill: Bool

    init(file url: URL) throws {
        let invalid = Issue(.invalidPicture)
        guard url.isFileURL, (url.host ?? "").isEmpty || url.host == "localhost" else { throw invalid }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true, let size = info.fileSize, size > 0 else { throw invalid }
        guard size <= Self.maxBytes else { throw Issue(.largePicture) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: Self.maxBytes + 1), data.count <= Self.maxBytes else { throw invalid }
        try self.init(data: data, website: false)
    }

    init(data: Data, website: Bool) throws {
        let invalid = Issue(.invalidPicture)
        let formats: [UTType] = website ? [.ico, .png, .jpeg, .gif, .webP] : Self.formats
        guard !data.isEmpty, data.count <= (website ? 524_288 : Self.maxBytes),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source),
              formats.contains(where: { $0.identifier == type as String }),
              let pixels = Self.dimensions(source) else { throw invalid }
        if website && (pixels.width > 2048 || pixels.height > 2048) { throw invalid }
        guard pixels.width <= 50_000, pixels.height <= 50_000,
              pixels.width * pixels.height <= 100_000_000 else { throw Issue(.largePicture) }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.side,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              image.width <= Self.side, image.height <= Self.side,
              let rgb = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw invalid }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = NSMutableData()
        guard let bitmap = context.makeImage(),
              let output = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
        else { throw invalid }
        CGImageDestinationAddImage(output, bitmap, nil)
        guard CGImageDestinationFinalize(output), bytes.length <= Self.maxBitmapBytes else { throw invalid }
        png = bytes as Data
        fill = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
    }

    private static func dimensions(_ source: CGImageSource) -> (width: Int, height: Int)? {
        guard CGImageSourceGetCount(source) > 0,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary)
                as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { return nil }
        return (w, h)
    }

    // Reject oversized, malformed or animated payloads from externally supplied backups.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        png = try container.decode(Data.self, forKey: .png)
        fill = try container.decode(Bool.self, forKey: .fill)
        guard png.count <= Self.maxBitmapBytes,
              let source = CGImageSourceCreateWithData(png as CFData, nil),
              CGImageSourceGetType(source) == UTType.png.identifier as CFString,
              CGImageSourceGetCount(source) == 1, let size = Self.dimensions(source),
              size.width <= Self.side, size.height <= Self.side,
              CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) != nil,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { throw Issue(.badBackup) }
    }
}
