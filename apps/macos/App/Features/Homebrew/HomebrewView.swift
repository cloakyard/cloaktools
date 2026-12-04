import CloakToolsCore
import SwiftUI

@MainActor @Observable
final class HomebrewBrowserState {
    enum Page { case maintenance, packages }
    var page = Page.maintenance
    var query = ""
    var searchRequest = 0
    var kind: BrewPackageKind?
}

struct HomebrewView: View {
    @Bindable var model: HomebrewModel
    @Bindable var browser: HomebrewBrowserState
    @State private var viewingReceipt: BrewUpdateReceipt?
    @State private var report: BrewReportKind?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.executable != nil {
                if browser.page == .maintenance {
                    installed
                } else {
                    HomebrewPackagesView(model: model, query: $browser.query, kind: $browser.kind, searchRequest: browser.searchRequest)
                        .focusedSceneValue(\.packageBrowser, browser)
                }
            } else if model.hasLoaded {
                ContentUnavailableView {
                    Label("Install Homebrew", systemImage: "shippingbox")
                } description: {
                    Text("Homebrew manages command-line tools and apps. Open the downloaded Homebrew.pkg and follow the installer.")
                } actions: {
                    Link("Download Installer", destination: AppLinks.homebrewInstaller)
                        .modifier(DialogActionStyle(prominent: true))
                    Button("Check Again") { perform(.load) }
                }
            } else {
                ProgressView("Looking for Homebrew…")
            }
        }
        .toolbar {
            if model.executable != nil {
                ToolbarItem(placement: .principal) {
                    Picker("Homebrew section", selection: $browser.page) {
                        Text("Maintenance").tag(HomebrewBrowserState.Page.maintenance)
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
            if phase == .active { Task { await model.open() } }
        }
    }

    private var installed: some View {
        Form {
            if let failure = model.maintenanceFailure { Section { HomebrewFailureView(failure: failure) } }
            Section("Package updates") {
                VStack(alignment: .leading, spacing: 8) {
                    if let updates = model.updates {
                        let count = updates.availableCount
                        Label(count == 0 ? "No available updates" : count == 1 ? "1 update available" : "\(count) updates available",
                              systemImage: count == 0 ? "checkmark.circle" : "arrow.down.circle")
                            .font(.headline)
                        if model.didUpgrade && model.updateReceipt == nil {
                            Text("Package update finished.").font(.callout).foregroundStyle(.secondary)
                        } else if let checked = model.checked {
                            Text("Catalog checked \(checked.formatted(date: .abbreviated, time: .shortened)).")
                                .font(.callout).foregroundStyle(.secondary)
                        } else {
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
                            if (model.updates?.availableCount ?? 0) > 0 {
                                Button("Update All") { perform(.upgrade) }.modifier(DialogActionStyle(prominent: true))
                            }
                            Button("Check for Updates") { perform(.check) }
                                .modifier(DialogActionStyle(prominent: (model.updates?.availableCount ?? 0) == 0))
                        }
                        .disabled(model.activity != nil)
                    }
                }
                .padding(.vertical, 4)
                if let receipt = model.updateReceipt {
                    LabeledContent {
                        Button("View Receipt…") { viewingReceipt = receipt }
                            .buttonStyle(.bordered).buttonBorderShape(.capsule)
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
            Section("Cleanup") {
                reportRow(.storage, title: "Storage breakdown", subtitle: "Largest packages and estimated cleanup space.", button: "View…")
                LabeledContent {
                    Button("Preview…") { perform(.preview) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                        .disabled(model.activity != nil)
                        .accessibilityLabel("Preview cache cleanup")
                } label: {
                    Text("Cache and old versions")
                    Text("Stale downloads and outdated package files.")
                }
                LabeledContent {
                    Button("Review…") { perform(.previewDependencies) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                        .disabled(model.activity != nil)
                        .accessibilityLabel("Review unused dependencies")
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
                reportRow(.security, title: "Security advisories", subtitle: "Check installed formula versions with OSV online.", button: "Check…")
            }
            HomebrewMaintenanceSections(model: model)
            if let activity = model.activity, activity.area == .packages {
                Section { OperationFeedback(activity: model.activityLabel ?? activity.label) }
            }
        }
        .formStyle(.grouped)
        .task(id: model.executable) { await model.refreshServices() }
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
                Label("Review cleanup", systemImage: "trash").font(.title2.bold())
                if let estimate = review.estimate {
                    Text("Homebrew can free approximately \(estimate).").font(.headline)
                }
                Text("Homebrew will remove eligible downloads, old versions and stale files. It keeps current packages and their dependencies.")
                DisclosureGroup("Files included in cleanup") {
                    ScrollView {
                        Text(review.output).font(.caption.monospaced()).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    }
                    .frame(height: 160)
                    .background(.background.secondary, in: .rect(cornerRadius: 8))
                }
                DialogFooter {
                    Button("Cancel") { model.review = nil }
                        .keyboardShortcut(.cancelAction).modifier(DialogActionStyle())
                } actions: {
                    Button("Clean Up", role: .destructive) { perform(.clean) }
                        .modifier(DialogActionStyle(prominent: true)).disabled(model.activity != nil)
                }
            }
            .padding(20).frame(width: 460).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func reportRow(_ kind: BrewReportKind, title: LocalizedStringKey, subtitle: LocalizedStringKey, button: LocalizedStringKey) -> some View {
        LabeledContent {
            Button(button) { report = kind }
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
                .disabled(model.activity != nil)
                .accessibilityLabel(kind == .storage ? "View storage breakdown" : "Check security advisories")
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
            LabeledContent {
                if package.pinned == true {
                    Label("Pinned", systemImage: "pin").font(.callout).foregroundStyle(.secondary)
                } else if let id = BrewPackageID(name: package.name, kind: kind) {
                    Button("Update") { perform(.upgradePackage(id)) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                        .disabled(model.activity != nil)
                        .accessibilityLabel("Update \(package.name)")
                }
            } label: {
                Text(package.name)
                Text("\(kind == .formula ? "Formula" : "Cask") · \(package.installedVersions.joined(separator: ", ")) → \(package.currentVersion)")
            }
        }
    }

    private func perform(_ action: HomebrewModel.Action) {
        Task { await model.perform(action) }
    }
}
