import SwiftUI
import TuneTagCore

/// What a field holds across the selected files.
struct SharedValue: Equatable {
    var text = ""
    var isMixed = false
    var isChanged = false

    init(_ field: TagField, _ items: [AudioItem]) {
        text = items.first?.text(field) ?? ""
        isMixed = items.contains { $0.text(field) != text }
        if isMixed { text = "" }
        isChanged = items.contains { $0.isChanged(field) }
    }
}

/// A labelled field that edits every selected file. The value is applied when typing ends.
struct TagFieldEditor: View {
    var model: AppModel
    var field: TagField
    var items: [AudioItem]
    var showsLabel = true
    var alignment = TextAlignment.leading

    @State private var text = ""
    @State private var isEdited = false
    /// The files being typed into. They can differ from `items` by the time focus moves away.
    @State private var targets: [UUID] = []
    @FocusState private var isFocused: Bool

    private var shared: SharedValue { SharedValue(field, items) }

    var body: some View {
        let shared = shared
        VStack(alignment: .leading, spacing: 3) {
            if showsLabel {
                HStack(spacing: 4) {
                    Text(field.title).font(.subheadline).foregroundStyle(.secondary)
                    if shared.isChanged { ChangedDot() }
                }
            }
            input(prompt: shared.isMixed ? (field.kind == .number || field.kind == .date || field == TagField("INITIALKEY") ? "Mixed" : "Multiple Values") : "")
                .textFieldStyle(.plain)
                .multilineTextAlignment(alignment)
                .focused($isFocused)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(minHeight: 26)
                .background(Palette.container, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isFocused ? Palette.accent : Palette.separator, lineWidth: isFocused ? 2 : 1)
                }
                .accessibilityLabel(field.title)
                .accessibilityHint(shared.isMixed ? "The selected files have different values" : "")
        }
        .onAppear { text = shared.text }
        .onChange(of: shared.text) { _, new in if !isFocused || !isEdited { text = new; isEdited = false } }
        .onChange(of: items.map(\.id)) { _, _ in
            apply()
            text = self.shared.text
            isEdited = false
            targets = items.map(\.id)
        }
        .onChange(of: text) { old, new in if isFocused, old != new { isEdited = true } }
        .onChange(of: isFocused) { _, focused in
            if focused { targets = items.map(\.id) } else { apply() }
        }
        .onSubmit(apply)
    }

    @ViewBuilder private func input(prompt: String) -> some View {
        if field.kind == .long {
            TextField(field.title, text: $text, prompt: Text(prompt), axis: .vertical).lineLimit(2...6)
        } else {
            TextField(field.title, text: $text, prompt: Text(prompt))
                .textInputSuggestions {
                    ForEach(suggestions, id: \.self) { Text($0).textInputCompletion($0) }
                }
        }
    }

    /// Values already used in the open files, so names are spelled the same way everywhere.
    private var suggestions: [String] {
        guard isFocused, isEdited, field.kind == .text, field != .title, text.count >= 1 else { return [] }
        let typed = text.lowercased()
        var seen = Set<String>()
        for item in model.items {
            for value in item[field] where value.lowercased().hasPrefix(typed) && value != text { seen.insert(value) }
            if seen.count > 50 { break }
        }
        return seen.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(6).map(\.self)
    }

    private func apply() {
        guard isEdited else { return }
        isEdited = false
        model.set(field, text, on: targets.compactMap(model.item))
    }
}

/// Marks a value that isn't saved yet.
struct ChangedDot: View {
    var body: some View {
        Circle().fill(Palette.accent).frame(width: 5, height: 5)
            .help("Changed, not saved")
            .accessibilityLabel("Changed")
    }
}

struct StarRating: View {
    var stars: Int?
    var set: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { star in
                Button { set(star == stars ? 0 : star) } label: {
                    Image(systemName: star <= (stars ?? 0) ? "star.fill" : "star")
                        .font(.system(size: 14))
                        .foregroundStyle(star <= (stars ?? 0) ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.tertiary))
                        .frame(width: 20, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue(stars.map { "\($0) of 5 stars" } ?? "Multiple values")
        .accessibilityAdjustableAction { direction in
            let now = stars ?? 0
            set(direction == .increment ? min(5, now + 1) : max(0, now - 1))
        }
    }
}
