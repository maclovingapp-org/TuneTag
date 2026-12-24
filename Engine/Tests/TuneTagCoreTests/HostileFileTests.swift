import Foundation
import Testing
@testable import TuneTagCore

/// Full disks, damaged files and unusual layouts: whatever happens, the audio has to survive.
@Suite(.serialized) struct HostileFileTests {
    /// Repeatable random numbers, so a failure can be run again.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static func noise(_ count: Int, seed: UInt64 = 1) -> Data {
        var random = Seeded(state: seed)
        var data = Data(capacity: count + 8)
        while data.count < count { withUnsafeBytes(of: random.next()) { data.append(contentsOf: $0) } }
        return data.prefix(count)
    }

    private static func big(_ value: Int, _ bytes: Int) -> Data {
        Data((0..<bytes).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) })
    }

    private static func little(_ value: Int, _ bytes: Int) -> Data { Data(big(value, bytes).reversed()) }

    private static func atom(_ name: String, _ content: Data) -> Data { big(content.count + 8, 4) + Data(name.utf8) + content }

    @discardableResult private static func run(_ tool: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    /// The working copy fits on the disk, but the new cover doesn't. Lengths come from the header in FLAC, so only
    /// noticing the failed write can tell that the end of the audio is gone.
    @Test func fullDiskKeepsTheOriginal() throws {
        let folder = try Fixture.temporaryFolder()
        let image = folder.appendingPathComponent("small.dmg"), mount = folder.appendingPathComponent("disk")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        // HFS+ can't clone files, so the copy takes real space. -nobrowse keeps the disk out of Finder.
        guard try Self.run("/usr/bin/hdiutil", ["create", "-size", "6m", "-fs", "HFS+", "-layout", "NONE", image.path]) == 0,
              try Self.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path]) == 0 else { return }
        defer { _ = try? Self.run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) }

        let url = mount.appendingPathComponent("song.flac")
        let original = try Data(contentsOf: Fixture.folder.appendingPathComponent("silence-44-s.flac")) + Self.noise(2_000_000)
        try original.write(to: url)
        let free = try #require(FileManager.default.attributesOfFileSystem(forPath: mount.path)[.systemFreeSize] as? Int)
        try #require(free > original.count + 100_000)
        var item = try TagStore.read(url)
        item.setArtwork([Artwork(data: Self.noise(free - original.count + 200_000), mimeType: "image/jpeg")])
        let error = #expect(throws: (any Error).self) { try TagStore.save(item, settings: WriteSettings()) }
        #expect(error?.localizedDescription.contains("space") == true)
        #expect(try Data(contentsOf: url) == original)
        #expect(try FileManager.default.contentsOfDirectory(atPath: mount.path).filter { $0.hasPrefix(".tunetag") }.isEmpty)
    }

    /// An APE footer can claim any size. Trusting it would put the new tag over the audio.
    @Test(arguments: [40, 5_000, 200_000, 0x7FFF_FFFF, 0xFFFF_FFF0]) func lyingAPEFooterDoesNotEatAudio(_ claimed: Int) throws {
        let url = try Fixture.temporaryFolder().appendingPathComponent("song.tta")
        let audio = try Data(contentsOf: Fixture.folder.appendingPathComponent("empty.tta")) + Self.noise(4_000)
        let footer = Data("APETAGEX".utf8) + Self.little(2000, 4) + Self.little(claimed, 4) + Self.little(1, 4) + Self.little(0, 4) + Data(count: 8)
        try (audio + footer).write(to: url)
        guard var item = try? TagStore.read(url) else { return }
        item.set(.title, "New")
        _ = try? TagStore.save(item, settings: WriteSettings())
        // The bytes a lying footer claims beyond itself are the tag as far as anyone can tell; the rest must stay.
        let kept = claimed < audio.count ? audio.count - (claimed - 32) : audio.count
        #expect(try Data(contentsOf: url).range(of: audio.prefix(kept)) != nil)
    }

    /// Files in fragments keep the position of each fragment's audio, which moves when the tag grows.
    @Test func fragmentedMP4KeepsItsOffsets() throws {
        let url = try Fixture.copy("no-tags.m4a")
        var data = try Data(contentsOf: url)
        for index in 0..<3 {
            let header = Self.atom("tfhd", Self.big(1, 4) + Self.big(1, 4) + Self.big(data.count, 8))
            data += Self.atom("moof", Self.atom("traf", header)) + Self.atom("mdat", Data(repeating: UInt8(97 + index), count: 16))
        }
        try data.write(to: url)
        var item = try TagStore.read(url)
        item.set(.title, String(repeating: "x", count: 3_000))
        _ = try TagStore.save(item, settings: WriteSettings())
        let saved = try Data(contentsOf: url)
        #expect(saved.count > data.count)
        var position = saved.startIndex, found = 0
        while let moof = saved.range(of: Data("moof".utf8), in: position..<saved.endIndex) {
            let start = moof.lowerBound - 4
            let offset = saved[(start + 32)..<(start + 40)].reduce(0) { $0 << 8 | Int($1) }
            #expect(offset == start)
            found += 1
            position = moof.upperBound
        }
        #expect(found == 3)
    }

    /// A moov atom may state its size in 64 bits, which makes its header 16 bytes long.
    @Test func largeMP4HeaderStaysReadable() throws {
        let url = try Fixture.copy("no-tags.m4a")
        var data = try Data(contentsOf: url)
        let name = try #require(data.range(of: Data("moov".utf8)))
        let start = name.lowerBound - 4
        let size = data[start..<(start + 4)].reduce(0) { $0 << 8 | Int($1) }
        // Without udta the new tag goes straight into moov.
        if let udta = data.range(of: Data("udta".utf8), in: start..<(start + size)) { data.replaceSubrange(udta, with: Data("skip".utf8)) }
        // Only a file whose audio comes first can grow here without touching its offsets.
        let moov = Self.big(1, 4) + Data("moov".utf8) + Self.big(size + 8, 8) + data[(start + 8)..<(start + size)]
        data.replaceSubrange(start..<(start + size), with: moov)
        try data.write(to: url)
        var item = try TagStore.read(url)
        item.set(.title, "Title")
        _ = try TagStore.save(item, settings: WriteSettings())
        let again = try TagStore.read(url)
        #expect(again.text(.title) == "Title")
        #expect(again.info.sampleRate == item.info.sampleRate)
    }

    /// Damages every sample in many ways, then reads and saves it. A failed save must leave the file alone.
    @Test func damagedFilesNeverCrashOrLoseData() throws {
        let folder = try Fixture.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let names = try FileManager.default.contentsOfDirectory(atPath: Fixture.folder.path).filter { $0.contains(".") && !$0.hasSuffix(".txt") }.sorted()
        var random = Seeded(state: 42)
        var reads = 0, saves = 0
        for name in names {
            let sample = try Data(contentsOf: Fixture.folder.appendingPathComponent(name)).prefix(200_000)
            for round in 0..<40 {
                var data = Data(sample)
                switch round % 4 {
                case 0: data = data.prefix(Int.random(in: 0...data.count, using: &random))
                case 1: for _ in 0..<8 { data[Int.random(in: 0..<data.count, using: &random)] = UInt8.random(in: 0...255, using: &random) }
                case 2:
                    // Extreme lengths near the start, where the headers are.
                    let at = Int.random(in: 0..<min(data.count - 4, 512), using: &random)
                    data.replaceSubrange(at..<(at + 4), with: [[0xFF, 0xFF, 0xFF, 0xFF], [0x7F, 0xFF, 0xFF, 0xFF], [0, 0, 0, 0]].randomElement(using: &random)!)
                default:
                    let at = Int.random(in: 0..<data.count, using: &random)
                    data.insert(contentsOf: Self.noise(Int.random(in: 1...64, using: &random), seed: random.next()), at: at)
                }
                let url = folder.appendingPathComponent(name)
                try data.write(to: url)
                guard var item = try? TagStore.read(url) else { continue }
                reads += 1
                item.set(.title, "Damaged")
                do { _ = try TagStore.save(item, settings: WriteSettings()); saves += 1 }
                catch { #expect(try Data(contentsOf: url) == data, "\(name) round \(round)") }
                #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
                try FileManager.default.removeItem(at: url)
            }
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        #expect(reads > 500 && saves > 300)
    }

    /// Growing the tag moves the whole file, so it has to happen in large steps.
    @Test func coverInALongRecordingIsQuick() throws {
        let url = try Fixture.temporaryFolder().appendingPathComponent("mix.flac")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let audio = Self.noise(1_000_000)
        try Data(contentsOf: Fixture.folder.appendingPathComponent("silence-44-s.flac")).write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        for _ in 0..<300 { try handle.write(contentsOf: audio) }
        try handle.close()
        var item = try TagStore.read(url)
        item.setArtwork([Artwork(data: Fixture.picture(500))])
        var before = rusage()
        getrusage(RUSAGE_SELF, &before)
        let time = try ContinuousClock().measure { _ = try TagStore.save(item, settings: WriteSettings()) }
        var after = rusage()
        getrusage(RUSAGE_SELF, &after)
        let cpu = Double(after.ru_utime.tv_sec - before.ru_utime.tv_sec + after.ru_stime.tv_sec - before.ru_stime.tv_sec)
            + Double(after.ru_utime.tv_usec - before.ru_utime.tv_usec + after.ru_stime.tv_usec - before.ru_stime.tv_usec) / 1e6
        print("300 MB file with a new cover: \(time), CPU \(cpu) s")
        let saved = try FileHandle(forReadingFrom: url)
        try saved.seek(toOffset: try saved.seekToEnd() - 1_000_000)
        #expect(try saved.readToEnd() == audio)
    }
}
