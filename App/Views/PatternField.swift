import SwiftUI
import TuneTagCore

/// A text field for patterns, with a menu that inserts fields and functions.
struct PatternField: View {
    @Binding var text: String
    var suggestions: [String] = []
    var showsFunctions = true

    var body: some View {
        HStack(spacing: 6) {
            TextField("Pattern", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .labelsHidden()
                .accessibilityLabel("Pattern")
            Menu {
                if !suggestions.isEmpty {
                    Section("Patterns") { ForEach(suggestions, id: \.self) { pattern in Button(pattern) { text = pattern } } }
                }
                Section("Insert Field") {
                    ForEach([TagField.title, .artist, .album, .albumArtist, .track, .disc, .date, .genre]) { field in
                        Button(field.title) { text += "%\(field.patternName)%" }
                    }
                    Menu("More Fields") {
                        ForEach(TagField.known.filter { $0.kind != .long }) { field in Button(field.title) { text += "%\(field.patternName)%" } }
                    }
                    if showsFunctions {
                        Menu("File") {
                            ForEach(AudioItem.filePatternNames, id: \.name) { name in Button(name.title) { text += "%\(name.name)%" } }
                        }
                    }
                }
                if showsFunctions {
                    Section("Insert Function") {
                        Menu("Functions") {
                            ForEach(PatternFunctions.all) { function in
                                Button { text += function.usage } label: { Text(function.usage); Text(function.summary) }
                            }
                        }
                    }
                }
            } label: { Image(systemName: "plus") }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Insert a field or function")
                .accessibilityLabel("Insert")
        }
    }
}

/// Chooses several fields from a menu.
struct FieldsMenu: View {
    @Binding var fields: [TagField]
    var emptyTitle: String

    var body: some View {
        Menu {
            if emptyTitle != "Choose Fields" { Button(emptyTitle) { fields = [] }; Divider() }
            ForEach(TagField.known.filter { $0.group == .main || $0.group == .people }) { toggle($0) }
            ForEach([TagField.Group.release, .details, .sorting, .classical, .podcast, .identifiers, .replayGain]) { group in
                Menu(group.rawValue) { ForEach(TagField.known.filter { $0.group == group }) { toggle($0) } }
            }
        } label: { Text(title).lineLimit(1) }
            .accessibilityLabel("Fields: \(title)")
    }

    private var title: String {
        if fields.isEmpty { return emptyTitle }
        let names = fields.map(\.title)
        return names.count > 3 ? names.prefix(3).joined(separator: ", ") + " + \(names.count - 3)" : names.joined(separator: ", ")
    }

    private func toggle(_ field: TagField) -> some View {
        Toggle(field.title, isOn: Binding(get: { fields.contains(field) }, set: { on in
            if on { fields.append(field) } else { fields.removeAll { $0 == field } }
        }))
    }
}

struct FieldPicker: View {
    @Binding var field: TagField

    var body: some View {
        StepRow("Field") { picker }
    }

    private var picker: some View {
        Picker("Field", selection: $field) {
            ForEach(TagField.Group.allCases.filter { $0 != .other }) { group in
                Section(group.rawValue) { ForEach(TagField.known.filter { $0.group == group }) { Text($0.title).tag($0) } }
            }
            if !field.isKnown { Text(field.title).tag(field) }
        }
        .labelsHidden()
    }
}
