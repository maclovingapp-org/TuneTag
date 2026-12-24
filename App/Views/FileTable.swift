import AppKit
import SwiftUI
import TuneTagCore

/// The file list. AppKit's table keeps tens of thousands of rows fast and gives native selection, resizing and
/// column reordering.
struct FileTable: NSViewRepresentable {
    var model: AppModel
    var settings: AppSettings
    // Passed in so SwiftUI updates the table when they change.
    var revision: Int
    var selection: Set<UUID>

    func makeCoordinator() -> Coordinator { Coordinator(model: model, settings: settings) }

    func makeNSView(context: Context) -> FadingScrollView {
        let table = ListTableView()
        table.style = .inset
        table.rowHeight = Metrics.rowHeight
        table.intercellSpacing = NSSize(width: 8, height: 0)
        table.backgroundColor = .clear
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = true
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClicked)
        table.setDraggingSourceOperationMask([.copy, .generic], forLocal: false)
        table.setAccessibilityLabel("Files")
        table.coordinator = context.coordinator
        let menu = NSMenu()
        menu.delegate = context.coordinator
        table.menu = menu
        let headerMenu = NSMenu()
        headerMenu.delegate = context.coordinator
        table.headerView?.menu = headerMenu
        context.coordinator.table = table

        let scroll = FadingScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets()
        scroll.onResize = { [weak coordinator = context.coordinator] in coordinator?.fillWidth() }
        context.coordinator.rebuildColumns()
        return scroll
    }

    func updateNSView(_ view: FadingScrollView, context: Context) { context.coordinator.update(revision: revision) }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSMenuDelegate {
        let model: AppModel
        let settings: AppSettings
        weak var table: ListTableView?
        private var ids: [UUID] = []
        private var columns: [TableColumn] = []
        private var shownRevision = -1
        private var isSyncing = false
        private var editing: (id: UUID, column: TableColumn)?
        private let thumbnails = Thumbnails.shared

        init(model: AppModel, settings: AppSettings) {
            self.model = model
            self.settings = settings
        }

        // MARK: Updating

        func update(revision: Int) {
            guard let table else { return }
            isSyncing = true
            defer { isSyncing = false }
            if columns != settings.columns { rebuildColumns() }
            if revision != shownRevision {
                shownRevision = revision
                if ids == model.visible {
                    // Same rows: refresh what's on screen and leave a cell that's being edited alone.
                    table.enumerateAvailableRowViews { rowView, row in
                        for column in 0..<rowView.numberOfColumns {
                            if let cell = rowView.view(atColumn: column) as? ListCell { self.fill(cell, row: row, column: self.columns[column]) }
                        }
                    }
                } else {
                    ids = model.visible
                    table.reloadData()
                }
                showSort()
            }
            let wanted = IndexSet(ids.indices.filter { model.selection.contains(ids[$0]) })
            if table.selectedRowIndexes != wanted {
                table.selectRowIndexes(wanted, byExtendingSelection: false)
                if let first = wanted.first { table.scrollRowToVisible(first) }
            }
        }

        func rebuildColumns() {
            guard let table else { return }
            isSyncing = true
            defer { isSyncing = false }
            columns = settings.columns
            table.tableColumns.forEach(table.removeTableColumn)
            for column in columns {
                let new = NSTableColumn(identifier: .init(column.id))
                new.title = column.fact == .status || column.fact == .artwork ? "" : column.title
                new.headerToolTip = column.title
                new.minWidth = column.minWidth
                new.width = settings.columnWidths[column.id] ?? column.defaultWidth
                if column.fact == .status || column.fact == .artwork { new.resizingMask = [] ; new.maxWidth = column.defaultWidth }
                if column.isNumeric { new.headerCell.alignment = .right }
                table.addTableColumn(new)
            }
            table.reloadData()
            showSort()
            fillWidth()
        }

        /// Until someone sizes a column by hand, the text columns share any spare width.
        func fillWidth() {
            guard let table, let scroll = table.enclosingScrollView, settings.columnWidths.isEmpty else { return }
            let wide = columns.indices.filter { columns[$0].field.map { [.title, .artist, .album].contains($0) } ?? (columns[$0].fact == .fileName) }
            guard !wide.isEmpty, table.tableColumns.count == columns.count else { return }
            let wasSyncing = isSyncing
            isSyncing = true
            defer { isSyncing = wasSyncing }
            let base = columns.reduce(0) { $0 + $1.defaultWidth + 8 } + 40
            let extra = max(0, scroll.contentSize.width - base) / Double(wide.count)
            for index in wide { table.tableColumns[index].width = (columns[index].defaultWidth + extra).rounded(.down) }
        }

        private func showSort() {
            guard let table else { return }
            for column in table.tableColumns {
                let key = model.sort.first { $0.column.id == column.identifier.rawValue }
                table.setIndicatorImage(key.flatMap { NSImage(named: $0.ascending ? "NSAscendingSortIndicator" : "NSDescendingSortIndicator") }, in: column)
            }
        }

        // MARK: Rows and cells

        func numberOfRows(in tableView: NSTableView) -> Int { ids.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, let column = columns.first(where: { $0.id == tableColumn.identifier.rawValue }) else { return nil }
            let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? ListCell ?? ListCell(column: column, delegate: self)
            cell.identifier = tableColumn.identifier
            fill(cell, row: row, column: column)
            return cell
        }

        private func fill(_ cell: ListCell, row: Int, column: TableColumn) {
            guard ids.indices.contains(row), let item = model.item(ids[row]) else { return }
            if let editing, editing.id == item.id, editing.column == column { return }
            switch column.fact {
            case .status:
                cell.show(dot: item.isDirty)
            case .artwork:
                cell.show(image: thumbnails.image(for: item) { [weak self, weak cell] in
                    // The row may show another file by the time the picture is ready.
                    guard let self, let cell, let table = self.table, table.row(for: cell) == row else { return }
                    self.fill(cell, row: row, column: column)
                }, hasArtwork: item.artworkSummary.count > 0)
            default:
                let changed = column.fact == .fileName ? item.isRenamed : column.field.map(item.isChanged) ?? false
                let text = column.text(item)
                // A file without a title is still recognisable by its name.
                let isStandIn = text.isEmpty && column.field == .title
                cell.show(text: isStandIn ? item.baseName : text, changed: changed, isStandIn: isStandIn)
            }
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { ListRowView() }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            model.item(ids[row]).map { $0.url as NSURL }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncing, let table else { return }
            model.selection = Set(table.selectedRowIndexes.filter(ids.indices.contains).map { ids[$0] })
        }

        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            guard tableColumn?.identifier.rawValue == TagField.title.key, let item = model.item(ids[row]) else { return nil }
            return item.text(.title).isEmpty ? item.fileName : item.text(.title)
        }

        // MARK: Columns

        func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
            guard let column = columns.first(where: { $0.id == tableColumn.identifier.rawValue }) else { return }
            model.toggleSort(column, adding: NSEvent.modifierFlags.contains(.shift))
        }

        func tableViewColumnDidResize(_ notification: Notification) {
            guard !isSyncing, let table else { return }
            var widths = settings.columnWidths
            for column in table.tableColumns { widths[column.identifier.rawValue] = column.width }
            settings.columnWidths = widths
        }

        func tableViewColumnDidMove(_ notification: Notification) {
            guard !isSyncing, let table else { return }
            let order = table.tableColumns.compactMap { column in columns.first { $0.id == column.identifier.rawValue } }
            columns = order
            settings.columns = order
        }

        // MARK: Typing in cells

        @objc func doubleClicked() {
            guard let table, table.clickedRow >= 0, table.clickedColumn >= 0 else { return }
            let column = columns[table.clickedColumn]
            if column.fact == .artwork { model.inspectorVisible = true; model.inspectorTab = .artwork } else { beginEditing(row: table.clickedRow, column: table.clickedColumn) }
        }

        func editSelection() {
            guard let table, table.selectedRow >= 0 else { return }
            let title = columns.firstIndex { $0.field == .title } ?? columns.firstIndex(where: \.isEditable)
            if let title { beginEditing(row: table.selectedRow, column: title) }
        }

        private func beginEditing(row: Int, column: Int) {
            guard let table, !model.isBusy, columns[column].isEditable, let item = model.item(ids[row]),
                  let cell = table.view(atColumn: column, row: row, makeIfNecessary: true) as? ListCell else { return }
            start(cell, row: row, column: column, item: item, text: columns[column].field.map(item.text) ?? item.baseName)
        }

        private func start(_ cell: ListCell, row: Int, column: Int, item: AudioItem, text: String) {
            guard let table, let field = cell.textField else { return }
            table.scrollRowToVisible(row)
            table.scrollColumnToVisible(column)
            editing = (item.id, columns[column])
            field.stringValue = text
            field.isEditable = true
            table.window?.makeFirstResponder(field)
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField, let editing, let table else { return }
            let text = field.stringValue
            self.editing = nil
            field.isEditable = false
            if let item = model.item(editing.id) {
                if editing.column.fact == .fileName { model.setFileName(text, on: item) }
                else if let tag = editing.column.field, text != item.text(tag) { model.set(tag, text, on: [item]) }
            }
            // The commit may have re-sorted the list, so the row is looked up again.
            ids = model.visible
            table.reloadData()
            guard let row = ids.firstIndex(of: editing.id) else { return }
            table.selectRowIndexes([row], byExtendingSelection: false)
            let movement = (notification.userInfo?["NSTextMovement"] as? Int).flatMap(NSTextMovement.init(rawValue:))
            let column = columns.firstIndex(of: editing.column) ?? 0
            // AppKit is still finishing this edit, so focus moves right after it.
            DispatchQueue.main.async {
                switch movement {
                case .tab: self.move(from: row, column, by: 1)
                case .backtab: self.move(from: row, column, by: -1)
                // A click elsewhere has already chosen where focus goes.
                case .return: table.window?.makeFirstResponder(table)
                default: break
                }
            }
        }

        /// Tab goes to the next editable cell, and on to the next row at the end.
        private func move(from row: Int, _ column: Int, by step: Int) {
            guard let table else { return }
            var row = row, column = column
            while true {
                column += step
                if !columns.indices.contains(column) { row += step; column = step > 0 ? 0 : columns.count - 1 }
                guard ids.indices.contains(row) else { table.window?.makeFirstResponder(table); return }
                if columns[column].isEditable { break }
            }
            table.selectRowIndexes([row], byExtendingSelection: false)
            beginEditing(row: row, column: column)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation(_:)), let field = control as? NSTextField, let table else { return false }
            editing = nil
            field.abortEditing()
            field.isEditable = false
            let row = table.row(for: field), column = table.column(for: field)
            if row >= 0, column >= 0, let cell = field.superview as? ListCell { fill(cell, row: row, column: columns[column]) }
            table.window?.makeFirstResponder(table)
            return true
        }

        // MARK: Menus

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let table else { return }
            if menu === table.headerView?.menu { fillColumnMenu(menu); return }
            if table.clickedRow >= 0, !table.selectedRowIndexes.contains(table.clickedRow) {
                table.selectRowIndexes([table.clickedRow], byExtendingSelection: false)
            }
            let model = model
            let targets = model.selectedItems
            guard !targets.isEmpty else { return }
            menu.add("Play") { Commands.play(model) }
            menu.add("Show in Finder") { model.reveal(targets) }
            menu.addItem(.separator())
            menu.add("Look Up Album…") { model.sheet = .lookup }
            menu.add("Rename…") { Commands.batch(.rename, model) }
            menu.add("Tags from File Names…") { Commands.batch(.fromFileName, model) }
            let rating = NSMenu()
            for stars in 0...5 {
                let item = rating.add(stars == 0 ? "No Rating" : String(repeating: "★", count: stars)) { model.setRating(stars, on: targets) }
                item.state = targets.allSatisfy { $0.stars == stars } ? .on : .off
            }
            menu.add("Rating") {}.submenu = rating
            menu.addItem(.separator())
            menu.add("Copy Tags") { model.copyTags() }
            menu.add("Paste Tags", enabled: NSPasteboard.general.data(forType: AppModel.tagsType) != nil) { model.pasteTags() }
            menu.addItem(.separator())
            menu.add("Revert Changes", enabled: targets.contains(where: \.isDirty)) { model.revert(targets) }
            menu.add("Remove from List") { AppDelegate.removeFromList(model) }
        }

        private func fillColumnMenu(_ menu: NSMenu) {
            let settings = settings
            func toggle(_ column: TableColumn, in menu: NSMenu) {
                menu.add(column.title) { settings.toggle(column) }.state = settings.columns.contains(column) ? .on : .off
            }
            for group in [TagField.Group.main, .people, .release, .details, .sorting, .classical, .identifiers] {
                let submenu = NSMenu()
                for field in TagField.known where field.group == group && field.kind != .long { toggle(TableColumn(field), in: submenu) }
                menu.add(group.rawValue) {}.submenu = submenu
            }
            let file = NSMenu()
            for column in TableColumn.facts { toggle(column, in: file) }
            menu.add("File") {}.submenu = file
            menu.addItem(.separator())
            menu.add("Reset Columns") { settings.columnWidths = [:]; settings.columns = TableColumn.standard }
        }
    }
}

extension AppSettings {
    func toggle(_ column: TableColumn) {
        if columns.contains(column) { if columns.count > 1 { columns.removeAll { $0 == column } } } else { columns.append(column) }
    }
}

extension NSMenu {
    @discardableResult
    func add(_ title: String, enabled: Bool = true, _ action: @escaping () -> Void) -> NSMenuItem {
        let target = MenuAction(action)
        let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
        item.target = target
        item.representedObject = target
        item.isEnabled = enabled
        autoenablesItems = false
        addItem(item)
        return item
    }
}

/// Runs a closure for a menu item. The item keeps it alive through `representedObject`.
private final class MenuAction: NSObject {
    let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    @objc func run() { handler() }
}

/// Adds the list's keys: Space plays, Return edits, Delete removes from the list.
final class ListTableView: NSTableView {
    weak var coordinator: FileTable.Coordinator?

    override func keyDown(with event: NSEvent) {
        guard let coordinator, event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 49: Commands.play(coordinator.model)
        case 36, 76: coordinator.editSelection()
        case 51, 117: AppDelegate.removeFromList(coordinator.model)
        default: super.keyDown(with: event)
        }
    }
}

final class ListCell: NSTableCellView {
    private var isChanged = false
    private var isStandIn = false

    init(column: TableColumn, delegate: NSTextFieldDelegate) {
        super.init(frame: .zero)
        if column.fact == .status || column.fact == .artwork {
            let view = NSImageView()
            view.imageScaling = .scaleProportionallyUpOrDown
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            imageView = view
            let size: CGFloat = column.fact == .status ? 8 : 22
            NSLayoutConstraint.activate([
                view.centerXAnchor.constraint(equalTo: centerXAnchor), view.centerYAnchor.constraint(equalTo: centerYAnchor),
                view.widthAnchor.constraint(equalToConstant: size), view.heightAnchor.constraint(equalToConstant: size),
            ])
            if column.fact == .artwork {
                view.wantsLayer = true
                view.layer?.cornerRadius = 4
                view.layer?.cornerCurve = .continuous
                view.layer?.masksToBounds = true
            }
        } else {
            let field = NSTextField(labelWithString: "")
            field.translatesAutoresizingMaskIntoConstraints = false
            field.lineBreakMode = .byTruncatingTail
            field.cell?.usesSingleLineMode = true
            field.allowsExpansionToolTips = true
            field.delegate = delegate
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            if column.isNumeric {
                field.alignment = .right
                field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            } else { field.font = .systemFont(ofSize: 13) }
            field.setAccessibilityLabel(column.title)
            addSubview(field)
            textField = field
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: leadingAnchor), field.trailingAnchor.constraint(equalTo: trailingAnchor),
                field.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(text: String, changed: Bool, isStandIn: Bool) {
        self.isStandIn = isStandIn
        textField?.stringValue = text
        isChanged = changed
        toolTip = isStandIn ? "No title. This is the file name." : nil
        setAccessibilityHelp(changed ? "Changed, not saved" : nil)
        updateColors()
    }

    func show(dot: Bool) {
        imageView?.image = dot ? NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Unsaved changes") : nil
        isChanged = true
        toolTip = dot ? "Unsaved changes" : nil
        updateColors()
    }

    func show(image: NSImage?, hasArtwork: Bool) {
        imageView?.image = image ?? (hasArtwork ? nil : NSImage(systemSymbolName: "music.note", accessibilityDescription: "No artwork"))
        imageView?.contentTintColor = .tertiaryLabelColor
        imageView?.layer?.backgroundColor = nil
    }

    override var backgroundStyle: NSView.BackgroundStyle { didSet { updateColors() } }

    private func updateColors() {
        let selected = backgroundStyle == .emphasized
        textField?.textColor = selected ? .alternateSelectedControlTextColor : isChanged ? .controlAccentColor : isStandIn ? .secondaryLabelColor : .labelColor
        if textField == nil, isChanged { imageView?.contentTintColor = selected ? .alternateSelectedControlTextColor : .controlAccentColor }
    }
}

/// A rounded highlight with no separator lines through it.
final class ListRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        (isEmphasized ? NSColor.selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 0.5), xRadius: Metrics.rowRadius, yRadius: Metrics.rowRadius).fill()
    }
    override func drawSeparator(in dirtyRect: NSRect) {}
}

/// Fades the table's edge only while there are more columns beyond it.
final class FadingScrollView: NSScrollView {
    var onResize: (() -> Void)?
    private let fades = EdgeFades()
    private var lastWidth: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(updateFades), name: NSView.boundsDidChangeNotification, object: contentView)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func tile() {
        super.tile()
        if subviews.last !== fades { addSubview(fades) }
        // Scroll bars stay above the fade.
        for scroller in [verticalScroller, horizontalScroller] { scroller?.wantsLayer = true; scroller?.layer?.zPosition = 1 }
        var area = contentView.frame
        if let header = documentView.flatMap({ ($0 as? NSTableView)?.headerView?.superview?.frame }) { area = area.union(header) }
        fades.frame = area
        if contentSize.width != lastWidth {
            lastWidth = contentSize.width
            DispatchQueue.main.async { [weak self] in self?.onResize?(); self?.updateFades() }
        }
        updateFades()
    }

    /// Whether columns continue beyond each edge.
    var overflow: (leading: Bool, trailing: Bool) {
        let limit = max(0, (documentView?.frame.width ?? 0) - contentView.bounds.width)
        let offset = min(max(0, contentView.bounds.minX), limit)
        return (offset > 1, offset < limit - 1)
    }

    @objc private func updateFades() { fades.set(overflow) }

    override func reflectScrolledClipView(_ view: NSClipView) {
        super.reflectScrolledClipView(view)
        updateFades()
    }
}

private final class EdgeFades: NSView {
    private let leading = CAGradientLayer(), trailing = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for fade in [leading, trailing] {
            fade.startPoint = CGPoint(x: 0, y: 0.5)
            fade.endPoint = CGPoint(x: 1, y: 0.5)
            fade.isHidden = true
            layer?.addSublayer(fade)
        }
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var wantsUpdateLayer: Bool { true }

    func set(_ overflow: (leading: Bool, trailing: Bool)) {
        // More contrast wins over softness: the scroll bar still shows there's more.
        let plain = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        leading.isHidden = !overflow.leading || plain
        trailing.isHidden = !overflow.trailing || plain
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        leading.frame = CGRect(x: 0, y: 0, width: Metrics.edgeFade, height: bounds.height)
        trailing.frame = CGRect(x: bounds.width - Metrics.edgeFade, y: 0, width: Metrics.edgeFade, height: bounds.height)
        CATransaction.commit()
    }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let color = NSColor.controlBackgroundColor
            leading.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
            trailing.colors = [color.withAlphaComponent(0).cgColor, color.cgColor]
        }
    }
}

/// Small covers for the list, made in the background and kept while memory allows.
final class Thumbnails {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, NSImage>()
    private var waiting: [String: [() -> Void]] = [:]

    func image(for item: AudioItem, whenReady: @escaping () -> Void) -> NSImage? {
        let key = item.artworkSummary.digest
        guard !key.isEmpty else { return nil }
        if let image = cache.object(forKey: key as NSString) { return image }
        waiting[key, default: []].append(whenReady)
        guard waiting[key]!.count == 1 else { return nil }
        let pending = item.edits.artwork, url = item.url
        Task {
            let small = await Task.detached(priority: .utility) { () -> CGImage? in
                let pictures = pending ?? (try? TagStore.readArtwork(url)) ?? []
                guard let cover = pictures.first(where: { $0.kind == Artwork.frontCover }) ?? pictures.first else { return nil }
                return ArtworkTools.thumbnail(of: cover.data, maxPixels: 64)
            }.value
            if let small { cache.setObject(NSImage(cgImage: small, size: .zero), forKey: key as NSString) }
            let ready = waiting.removeValue(forKey: key) ?? []
            if cache.object(forKey: key as NSString) != nil { ready.forEach { $0() } }
        }
        return nil
    }
}
