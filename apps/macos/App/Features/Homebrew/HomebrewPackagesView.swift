import CloakToolsCore
import SwiftUI

struct HomebrewPackagesView: View {
    let model: HomebrewModel
    @Binding var query: String
    @Binding var kind: BrewPackageKind?
    let searchRequest: Int
    @State private var lookedUp: BrewCommandQuery?
    @State private var providers: [BrewPackageID] = []
    @State private var lookupFailed = false
    @State private var retryLookup = 0
    @FocusState private var searchFocused: Bool
    @State private var visibleCount = 50
    @State private var removing: BrewPackageID?
    @State private var decisionOnly: BrewPackageID?
    @State private var inspecting: BrewPackageID?
    @State private var adopting = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .body) private var filterWidth: CGFloat = 112

    private var searching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let command = BrewCommandQuery(query)
        let names = command?.isDiagnostic == true ? [] : model.catalog?.matching(query, kind: kind) ?? []
        let lookup = kind == .cask || model.catalog == nil ? nil : command
        let ready = lookup != nil && lookedUp == lookup
        let found = ready ? providers.filter { model.catalog?.contains($0) == true } : []
        let matches = found + names.filter { !found.contains($0) }
        let waitingForLookup = matches.isEmpty && lookup != nil && !ready
        let lookupUnavailable = matches.isEmpty && ready && lookupFailed
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(searching ? "Search results" : "Installed packages")
                    .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if model.catalog != nil && !waitingForLookup && !lookupUnavailable {
                    let count = matches.count
                    Text(count == 1 ? "1 package" : "\(count.formatted()) packages")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
                Button("Adopt Apps…", systemImage: "plus.app") { adopting = true }
                    .modifier(DialogActionStyle())
                    .disabled(!model.canChangePackages)
                    .help("Find apps on this Mac that Homebrew can manage")
            }
            HStack(spacing: 8) {
                WorkbenchSearchField(query: $query, prompt: "Search packages or commands")
                    .fixedSize(horizontal: false, vertical: true)
                    .focused($searchFocused)
                    .help("Search by package name, command name, or a pasted command-not-found message")
                packageTypeFilter
            }
            if let activity = model.activity { OperationFeedback(activity: model.activityLabel ?? activity.label) }
            BrewVendorFeedback(model: model)
            if let notice = model.packageNotice {
                Label(notice, systemImage: "info.circle").font(.callout)
            }
            if let failure = model.packageFailure {
                HomebrewFailureView(failure: failure)
                if model.catalogNeedsReload {
                    if model.catalog != nil {
                        Text("Showing the last package list. Retry to verify what’s installed.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Button("Retry") { perform(.packages) }.disabled(model.activity != nil)
                }
            }
            if let catalog = model.catalog {
                Group {
                    if lookupUnavailable, let lookup {
                        ContentUnavailableView {
                            Label("Command lookup unavailable", systemImage: "exclamationmark.circle")
                        } description: {
                            Text("Couldn’t look up the command “\(lookup.name)”.")
                        } actions: {
                            Button("Retry Lookup") { retryLookup += 1 }
                        }
                    } else if waitingForLookup {
                        ProgressView("Finding packages…").controlSize(.small)
                    } else {
                        results(matches, installed: catalog.installed, command: lookup, providers: Set(found))
                            .id(kind)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
            }
        }
        .padding(20)
        .task(id: LookupRequest(query: lookup, location: model.executable, retry: retryLookup)) {
            lookedUp = nil
            providers = []
            lookupFailed = false
            guard let lookup else { return }
            do {
                try await Task.sleep(for: .milliseconds(300))
                let result = try await model.commandProviders(for: lookup)
                try Task.checkCancellation()
                providers = result
            } catch {
                guard !Task.isCancelled else { return }
                lookupFailed = true
            }
            lookedUp = lookup
        }
        .onChange(of: searchRequest) { searchFocused = true }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Refresh Catalog", systemImage: "arrow.clockwise") { perform(.refreshCatalog) }
                    .help("Refresh the Homebrew catalog and installed packages")
                    .disabled(model.activity != nil)
            }
            .visibilityPriority(.low)
        }
        .onChange(of: query) { visibleCount = 50 }
        .onChange(of: kind) { visibleCount = 50 }
        .onAppear { if model.activity == nil { perform(.packages) } }
        .onChange(of: model.activity) { loadIfNeeded() }
        .onChange(of: model.guided.map(\.id)) { old, _ in
            if let displayed = decisionOnly, !model.guided.contains(where: { !$0.batch && $0.package == displayed }) {
                inspecting = nil
            } else if inspecting == nil, let fresh = model.guided.first(where: { !$0.batch && $0.operation != .update && !old.contains($0.id) }) {
                decisionOnly = fresh.package
                inspecting = fresh.package
            }
        }
        .sheet(isPresented: $adopting) {
            BrewAdoptionView(model: model)
        }
        .sheet(item: $inspecting, onDismiss: { decisionOnly = nil }) { package in
            BrewPackageDetailsView(model: model, package: package, offersInstall: true) { inspecting = nil }
                .frame(width: 460)
        }
        .alert("Uninstall \(removing?.name ?? "")?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { package in
            Button("Cancel", role: .cancel) {}
            Button("Uninstall", role: .destructive) { perform(.uninstall(package)) }
        } message: { package in
            Text("Homebrew will remove this \(package.kind.rawValue) from your Mac.")
        }
    }

    private var packageTypeFilter: some View {
        let solid = reduceTransparency || contrast == .increased
        return PackageTypePopUp(kind: $kind, bordered: solid)
            .frame(width: filterWidth, height: 28)
            .glassEffect(solid ? .identity : .regular.interactive(), in: .capsule)
            .help("Filter packages by type")
    }

    @ViewBuilder private func results(_ matches: [BrewPackageID], installed: Set<BrewPackageID>,
                                      command: BrewCommandQuery?, providers: Set<BrewPackageID>) -> some View {
        if matches.isEmpty {
            ContentUnavailableView {
                Label(emptyTitle, systemImage: searching ? "magnifyingglass" : "shippingbox")
            } description: {
                if command?.isDiagnostic == true {
                    Text("Homebrew couldn’t find a formula for this command.")
                } else if kind == .cask && BrewCommandQuery(query)?.isDiagnostic == true {
                    Text("Choose All Types to search for a command.")
                } else {
                    Text(searching ? "Try another package or command name." : "Search by name to find a package to install.")
                }
            } actions: {
                if kind != nil {
                    Button("Show All Types") { kind = nil }
                } else if searching {
                    Button("Clear Search") { query = "" }
                }
            }
        } else {
            List {
                if searching {
                    ForEach(matches.prefix(visibleCount)) { package in
                        row(package, installed: package.isInstalled(in: installed),
                            command: providers.contains(package) ? command?.name : nil)
                    }
                    if matches.count > visibleCount {
                        Button("Show More") { visibleCount += 50 }
                            .listRowSeparator(.hidden)
                    }
                } else if kind != nil {
                    ForEach(matches.sorted(by: displayOrder)) { row($0, installed: true) }
                } else {
                    let casks = matches.filter { $0.kind == .cask }
                    installedGroup("Apps and other casks", packages: casks)
                    installedGroup("Formulae", packages: matches.filter { $0.kind == .formula }, topSpacing: casks.isEmpty ? 0 : 12)
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .id(query)
        }
    }

    private var emptyTitle: LocalizedStringKey {
        switch kind {
        case .formula: searching ? "No matching formulae" : "No installed formulae"
        case .cask: searching ? "No matching casks" : "No installed casks"
        case nil: searching ? "No matching packages" : "No installed packages"
        }
    }

    @ViewBuilder private func installedGroup(_ title: LocalizedStringKey, packages: [BrewPackageID], topSpacing: CGFloat = 0) -> some View {
        if !packages.isEmpty {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, topSpacing)
                .accessibilityAddTraits(.isHeader)
                .listRowSeparator(.hidden)
            ForEach(packages.sorted(by: displayOrder)) { row($0, installed: true) }
        }
    }

    private func displayOrder(_ lhs: BrewPackageID, _ rhs: BrewPackageID) -> Bool {
        let order = lhs.displayName.localizedStandardCompare(rhs.displayName)
        return order == .orderedSame ? lhs.name < rhs.name : order == .orderedAscending
    }

    private func row(_ package: BrewPackageID, installed: Bool, command: String? = nil) -> some View {
        let tap = package.tapName
        let typeLabel = package.kind == .cask ? "Cask" : "Formula"
        let detail = [command.map { "Provides " + $0 } ?? "", searching && kind == nil ? typeLabel : "", tap, searching && installed ? "Installed" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let tint = package.kind == .cask ? Color.accentColor : Color.secondary
        return HStack(spacing: 10) {
            Button { inspecting = package } label: {
                HStack(spacing: 10) {
                    Image(systemName: package.kind == .cask ? "macwindow" : "shippingbox")
                        .font(.body.weight(.medium)).foregroundStyle(tint)
                        .frame(width: 30, height: 30)
                        .background(tint.opacity(0.1), in: .rect(cornerRadius: 7))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(package.displayName).fontWeight(.medium)
                            .lineLimit(1).truncationMode(.middle)
                        if !detail.isEmpty {
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Show details for " + package.name)
            .accessibilityLabel("Details for \(package.name), \(typeLabel)")
            .accessibilityValue(command.map { "Provides " + $0 } ?? "")
            if model.guided.contains(where: { !$0.batch && $0.package == package }) {
                Button("Review…") { decisionOnly = package; inspecting = package }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    .accessibilityLabel("Review action for \(package.name)")
            } else if installed {
                Button { Task { if !(await model.prepareRemoval(package)) { removing = package } } } label: {
                    Image(systemName: "trash").frame(width: 28, height: 28).contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Uninstall " + package.name + "…")
                .accessibilityLabel("Uninstall \(package.name) \(package.kind.rawValue)")
                .disabled(!model.canChangePackages)
            } else {
                Button("Install") { perform(.install(package)) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    .accessibilityLabel("Install \(package.name) \(package.kind.rawValue)")
                    .disabled(!model.canChangePackages)
            }
        }
        .padding(.vertical, 4)
        .listRowSeparator(.hidden)
    }

    private func loadIfNeeded() {
        if model.activity == nil && model.catalogNeedsReload && model.packageFailure == nil { perform(.packages) }
    }

    private func perform(_ action: HomebrewModel.Action) {
        Task { await model.perform(action) }
    }
}

private struct LookupRequest: Equatable {
    let query: BrewCommandQuery?
    let location: URL?
    let retry: Int
}

private struct PackageTypePopUp: NSViewRepresentable {
    @Binding var kind: BrewPackageKind?
    let bordered: Bool
    private static let choices: [(kind: BrewPackageKind?, title: String)] = [
        (nil, String(localized: "All Types")),
        (.formula, String(localized: "Formulae")),
        (.cask, String(localized: "Casks"))
    ]

    func makeCoordinator() -> Coordinator { Coordinator($kind) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.cell = FilterCell(textCell: "", pullsDown: false)
        button.addItems(withTitles: Self.choices.map(\.title))
        button.controlSize = .large
        button.alignment = .natural
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setAccessibilityLabel(String(localized: "Package type"))
        button.target = context.coordinator
        button.action = #selector(Coordinator.selectType(_:))
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.selection = $kind
        button.isBordered = bordered
        if let index = Self.choices.firstIndex(where: { $0.kind == kind }), button.indexOfSelectedItem != index {
            button.selectItem(at: index)
        }
    }

    @MainActor final class Coordinator: NSObject {
        var selection: Binding<BrewPackageKind?>
        init(_ selection: Binding<BrewPackageKind?>) { self.selection = selection }

        @objc func selectType(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard PackageTypePopUp.choices.indices.contains(index) else { return }
            selection.wrappedValue = PackageTypePopUp.choices[index].kind
        }
    }

    private final class FilterCell: NSPopUpButtonCell {
        override func drawInterior(withFrame frame: NSRect, in controlView: NSView) {
            let content = isBordered ? frame : frame.insetBy(dx: 6, dy: 0)
            super.drawInterior(withFrame: content, in: controlView)
        }
    }
}

extension BrewPackageID {
    var tapName: String {
        name.split(separator: "/").dropLast().joined(separator: "/")
    }
}

struct HomebrewFailureView: View {
    let failure: HomebrewModel.Failure

    var body: some View {
        OperationFeedback(error: failure.title)
        if let guidance = failure.guidance { Text(guidance).font(.callout) }
        DisclosureGroup("Homebrew details") {
            ScrollView {
                Text(failure.detail).font(.callout.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 110)
        }
    }
}

extension FocusedValues {
    @Entry var packageBrowser: HomebrewBrowserState?
}
