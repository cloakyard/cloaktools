import CloakToolsCore
import SwiftUI

struct HomebrewPackagesView: View {
    let model: HomebrewModel
    @Binding var query: String
    @Binding var kind: BrewPackageKind?
    @State private var visibleCount = 50
    @State private var removing: BrewPackageID?
    @State private var inspecting: BrewPackageID?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var searching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let matches = model.catalog?.matching(query, kind: kind)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(searching ? "Search results" : "Installed packages")
                    .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if let count = matches?.count {
                    Text(count == 1 ? "1 package" : "\(count.formatted()) packages")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            HStack(spacing: 8) {
                WorkbenchSearchField(query: $query, prompt: "Search Homebrew packages")
                    .fixedSize(horizontal: false, vertical: true)
                packageTypeFilter
            }
            if let activity = model.activity { OperationFeedback(activity: activity.label) }
            if let notice = model.packageNotice {
                Label(notice, systemImage: "info.circle").font(.callout)
            }
            if model.errorTitle != nil { HomebrewFailureView(model: model) }
            if let catalog = model.catalog, let matches {
                results(matches, installed: catalog.installed)
                    .id(kind)
            } else {
                Spacer()
            }
        }
        .padding(20)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Refresh Catalog", systemImage: "arrow.clockwise") { perform(.check) }
                    .help("Refresh the Homebrew catalog and installed packages")
                    .disabled(model.activity != nil)
            }
            .visibilityPriority(.low)
        }
        .onChange(of: query) { visibleCount = 50 }
        .onChange(of: kind) { visibleCount = 50 }
        .onAppear { if model.activity == nil { perform(.packages) } }
        .onChange(of: model.activity) { loadIfNeeded() }
        .sheet(item: $inspecting) { package in
            BrewPackageDetailsView(model: model, package: package)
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
        let picker = Picker("Package type", selection: $kind) {
            Text("All Types").tag(BrewPackageKind?.none)
            Text("Formulae").tag(BrewPackageKind.formula)
            Text("Casks").tag(BrewPackageKind.cask)
        }
        .pickerStyle(.menu)
        .labelsHidden()

        return Group {
            if reduceTransparency || contrast == .increased {
                picker.buttonStyle(.bordered)
            } else {
                picker.buttonStyle(.borderless)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 28)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        .controlSize(.large)
        .fixedSize()
        .help("Filter packages by type")
    }

    @ViewBuilder private func results(_ matches: [BrewPackageID], installed: Set<BrewPackageID>) -> some View {
        if matches.isEmpty {
            ContentUnavailableView {
                Label(emptyTitle, systemImage: searching ? "magnifyingglass" : "shippingbox")
            } description: {
                Text(searching ? "Try another package name." : "Search by name to find a package to install.")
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
                        row(package, installed: installed.contains(package))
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

    private func row(_ package: BrewPackageID, installed: Bool) -> some View {
        let tap = package.name.split(separator: "/").dropLast().joined(separator: "/")
        let typeLabel = package.kind == .cask ? "Cask" : "Formula"
        let detail = [searching && kind == nil ? typeLabel : "", tap, searching && installed ? "Installed" : ""]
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
            if installed {
                Button { removing = package } label: {
                    Image(systemName: "trash").frame(width: 28, height: 28).contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Uninstall " + package.name + "…")
                .accessibilityLabel("Uninstall \(package.name) \(package.kind.rawValue)")
                .disabled(model.activity != nil)
            } else {
                Button("Install") { perform(.install(package)) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    .accessibilityLabel("Install \(package.name) \(package.kind.rawValue)")
                    .disabled(model.activity != nil)
            }
        }
        .padding(.vertical, 4)
        .listRowSeparator(.hidden)
    }

    private func loadIfNeeded() {
        if model.activity == nil && model.catalog == nil && model.errorTitle == nil { perform(.packages) }
    }

    private func perform(_ action: HomebrewModel.Action) {
        Task { await model.perform(action) }
    }
}

private extension BrewPackageID {
    var displayName: String {
        name.split(separator: "/").last.map(String.init) ?? name
    }
}

struct HomebrewFailureView: View {
    let model: HomebrewModel

    var body: some View {
        OperationFeedback(error: model.errorTitle)
        DisclosureGroup("Homebrew details") {
            ScrollView {
                Text(model.errorDetail).font(.callout.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 110)
        }
    }
}
