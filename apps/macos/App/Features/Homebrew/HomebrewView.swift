import CloakToolsCore
import SwiftUI

@MainActor @Observable
final class HomebrewBrowserState {
    enum Page { case maintenance, apps, packages }
    let appStore: AppStoreUpdateModel
    var page = Page.maintenance
    var appQuery = ""
    var appSource: BrewLocalApp.Source?
    var query = ""
    var searchRequest = 0
    var kind: BrewPackageKind?

    init(appStore: AppStoreUpdateModel = AppStoreUpdateModel()) {
        self.appStore = appStore
    }

    // The first lookup is explicit. Automatic scans and other filters stay local.
    var refreshesAppStore: Bool {
        appSource == .appStore && appStore.hasRequestedCheck
    }

    func refreshApps(using model: HomebrewModel) async {
        guard model.activity == nil, !appStore.checking else { return }
        let checkStore = refreshesAppStore
        await model.perform(.apps)
        if checkStore { await appStore.check() }
    }
}

struct HomebrewView: View {
    @Bindable var model: HomebrewModel
    @Bindable var browser: HomebrewBrowserState
    @State private var reviewingPackage: BrewPackageID?
    @State private var reviewingRemaining = false
    @State private var viewingReceipt: BrewUpdateReceipt?
    @State private var report: BrewReportKind?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.executable != nil {
                if browser.page == .maintenance {
                    installed
                } else if browser.page == .apps {
                    BrewAppsView(model: model, browser: browser)
                        .focusedSceneValue(\.packageBrowser, browser)
                } else {
                    HomebrewPackagesView(model: model, query: $browser.query, kind: $browser.kind, searchRequest: browser.searchRequest)
                        .focusedSceneValue(\.packageBrowser, browser)
                }
            } else if model.hasLoaded {
                Form {
                    Section("Install Homebrew") {
                        Text("Homebrew manages command-line tools and apps. Open the downloaded Homebrew.pkg and follow the installer.")
                        HStack {
                            Button("Check Again") { perform(.load) }.modifier(DialogActionStyle())
                            Link("Download Installer", destination: AppLinks.homebrewInstaller)
                                .modifier(DialogActionStyle(prominent: true))
                        }
                    }
                    AppStoreUpdatesSection(store: browser.appStore)
                }
                .formStyle(.grouped)
            } else {
                ProgressView("Looking for Homebrew…")
            }
        }
        .toolbar {
            if model.executable != nil {
                ToolbarItem(placement: .principal) {
                    Picker("App Management section", selection: $browser.page) {
                        Text("Maintenance").tag(HomebrewBrowserState.Page.maintenance)
                        Text("Apps").tag(HomebrewBrowserState.Page.apps)
                        Text("Packages").tag(HomebrewBrowserState.Page.packages)
                    }
                    .pickerStyle(.tabs).labelsHidden()
                }
                .sharedBackgroundVisibility(.visible)
                .visibilityPriority(.high)
            }
        }
        .onAppear { Task { await model.open() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    if await browser.appStore.reconcileOnReturn(), browser.page == .apps, model.executable != nil {
                        await model.perform(.apps)
                    }
                    await model.open()
                    if model.hasVendorChecks { await model.recheckVendorOperations() }
                }
            }
        }
    }

    private var installed: some View {
        let pending = Set(model.guided.filter(\.batch).map(\.package))
        let remainingOnly = !pending.isEmpty && model.updates.map { updates in
            [(BrewPackageKind.formula, updates.formulae), (.cask, updates.casks)].allSatisfy { kind, items in
                items.filter { $0.pinned != true }.allSatisfy { item in
                    BrewPackageID(name: item.name, kind: kind).map(pending.contains) == true
                }
            }
        } == true
        return Form {
            if let failure = model.maintenanceFailure { Section { HomebrewFailureView(failure: failure) } }
            Section("Homebrew updates") {
                VStack(alignment: .leading, spacing: 8) {
                    if let updates = model.updates {
                        let count = updates.availableCount
                        let pinned = updates.pinnedCount
                        let pinnedSummary = pinned == 1 ? "1 pinned update" : "\(pinned.formatted()) pinned updates"
                        if remainingOnly {
                            Label(pending.count == 1 ? "1 update to review" : "\(pending.count) updates to review", systemImage: "list.bullet.clipboard")
                                .font(.headline)
                        } else if count == 0 && pinned > 0 {
                            Label(pinnedSummary, systemImage: "pin").font(.headline)
                        } else {
                            Label(count == 0 ? "No available updates" : count == 1 ? "1 update available" : "\(count) updates available",
                              systemImage: count == 0 ? "checkmark.circle" : "arrow.down.circle")
                                .font(.headline)
                        }
                        if pinned > 0 && (count > 0 || remainingOnly) {
                            Label(pinnedSummary, systemImage: "pin").font(.callout).foregroundStyle(.secondary)
                        }
                        if model.didUpgrade && model.updateReceipt == nil {
                            Text("Package update finished.").font(.callout).foregroundStyle(.secondary)
                        } else if let checked = model.checked {
                            Text("Catalog checked \(checked.formatted(date: .abbreviated, time: .shortened)).")
                                .font(.callout).foregroundStyle(.secondary)
                        } else if !remainingOnly {
                            Text("Based on your local Homebrew catalog. Check for Updates refreshes it.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if model.noticeArea == .updates, let notice = model.maintenanceNotice {
                        Text(notice).font(.callout)
                    }
                    if let activity = model.activity, activity.area == .updates {
                        OperationFeedback(activity: model.activityLabel ?? activity.label)
                    } else {
                        HStack {
                            Button("Check for Updates") { perform(.check) }
                                .modifier(DialogActionStyle(prominent: !remainingOnly && (model.updates?.availableCount ?? 0) == 0))
                            if remainingOnly {
                                Button("Review Remaining…") { reviewingRemaining = true }.modifier(DialogActionStyle(prominent: true))
                            } else if (model.updates?.availableCount ?? 0) > 0 {
                                Button("Update All") { perform(.upgrade) }.modifier(DialogActionStyle(prominent: true))
                            }
                        }
                        .disabled(model.activity != nil)
                    }
                }
                .padding(.vertical, 4)
                ForEach(model.guided.filter { !$0.batch }) { step in
                    LabeledContent(step.package.displayName) {
                        BrewPackageActionButton(.review, package: step.package) { reviewingPackage = step.package }
                    }
                }
                BrewVendorFeedback(model: model)
                if !remainingOnly && !pending.isEmpty {
                    let count = model.guided.filter(\.batch).count
                    LabeledContent {
                        InlineActionButton("Review remaining updates…", systemImage: "doc.text.magnifyingglass") {
                            reviewingRemaining = true
                        }
                    } label: {
                        Text(count == 1 ? "1 update needs attention" : "\(count) updates need attention")
                    }
                }
                if let receipt = model.updateReceipt {
                    LabeledContent {
                        InlineActionButton("View Update All receipt…", systemImage: "doc.text") { viewingReceipt = receipt }
                    } label: {
                        Text("Update All receipt")
                        Text(receipt.summary)
                    }
                }
                if let updates = model.updates, !updates.formulae.isEmpty || !updates.casks.isEmpty {
                    if updates.formulae.count + updates.casks.count <= 4 {
                        packageRows(updates)
                    } else {
                        DisclosureGroup("Review individual updates") { packageRows(updates) }
                    }
                }
            }
            AppStoreUpdatesSection(store: browser.appStore)
            Section("Cleanup") {
                reportRow(.storage, title: "Storage breakdown", subtitle: "Largest packages and estimated cleanup space.")
                LabeledContent {
                    InlineActionButton("Preview cache cleanup…", systemImage: "eye") { perform(.preview) }
                        .disabled(model.activity != nil)
                } label: {
                    Text("Cache and old versions")
                    Text("Stale downloads and outdated package files.")
                }
                LabeledContent {
                    InlineActionButton("Review unused dependencies…", systemImage: "doc.text.magnifyingglass") {
                        perform(.previewDependencies)
                    }
                    .disabled(model.activity != nil)
                } label: {
                    Text("Unused dependencies")
                    Text("Formulae Homebrew no longer needs.")
                }
                if let activity = model.activity, activity.area == .cleanup {
                    OperationFeedback(activity: model.activityLabel ?? activity.label)
                } else if model.noticeArea == .cleanup, let message = model.maintenanceNotice ?? model.cleanupResult {
                    Label(message, systemImage: "info.circle").font(.callout)
                }
            }
            Section("Security") {
                reportRow(.security, title: "Security advisories", subtitle: "Check installed formula versions with OSV online.")
            }
            HomebrewMaintenanceSections(model: model)
            if let activity = model.activity, activity.area == .packages {
                Section { OperationFeedback(activity: model.activityLabel ?? activity.label) }
            }
        }
        .formStyle(.grouped)
        .task(id: model.executable) { await model.refreshServices() }
        .onChange(of: model.guided.map(\.id)) { old, _ in
            if let current = reviewingPackage, !model.guided.contains(where: { !$0.batch && $0.package == current }) {
                reviewingPackage = nil
            } else if reviewingPackage == nil && report == nil {
                reviewingPackage = model.guided.first(where: { !$0.batch && !old.contains($0.id) })?.package
            }
        }
        .sheet(item: $reviewingPackage) { p in
            if let step = model.guided.first(where: { !$0.batch && $0.package == p }) {
                BrewGuidedActionView(model: model, step: step) { reviewingPackage = nil }
            }
        }
        .onChange(of: model.guided.contains(where: \.batch)) { _, hasRemaining in
            if !hasRemaining { reviewingRemaining = false }
        }
        .sheet(isPresented: $reviewingRemaining) {
            BrewRemainingUpdatesView(model: model) { reviewingRemaining = false }
        }
        .sheet(item: $viewingReceipt) { receipt in
            BrewUpdateReceiptView(receipt: receipt) { viewingReceipt = nil }
        }
        .sheet(item: $report) { kind in
            BrewReportView(model: model, kind: kind)
        }
        .sheet(item: $model.dependencyReview) { _ in
            BrewDependencyReviewView(model: model)
        }
        .sheet(item: $model.restoreReview) { review in
            BrewRestoreReviewView(model: model, review: review)
        }
        .sheet(item: $model.review) { review in
            VStack(alignment: .leading, spacing: 14) {
                DialogHeading(title: "Review cleanup", subtitle: review.estimate.map { "Estimated space to free · \($0)" } ?? "Cache and old versions",
                              symbol: "trash")
                Text("Homebrew will remove eligible downloads, old versions and stale files. It keeps current packages and their dependencies.")
                DisclosureGroup("Files included in cleanup") {
                    ScrollView {
                        Text(review.output).font(.caption.monospaced()).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: 160)
                    .background(.background.secondary, in: .rect(cornerRadius: 8))
                }
                DialogFooter {
                    Button("Cancel") { model.review = nil }
                        .keyboardShortcut(.cancelAction).modifier(DialogActionStyle())
                } actions: {
                    Button("Clean Up", role: .destructive) { perform(.clean) }
                        .modifier(DialogActionStyle()).disabled(model.activity != nil)
                }
            }
            .padding(20).frame(width: 460).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func reportRow(_ kind: BrewReportKind, title: LocalizedStringKey, subtitle: LocalizedStringKey) -> some View {
        LabeledContent {
            InlineActionButton(kind == .storage ? "View storage breakdown…" : "Check security advisories online…",
                               systemImage: kind == .storage ? "chart.pie" : "shield.lefthalf.filled") {
                report = kind
            }
            .disabled(model.activity != nil)
        } label: {
            Text(title)
            Text(subtitle)
        }
    }

    @ViewBuilder private func packageRows(_ updates: BrewUpdates) -> some View {
        packages(updates.formulae, kind: .formula)
        packages(updates.casks, kind: .cask)
    }

    private func packages(_ packages: [BrewPackage], kind: BrewPackageKind) -> some View {
        ForEach(packages, id: \.name) { package in
            HStack(spacing: 10) {
                BrewPackageIcon(kind: kind)
                VStack(alignment: .leading, spacing: 2) {
                    Text(package.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    BrewVersionLabel(source: kind == .formula ? "Formula" : "Cask",
                                     installed: package.installedVersions.joined(separator: ", "),
                                     latest: package.currentVersion)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                if package.pinned == true {
                    Label("Pinned", systemImage: "pin").font(.callout).foregroundStyle(.secondary)
                } else if model.guided.contains(where: { $0.batch && $0.package.name == package.name && $0.package.kind == kind }) {
                    Text("Needs review").font(.callout).foregroundStyle(.secondary)
                } else if let id = BrewPackageID(name: package.name, kind: kind) {
                    BrewPackageActionButton(.update, package: id) { perform(.upgradePackage(id)) }
                        .disabled(model.activity != nil)
                }
            }
        }
    }

    private func perform(_ action: HomebrewModel.Action) {
        Task { await model.perform(action) }
    }
}
