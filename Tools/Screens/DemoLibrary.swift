import AppKit
import TuneTagCore

/// A made-up music library, written to real files so the app reads it the normal way.
enum DemoLibrary {
    private struct Album {
        let artist, title, genre, year: String
        let tracks: [String]
        let sample: String
    }

    private static let albums = [
        Album(artist: "Harbour Lights", title: "Slow Tide", genre: "Indie Folk", year: "2024",
              tracks: ["Low Water", "Paper Boats", "The Lamplighter", "Salt on the Window", "Anchor Street", "Morning Ferry"], sample: "silence-44-s.flac"),
        Album(artist: "Nora Vance", title: "Night Bus Sessions", genre: "Jazz", year: "2021",
              tracks: ["Last Stop", "Blue Transfer", "Window Seat", "Rain at Terminal Two"], sample: "xing.mp3"),
        Album(artist: "Glass Orchard", title: "Static Bloom", genre: "Electronic", year: "2023",
              tracks: ["Seedling", "Voltage Garden", "Pollen", "Greenhouse", "Afterglow"], sample: "has-tags.m4a"),
    ]

    /// With `untidy`, one album sits in Downloads under the kind of names files often arrive with.
    static func make(samples: URL, in folder: URL, untidy: Bool = false) throws -> [URL] {
        try? FileManager.default.removeItem(at: folder)
        var urls: [URL] = []
        for album in albums {
            let isUntidy = untidy && album.genre == "Jazz"
            let place = folder.appendingPathComponent(isUntidy ? "Downloads" : "\(album.artist)/\(album.title)", isDirectory: true)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            let cover = Artwork(data: draw(album))
            let sample = samples.appendingPathComponent(album.sample)
            for (index, track) in album.tracks.enumerated() {
                let name = isUntidy ? "\(album.artist)_\(track)_(\(index + 1))".lowercased().replacingOccurrences(of: " ", with: "_") : String(format: "%02d %@", index + 1, track)
                let url = place.appendingPathComponent("\(name).\(sample.pathExtension)")
                // The listing script makes one file per track, so lengths differ as they do on a real album.
                let own = samples.appendingPathComponent("\(sample.deletingPathExtension().lastPathComponent)-\(index + 1).\(sample.pathExtension)")
                try FileManager.default.copyItem(at: FileManager.default.fileExists(atPath: own.path) ? own : sample, to: url)
                var item = try TagStore.read(url)
                for field in item.savedFields.keys { item.set(field, []) }
                item.set(.title, track)
                item.set(.artist, album.artist)
                item.set(.album, album.title)
                item.set(.genre, album.genre)
                item.set(.date, album.year)
                item.set(.track, "\(index + 1)")
                item.set(.trackTotal, "\(album.tracks.count)")
                item.set(.composer, album.artist)
                item.set(.producer, "Ines Okafor")
                if index == 0 { item.set(.lyrics, "The water’s low, the boats lean in,\nthe harbour hums a quiet hymn.\n\nWe wait for morning, you and I,\nand count the lamps along the sky.") }
                item.setArtwork([cover])
                _ = try TagStore.save(item, settings: WriteSettings())
                urls.append(url)
            }
        }
        // Loose files that need work.
        let loose = folder.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: loose, withIntermediateDirectories: true)
        for name in ["harbour_lights-anchor_street_(live).mp3", "track 07 final MASTER.mp3"] {
            let url = loose.appendingPathComponent(name)
            try FileManager.default.copyItem(at: samples.appendingPathComponent("xing.mp3"), to: url)
            urls.append(url)
        }
        return urls
    }

    private static func draw(_ album: Album) -> Data {
        let size: CGFloat = 1000
        let context = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
        }
        let all = NSRect(x: 0, y: 0, width: size, height: size)
        switch album.genre {
        case "Indie Folk":
            // A low sun over the sea.
            NSGradient(colors: [color(0xF3B98B), color(0xF6DFC0)])!.draw(in: all, angle: 90)
            color(0xE4683F).setFill()
            NSBezierPath(ovalIn: NSRect(x: 330, y: 430, width: 340, height: 340)).fill()
            for (row, hex) in [0x7FA9A8, 0x4F858B, 0x2E626D, 0x17414F].enumerated() {
                let wave = NSBezierPath()
                wave.move(to: .zero)
                for x in stride(from: CGFloat(0), through: size, by: 10) {
                    wave.line(to: NSPoint(x: x, y: 540 - CGFloat(row) * 130 + sin(x / 105 + CGFloat(row) * 1.7) * 26))
                }
                wave.line(to: NSPoint(x: size, y: 0))
                color(hex).setFill()
                wave.fill()
            }
        case "Jazz":
            // Lit windows of a bus at night.
            color(0x141B34).setFill(); all.fill()
            color(0xF2C14E).setFill()
            NSBezierPath(ovalIn: NSRect(x: 700, y: 730, width: 130, height: 130)).fill()
            color(0xB5304A).setFill()
            NSBezierPath(roundedRect: NSRect(x: -80, y: 240, width: 960, height: 400), xRadius: 70, yRadius: 70).fill()
            for index in 0..<4 {
                color(index == 2 ? 0x5B1F38 : 0xFFD98A).setFill()
                NSBezierPath(roundedRect: NSRect(x: 40 + index * 205, y: 400, width: 165, height: 170), xRadius: 24, yRadius: 24).fill()
            }
            for x in [130, 610] {
                color(0x0B1022).setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: 165, width: 170, height: 170)).fill()
                color(0x8A93B5).setFill(); NSBezierPath(ovalIn: NSRect(x: x + 55, y: 220, width: 60, height: 60)).fill()
            }
        default:
            // A flower of flat petals.
            color(0xF4EBDD).setFill(); all.fill()
            for index in 0..<10 {
                NSGraphicsContext.saveGraphicsState()
                let turn = NSAffineTransform()
                turn.translateX(by: size / 2, yBy: size / 2)
                turn.rotate(byDegrees: CGFloat(index) * 36)
                turn.concat()
                color(index.isMultiple(of: 2) ? 0xE84F7D : 0x6A4BC4, 0.86).setFill()
                NSBezierPath(ovalIn: NSRect(x: -85, y: 90, width: 170, height: 330)).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            color(0xF6B73C).setFill()
            NSBezierPath(ovalIn: NSRect(x: 390, y: 390, width: 220, height: 220)).fill()
        }
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.9])!
    }
}
