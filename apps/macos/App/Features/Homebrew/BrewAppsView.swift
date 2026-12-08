import AppKit
import CloakToolsCore
import SwiftUI

private extension BrewLocalApp.Source {
    var title: String {
        switch self {
        case .homebrew: "Homebrew"
        case .adoptable: "Can Adopt"
        case .appStore: "App Store"
        case .system: "macOS"
        case .other: "Other"
        }
    }
}

struct BrewAppsView: View {
    let model: HomebrewModel
    @Bindable var browser: HomebrewBrowserState
    @State private var adopting: BrewLocalApp?
    @State private var details: BrewPackageID?
    @State private var needsScan = true
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .body) private var filterWidth: CGFloat = 130

    var body: some View {
        let apps = model.apps?.filter { $0.matches(browser.appQuery, source: browser.appSource) }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Installed apps").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if let count = apps?.count {
                    Text(count == 1 ? "1 app" : "\(count.formatted()) apps")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            HStack(spacing: 8) {
                WorkbenchSearchField(query: $browser.appQuery, prompt: "Search apps or casks")
                    .fixedSize(horizontal: false, vertical: true)
                    .focused($searchFocused)
                sourceFilter
            }
            if adopting == nil, let activity = model.activity {
                OperationFeedback(activity: activity.label)
            } else if let failure = model.appFailure, failure.action == .apps {
                HomebrewFailureView(failure: failure)
                Button("Try Again", action: refresh)
            } else if let notice = model.appNotice {
                Label(notice, systemImage: "info.circle").font(.callout)
            }
            if let apps, !apps.isEmpty {
                List(apps) { app in row(app) }
                    .listStyle(.inset).scrollContentBackground(.hidden)
                    .accessibilityLabel("Installed apps and Homebrew status")
            } else if apps != nil && model.activity == nil && model.appFailure?.action != .apps {
                ContentUnavailableView {
                    Label("No matching apps", systemImage: "magnifyingglass")
                } description: {
                    Text("Try another app name or source.")
                } actions: {
                    Button("Show All Apps") { browser.appQuery = ""; browser.appSource = nil }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
            }
        }
        .padding(20)
        .onAppear { needsScan = true; scanIfIdle() }
        .onChange(of: model.activity) { scanIfIdle() }
        .onChange(of: browser.searchRequest) { searchFocused = true }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Refresh Apps", systemImage: "arrow.clockwise", action: refresh)
                    .help("Rescan installed apps and Homebrew casks")
                    .disabled(model.activity != nil)
            }
            .visibilityPriority(.low)
        }
        .sheet(item: $adopting) { app in
            BrewAdoptionView(model: model, choices: app.choices, query: browser.appQuery)
        }
        .sheet(item: $details) { package in
            BrewPackageDetailsView(model: model, package: package) { details = nil }
                .frame(width: 460)
        }
    }

    private var sourceFilter: some View {
        let sources: [BrewLocalApp.Source?] = [nil] + BrewLocalApp.Source.allCases.map(Optional.some)
        let solid = reduceTransparency || contrast == .increased
        return BrewFilterPopUp(selection: Binding(get: { sources.firstIndex(of: browser.appSource) ?? 0 },
                                                  set: { browser.appSource = sources[$0] }),
                               titles: sources.map { $0?.title ?? "All Apps" }, label: "App source", bordered: solid)
            .frame(width: filterWidth, height: 28)
            .glassEffect(solid ? .identity : .regular.interactive(), in: .capsule)
            .help("Filter by source or adoption availability")
    }

    private func row(_ app: BrewLocalApp) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable().frame(width: 34, height: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(app.version.isEmpty ? app.url.deletingLastPathComponent().lastPathComponent : app.version)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .help((app.url.path as NSString).abbreviatingWithTildeInPath)
            Spacer(minLength: 4)
            Text(app.source.title).font(.callout).foregroundStyle(.secondary).fixedSize()
            if let owner = app.owner {
                InlineActionButton("Homebrew details for \(app.name)", systemImage: "info.circle") { details = owner }
                    .disabled(!model.canChangePackages)
            } else if !app.choices.isEmpty {
                InlineActionButton("Adopt \(app.name) with Homebrew…", systemImage: "plus.circle") { adopting = app }
                    .disabled(!model.canChangePackages || model.appFailure?.action == .apps)
            } else {
                Color.clear.frame(width: 28, height: 28).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .listRowSeparator(.hidden)
    }

    private func refresh() {
        Task { await model.perform(.apps) }
    }

    private func scanIfIdle() {
        guard needsScan, model.activity == nil else { return }
        needsScan = false
        refresh()
    }
}
