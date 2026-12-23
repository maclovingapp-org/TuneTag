import SwiftUI
import TuneTagCore

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                row("All Files", "music.note.list", model.items.count, .all)
                row("Unsaved Changes", "pencil.circle", model.changedCount, .changed)
                row("History", "clock.arrow.circlepath", nil, .history)

                if !model.items.isEmpty {
                    SidebarHeading(title: "Check")
                    ForEach(LibraryCheck.allCases) { check in
                        row(check.title, check.symbol, model.checkCounts[check] ?? 0, .check(check)).help(check.help)
                    }

                    HStack(spacing: 4) {
                        SidebarHeading(title: "Browse")
                        Picker("Browse by", selection: $model.browse) {
                            ForEach(BrowseMode.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .fixedSize()
                        .padding(.top, 10)
                    }
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(model.groups) { group in
                            row(group.label, model.browse.symbol, group.count, .group(model.browse, group.name))
                                .help(model.browse == .folders ? group.name : group.label)
                        }
                    }
                }
            }
            .padding(.horizontal, Metrics.sidebarInset)
            .padding(.bottom, 8)
        }
        .scrollIndicators(.never)
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: Metrics.trafficLightsInset) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Menu {
                Button("Add Files…") { Commands.addFiles(model) }
                Button("Add Folder…") { Commands.addFolder(model) }
            } label: {
                Label("Add Music", systemImage: "plus")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: Metrics.barControlHeight)
                    .contentShape(Capsule())
            } primaryAction: { Commands.addFiles(model) }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .glassEffect(.regular.interactive(), in: .capsule)
            .disabled(model.isBusy)
            .padding(Metrics.sidebarInset)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar")
    }

    private func row(_ title: String, _ symbol: String, _ count: Int?, _ item: SidebarItem) -> some View {
        SidebarRow(title: title, symbol: symbol, count: count == 0 ? nil : count, isSelected: model.sidebar == item) {
            Commands.endEditing()
            model.sidebar = item
        }
    }
}
