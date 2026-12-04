import CloakToolsCore
import SwiftUI

struct HomebrewPackagesView: View {
    let model: HomebrewModel
    @Binding var query: String
    @State private var visibleCount = 50
    @State private var removing: BrewPackageID?

    private var searching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let matches = model.catalog?.matching(query)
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
            WorkbenchSearchField(query: $query, prompt: "Search all Homebrew packages")
                .fixedSize(horizontal: false, vertical: true)
            if let activity = model.activity { OperationFeedback(activity: activity.label) }
            if let notice = model.packageNotice {
                Label(notice, systemImage: "info.circle").font(.callout)
            }
            if model.errorTitle != nil { HomebrewFailureView(model: model) }
            if let catalog = model.catalog, let matches {
                results(matches, installed: catalog.installed)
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
        .onAppear { if model.activity == nil { perform(.packages) } }
        .onChange(of: model.activity) { loadIfNeeded() }
        .alert("Uninstall \(removing?.name ?? "")?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { package in
            Button("Cancel", role: .cancel) {}
            Button("Uninstall", role: .destructive) { perform(.uninstall(package)) }
        } message: { package in
            Text("Homebrew will remove this \(package.kind.rawValue) from your Mac.")
        }
    }

    @ViewBuilder private func results(_ matches: [BrewPackageID], installed: Set<BrewPackageID>) -> some View {
        if matches.isEmpty {
            ContentUnavailableView {
                Label(searching ? "No matching packages" : "No installed packages",
                      systemImage: searching ? "magnifyingglass" : "shippingbox")
            } description: {
                Text(searching ? "Try another name or refresh the Homebrew catalog." : "Search by name to install your first package.")
            } actions: {
                if searching { Button("Clear Search") { query = "" } }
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
        let kind = package.kind == .cask ? "Cask" : "Formula"
        let tint = package.kind == .cask ? Color.accentColor : Color.secondary
        return HStack(spacing: 10) {
            Image(systemName: package.kind == .cask ? "macwindow" : "shippingbox")
                .font(.body.weight(.medium)).foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.1), in: .rect(cornerRadius: 7))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(package.displayName).fontWeight(.medium).textSelection(.enabled)
                    .lineLimit(1).truncationMode(.middle)
                if searching || !tap.isEmpty {
                    Text([searching ? kind : "", tap, searching && installed ? "Installed" : ""]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .help(package.name)
            Spacer(minLength: 8)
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
