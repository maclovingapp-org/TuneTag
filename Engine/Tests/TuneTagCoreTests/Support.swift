import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import TuneTagCore

enum Fixture {
    static let folder = Bundle.module.resourceURL!.appendingPathComponent("Fixtures")

    /// Copies a sample into a fresh folder, so tests never touch each other or the originals.
    static func copy(_ name: String, as newName: String? = nil, in folder: URL? = nil) throws -> URL {
        let folder = try folder ?? temporaryFolder()
        let url = folder.appendingPathComponent(newName ?? (name as NSString).lastPathComponent)
        try FileManager.default.copyItem(at: Self.folder.appendingPathComponent(name), to: url)
        return url
    }

    static func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("TuneTagTests/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A small solid-colour picture.
    static func picture(_ size: Int = 64, type: String = "public.jpeg", gray: CGFloat = 0.5) -> Data {
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(red: gray, green: 0.2, blue: 0.7, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    static func item(_ path: String = "/Music/a.mp3", _ fields: [TagField: String] = [:], duration: Double = 200) -> AudioItem {
        var info = AudioInfo()
        info.duration = duration
        return AudioItem(url: URL(fileURLWithPath: path), fields: fields.mapValues { [$0] }, artwork: ArtworkSummary(), info: info)
    }
}
