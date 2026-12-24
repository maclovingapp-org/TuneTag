import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One embedded picture.
public struct Artwork: Hashable, Sendable, Codable {
    public var data: Data
    public var mimeType: String
    public var kind: String
    public var caption: String

    public static let frontCover = "Front Cover"

    public init(data: Data, mimeType: String? = nil, kind: String = Artwork.frontCover, caption: String = "") {
        self.data = data
        self.mimeType = mimeType ?? ArtworkTools.mimeType(of: data)
        self.kind = kind.isEmpty ? "Other" : kind
        self.caption = caption
    }
}

/// What the file list knows about a file's artwork without keeping the images in memory.
public struct ArtworkSummary: Hashable, Sendable, Codable {
    public var count = 0
    public var byteCount = 0
    public var width = 0
    public var height = 0
    /// Identifies the set of pictures, so files with the same cover compare equal.
    public var digest = ""

    public init() {}

    public init(_ pictures: [Artwork]) {
        count = pictures.count
        guard let first = pictures.first(where: { $0.kind == Artwork.frontCover }) ?? pictures.first else { return }
        byteCount = first.data.count
        if let size = ArtworkTools.pixelSize(of: first.data) { (width, height) = size }
        var hash = SHA256()
        for picture in pictures {
            hash.update(data: Data(picture.kind.utf8))
            hash.update(data: Data(picture.caption.utf8))
            hash.update(data: picture.data)
        }
        digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

public enum ArtworkTools {
    public static func mimeType(of data: Data) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              let mime = UTType(type)?.preferredMIMEType else { return "image/jpeg" }
        return mime
    }

    public static func isImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0 && CGImageSourceGetType(source) != nil
    }

    public static func pixelSize(of data: Data) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }

    /// More pixels than any cover has. A picture of a few KB can claim a size that takes gigabytes to decode.
    static let mostPixels = 200_000_000

    private static func canDecode(_ size: (Int, Int)) -> Bool {
        let (pixels, overflow) = size.0.multipliedReportingOverflow(by: size.1)
        return size.0 > 0 && size.1 > 0 && !overflow && pixels <= mostPixels
    }

    /// A small version to show on screen, or nil when the data isn't a picture that can be decoded safely.
    public static func thumbnail(of data: Data, maxPixels: Int) -> CGImage? {
        guard let size = pixelSize(of: data), canDecode(size),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }

    public static func fileExtension(for mimeType: String) -> String {
        if mimeType == "image/jpeg" || mimeType == "image/jpg" { return "jpg" }
        return UTType(mimeType: mimeType)?.preferredFilenameExtension ?? "jpg"
    }

    /// Makes the longest side at most `maxPixels` and stores it as JPEG. Images that already fit and are JPEG
    /// (or PNG, unless `forceJPEG`) come back unchanged.
    public static func resized(_ artwork: Artwork, maxPixels: Int, quality: Double = 0.88, forceJPEG: Bool = false) -> Artwork {
        guard let size = pixelSize(of: artwork.data), canDecode(size) else { return artwork }
        let accepted = artwork.mimeType == "image/jpeg" || (artwork.mimeType == "image/png" && !forceJPEG)
        if max(size.0, size.1) <= maxPixels && accepted { return artwork }
        guard let source = CGImageSourceCreateWithData(artwork.data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: min(maxPixels, max(size.0, size.1)),
              ] as CFDictionary) else { return artwork }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            return artwork
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return artwork }
        return Artwork(data: output as Data, mimeType: "image/jpeg", kind: artwork.kind, caption: artwork.caption)
    }

    /// Image files people keep next to an album, best first.
    public static func folderImage(in folder: URL) -> URL? {
        let names = ["cover", "folder", "front", "album", "albumart", "artwork"]
        let extensions = ["jpg", "jpeg", "png", "webp", "heic"]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return nil }
        let images = files.filter { extensions.contains($0.pathExtension.lowercased()) }
        for name in names {
            if let match = images.first(where: { $0.deletingPathExtension().lastPathComponent.lowercased() == name }) { return match }
        }
        return nil
    }
}
