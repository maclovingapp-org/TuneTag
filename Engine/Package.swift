// swift-tools-version: 6.2
import PackageDescription

let tagLibDirectories = [
    "", "toolkit", "ape", "asf", "dsdiff", "dsf", "flac", "it", "matroska", "matroska/ebml", "mod", "mp4", "mpc",
    "mpeg", "mpeg/id3v1", "mpeg/id3v2", "mpeg/id3v2/frames", "ogg", "ogg/flac", "ogg/opus", "ogg/speex", "ogg/vorbis",
    "riff", "riff/aiff", "riff/wav", "s3m", "shorten", "trueaudio", "wavpack", "xm",
]

let package = Package(
    name: "TuneTagEngine",
    platforms: [.macOS(.v26)],
    products: [.library(name: "TuneTagCore", targets: ["TuneTagCore"])],
    targets: [
        .target(
            name: "CTagLib",
            exclude: ["COPYING.MPL", "COPYING.LGPL", "AUTHORS", "SOURCE.txt", "utfcpp/LICENSE",
                      "taglib/toolkit/propertymapping.dox", "taglib/toolkit/tmap.tcc", "taglib/toolkit/tlist.tcc"],
            sources: ["taglib"],
            cxxSettings: [.define("TAGLIB_STATIC"), .define("HAVE_ZLIB"), .headerSearchPath("utfcpp")]
                + tagLibDirectories.map { .headerSearchPath("taglib/\($0)") },
            linkerSettings: [.linkedLibrary("z")]
        ),
        .target(
            name: "TagBridge",
            dependencies: ["CTagLib"],
            cxxSettings: [.define("TAGLIB_STATIC")]
                + tagLibDirectories.map { .headerSearchPath("../CTagLib/taglib/\($0)") }
        ),
        .target(name: "TuneTagCore", dependencies: ["TagBridge"]),
        .testTarget(name: "TuneTagCoreTests", dependencies: ["TuneTagCore"], resources: [.copy("Fixtures")]),
    ],
    cxxLanguageStandard: .cxx17
)
