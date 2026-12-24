import SwiftUI
import TuneTagCore
import UniformTypeIdentifiers

// MARK: - Tags

struct TagsPane: View {
    var model: AppModel
    var items: [AudioItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if items.contains(where: { !$0.info.supportsAllFields }) {
                Label("\(items.first { !$0.info.supportsAllFields }!.info.codec) files can only store a title and a comment.", systemImage: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            editor(.title)
            editor(.artist)
            editor(.album)
            editor(.albumArtist)
            HStack(alignment: .bottom, spacing: 10) {
                editor(.genre)
                editor(.date).frame(width: 92)
            }
            HStack(alignment: .bottom, spacing: 10) {
                pair("Track", .track, .trackTotal)
                pair("Disc", .disc, .discTotal)
            }
            editor(.composer)
            editor(.producer)
            HStack(alignment: .bottom, spacing: 10) {
                editor(.bpm)
                editor(TagField("INITIALKEY"))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Rating").font(.subheadline).foregroundStyle(.secondary)
                    StarRating(stars: Set(items.map(\.stars)).count == 1 ? items[0].stars : nil) { model.setRating($0, on: items) }
                        .frame(height: 26)
                }
            }
            editor(.comment)
            compilation
            Button("More Fields…") { model.inspectorTab = .fields }
                .buttonStyle(.link)
                .font(.subheadline)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            CoverView(model: model, item: items[0], size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(items.count == 1 ? items[0].fileName : "\(items.count.formatted()) files")
                    .font(.headline)
                    .lineLimit(2)
                    .truncationMode(.middle)
                Text(items.count == 1 ? summary(items[0]) : "Changes apply to all of them")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func summary(_ item: AudioItem) -> String {
        [item.info.codec, TextTools.duration(item.info.duration), item.info.bitrate > 0 ? "\(item.info.bitrate) kbps" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func editor(_ field: TagField) -> some View { TagFieldEditor(model: model, field: field, items: items) }

    private func pair(_ title: String, _ number: TagField, _ total: TagField) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                if items.contains(where: { $0.isChanged(number) || $0.isChanged(total) }) { ChangedDot() }
            }
            HStack(spacing: 5) {
                TagFieldEditor(model: model, field: number, items: items, showsLabel: false, alignment: .center)
                Text("of").font(.subheadline).foregroundStyle(.secondary)
                TagFieldEditor(model: model, field: total, items: items, showsLabel: false, alignment: .center)
            }
        }
    }

    private var compilation: some View {
        Toggle(sources: items.map { item in
            Binding(get: { !["", "0"].contains(item.text(.compilation)) }, set: { on in
                // SwiftUI sets every source; one of them changes all files in a single undo step.
                if item.id == items.first?.id { model.set(.compilation, on ? "1" : "", on: items) }
            })
        }, isOn: \.self) { Text("Part of a compilation") }
            .toggleStyle(.checkbox)
    }
}

/// A file's cover, loaded when it's shown.
struct CoverView: View {
    var model: AppModel
    var item: AudioItem
    var size: CGFloat
    @State private var image: NSImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size > 100 ? 10 : 6, style: .continuous)
        ZStack {
            shape.fill(Palette.hover)
            if let image {
                Image(nsImage: image).resizable().scaledToFit().clipShape(shape)
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.32, weight: .light)).foregroundStyle(.tertiary)
            }
        }
        .frame(width: size, height: size)
        .task(id: item.artworkSummary.digest) {
            guard item.artworkSummary.count > 0 else { image = nil; return }
            let pending = item.edits.artwork, url = item.url, pixels = Int(size * 2)
            let small = await Task.detached { () -> CGImage? in
                let pictures = pending ?? (try? TagStore.readArtwork(url)) ?? []
                let cover = pictures.first { $0.kind == Artwork.frontCover } ?? pictures.first
                return cover.flatMap { ArtworkTools.thumbnail(of: $0.data, maxPixels: pixels) }
            }.value
            if !Task.isCancelled { image = small.map { NSImage(cgImage: $0, size: .zero) } }
        }
        .accessibilityLabel(item.artworkSummary.count > 0 ? "Artwork" : "No artwork")
    }
}

// MARK: - Artwork

/// A small picture in the list of a file's pictures, decoded once and in the background.
private struct PictureThumbnail: View {
    var data: Data
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit().clipShape(.rect(cornerRadius: 4)) }
        }
        .frame(width: 32, height: 32)
        .task(id: data) {
            let data = data
            image = await Task.detached { ArtworkTools.thumbnail(of: data, maxPixels: 64) }.value
        }
    }
}

struct ArtworkPane: View {
    var model: AppModel
    var items: [AudioItem]
    @State private var pictures: [Artwork] = []
    @State private var isTargeted = false

    private var digests: Set<String> { Set(items.map(\.artworkSummary.digest)) }
    private var hasArtwork: Bool { items.contains { $0.artworkSummary.count > 0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CoverView(model: model, item: items[0], size: Metrics.inspectorWidth - 2 * Metrics.inspectorPadding)
                .overlay {
                    if digests.count > 1 {
                        Text("Different artwork")
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .glassEffect(.regular, in: .capsule)
                    } else if !hasArtwork {
                        Text("Drop a picture here").font(.subheadline).foregroundStyle(.secondary).offset(y: 70)
                    }
                }
                .overlay {
                    if isTargeted { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.accent, lineWidth: 3) }
                }
                .onDrop(of: [.fileURL, .image], isTargeted: $isTargeted, perform: drop)

            if digests.count == 1, hasArtwork {
                Text(description).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                button("Choose…", "photo.badge.plus") { if let data = Commands.choosePicture() { model.setCover(data, on: items) } }
                button("Paste", "doc.on.clipboard", action: paste)
                button("From Folder", "folder") {
                    model.commit(BatchRunner.run([.artworkFromFolder(onlyMissing: false)], on: items.compactMap { model.item($0.id) }), name: "Artwork from Folder")
                }
                .help("Use cover.jpg, folder.jpg or front.png next to the file")
                button("Save As…", "square.and.arrow.down") { Commands.saveArtwork(of: items[0], model) }.disabled(!hasArtwork)
                button("Resize…", "arrow.down.right.and.arrow.up.left") { Commands.batch(.resizeArtwork, model) }.disabled(!hasArtwork)
                button("Remove", "trash") { model.setArtwork([], on: items, name: "Remove Artwork") }.disabled(!hasArtwork)
            }

            if items.count == 1, !pictures.isEmpty {
                InspectorSection(title: pictures.count == 1 ? "Picture" : "\(pictures.count) Pictures") {
                    ForEach(pictures.indices, id: \.self) { index in pictureRow(index) }
                    Button("Add Another Picture…") {
                        if let data = Commands.choosePicture(), ArtworkTools.isImage(data) {
                            model.setArtwork(pictures + [Artwork(data: data, kind: "Back Cover")], on: items)
                        }
                    }
                    .buttonStyle(.link)
                    .font(.subheadline)
                }
            }
        }
        .task(id: items.map(\.artworkSummary.digest)) { pictures = items.count == 1 ? model.pictures(of: items[0]) : [] }
        .onPasteCommand(of: [.image, .fileURL]) { _ in paste() }
    }

    private var description: String {
        let art = items[0].artworkSummary
        return "\(art.width) × \(art.height), \(Int64(art.byteCount).formatted(.byteCount(style: .file)))"
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).lineLimit(1).frame(maxWidth: .infinity)
        }
    }

    private func pictureRow(_ index: Int) -> some View {
        HStack(spacing: 8) {
            PictureThumbnail(data: pictures[index].data)
            Picker("Kind", selection: Binding(get: { pictures[index].kind }, set: { change(index, kind: $0) })) {
                ForEach(TagStore.pictureKinds, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            Button { model.setArtwork(pictures.enumerated().filter { $0.offset != index }.map(\.element), on: items) } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Remove this picture")
            .accessibilityLabel("Remove picture")
        }
    }

    private func change(_ index: Int, kind: String) {
        var new = pictures
        new[index].kind = kind
        model.setArtwork(new, on: items)
    }

    private func paste() {
        let board = NSPasteboard.general
        if let url = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first,
           let data = try? Data(contentsOf: url) { model.setCover(data, on: items) }
        else if let data = board.data(forType: .png) ?? board.data(forType: .init("public.jpeg")) ?? board.data(forType: .tiff) { model.setCover(data, on: items) }
        else { model.show("There’s no picture on the clipboard.", symbol: "doc.on.clipboard") }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        let model = model, ids = items.map(\.id)
        let apply: @Sendable (Data?) -> Void = { data in
            Task { @MainActor in if let data { model.setCover(data, on: ids.compactMap(model.item)) } }
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in apply(url.flatMap { try? Data(contentsOf: $0) }) }
        } else {
            _ = provider.loadDataRepresentation(for: .image) { data, _ in apply(data) }
        }
        return true
    }
}

// MARK: - Lyrics

struct LyricsPane: View {
    var model: AppModel
    var items: [AudioItem]
    @State private var text = ""
    @State private var editedID: UUID?
    @State private var isSearching = false
    @FocusState private var isFocused: Bool

    var body: some View {
        if items.count > 1 {
            VStack(spacing: 12) {
                InspectorEmpty(symbol: "quote.bubble", title: "\(items.count) Files",
                               message: "Lyrics are edited one file at a time. You can look them up for all selected files.")
                    .frame(maxHeight: 200)
                Button(isSearching ? "Looking Up…" : "Look Up Missing Lyrics") { Task { await lookUp(items.filter { $0[.lyrics].isEmpty }) } }
                    .disabled(isSearching)
                Spacer()
            }
        } else {
            let item = items[0]
            VStack(alignment: .leading, spacing: 10) {
                TextEditor(text: $text)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .focused($isFocused)
                    .padding(6)
                    .background(Palette.container, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isFocused ? Palette.accent : Palette.separator, lineWidth: isFocused ? 2 : 1)
                    }
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty, !isFocused { Text("No lyrics").foregroundStyle(.tertiary).padding(12).allowsHitTesting(false) }
                    }
                    .accessibilityLabel("Lyrics")
                HStack {
                    Button(isSearching ? "Looking Up…" : "Look Up Lyrics") { Task { await lookUp([item]) } }
                        .disabled(isSearching || item[.title].isEmpty || item[.artist].isEmpty)
                        .help("Search LRCLIB by title and artist")
                    Spacer()
                    if item.isChanged(.lyrics) { ChangedDot() }
                }
            }
            .onAppear { load(item) }
            .onDisappear(perform: apply)
            .onChange(of: item.id) { _, _ in apply(); load(item) }
            .onChange(of: item.text(.lyrics)) { _, new in if !isFocused { text = new } }
            .onChange(of: isFocused) { _, focused in if !focused { apply() } }
        }
    }

    private func load(_ item: AudioItem) { text = item.text(.lyrics); editedID = item.id }

    private func apply() {
        guard let editedID, let item = model.item(editedID), item.text(.lyrics) != text else { return }
        model.set(.lyrics, text, on: [item])
    }

    private func lookUp(_ targets: [AudioItem]) async {
        isSearching = true
        defer { isSearching = false }
        var found: [AudioItem] = []
        do {
            for target in targets where !target[.title].isEmpty && !target[.artist].isEmpty {
                guard let lyrics = try await LyricsService(client: model.web).lyrics(for: target), var item = model.item(target.id) else { continue }
                item.set(.lyrics, lyrics.synced.isEmpty ? lyrics.plain : lyrics.synced)
                found.append(item)
            }
        } catch { model.show(error.localizedDescription, symbol: "wifi.exclamationmark") }
        model.commit(found, name: "Look Up Lyrics")
        if let first = found.first, items.count == 1 { text = first.text(.lyrics) }
        if targets.count > 1 || found.isEmpty { model.show(found.isEmpty ? "No lyrics found." : "Found lyrics for \(found.count) of \(targets.count) files.", symbol: "quote.bubble") }
    }
}

// MARK: - All fields

struct FieldsPane: View {
    var model: AppModel
    var items: [AudioItem]
    /// Fields added here before they have a value.
    @State private var added: [TagField] = []
    @State private var customName = ""
    @State private var isNaming = false

    private var fields: [TagField] {
        var present = Set(items.flatMap { $0.edits.fields.keys })
        present.formUnion(added)
        // Lyrics have a tab of their own.
        present.remove(.lyrics)
        return Array(present)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Menu("Add Field") {
                ForEach(TagField.Group.allCases.filter { $0 != .other }) { group in
                    Menu(group.rawValue) {
                        ForEach(TagField.known.filter { $0.group == group && !fields.contains($0) && $0 != .lyrics }) { field in
                            Button(field.title) { added.append(field) }
                        }
                    }
                }
                Divider()
                Button("Custom Field…") { isNaming = true }
            }
            .fixedSize()
            ForEach(TagField.Group.allCases) { group in
                let inGroup = TagField.known.filter { $0.group == group && fields.contains($0) } + (group == .other ? fields.filter { !$0.isKnown }.sorted() : [])
                if !inGroup.isEmpty {
                    InspectorSection(title: group.rawValue) {
                        ForEach(inGroup) { field in
                            HStack(alignment: .bottom, spacing: 6) {
                                TagFieldEditor(model: model, field: field, items: items)
                                Button {
                                    added.removeAll { $0 == field }
                                    model.edit(items, name: "Remove \(field.title)") { $0.set(field, []) }
                                } label: { Image(systemName: "minus.circle").frame(width: 20, height: 26) }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                                    .help("Remove \(field.title)")
                                    .accessibilityLabel("Remove \(field.title)")
                            }
                        }
                    }
                }
            }
            Text("Separate several values with a semicolon and a space.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
        }
        .onChange(of: items.map(\.id)) { _, _ in added = [] }
        .alert("Custom Field", isPresented: $isNaming) {
            TextField("Name", text: $customName)
            Button("Add") {
                let name = customName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty, !name.contains("=") { added.append(.named(name)) }
                customName = ""
            }
            Button("Cancel", role: .cancel) { customName = "" }
        } message: { Text("Other apps show the field under this name.") }
    }
}

// MARK: - File info

struct InfoPane: View {
    var items: [AudioItem]

    var body: some View {
        if items.count == 1 { single(items[0]) } else { several }
    }

    private func single(_ item: AudioItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            InspectorSection(title: "Audio") {
                InspectorRow(label: "Format", value: item.info.codec)
                InspectorRow(label: "Length", value: TextTools.duration(item.info.duration))
                if item.info.bitrate > 0 { InspectorRow(label: "Bit rate", value: "\(item.info.bitrate) kbps") }
                if item.info.sampleRate > 0 { InspectorRow(label: "Sample rate", value: TableColumn(.sampleRate).text(item)) }
                if item.info.bitsPerSample > 0 { InspectorRow(label: "Bit depth", value: "\(item.info.bitsPerSample)-bit") }
                InspectorRow(label: "Channels", value: item.info.channels == 1 ? "Mono" : item.info.channels == 2 ? "Stereo" : "\(item.info.channels)")
                InspectorRow(label: "Quality", value: item.info.isLossless ? "Lossless" : "Compressed")
            }
            InspectorSection(title: "Tags") {
                InspectorRow(label: "Stored as", value: item.info.tagKinds.isEmpty ? "No tags yet" : item.info.tagKinds.joined(separator: ", "))
                InspectorRow(label: "Fields", value: item.edits.fields.count.formatted())
                InspectorRow(label: "Pictures", value: item.artworkSummary.count.formatted())
            }
            InspectorSection(title: "File") {
                InspectorRow(label: "Name", value: item.url.lastPathComponent)
                if item.isRenamed { InspectorRow(label: "New name", value: item.fileName) }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Folder").foregroundStyle(.secondary)
                    Text((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                InspectorRow(label: "Size", value: TableColumn(.size).text(item))
                InspectorRow(label: "Modified", value: TableColumn(.modified).text(item))
            }
        }
    }

    private var several: some View {
        InspectorSection(title: "\(items.count.formatted()) Files") {
            InspectorRow(label: "Total length", value: TextTools.duration(items.reduce(0) { $0 + $1.info.duration }))
            InspectorRow(label: "Total size", value: Int64(items.reduce(0) { $0 + $1.fileSize }).formatted(.byteCount(style: .file)))
            InspectorRow(label: "Formats", value: Set(items.map(\.info.codec)).sorted().joined(separator: ", "))
            InspectorRow(label: "Lossless", value: "\(items.filter(\.info.isLossless).count) of \(items.count)")
            InspectorRow(label: "Folders", value: Set(items.map { $0.url.deletingLastPathComponent() }).count.formatted())
        }
    }
}
