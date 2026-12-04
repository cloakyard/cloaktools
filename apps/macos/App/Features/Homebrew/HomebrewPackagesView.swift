import CloakToolsCore
import SwiftUI

struct HomebrewPackagesView: View {
    let model: HomebrewModel
    @State private var query = ""
    @State private var visibleCount = 50
    @State private var removing: BrewPackageID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                WorkbenchSearchField(query: $query, prompt: "Search packages by name")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Refresh Catalog", systemImage: "arrow.clockwise") { perform(.check) }
                    .labelStyle(.iconOnly).help("Refresh the Homebrew catalog and installed packages").disabled(model.activity != nil)
            }
            if let activity = model.activity { OperationFeedback(activity: activity.label) }
            if let notice = model.packageNotice {
                Label(notice, systemImage: "info.circle").font(.callout)
            }
            if model.errorTitle != nil { HomebrewFailureView(model: model) }
            if let catalog = model.catalog {
                results(catalog)
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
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

    @ViewBuilder private func results(_ catalog: BrewCatalog) -> some View {
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let matches = catalog.matching(query)
        if matches.isEmpty {
            ContentUnavailableView {
                Label(searching ? "No matching packages" : "No installed packages",
                      systemImage: searching ? "magnifyingglass" : "shippingbox")
            } description: {
                Text(searching ? "Try another name or refresh the Homebrew catalog." : "Search by name to install your first package.")
            }
        } else {
            Text("\(searching ? "Search results" : "Installed packages") (\(matches.count))")
                .font(.headline).accessibilityAddTraits(.isHeader)
            List {
                ForEach(matches.prefix(visibleCount)) { package in
                    HStack(spacing: 10) {
                        Image(systemName: package.kind == .cask ? "macwindow" : "shippingbox")
                            .foregroundStyle(.secondary).frame(width: 22).accessibilityHidden(true)
                        VStack(alignment: .leading) {
                            Text(package.name).fontWeight(.medium).textSelection(.enabled)
                            Text(package.kind == .cask ? "App or cask" : "Formula").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if catalog.installed.contains(package) {
                            Button("Uninstall…") { removing = package }
                                .accessibilityLabel("Uninstall \(package.name) \(package.kind.rawValue)")
                        } else {
                            Button("Install") { perform(.install(package)) }
                                .accessibilityLabel("Install \(package.name) \(package.kind.rawValue)")
                        }
                    }
                    .buttonStyle(.bordered).disabled(model.activity != nil)
                    .padding(.vertical, 3)
                }
                if matches.count > visibleCount {
                    Button("Show More") { visibleCount += 50 }
                }
            }
            .listStyle(.inset)
        }
    }

    private func loadIfNeeded() {
        if model.activity == nil && model.catalog == nil && model.errorTitle == nil { perform(.packages) }
    }

    private func perform(_ action: HomebrewModel.Action) {
        Task { await model.perform(action) }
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
