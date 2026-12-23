import SwiftUI
import TuneTagCore

/// Builds a list of steps, shows what they'd do to each file, and applies them. Applying only changes pending
/// values; files are written on Save.
struct BatchSheet: View {
    struct Entry: Identifiable { let id = UUID(); var step: BatchStep }

    var model: AppModel
    @State private var steps: [Entry]
    @State private var name: String
    @State private var preview = BatchPreview()
    @State private var isNaming = false
    @State private var newName = ""
    @State private var isApplying = false
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, steps: [BatchStep], name: String?) {
        self.model = model
        _steps = State(initialValue: steps.map { Entry(step: $0) })
        _name = State(initialValue: name ?? "")
    }

    private var isReady: Bool { !steps.isEmpty && steps.allSatisfy { $0.step.problem == nil } }
    private var title: String { !name.isEmpty ? name : steps.count == 1 ? steps[0].step.kind.title : "Change Files" }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.title3.weight(.semibold)).lineLimit(1)
                        .padding(.horizontal, 20)
                        .padding(.top, 20)
                        .padding(.bottom, 12)
                        .accessibilityAddTraits(.isHeader)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach($steps) { $entry in
                                StepCard(step: $entry.step, model: model, canRemove: steps.count > 1,
                                         moveUp: entry.id == steps.first?.id ? nil : { move(entry.id, by: -1) },
                                         moveDown: entry.id == steps.last?.id ? nil : { move(entry.id, by: 1) }) {
                                    steps.removeAll { $0.id == entry.id }
                                }
                            }
                            Menu {
                                ForEach(BatchStep.Kind.allCases) { kind in
                                    Button(kind.title, systemImage: kind.symbol) { steps.append(Entry(step: kind.defaultStep)) }
                                }
                            } label: { Label("Add Step", systemImage: "plus") }
                                .fixedSize()
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                    }
                }
                .frame(width: 380)
                Divider()
                PreviewList(preview: preview, isReady: isReady)
            }
            Divider()
            footer
        }
        .frame(width: 940, height: 600)
        .task(id: steps.map(\.step)) {
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { await refresh() }
        }
        .alert("Save Action", isPresented: $isNaming) {
            TextField("Name", text: $newName)
            Button("Save", action: saveAction)
            Button("Cancel", role: .cancel) {}
        } message: { Text("It will appear in the Actions menu.") }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button("Save as Action…") { newName = name.isEmpty ? title : name; isNaming = true }.disabled(!isReady)
            Spacer()
            if isApplying { ProgressView().controlSize(.small) }
            Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(applyTitle) { Task { await apply() } }
                .keyboardShortcut(.defaultAction)
                .disabled(!isReady || isApplying || (preview.isComplete && preview.changed == 0))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var applyTitle: String {
        guard preview.isComplete, preview.changed > 0 else { return "Apply" }
        return preview.changed == 1 ? "Change 1 File" : "Change \(preview.changed.formatted()) Files"
    }

    private func move(_ id: UUID, by offset: Int) {
        guard let index = steps.firstIndex(where: { $0.id == id }), steps.indices.contains(index + offset) else { return }
        steps.swapAt(index, index + offset)
    }

    private func options(artwork: Bool) -> BatchRunner.Options {
        var options = BatchRunner.Options()
        options.includesArtwork = artwork
        options.nameReplacement = model.settings.nameReplacement
        return options
    }

    private func refresh() async {
        guard isReady else { preview = BatchPreview(); return }
        let items = model.targets, list = steps.map(\.step), options = options(artwork: false)
        let task = Task.detached { () -> BatchPreview in
            let result = BatchRunner.run(list, on: items, options: options)
            return BatchPreview(before: items, after: result, steps: list)
        }
        let new = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if !Task.isCancelled { preview = new }
    }

    private func apply() async {
        isApplying = true
        let items = model.targets, list = steps.map(\.step), options = options(artwork: true)
        let result = await Task.detached { BatchRunner.run(list, on: items, options: options) }.value
        let changed = zip(items, result).filter { $0.edits != $1.edits }.count
        for case .rename(let pattern) in list { model.settings.remember(namePattern: pattern) }
        model.commit(result, name: title)
        isApplying = false
        dismiss()
        model.show(changed == 0 ? "Nothing needed changing." : "Changed \(changed.formatted()) \(changed == 1 ? "file" : "files"). Save to keep the changes.",
                   symbol: changed == 0 ? "checkmark.circle" : "pencil.circle.fill")
    }

    private func saveAction() {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        name = trimmed
        let action = SavedAction(name: trimmed, steps: steps.map(\.step))
        // The same name replaces the earlier version.
        if let index = model.settings.actions.firstIndex(where: { $0.name == trimmed }) {
            model.settings.actions[index].steps = action.steps
        } else { model.settings.actions.append(action) }
    }
}

/// What a batch would change, computed off the main thread.
struct BatchPreview: Sendable {
    struct Change: Sendable { let label: String; let old: String; let new: String }
    struct Row: Identifiable, Sendable { let id: UUID; let file: String; let changes: [Change] }

    var rows: [Row] = []
    var changed = 0
    var total = 0
    /// Artwork steps aren't run for the preview.
    var hasArtworkStep = false
    var isComplete = false

    init() {}

    nonisolated init(before: [AudioItem], after: [AudioItem], steps: [BatchStep]) {
        total = before.count
        for (old, new) in zip(before, after) where old.edits != new.edits {
            changed += 1
            guard rows.count < 400 else { continue }
            var changes: [Change] = []
            if old.currentURL != new.currentURL {
                let sameFolder = old.folder == new.folder
                changes.append(Change(label: "File Name", old: old.fileName, new: sameFolder ? new.fileName : new.currentURL.pathComponents.suffix(3).joined(separator: "/")))
            }
            for field in Set(old.edits.fields.keys).union(new.edits.fields.keys).sorted() where old[field] != new[field] {
                changes.append(Change(label: field.title, old: old.text(field), new: new.text(field)))
            }
            if old.artworkSummary != new.artworkSummary { changes.append(Change(label: "Artwork", old: "\(old.artworkSummary.count) pictures", new: "None")) }
            rows.append(Row(id: old.id, file: old.fileName, changes: changes))
        }
        hasArtworkStep = steps.contains { [.artworkFromFolder, .resizeArtwork].contains($0.kind) }
        isComplete = !hasArtworkStep
    }
}

private struct PreviewList: View {
    var preview: BatchPreview
    var isReady: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(heading)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 12)
            if preview.rows.isEmpty {
                InspectorEmpty(symbol: isReady ? "checkmark.circle" : "ellipsis.circle", title: message.0, message: message.1)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(preview.rows) { row in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(row.file).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                ForEach(row.changes.prefix(6).indices, id: \.self) { index in
                                    ChangeLine(label: row.changes[index].label, old: row.changes[index].old, new: row.changes[index].new)
                                }
                                if row.changes.count > 6 { Text("and \(row.changes.count - 6) more").foregroundStyle(.secondary) }
                            }
                        }
                        if preview.changed > preview.rows.count {
                            Text("and \((preview.changed - preview.rows.count).formatted()) more files").foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var heading: String {
        preview.total == 0 ? "Preview" : "Preview: \(preview.changed.formatted()) of \(preview.total.formatted()) files change"
    }

    private var message: (String, String) {
        if !isReady { return ("Not Ready Yet", "Fill in the step on the left to see what it does.") }
        if preview.hasArtworkStep { return ("Artwork Isn’t Previewed", "Pictures are read when you apply. You can undo it, and nothing is written until you save.") }
        return ("Nothing to Change", "These files already look the way the steps would leave them.")
    }
}

private struct StepCard: View {
    @Binding var step: BatchStep
    var model: AppModel
    var canRemove: Bool
    var moveUp: (() -> Void)?
    var moveDown: (() -> Void)?
    var remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: step.kind.symbol).foregroundStyle(.secondary).frame(width: Metrics.iconColumn).accessibilityHidden(true)
                Text(step.kind.title).font(.headline)
                Spacer()
                if canRemove {
                    Menu {
                        Button("Move Up") { moveUp?() }.disabled(moveUp == nil)
                        Button("Move Down") { moveDown?() }.disabled(moveDown == nil)
                        Divider()
                        Button("Remove Step", action: remove)
                    } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("Step options")
                }
            }
            StepEditor(step: $step, model: model)
            if let problem = step.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .symbolRenderingMode(.multicolor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// The controls of one step.
private struct StepEditor: View {
    @Binding var step: BatchStep
    var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { controls }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func binding<Value>(_ value: Value, _ make: @escaping (Value) -> BatchStep) -> Binding<Value> {
        Binding(get: { value }, set: { step = make($0) })
    }

    @ViewBuilder private var controls: some View {
        switch step {
        case .rename(let pattern):
            PatternField(text: binding(pattern) { .rename(pattern: $0) }, suggestions: renameSuggestions)
            note("A slash makes folders. Text in [square brackets] is left out when its fields are empty.")
        case .fromFileName(let pattern):
            PatternField(text: binding(pattern) { .fromFileName(pattern: $0) }, suggestions: NameParser.suggestions, showsFunctions: false)
            note("Describe how the names are written. Use %skip% for parts to ignore, and slashes to read folder names.")
        case .setField(let field, let pattern, let onlyIfEmpty):
            FieldPicker(field: binding(field) { .setField(field: $0, pattern: pattern, onlyIfEmpty: onlyIfEmpty) })
            PatternField(text: binding(pattern) { .setField(field: field, pattern: $0, onlyIfEmpty: onlyIfEmpty) })
            Toggle("Only where it’s empty", isOn: binding(onlyIfEmpty) { .setField(field: field, pattern: pattern, onlyIfEmpty: $0) })
        case .replace(let fields, let find, let with, let isRegex, let matchCase):
            StepRow("In") {
                FieldsMenu(fields: binding(fields) { .replace(fields: $0, find: find, with: with, isRegex: isRegex, matchCase: matchCase) }, emptyTitle: "All Text Fields")
            }
            StepRow("Find") {
                TextField("Find", text: binding(find) { .replace(fields: fields, find: $0, with: with, isRegex: isRegex, matchCase: matchCase) }).labelsHidden()
            }
            StepRow("Replace with") {
                TextField("Replace with", text: binding(with) { .replace(fields: fields, find: find, with: $0, isRegex: isRegex, matchCase: matchCase) }).labelsHidden()
            }
            HStack(spacing: 16) {
                Toggle("Match case", isOn: binding(matchCase) { .replace(fields: fields, find: find, with: with, isRegex: isRegex, matchCase: $0) })
                Toggle("Regular expression", isOn: binding(isRegex) { .replace(fields: fields, find: find, with: with, isRegex: $0, matchCase: matchCase) })
            }
        case .changeCase(let fields, let style):
            StepRow("In") { FieldsMenu(fields: binding(fields) { .changeCase(fields: $0, style: style) }, emptyTitle: "All Text Fields") }
            StepRow("Style") {
                Picker("Style", selection: binding(style) { .changeCase(fields: fields, style: $0) }) { ForEach(TextCase.allCases) { Text($0.title).tag($0) } }
                .labelsHidden()
            }
            if style == .title { note("Keeps names like McCartney and AC/DC, and small words like “of” lowercase.") }
        case .number(let options):
            StepRow("Start at") { Stepper("\(options.start)", value: binding(options.start) { value in .number(options.with { $0.start = value }) }, in: 0...999).accessibilityLabel("Start at") }
            StepRow("Start again") {
                Picker("Start again", selection: binding(options.restart) { value in .number(options.with { $0.restart = value }) }) {
                    Text("Never").tag(BatchStep.NumberOptions.Restart.never)
                    Text("For each folder").tag(BatchStep.NumberOptions.Restart.folder)
                    Text("For each album and disc").tag(BatchStep.NumberOptions.Restart.album)
                }
                .labelsHidden()
            }
            StepRow("Digits") {
                Picker("Digits", selection: binding(options.padding) { value in .number(options.with { $0.padding = value }) }) {
                    Text("1, 2, 3").tag(0); Text("01, 02, 03").tag(2); Text("001, 002, 003").tag(3)
                }
                .labelsHidden()
            }
            Toggle("Set the total as well", isOn: binding(options.setTotal) { value in .number(options.with { $0.setTotal = value }) })
            note("Files are numbered in the order the list shows them.")
        case .cleanUp(let options):
            Toggle("Remove extra spaces", isOn: binding(options.trimSpaces) { value in .cleanUp(options.with { $0.trimSpaces = value }) })
            Toggle("Remove repeated values", isOn: binding(options.removeDuplicateValues) { value in .cleanUp(options.with { $0.removeDuplicateValues = value }) })
            Toggle("Turn underscores into spaces", isOn: binding(options.underscoresToSpaces) { value in .cleanUp(options.with { $0.underscoresToSpaces = value }) })
            Toggle("Straighten curly quotes", isOn: binding(options.straightenQuotes) { value in .cleanUp(options.with { $0.straightenQuotes = value }) })
            Toggle("Remove web addresses", isOn: binding(options.removeURLs) { value in .cleanUp(options.with { $0.removeURLs = value }) })
        case .featuring(let place):
            StepRow("Move “feat.” to") {
                Picker("Move “feat.” to", selection: binding(place) { .featuring($0) }) {
                    Text("Artist").tag(BatchStep.FeaturingPlace.artist); Text("Title").tag(BatchStep.FeaturingPlace.title)
                }
                .labelsHidden()
            }
        case .splitValues(let field, let separator):
            FieldPicker(field: binding(field) { .splitValues(field: $0, separator: separator) })
            StepRow("Split at") { TextField("Split at", text: binding(separator) { .splitValues(field: field, separator: $0) }).labelsHidden().frame(width: 90) }
            note("“Rock; Pop” becomes two values that other apps can list separately.")
        case .joinValues(let field, let separator):
            FieldPicker(field: binding(field) { .joinValues(field: $0, separator: separator) })
            StepRow("Join with") { TextField("Join with", text: binding(separator) { .joinValues(field: field, separator: $0) }).labelsHidden().frame(width: 90) }
        case .removeFields(let fields):
            FieldsMenu(fields: binding(fields) { .removeFields($0) }, emptyTitle: "Choose Fields")
        case .keepFields(let fields):
            FieldsMenu(fields: binding(fields) { .keepFields($0) }, emptyTitle: "Choose Fields")
            note("Every other text field is removed. Artwork stays.")
        case .repairText(let fields, let encoding):
            StepRow("In") { FieldsMenu(fields: binding(fields) { .repairText(fields: $0, encoding: encoding) }, emptyTitle: "All Text Fields") }
            StepRow("The text should be") {
                Picker("The text should be", selection: binding(encoding) { .repairText(fields: fields, encoding: $0) }) { ForEach(TextRepair.allCases) { Text($0.title).tag($0) } }
                .labelsHidden()
            }
            note("For old tags that show as symbols, like “Êèíî” instead of “Кино”.")
        case .artworkFromFolder(let onlyMissing):
            Toggle("Only files without artwork", isOn: binding(onlyMissing) { .artworkFromFolder(onlyMissing: $0) })
            note("Uses cover, folder, front, album or artwork (JPG, PNG, WebP, HEIC) from each file’s folder.")
        case .resizeArtwork(let pixels):
            StepRow("Largest side") {
                Picker("Largest side", selection: binding(pixels) { .resizeArtwork(maxPixels: $0) }) {
                    ForEach([300, 500, 600, 800, 1000, 1200, 1500, 2000, 3000], id: \.self) { Text("\($0) pixels").tag($0) }
                }
                .labelsHidden()
            }
            note("Smaller pictures are left as they are.")
        case .removeArtwork:
            note("Removes every embedded picture.")
        }
    }

    private var renameSuggestions: [String] {
        var seen = Set<String>()
        return (model.settings.recentNamePatterns + [
            "$num(%track%,2) - %title%", "$num(%track%,2) %title%", "%artist% - %title%", "[%disc%-]$num(%track%,2) - %title%",
            "%artist% - %album% - $num(%track%,2) - %title%", "$if2(%albumartist%,%artist%)/%album%/$num(%track%,2) %title%",
            "$if2(%albumartist%,%artist%)/[%year% - ]%album%/$num(%track%,2) %title%",
        ]).filter { seen.insert($0).inserted }
    }
}

private extension BatchStep.NumberOptions {
    func with(_ change: (inout Self) -> Void) -> Self { var copy = self; change(&copy); return copy }
}
private extension BatchStep.CleanOptions {
    func with(_ change: (inout Self) -> Void) -> Self { var copy = self; change(&copy); return copy }
}

/// Labels share one column, so the controls line up.
struct StepRow<Content: View>: View {
    var label: String
    @ViewBuilder var content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).frame(width: 92, alignment: .leading).accessibilityHidden(true)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
