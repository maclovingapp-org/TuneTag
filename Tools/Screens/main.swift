import AppKit
import MaclovingOnboarding
import SwiftUI
import TuneTagCore

// Renders the app's screens and onboarding pages to PNG in light and dark. Windows are placed far outside every
// display and never activated, so nothing appears on screen and focus stays where it is.
//   Screens <samples folder> <icon.png> <output folder> [only names containing this]

let arguments = CommandLine.arguments
guard arguments.count >= 4, let icon = NSImage(contentsOfFile: arguments[2]) else {
    FileHandle.standardError.write(Data("usage: Screens <samples folder> <icon.png> <output folder> [filter]\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: arguments[3], isDirectory: true)
let filter = arguments.count > 4 ? arguments[4] : ""
if arguments[3] != "--check" { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }

/// Draws controls as in the front app. The real app is never activated.
final class ScreensApplication: NSApplication {
    override var isActive: Bool { true }
}

let app = ScreensApplication.shared
app.setActivationPolicy(.prohibited)
app.applicationIconImage = icon
MaclovingOnboarding.previewAppName = "TuneTag"

/// Draws controls as in the key window, and may sit outside the displays.
final class OffscreenWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    // AppKit asks these when it draws the title bar buttons and prominent buttons.
    @objc func hasKeyAppearance() -> Bool { true }
    @objc func hasMainAppearance() -> Bool { true }
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func _hasActiveControls() -> Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

func run(_ operation: @escaping () async -> Void) {
    var finished = false
    Task { await operation(); finished = true }
    while !finished { wait(0.02) }
}

/// Captures this process's own window, so glass and materials are included. Needs no screen recording permission.
func capture(_ window: NSWindow) -> CGImage? {
    typealias Function = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
    let create = unsafeBitCast(symbol, to: Function.self)
    return create(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?.takeRetainedValue()
}

func render(_ name: String, size: NSSize, seconds: Double = 0.7, _ content: some View) {
    guard filter == "listing" || filter.isEmpty || filter.split(separator: ",").contains(where: name.hasPrefix) else { return }
    for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        let window = OffscreenWindow(contentRect: NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: size),
                                     styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = NSHostingView(rootView: content.environment(\.controlActiveState, .key))
        window.setContentSize(size)
        window.orderBack(nil)
        wait(seconds)
        if let image = capture(window), let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
            try? data.write(to: output.appendingPathComponent("\(name)-\(label).png"))
        } else { print("couldn't capture \(name)") }
        window.orderOut(nil)
        window.contentView = nil
    }
    print(name)
}

if arguments[3] == "--check" {
    run { try? await WindowChecks(samples: URL(fileURLWithPath: arguments[1], isDirectory: true)).run() }
    print(WindowChecks.failures == 0 ? "All window checks passed" : "\(WindowChecks.failures) window checks failed")
    exit(WindowChecks.failures == 0 ? 0 : 1)
}

let work = FileManager.default.temporaryDirectory.appendingPathComponent("TuneTagScreens-\(getpid())", isDirectory: true)
let isListing = filter == "listing"
_ = try DemoLibrary.make(samples: URL(fileURLWithPath: arguments[1], isDirectory: true), in: work.appendingPathComponent("Music"), untidy: isListing)
let suite = "com.macloving.tunetag.screens.demo\(getpid())"
UserDefaults.standard.removePersistentDomain(forName: suite)
try? FileManager.default.removeItem(at: work.appendingPathComponent("History"))

func makeModel() -> AppModel {
    AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), history: HistoryStore(folder: work.appendingPathComponent("History")))
}

let regular = NSSize(width: 1240, height: 760)
let narrow = NSSize(width: Metrics.windowMinWidth, height: Metrics.windowMinHeight)
let model = makeModel()
if isListing {
    renderListing(model, music: work.appendingPathComponent("Music"))
    UserDefaults.standard.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: work)
    exit(0)
}
render("01-empty", size: regular, MainWindow(model: model))
run { await model.add([work.appendingPathComponent("Music")]) }
model.notice = nil
model.sort = [SortKey(column: TableColumn(TagField.album)), SortKey(column: TableColumn(TagField.track))]
render("02-library", size: regular, seconds: 2.5, MainWindow(model: model))
render("03-narrow", size: narrow, MainWindow(model: model))

let folk = model.items.filter { $0.text(.genre) == "Indie Folk" }
model.selection = [folk[0].id]
model.set(.title, "Low Water (Remastered)", on: [folk[0]])
model.set(.bpm, "96", on: [folk[0]])
for tab in InspectorTab.allCases {
    model.inspectorTab = tab
    render("04-inspector-\(tab.rawValue)", size: regular, MainWindow(model: model))
}
model.inspectorTab = .tags
model.selection = Set(folk.map(\.id))
render("05-several", size: regular, MainWindow(model: model))
model.inspectorVisible = false
render("06-no-inspector", size: regular, MainWindow(model: model))
model.inspectorVisible = true
model.selection = []
model.sidebar = .check(.artwork)
render("07-check", size: regular, MainWindow(model: model))
model.sidebar = .all
model.search = "zzz"
render("08-no-results", size: regular, MainWindow(model: model))
model.search = ""

let batchSize = NSSize(width: 940, height: 600)
func sheet(_ view: some View) -> some View { view.background(Color(nsColor: .windowBackgroundColor)) }
render("10-batch-rename", size: batchSize, sheet(BatchSheet(model: model, steps: [.rename(pattern: "$if2(%albumartist%,%artist%)/%album%/$num(%track%,2) - %title%")], name: nil)))
render("11-batch-steps", size: batchSize, sheet(BatchSheet(model: model, steps: [
    .replace(fields: [.title], find: "the", with: "The", isRegex: false, matchCase: false), .number(BatchStep.NumberOptions()), .setField(field: .albumArtist, pattern: "%artist%", onlyIfEmpty: true),
], name: "My Action")))
render("12-batch-invalid", size: batchSize, sheet(BatchSheet(model: model, steps: [.rename(pattern: "%track")], name: nil)))
render("13-lookup", size: NSSize(width: 980, height: 640), sheet(LookupSheet(model: makeModel())))
// Searches MusicBrainz for a real album, so it only runs when asked for.
if ProcessInfo.processInfo.environment["TUNETAG_LIVE"] != nil {
    let live = makeModel()
    live.append(model.items.filter { $0.text(.genre) == "Jazz" }.map { item in
        var item = item
        item.set(.artist, "Massive Attack"); item.set(.album, "Mezzanine"); item.set(.title, ["Angel", "Risingson", "Teardrop", "Inertia Creeps"][Int(item.text(.track))! - 1])
        return item
    })
    render("16-lookup-live", size: NSSize(width: 980, height: 640), seconds: 14, sheet(LookupSheet(model: live)))
}
render("14-export", size: NSSize(width: 440, height: 250), sheet(ExportSheet(model: model)))
render("15-problems", size: NSSize(width: 460, height: 240), sheet(ProblemsSheet(report: ProblemReport(title: "2 files couldn’t be read", problems: [
    Problem(file: "broken.mp3", message: "The file is damaged or isn’t audio."), Problem(file: "empty.flac", message: "The file is empty."),
]))))
for category in SettingsCategory.allCases {
    UserDefaults.standard.set(category.rawValue, forKey: SettingsCategory.storageKey)
    render("20-settings-\(category.rawValue)", size: NSSize(width: 760, height: 520), SettingsView(model: model))
}

run { await model.save(model.changedItems) }
render("30-saved", size: regular, seconds: 2.5, MainWindow(model: model))
model.notice = nil
model.sidebar = .history
render("31-history", size: regular, MainWindow(model: model))

let pages = OnboardingContent.pages()
for (index, page) in pages.enumerated() {
    render("40-onboarding-\(index + 1)-\(page.id)", size: NSSize(width: 600, height: 500), seconds: 1.6,
           MaclovingOnboardingView(flow: OnboardingFlow(pages: pages, startAt: index)))
}
UserDefaults.standard.removePersistentDomain(forName: suite)
try? FileManager.default.removeItem(at: work)
