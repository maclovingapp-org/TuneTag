import SwiftUI
import TuneTagCore

struct ExportSheet: View {
    var model: AppModel
    @AppStorage("exportFormat") private var format = ExportFormat.csv
    @AppStorage("exportPattern") private var pattern = "%artist% - %title%"
    @State private var fields: [TagField] = [.track, .title, .artist, .album, .albumArtist, .genre, .date]
    @Environment(\.dismiss) private var dismiss

    private var problem: String? {
        if format == .text { do { _ = try TuneTagCore.Pattern(pattern) } catch { return error.localizedDescription } }
        return nil
    }

    var body: some View {
        let count = model.targets.count
        VStack(alignment: .leading, spacing: 16) {
            Text("Export \(count.formatted()) \(count == 1 ? "File" : "Files")").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Picker("Format", selection: $format) { ForEach(ExportFormat.allCases) { Text($0.title).tag($0) } }
            switch format {
            case .csv, .html: LabeledContent("Columns") { FieldsMenu(fields: $fields, emptyTitle: "Choose Fields") }
            case .text:
                PatternField(text: $pattern)
                if let problem { Text(problem).font(.subheadline).foregroundStyle(.secondary) }
            case .json: Text("Every tag and the audio details.").foregroundStyle(.secondary)
            case .m3u: Text("Paths are relative to the playlist, so the folder can move.").foregroundStyle(.secondary)
            }
            if format == .csv {
                Text("You can edit the table in Numbers or Excel and read it back with File › Import Tags from CSV.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Export…", action: export).keyboardShortcut(.defaultAction).disabled(problem != nil || (fields.isEmpty && [.csv, .html].contains(format)))
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 440)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Music.\(format.fileExtension)"
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Exporter.export(model.targets, as: format, fields: fields, pattern: pattern, to: url).write(to: url, options: .atomic)
            dismiss()
            model.show("Exported to \(url.lastPathComponent)", symbol: "square.and.arrow.up")
        } catch {
            dismiss()
            model.show(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
        }
    }
}

struct ProblemsSheet: View {
    var report: ProblemReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(report.title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(report.problems) { problem in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(problem.file).fontWeight(.medium)
                            Text(problem.message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: min(360, CGFloat(report.problems.count) * 52))
            HStack {
                Button("Copy List") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report.problems.map { "\($0.file): \($0.message)" }.joined(separator: "\n"), forType: .string)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
