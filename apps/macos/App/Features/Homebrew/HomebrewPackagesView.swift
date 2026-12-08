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
    @State private var visibleCount = 50
    @State private var removing: BrewPackageID?
    @State private var decisionOnly: BrewPackageID?
    @State private var inspecting: BrewPackageID?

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
            BrewBrowserHeader(
                title: searching ? "Search results" : "Installed packages",
                count: model.catalog == nil || waitingForLookup || lookupUnavailable ? nil :
                    matches.count == 1 ? "1 package" : "\(matches.count.formatted()) packages",
                query: $query, prompt: "Search packages or commands", searchRequest: searchRequest,
                searchHelp: "Search by package name, command name, or a pasted command-not-found message",
                selection: $kind, options: [(nil, "All Types"), (.formula, "Formulae"), (.cask, "Casks")],
                filterLabel: "Package type", filterHelp: "Filter packages by type"
            )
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
            BrewListHeading(title: title, topSpacing: topSpacing)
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
        return HStack(spacing: 10) {
            Button { inspecting = package } label: {
                HStack(spacing: 10) {
                    BrewPackageIcon(kind: package.kind)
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
            .accessibilityValue(Text([command.map { "Provides " + $0 } ?? "", installed ? "Installed" : ""]
                .filter { !$0.isEmpty }.joined(separator: ", ")))
            if model.guided.contains(where: { !$0.batch && $0.package == package }) {
                BrewPackageActionButton(.review, package: package) {
                    decisionOnly = package
                    inspecting = package
                }
            } else if installed {
                BrewPackageActionButton(.uninstall, package: package) {
                    Task { if !(await model.prepareRemoval(package)) { removing = package } }
                }
                .disabled(!model.canChangePackages)
            } else {
                BrewPackageActionButton(.install, package: package) { perform(.install(package)) }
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

extension BrewPackageID {
    var tapName: String {
        name.split(separator: "/").dropLast().joined(separator: "/")
    }
}

struct HomebrewFailureView: View {
    let failure: HomebrewModel.Failure

    var embeddedInDetails = false

    private var diagnostics: some View {
        Text(failure.detail).font(.callout.monospaced()).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        if failure.needsAppManagement {
            Label("Check App Management access", systemImage: "lock.shield").font(.headline)
        } else {
            InlineError(message: failure.title)
        }
        if let guidance = failure.guidance { Text(guidance).font(.callout) }
        DisclosureGroup("Homebrew details") {
            if embeddedInDetails {
                diagnostics
            } else {
                DialogDetails { diagnostics }.frame(maxHeight: 110)
            }
        }
    }
}

extension FocusedValues {
    @Entry var packageBrowser: HomebrewBrowserState?
}

struct BrewPackageIcon: View {
    let kind: BrewPackageKind

    var body: some View {
        let tint = kind == .cask ? Color.accentColor : Color.secondary
        Image(systemName: kind == .cask ? "macwindow" : "shippingbox")
            .font(.body.weight(.medium)).foregroundStyle(tint)
            .frame(width: 34, height: 34)
            .background(tint.opacity(0.1), in: .rect(cornerRadius: 7))
            .accessibilityHidden(true)
    }
}
