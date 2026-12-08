import SwiftUI

/// Both Homebrew lists keep their controls anchored as results and filters change.
struct BrewBrowserHeader<Filter: Equatable>: View {
    let title: LocalizedStringKey
    let count: String?
    @Binding var query: String
    let prompt: String
    let searchRequest: Int
    let searchHelp: String
    @Binding var selection: Filter?
    let options: [(value: Filter?, title: String)]
    let filterLabel: String
    let filterHelp: String
    var appStore: AppStoreUpdateModel? = nil

    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .body) private var filterWidth: CGFloat = 152

    var body: some View {
        let solid = reduceTransparency || contrast == .increased
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let count {
                    ViewThatFits(in: .horizontal) {
                        if let checked = appStore?.report?.checked {
                            Text("\(count) · Checked \(checked.formatted(date: .omitted, time: .shortened))")
                        }
                        Text(count)
                    }
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
                if let appStore {
                    Group {
                        if appStore.hasRequestedCheck {
                            OpenAppStoreButton(store: appStore)
                        } else {
                            CheckAppStoreButton(store: appStore)
                        }
                    }
                    .buttonSizing(.flexible)
                    .frame(width: filterWidth)
                }
            }
            .frame(minHeight: 28)
            HStack(spacing: 8) {
                WorkbenchSearchField(query: $query, prompt: prompt)
                    .fixedSize(horizontal: false, vertical: true)
                    .focused($searchFocused)
                    .help(searchHelp)
                BrewFilterPopUp(selection: Binding(
                    get: { options.firstIndex { $0.value == selection } ?? 0 },
                    set: { selection = options[$0].value }
                ), titles: options.map(\.title), label: filterLabel, bordered: solid)
                .frame(width: filterWidth, height: 28)
                .glassEffect(solid ? .identity : .regular.interactive(), in: .capsule)
                .help(filterHelp)
            }
        }
        .onChange(of: searchRequest) { searchFocused = true }
    }
}

private struct BrewFilterPopUp: NSViewRepresentable {
    @Binding var selection: Int
    let titles: [String]
    let label: String
    let bordered: Bool

    func makeCoordinator() -> Coordinator { Coordinator($selection) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.cell = FilterCell(textCell: "", pullsDown: false)
        button.addItems(withTitles: titles)
        button.controlSize = .large
        button.alignment = .natural
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setAccessibilityLabel(label)
        button.target = context.coordinator
        button.action = #selector(Coordinator.selectType(_:))
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.selection = $selection
        button.isBordered = bordered
        if button.indexOfSelectedItem != selection {
            button.selectItem(at: selection)
        }
    }

    @MainActor final class Coordinator: NSObject {
        var selection: Binding<Int>
        init(_ selection: Binding<Int>) { self.selection = selection }

        @objc func selectType(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard index >= 0, index < sender.numberOfItems else { return }
            selection.wrappedValue = index
        }
    }

    private final class FilterCell: NSPopUpButtonCell {
        override func drawInterior(withFrame frame: NSRect, in controlView: NSView) {
            let content = isBordered ? frame : frame.insetBy(dx: 6, dy: 0)
            super.drawInterior(withFrame: content, in: controlView)
        }
    }
}

struct BrewListHeading: View {
    let title: LocalizedStringKey
    let topSpacing: CGFloat

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, topSpacing)
            .accessibilityAddTraits(.isHeader)
            .listRowSeparator(.hidden)
    }
}

struct BrewVersionLabel: View {
    let source: String?
    let installed: String
    let latest: String?

    var body: some View {
        HStack(spacing: 5) {
            if let source {
                Text(source)
                Text("·").accessibilityHidden(true)
            }
            Text(installed).truncationMode(.middle)
            if let latest {
                Image(systemName: "arrow.right").imageScale(.small).accessibilityHidden(true)
                Text(latest).fontWeight(.medium).foregroundStyle(.tint)
            }
        }
        .font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
    }
}
