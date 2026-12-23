import SwiftUI
import TuneTagCore

/// Every save, newest first, with a button to put the old tags and names back.
struct HistoryScreen: View {
    var model: AppModel
    @State private var expanded: Set<UUID> = []

    var body: some View {
        VStack(spacing: 0) {
            TopBar {
                BarTitle(title: "History", subtitle: model.settings.historyDays > 0 ? "Kept for \(model.settings.historyDays) days" : "Kept until you delete it")
                Spacer(minLength: 8)
            }
            if model.historyEntries.isEmpty {
                InspectorEmpty(symbol: "clock.arrow.circlepath", title: "Nothing Saved Yet",
                               message: "After you save, you can put the previous tags, artwork and file names back from here.")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(model.historyEntries) { entry in
                            HistoryRow(model: model, entry: entry, isExpanded: Binding(
                                get: { expanded.contains(entry.id) },
                                set: { if $0 { expanded.insert(entry.id) } else { expanded.remove(entry.id) } }
                            ))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 60)
                }
            }
        }
        .overlay(alignment: .bottom) { ProgressNote(model: model) }
    }
}

private struct ProgressNote: View {
    var model: AppModel
    var body: some View {
        if let progress = model.progress {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(progress.label) }
                .padding(.horizontal, 16)
                .frame(height: Metrics.barControlHeight)
                .glassEffect(.regular, in: .capsule)
                .padding(.bottom, 16)
        } else if let notice = model.notice {
            Label(notice.text, systemImage: notice.symbol)
                .padding(.horizontal, 16)
                .frame(height: Metrics.barControlHeight)
                .glassEffect(.regular, in: .capsule)
                .padding(.bottom, 16)
                .task(id: notice.id) {
                    AccessibilityNotification.Announcement(notice.text).post()
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { model.notice = nil }
                }
        }
    }
}

private struct HistoryRow: View {
    var model: AppModel
    var entry: HistoryStore.Entry
    @Binding var isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button { isExpanded.toggle() } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 20, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? "Hide details" : "Show details")
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.fileCount == 1 ? URL(fileURLWithPath: entry.records[0].path).lastPathComponent : "\(entry.fileCount.formatted()) files")
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)) · \(summary)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if entry.restored { Text("Put back").font(.subheadline).foregroundStyle(.secondary) }
                Button("Put Back") { Task { await model.restore(entry) } }
                    .disabled(model.isBusy || entry.restored)
                    .help("Write the previous tags, artwork and names to these files")
            }
            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(entry.records.prefix(50).indices, id: \.self) { details(entry.records[$0]) }
                    if entry.fileCount > 50 { Text("and \((entry.fileCount - 50).formatted()) more").foregroundStyle(.secondary) }
                }
                .font(.subheadline)
                .padding(.leading, 30)
            }
        }
        .padding(12)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var summary: String {
        var parts = Set(entry.records.flatMap { $0.newFields.keys }).map { TagField($0).title }.sorted()
        if entry.records.contains(where: { $0.artwork != nil }) { parts.append("Artwork") }
        if entry.records.contains(where: { $0.path != $0.oldPath }) { parts.append("File name") }
        return parts.count > 4 ? parts.prefix(4).joined(separator: ", ") + " and \(parts.count - 4) more" : parts.joined(separator: ", ")
    }

    private func details(_ record: HistoryStore.Record) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if entry.fileCount > 1 { Text(URL(fileURLWithPath: record.path).lastPathComponent).fontWeight(.medium) }
            if record.path != record.oldPath {
                ChangeLine(label: "Name", old: URL(fileURLWithPath: record.oldPath).lastPathComponent, new: URL(fileURLWithPath: record.path).lastPathComponent)
            }
            ForEach(record.newFields.keys.sorted(), id: \.self) { key in
                ChangeLine(label: TagField(key).title, old: (record.fields[key] ?? []).joined(separator: "; "), new: (record.newFields[key] ?? []).joined(separator: "; "))
            }
            if record.artwork != nil { Text("Artwork changed").foregroundStyle(.secondary) }
        }
    }
}

/// "Title  old → new", used in History and in batch previews.
struct ChangeLine: View {
    var label: String
    var old: String
    var new: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label).foregroundStyle(.secondary).frame(width: 96, alignment: .leading).lineLimit(1)
            // Long values go on two lines, so the new one can be read in full.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    oldValue.lineLimit(1)
                    arrow
                    newValue.lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    oldValue.lineLimit(1).truncationMode(.middle)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        arrow
                        newValue.lineLimit(2).truncationMode(.middle)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var oldValue: Text { Text(old.isEmpty ? "Empty" : old).foregroundStyle(old.isEmpty ? .tertiary : .secondary) }
    private var newValue: Text { Text(new.isEmpty ? "Empty" : new).foregroundStyle(new.isEmpty ? .tertiary : .primary) }
    private var arrow: some View {
        Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary).accessibilityLabel("to")
    }
}
