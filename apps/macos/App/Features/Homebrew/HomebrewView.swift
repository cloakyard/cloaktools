import CloakToolsCore
import SwiftUI

struct HomebrewView: View {
    @Bindable var model: HomebrewModel
    private enum Page { case maintenance, packages }
    @State private var page = Page.maintenance
    @State private var packageQuery = ""
    @State private var packageKind: BrewPackageKind?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.executable != nil {
                if page == .maintenance {
                    installed
                } else {
                    HomebrewPackagesView(model: model, query: $packageQuery, kind: $packageKind)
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
                    Picker("Homebrew section", selection: $page) {
                        Text("Maintenance").tag(Page.maintenance)
                        Text("Packages").tag(Page.packages)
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
            Section("Package updates") {
                VStack(alignment: .leading, spacing: 8) {
                    if let updates = model.updates {
                        let count = updates.availableCount
                        Label(count == 0 ? "No available updates" : count == 1 ? "1 update available" : "\(count) updates available",
                              systemImage: count == 0 ? "checkmark.circle" : "arrow.down.circle")
                            .font(.headline)
                        if model.didUpgrade {
                            Text("Package update finished.").font(.callout).foregroundStyle(.secondary)
                        } else if let checked = model.checked {
                            Text("Catalog checked \(checked.formatted(date: .abbreviated, time: .shortened)).")
                                .font(.callout).foregroundStyle(.secondary)
                        } else {
                            Text("Based on your local Homebrew catalog. Check for Updates refreshes it.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if let activity = model.activity, [.load, .check, .upgrade].contains(activity) {
                        OperationFeedback(activity: activity.label)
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
                if let updates = model.updates, !updates.formulae.isEmpty || !updates.casks.isEmpty {
                    if updates.formulae.count + updates.casks.count <= 4 {
                        packageRows(updates)
                    } else {
                        DisclosureGroup("Package versions") { packageRows(updates) }
                    }
                }
            }
            Section("Cache & old versions") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Free space used by stale downloads and old package versions.")
                    if let result = model.cleanupResult {
                        Label(result, systemImage: "checkmark.circle").font(.callout)
                    }
                    if let activity = model.activity, [.preview, .clean].contains(activity) {
                        OperationFeedback(activity: activity.label)
                    } else {
                        Button("Preview Cleanup…") { perform(.preview) }
                            .modifier(DialogActionStyle()).disabled(model.activity != nil)
                    }
                }
                .padding(.vertical, 4)
            }
            if let activity = model.activity, ![.load, .check, .upgrade, .preview, .clean].contains(activity) {
                Section { OperationFeedback(activity: activity.label) }
            }
            if model.errorTitle != nil { Section { HomebrewFailureView(model: model) } }
        }
        .formStyle(.grouped)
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
                        .modifier(DialogActionStyle(prominent: true))
                }
            }
            .padding(20).frame(width: 460).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func packageRows(_ updates: BrewUpdates) -> some View {
        packages(updates.formulae, kind: "Formula")
        packages(updates.casks, kind: "App or cask")
    }

    private func packages(_ packages: [BrewPackage], kind: String) -> some View {
        ForEach(packages, id: \.name) { package in
            LabeledContent {
                Text("\(package.installedVersions.joined(separator: ", ")) → \(package.currentVersion)")
            } label: {
                Text(package.name)
                Text(package.pinned == true ? "\(kind) · Pinned, skipped by Update All" : kind)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func perform(_ action: HomebrewModel.Action) {
        Task { await model.perform(action) }
    }
}
