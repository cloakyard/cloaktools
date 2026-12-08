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
                filterLabel: "App source", filterHelp: "Filter by source or adoption availability"
            )
            if browser.appSource == .appStore {
                AppStoreUpdateStatus(store: browser.appStore)
            }
            if adopting == nil, let activity = model.activity {
                OperationFeedback(activity: model.activityLabel ?? activity.label)
            } else if let failure = model.appFailure, failure.action == .apps {
                HomebrewFailureView(failure: failure)
                if model.apps != nil {
                    Text("Showing the last app list. Retry to verify what’s installed.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button("Retry", action: refresh).disabled(model.activity != nil)
            } else if let notice = model.appNotice {
                Label(notice, systemImage: "info.circle").font(.callout)
            }
            if let apps, !apps.isEmpty {
                List(apps) { app in row(app) }
                    .listStyle(.inset).scrollContentBackground(.hidden)
                    .accessibilityLabel("Installed apps and Homebrew status")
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
                    } else {
                        Button("Refresh Apps", action: refresh)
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

    private func row(_ app: BrewLocalApp) -> some View {
        let managed = app.owner != nil
        let update = browser.appStore.update(for: app)
        let actionable = managed || !app.choices.isEmpty || update != nil
        let action = update != nil ? "View \(app.name) in the App Store" :
            managed ? "Show Homebrew details for \(app.name)" : "Review adoption of \(app.name)…"
        let path = (app.url.path as NSString).abbreviatingWithTildeInPath
        return Group {
            if actionable {
                Button {
                    if let update { browser.appStore.open(update) }
                    else if let owner = app.owner { details = owner }
                    else { adopting = app }
                } label: {
                    rowContent(app, symbol: update != nil ? "arrow.up.right.square" : managed ? "info.circle" : "plus.circle", update: update)
                }
                .buttonStyle(.plain)
                .help("\(action)\n\(path)")
                .accessibilityLabel(Text(action))
                .accessibilityValue(Text([app.version, app.source.title, update.map { "Update available, \($0.latest)" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")))
                .disabled(!app.choices.isEmpty && (!model.canChangePackages || model.appFailure?.action == .apps))
            } else {
                rowContent(app, symbol: nil).help(path)
                    .accessibilityElement(children: .combine)
            }
        }
        .listRowSeparator(.hidden)
    }

    private func rowContent(_ app: BrewLocalApp, symbol: String?, update: AppStoreUpdates.Update? = nil) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable().frame(width: 34, height: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(update.map { "\($0.installed) → \($0.latest)" } ??
                     (app.version.isEmpty ? app.url.deletingLastPathComponent().lastPathComponent : app.version))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(status(for: app, update: update)).font(.callout)
                .foregroundStyle(update == nil ? Color.secondary : Color.accentColor).fixedSize()
            if let symbol {
                InlineActionIcon(systemImage: symbol).foregroundStyle(.tint).accessibilityHidden(true)
            } else {
                Color.clear.frame(width: 28, height: 28).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }

    private func status(for app: BrewLocalApp, update: AppStoreUpdates.Update?) -> String {
        if update != nil { return browser.appSource == .appStore ? "Update available" : "App Store update" }
        if browser.appSource == .appStore, let report = browser.appStore.report {
            if report.unverifiedApps.contains(app.url) { return "Unverified" }
            if report.incompatibleApps.contains(app.url) { return "Requires newer macOS" }
        }
        return app.source.title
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
