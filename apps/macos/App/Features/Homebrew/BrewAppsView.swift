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

    private var searching: Bool {
        !browser.appQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let apps = model.apps?.filter { $0.matches(browser.appQuery, source: browser.appSource) }
        VStack(alignment: .leading, spacing: 12) {
            BrewBrowserHeader(
                title: searching ? "Search results" : "Installed apps",
                count: apps.map { $0.count == 1 ? "1 app" : "\($0.count.formatted()) apps" },
                query: $browser.appQuery, prompt: "Search apps or casks", searchRequest: browser.searchRequest,
                searchHelp: "Search by app name or Homebrew cask",
                selection: $browser.appSource, options: [(nil, "All Apps")] +
                    BrewLocalApp.Source.allCases.map { ($0, $0.title) },
                filterLabel: "App source", filterHelp: "Filter by source or adoption availability",
                appStore: browser.appSource == .appStore ? browser.appStore : nil
            )
            if adopting == nil, let activity = model.activity {
                OperationFeedback(activity: model.activityLabel ?? activity.label)
            } else if let failure = model.appFailure, failure.action == .apps {
                HomebrewFailureView(failure: failure)
                if model.apps != nil {
                    Text("Showing the last app list. Retry to verify what’s installed.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button("Retry", action: scanApps).disabled(model.activity != nil)
            } else if let notice = model.appNotice {
                Label(notice, systemImage: "info.circle").font(.callout)
            }
            if browser.appSource == .appStore {
                if browser.appStore.checking {
                    OperationFeedback(activity: "Checking the App Store…")
                } else if browser.appStore.failed {
                    InlineError(message: browser.appStore.report == nil
                        ? "Couldn’t check the App Store. Use Refresh in the toolbar to retry."
                        : "Couldn’t check the App Store. Showing the last results. Use Refresh to retry.")
                }
            }
            if let apps, !apps.isEmpty {
                List {
                    if browser.appSource == .appStore, let report = browser.appStore.report {
                        let groups = Dictionary(grouping: apps) { report.status(for: $0.url, version: $0.version) }
                        let statuses = AppStoreUpdates.Status.allCases.filter { groups[$0] != nil }
                        ForEach(statuses, id: \.self) { status in
                            let members = groups[status, default: []]
                            BrewListHeading(title: "\(status.title) · \(members.count.formatted())",
                                            topSpacing: status == statuses.first ? 0 : 12)
                            ForEach(members) { row($0) }
                        }
                    } else {
                        ForEach(apps) { row($0) }
                    }
                }
                .listStyle(.inset).scrollContentBackground(.hidden)
                .accessibilityLabel("Installed apps")
                .id(browser.appQuery).id(browser.appSource)
            } else if apps != nil && model.activity == nil && model.appFailure?.action != .apps {
                let filtered = searching || browser.appSource != nil
                ContentUnavailableView {
                    Label(filtered ? "No matching apps" : "No apps found", systemImage: filtered ? "magnifyingglass" : "macwindow")
                } description: {
                    Text(filtered ? "Try another app name or source." : "Refresh to check the Applications folders again.")
                } actions: {
                    if filtered {
                        Button("Show All Apps") { browser.appQuery = ""; browser.appSource = nil }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
            }
        }
        .padding(20)
        .onAppear { needsScan = true; scanIfIdle() }
        .onChange(of: model.activity) { scanIfIdle() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(browser.refreshesAppStore ? "Refresh Apps and Check App Store" : "Refresh Apps",
                       systemImage: "arrow.clockwise") {
                    Task { await browser.refreshApps(using: model) }
                }
                .help(browser.refreshesAppStore
                    ? "Rescan installed apps and check Apple’s catalog for updates"
                    : "Rescan installed apps and Homebrew casks")
                .disabled(model.activity != nil || browser.appStore.checking)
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

    private func row(_ app: BrewLocalApp) -> some View {
        let source = browser.appSource == nil ? app.source.title : nil
        let path = (app.url.path as NSString).abbreviatingWithTildeInPath
        return Group {
            if app.source == .appStore, let update = browser.appStore.report?.update(for: app.url, version: app.version) {
                AppStoreUpdateRow(update: update, store: browser.appStore, source: source)
            } else if app.owner != nil || !app.choices.isEmpty {
                let action = app.owner != nil ? "Show Homebrew details for \(app.name)" : "Review adoption of \(app.name)…"
                Button {
                    if let owner = app.owner { details = owner }
                    else { adopting = app }
                } label: {
                    InstalledAppLabel(url: app.url, version: app.version, source: source,
                                      symbol: app.owner != nil ? "info.circle" : "plus.circle")
                }
                .buttonStyle(.plain)
                .help("\(action)\n\(path)")
                .accessibilityLabel(Text(action))
                .accessibilityValue(Text([app.version, app.source.title].filter { !$0.isEmpty }.joined(separator: ", ")))
                .disabled(!app.choices.isEmpty && (!model.canChangePackages || model.appFailure?.action == .apps))
            } else {
                InstalledAppLabel(url: app.url, version: app.version, source: source)
                    .help(path).accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 3)
        .listRowSeparator(.hidden)
    }

    private func scanApps() {
        Task { await model.perform(.apps) }
    }

    private func scanIfIdle() {
        guard needsScan, model.activity == nil else { return }
        needsScan = false
        scanApps()
    }
}

private extension AppStoreUpdates.Status {
    var title: String {
        switch self {
        case .available: "Updates available"
        case .current: "Up to date"
        case .incompatible: "Requires newer macOS"
        case .unverified: "Unverified"
        case .unchecked: "Not checked"
        }
    }
}

struct InstalledAppLabel: View {
    let url: URL
    let version: String
    let source: String?
    var latest: String?
    var symbol: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().frame(width: 34, height: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(url.deletingPathExtension().lastPathComponent)
                    .fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                BrewVersionLabel(source: source,
                                 installed: version.isEmpty ? url.deletingLastPathComponent().lastPathComponent : version,
                                 latest: latest)
            }
            Spacer(minLength: 4)
            if let symbol {
                InlineActionIcon(systemImage: symbol).foregroundStyle(.tint).accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
    }
}
