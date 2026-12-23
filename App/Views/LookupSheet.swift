import SwiftUI
import TuneTagCore

/// Finds an album on MusicBrainz, pairs its tracks with the files, and fills in tags and artwork.
struct LookupSheet: View {
    var model: AppModel
    @State private var artist = ""
    @State private var album = ""
    @State private var results: [ReleaseSummary] = []
    @State private var chosen: ReleaseSummary.ID?
    @State private var release: Release?
    @State private var matches: [UUID: ReleaseTrack.ID] = [:]
    @State private var state = Phase.idle
    @State private var message: String?
    @State private var includesArtwork = true
    @State private var includesIDs = true
    @State private var onlyEmpty = false
    @State private var isApplying = false
    @State private var searchTask: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    enum Phase { case idle, searching, searched }

    private var service: MusicBrainz { MusicBrainz(client: model.web) }
    private var files: [AudioItem] { model.targets }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Look Up Album").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                TextField("Artist", text: $artist).frame(width: 190).onSubmit(search)
                TextField("Album, barcode or MusicBrainz link", text: $album).frame(width: 260).onSubmit(search)
                Button("Search", action: search).disabled(artist.isEmpty && album.isEmpty)
            }
            .textFieldStyle(.roundedBorder)
            .padding(20)
            Divider()
            HStack(spacing: 0) {
                resultList.frame(width: 340)
                Divider()
                trackList.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            footer
        }
        .frame(width: 980, height: 640)
        .onAppear(perform: start)
        .onDisappear { searchTask?.cancel() }
        .task(id: chosen) { await load() }
    }

    // MARK: Results

    @ViewBuilder private var resultList: some View {
        switch state {
        case .idle:
            InspectorEmpty(symbol: "sparkle.magnifyingglass", title: "Find an Album", message: "Enter an artist, an album or both.")
        case .searching:
            VStack(spacing: 10) { ProgressView(); Text("Searching MusicBrainz").foregroundStyle(.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        case .searched where results.isEmpty:
            InspectorEmpty(symbol: message == nil ? "magnifyingglass" : "wifi.exclamationmark", title: message == nil ? "Nothing Found" : "Search Didn’t Work",
                           message: message ?? "Try only the album name, or check the spelling.")
        case .searched:
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(results) { result in
                        ResultRow(result: result, fileCount: files.count, isSelected: chosen == result.id, service: service) { chosen = result.id }
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: Tracks

    @ViewBuilder private var trackList: some View {
        if let release {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 12) {
                        RemoteCover(id: release.id, service: service, size: 64)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(release.summary.title).font(.headline).lineLimit(1)
                            Text(release.summary.artist).lineLimit(1)
                            Text(release.summary.details).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.bottom, 14)
                    ForEach(files) { file in
                        HStack(spacing: 12) {
                            Text(file.fileName).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                            Text(TextTools.duration(file.info.duration)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                            Picker("Track for \(file.fileName)", selection: Binding(get: { matches[file.id] }, set: { choose($0, for: file.id) })) {
                                Text("Don’t change").tag(ReleaseTrack.ID?.none)
                                Divider()
                                ForEach(release.tracks) { track in
                                    Text("\(position(track, in: release)). \(track.title)  \(TextTools.duration(track.duration))").tag(Optional(track.id))
                                }
                            }
                            .labelsHidden()
                            .frame(width: 280)
                        }
                        .frame(minHeight: 32)
                    }
                }
                .padding(20)
            }
        } else if let message, state == .searched, !results.isEmpty {
            InspectorEmpty(symbol: "wifi.exclamationmark", title: "Couldn’t Load the Album", message: message)
        } else if chosen != nil {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            InspectorEmpty(symbol: "list.number", title: "\(files.count.formatted()) \(files.count == 1 ? "File" : "Files")",
                           message: "Choose an album to pair its tracks with your files.")
        }
    }

    private func position(_ track: ReleaseTrack, in release: Release) -> String {
        (release.tracks.last?.disc ?? 1) > 1 ? "\(track.disc)-\(track.number)" : "\(track.number)"
    }

    /// A track belongs to one file, so choosing it takes it from another.
    private func choose(_ track: ReleaseTrack.ID?, for file: UUID) {
        if let track, let other = matches.first(where: { $0.value == track })?.key { matches[other] = nil }
        matches[file] = track
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 16) {
            Toggle("Artwork", isOn: $includesArtwork)
            Toggle("MusicBrainz IDs", isOn: $includesIDs).help("Lets other apps recognise the exact recording and release")
            Toggle("Only fill empty fields", isOn: $onlyEmpty)
            Spacer()
            if isApplying { ProgressView().controlSize(.small) }
            Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(matches.isEmpty ? "Apply" : "Apply to \(matches.count) \(matches.count == 1 ? "File" : "Files")") { Task { await apply() } }
                .keyboardShortcut(.defaultAction)
                .disabled(matches.isEmpty || release == nil || isApplying)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: Work

    private func start() {
        func common(_ values: [String]) -> String {
            Dictionary(values.filter { !$0.isEmpty }.map { ($0, 1) }, uniquingKeysWith: +).max { $0.value < $1.value }?.key ?? ""
        }
        album = common(files.map { $0.text(.album) })
        artist = common(files.map { $0[.albumArtist].first ?? $0[.artist].first ?? "" })
        // Untagged files often sit in a folder named after the album.
        if album.isEmpty, let folder = files.first?.url.deletingLastPathComponent().lastPathComponent, files.count > 1 {
            let parts = folder.components(separatedBy: " - ")
            if parts.count == 2 { artist = artist.isEmpty ? parts[0] : artist; album = parts[1] } else { album = folder }
        }
        if !album.isEmpty { search() }
    }

    private func search() {
        guard !(artist.isEmpty && album.isEmpty) else { return }
        searchTask?.cancel()
        state = .searching
        (results, chosen, release, matches, message) = ([], nil, nil, [:], nil)
        let service = service, artist = artist, album = album, count = files.count
        searchTask = Task {
            do {
                let isDirect = MusicBrainz.releaseID(in: album) != nil || (album.count >= 8 && album.allSatisfy(\.isNumber))
                let found = isDirect ? try await service.search(text: album) : try await service.search(artist: artist, album: album, tracks: count)
                if Task.isCancelled { return }
                results = found
                // The best match opens right away.
                chosen = found.first?.id
            } catch is CancellationError { return
            } catch { message = error.localizedDescription }
            state = .searched
        }
    }

    private func load() async {
        guard let chosen else { return }
        (release, matches, message) = (nil, [:], nil)
        do {
            let loaded = try await service.release(chosen)
            if Task.isCancelled { return }
            release = loaded
            matches = TrackMatcher.match(files, to: loaded.tracks)
        } catch is CancellationError {
        } catch { message = error.localizedDescription }
    }

    private func apply() async {
        guard let release else { return }
        isApplying = true
        defer { isApplying = false }
        var cover: Artwork?
        if includesArtwork, files.contains(where: { matches[$0.id] != nil && !(onlyEmpty && $0.artworkSummary.count > 0) }) {
            do { cover = try await service.cover(for: release.id, size: model.settings.coverSize) }
            catch { model.show("The tags were filled in, but the artwork couldn’t be downloaded.", symbol: "wifi.exclamationmark") }
        }
        let limit = model.settings.artworkLimit
        if limit > 0 { cover = cover.map { ArtworkTools.resized($0, maxPixels: limit) } }
        let updated = files.compactMap { file -> AudioItem? in
            guard let id = matches[file.id], let track = release.tracks.first(where: { $0.id == id }) else { return nil }
            return LookupSheet.fill(file, from: track, cover: cover, includesIDs: includesIDs, onlyEmpty: onlyEmpty)
        }
        model.commit(updated, name: "Look Up Album")
        if model.notice == nil { model.show("Filled in \(updated.count) \(updated.count == 1 ? "file" : "files"). Save to keep the changes.", symbol: "pencil.circle.fill") }
        dismiss()
    }

    static func fill(_ file: AudioItem, from track: ReleaseTrack, cover: Artwork?, includesIDs: Bool, onlyEmpty: Bool) -> AudioItem {
        var file = file
        for (field, values) in track.fields {
            if !includesIDs, field.key.hasPrefix("MUSICBRAINZ_") { continue }
            if onlyEmpty, !file[field].isEmpty { continue }
            file.set(field, values)
        }
        if let cover, file.info.supportsPictures, !(onlyEmpty && file.artworkSummary.count > 0) { file.setArtwork([cover]) }
        return file
    }
}

private extension ReleaseSummary {
    var details: String {
        [year, country, format, "\(trackCount) \(trackCount == 1 ? "track" : "tracks")", label, note].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct ResultRow: View {
    var result: ReleaseSummary
    var fileCount: Int
    var isSelected: Bool
    var service: MusicBrainz
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                RemoteCover(id: result.id, service: service, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(result.title).fontWeight(.medium).lineLimit(1)
                    Text(result.artist).lineLimit(1)
                    Text(result.details).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if result.trackCount == fileCount {
                    Image(systemName: "checkmark.circle").foregroundStyle(.secondary).help("Same number of tracks as your files")
                        .accessibilityLabel("Same number of tracks")
                }
            }
            .padding(8)
            .background(isSelected ? Palette.accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(result.details)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct RemoteCover: View {
    var id: String
    var service: MusicBrainz
    var size: CGFloat
    @State private var image: NSImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        ZStack {
            shape.fill(Palette.hover)
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Image(systemName: "music.note").foregroundStyle(.tertiary) }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .task(id: id) {
            image = nil
            if let data = try? await service.thumbnail(for: id), !Task.isCancelled { image = NSImage(data: data) }
        }
        .accessibilityHidden(true)
    }
}
