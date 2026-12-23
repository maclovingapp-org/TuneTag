import AppKit
import SwiftUI
import TuneTagCore


/// Runs the real views in a window that sits outside every display and is never activated.
@MainActor
final class Stage {
    let window: NSWindow

    init(_ model: AppModel, width: CGFloat = 1240, height: CGFloat = 760) {
        window = OffscreenWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
                                 styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = NSHostingView(rootView: MainWindow(model: model))
        window.setContentSize(NSSize(width: width, height: height))
    }

    func settle(_ seconds: Double = 0.3) async { try? await Task.sleep(for: .seconds(seconds)); window.layoutIfNeeded() }
    func views<T: NSView>(_ type: T.Type) -> [T] {
        func walk(_ view: NSView) -> [T] { ([view as? T].compactMap(\.self)) + view.subviews.flatMap(walk) }
        return walk(window.contentView!)
    }
    var table: ListTableView { views(ListTableView.self)[0] }
    var scroll: FadingScrollView { views(FadingScrollView.self)[0] }
    func type(_ text: String) {
        let editor = window.firstResponder as? NSTextView
        editor?.selectAll(nil)
        editor?.insertText(text, replacementRange: editor!.selectedRange())
    }
}


/// Checks of the real window: typing, focus and layout. The macOS test runner can't create windows, so these run
/// from this tool:  Scripts/window-checks.sh
@MainActor
struct WindowChecks {
    let samples: URL
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TuneTagWindowChecks-\(UUID().uuidString)", isDirectory: true)
    let suite = "com.macloving.tunetag.windowchecks"
    nonisolated(unsafe) static var failures = 0

    static func expect(_ condition: Bool, _ what: String, line: Int = #line) {
        print(condition ? "  ok    \(what)" : "  FAIL  \(what) (line \(line))")
        if !condition { failures += 1 }
    }

    func library(_ count: Int) async throws -> AppModel {
        let place = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        UserDefaults.standard.removePersistentDomain(forName: suite)
        let model = AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), history: HistoryStore(folder: place.appendingPathComponent("History")))
        for index in 1...count { try FileManager.default.copyItem(at: samples.appendingPathComponent("xing.mp3"), to: place.appendingPathComponent("\(index).mp3")) }
        await model.add([place])
        model.edit(model.items, name: "Setup") { item in item.set(.title, "Song \(item.baseName)"); item.set(.artist, "Artist") }
        return model
    }

    func run() async throws {
        defer { try? FileManager.default.removeItem(at: folder); UserDefaults.standard.removePersistentDomain(forName: suite) }
        try await coversAppear()
        try await typingInTheTable()
        try await typingInTheInspector()
        for width in [Metrics.windowMinWidth, 1240, 1900] { try await everyColumnCanBeReached(width) }
    }

    private func coversAppear() async throws {
        print("Covers in the table")
        let model = try await library(3)
        let picture = NSImage(size: NSSize(width: 90, height: 90), flipped: false) { NSColor.systemTeal.setFill(); $0.fill(); return true }
        let data = NSBitmapImageRep(data: picture.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        model.edit(model.items, name: "Cover") { $0.setArtwork([Artwork(data: data)]) }
        await model.save(model.items)
        let stage = Stage(model)
        await stage.settle()
        func covers() -> Int {
            (0..<stage.table.numberOfRows).filter { row in
                (0..<stage.table.numberOfColumns).contains { column in
                    let cell = stage.table.view(atColumn: column, row: row, makeIfNecessary: false) as? NSTableCellView
                    return (cell?.imageView?.image?.size.width ?? 0) >= 60
                }
            }.count
        }
        var waited = 0.0
        while covers() < 3, waited < 5 { await stage.settle(0.1); waited += 0.1 }
        Self.expect(covers() == 3, "every saved cover shows without touching the list (after \(String(format: "%.1f", waited)) s, \(covers()) of 3)")
    }

    private func typingInTheTable() async throws {
        print("Typing in the table")
        let model = try await library(3), songs = model.items
        model.selection = [songs[0].id]
        let stage = Stage(model)
        await stage.settle()
        Self.expect(stage.table.selectedRow == 0, "the selection shows in the table")
        stage.table.coordinator?.editSelection()
        stage.type("Typed")
        stage.window.firstResponder?.doCommand(by: #selector(NSResponder.insertTab(_:)))
        await stage.settle(0.15)
        Self.expect(model.item(songs[0].id)?.text(.title) == "Typed", "Tab keeps the title")
        stage.type("Someone")
        stage.window.firstResponder?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        await stage.settle(0.15)
        Self.expect(model.item(songs[0].id)?.text(.artist) == "Someone", "Tab moved to the artist, and Return keeps it")
        Self.expect(stage.window.firstResponder === stage.table, "the list has focus again")
        stage.table.coordinator?.editSelection()
        stage.type("Nope")
        stage.window.firstResponder?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        Self.expect(model.item(songs[0].id)?.text(.title) == "Typed", "Escape leaves the value alone")
    }

    private func typingInTheInspector() async throws {
        print("Typing in the inspector")
        let model = try await library(4), songs = model.items
        model.selection = [songs[0].id, songs[1].id]
        let stage = Stage(model)
        await stage.settle(0.6)
        func focus(_ value: String) async {
            let field = stage.views(NSTextField.self).first { $0.isEditable && $0.stringValue == value && $0.enclosingScrollView !== stage.scroll }
            Self.expect(field != nil, "a field shows “\(value)”")
            stage.window.makeFirstResponder(field)
            await stage.settle(0.2)
        }
        await focus("Artist")
        stage.type("Both")
        await stage.settle(0.2)
        model.selection = [songs[2].id]
        await stage.settle(0.5)
        Self.expect(model.items.map { $0.text(.artist) } == ["Both", "Both", "Artist", "Artist"],
                    "an edit goes to the files it was typed for, even when the selection changes first")
        await focus("Song 3")
        stage.type("Third")
        await stage.settle(0.2)
        stage.window.makeFirstResponder(nil)
        await stage.settle(0.3)
        Self.expect(model.item(songs[2].id)?.text(.title) == "Third", "leaving the field keeps the value")
        Self.expect(model.item(songs[0].id)?.text(.title) == "Song 1", "other files are untouched")
    }

    private func everyColumnCanBeReached(_ width: CGFloat) async throws {
        print("Table and inspector, \(Int(width)) points wide")
        let model = try await library(3)
        let stage = Stage(model, width: width)
        for inspector in [true, false] {
            model.inspectorVisible = inspector
            await stage.settle(0.7)
            let name = inspector ? "with inspector" : "without inspector"
            let scroll = stage.scroll, table = stage.table
            let edge = scroll.convert(scroll.bounds, to: nil).maxX
            Self.expect(edge <= width - Metrics.containerMargin - (inspector ? Metrics.inspectorWidth + Metrics.gutter : 0) + 1, "the table ends before the edge, \(name)")
            Self.expect(scroll.frame.width >= Metrics.tableMinWidth - 1, "the table keeps its minimum width, \(name)")
            let limit = table.frame.width - scroll.contentView.bounds.width
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
            Self.expect(scroll.overflow == (false, limit > 1), "the fade shows only where columns continue, \(name)")
            table.scrollColumnToVisible(table.numberOfColumns - 1)
            scroll.reflectScrolledClipView(scroll.contentView)
            Self.expect(table.visibleRect.maxX >= table.rect(ofColumn: table.numberOfColumns - 1).maxX - 1, "the last column can be reached, \(name)")
            Self.expect(abs(table.headerView!.visibleRect.minX - table.visibleRect.minX) < 1, "the header scrolls with the rows, \(name)")
            if limit > 1 {
                scroll.contentView.scroll(to: NSPoint(x: limit, y: 0))
                Self.expect(scroll.overflow == (true, false), "no fade over the last column, \(name)")
            }
        }
    }
}
