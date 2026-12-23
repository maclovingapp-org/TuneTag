import Foundation

public enum SupportedFormats {
    /// Grouped for the help page and onboarding.
    public static let groups: [(String, [String])] = [
        ("MPEG and AAC", ["mp3", "mp2", "mp1", "aac"]),
        ("MPEG-4", ["m4a", "m4b", "m4r", "m4p", "mp4", "m4v", "3g2", "3gp"]),
        ("FLAC and Ogg", ["flac", "ogg", "oga", "opus", "spx"]),
        ("PCM and DSD", ["wav", "wave", "aif", "aiff", "aifc", "afc", "dsf", "dff", "dsdiff"]),
        ("Other lossless", ["ape", "wv", "tta", "tak", "ofr", "ofs"]),
        ("Musepack and Windows Media", ["mpc", "mp+", "mpp", "wma", "asf"]),
        ("Matroska", ["mka", "mkv", "webm"]),
        ("Tracker modules (title and comment)", ["mod", "s3m", "it", "xm"]),
        ("Shorten (read and rename only)", ["shn"]),
    ]
    public static let extensions: Set<String> = Set(groups.flatMap(\.1))

    public static func supports(_ url: URL) -> Bool { extensions.contains(url.pathExtension.lowercased()) }

    /// Every supported file in the given files and folders, in Finder order, without duplicates.
    public static func files(in urls: [URL], includeSubfolders: Bool = true) -> [URL] {
        var found: [URL] = []
        var seen = Set<String>()
        func add(_ url: URL) {
            let file = url.standardizedFileURL
            if supports(file), seen.insert(file.path).inserted { found.append(file) }
        }
        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            guard isDirectory.boolValue else { add(url); continue }
            var options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
            if !includeSubfolders { options.insert(.skipsSubdirectoryDescendants) }
            let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: options)
            var inside: [URL] = []
            while let next = walker?.nextObject() as? URL {
                if supports(next), (try? next.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile != false { inside.append(next) }
            }
            inside.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            inside.forEach(add)
        }
        return found
    }
}
