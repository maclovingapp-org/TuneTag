import SwiftUI
import TuneTagCore

/// The Macloving inspector: an inset, rounded, flat panel with a capsule tab strip.
struct InspectorPanel: View {
    @Bindable var model: AppModel

    var body: some View {
        let items = model.selectedItems
        VStack(spacing: 0) {
            CapsuleTabs(selection: $model.inspectorTab)
                .padding(10)
            if items.isEmpty {
                InspectorEmpty(symbol: "tag", title: "No Selection", message: "Select files to see and change their tags.")
            } else if model.inspectorTab == .lyrics {
                LyricsPane(model: model, items: items).padding([.horizontal, .bottom], Metrics.inspectorPadding)
            } else {
                ScrollView {
                    Group {
                        switch model.inspectorTab {
                        case .tags: TagsPane(model: model, items: items)
                        case .artwork: ArtworkPane(model: model, items: items)
                        case .fields: FieldsPane(model: model, items: items)
                        case .info, .lyrics: InfoPane(items: items)
                        }
                    }
                    .padding(.horizontal, Metrics.inspectorPadding)
                    .padding(.top, 4)
                    .padding(.bottom, Metrics.inspectorPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(width: Metrics.inspectorWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: Metrics.inspectorRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Metrics.inspectorRadius, style: .continuous))
        .disabled(model.isBusy)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Inspector")
    }
}

/// A quiet capsule track with a capsule selection: selected height = track height − 2 × inset.
struct CapsuleTabs: View {
    @Binding var selection: InspectorTab
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(InspectorTab.allCases) { tab in
                Button {
                    Commands.endEditing()
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { selection = tab }
                } label: {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(selection == tab ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: Metrics.tabSelectedHeight)
                        .background {
                            if selection == tab {
                                Capsule()
                                    .fill(Palette.tabSelected)
                                    .shadow(color: .black.opacity(0.08), radius: 1, y: 0.5)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(tab.title)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selection == tab ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(Metrics.tabTrackInset)
        .frame(height: Metrics.tabTrackHeight)
        .background(Palette.tabTrack, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Inspector sections")
    }
}

struct InspectorSection<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 16)
    }
}

struct InspectorRow: View {
    var label: String
    var value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 8)
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The no-selection state, centred in the inspector body.
struct InspectorEmpty: View {
    var symbol: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
