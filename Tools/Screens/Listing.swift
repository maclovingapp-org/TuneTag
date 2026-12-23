import SwiftUI
import TuneTagCore

/// The screenshots for macloving.app. Made by Scripts/listing.sh, which supplies songs of normal length.
@MainActor
func renderListing(_ model: AppModel, music: URL) {
    let size = NSSize(width: 1360, height: 820)
    run { await model.add([music]) }
    model.sort = [SortKey(column: TableColumn(TagField.album)), SortKey(column: TableColumn(TagField.track))]
    model.edit(model.items, name: "Setup") { item in
        guard !item.text(.artist).isEmpty else { return }
        item.set(.albumArtist, item.text(.artist))
        item.set(.disc, "1")
        item.set(.discTotal, "1")
        item.set(.bpm, "\(84 + (Int(item.text(.track)) ?? 0) * 6)")
        item.set(TagField("INITIALKEY"), ["Am", "C", "Em", "G", "Dm", "F"][(Int(item.text(.track)) ?? 1) - 1])
    }
    run { _ = await model.save(model.changedItems) }
    model.notice = nil

    let folk = model.items.filter { $0.text(.genre) == "Indie Folk" }
    let jazz = model.items.filter { $0.text(.genre) == "Jazz" }
    model.selection = [folk[2].id]
    model.set(.title, "The Lamplighter (Live)", on: [folk[2]])
    render("listing-tags", size: size, seconds: 2, MainWindow(model: model))
    model.inspectorTab = .artwork
    model.selection = [folk[0].id]
    render("listing-artwork", size: size, seconds: 2, MainWindow(model: model))
    model.inspectorTab = .tags
    model.selection = Set(folk.map(\.id))
    model.set(.genre, "Folk", on: folk)
    render("listing-several", size: size, seconds: 2, MainWindow(model: model))
    model.revert(model.changedItems)

    model.selection = Set(jazz.map(\.id))
    render("listing-rename", size: size, seconds: 2, OverWindow(model: model, sheet: BatchSheet(
        model: model, steps: [.rename(pattern: "%artist%/%album%/$num(%track%,2) %title%")], name: nil)))
    var numbers = BatchStep.NumberOptions()
    numbers.restart = .album
    let tagged = model.items.filter { !$0.text(.album).isEmpty }
    model.selection = Set(tagged.map(\.id))
    render("listing-steps", size: size, seconds: 2, OverWindow(model: model, sheet: BatchSheet(model: model, steps: [
        .setField(field: .comment, pattern: "%album% (%year%)", onlyIfEmpty: true), .number(numbers),
        .rename(pattern: "%artist%/%album%/$num(%track%,2) %title%"),
    ], name: "Tidy Albums")))
}

/// A sheet as it appears over the main window.
private struct OverWindow<Sheet: View>: View {
    var model: AppModel
    var sheet: Sheet

    var body: some View {
        MainWindow(model: model)
            .overlay { Color.black.opacity(0.18).ignoresSafeArea() }
            .overlay {
                sheet
                    .frame(width: 940, height: 600)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .clipShape(.rect(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 30, y: 12)
            }
    }
}
