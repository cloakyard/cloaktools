import AppKit
import CloakToolsCore
import SwiftUI

struct BrewAdoptionView: View {
    let model: HomebrewModel
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [BrewAdoption]?
    @State private var selected: BrewAdoption?
    @State private var query = ""
    @State private var scan = 0
    @State private var error: String?
    @State private var adopting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let selected {
                review(selected)
            } else {
                DialogHeading(title: "Adopt Apps", subtitle: "Choose an existing app to manage its updates with Homebrew.",
                              symbol: "plus.app")
                if let candidates {
                    choices(candidates)
                } else if let error {
                    ContentUnavailableView("Couldn’t find apps", systemImage: "exclamationmark.circle", description: Text(error))
                } else {
                    ProgressView("Matching apps with Homebrew casks…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            DialogFooter {
                if selected != nil && !model.catalogNeedsReload {
                    Button("Back") { selected = nil; error = nil }
                        .keyboardShortcut(.cancelAction).modifier(DialogActionStyle())
                } else {
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction).modifier(DialogActionStyle())
                }
            } actions: {
                if let selected, error == nil {
                    Button(adopting ? "Adopting…" : "Adopt") {
                        adopting = true
                        Task { await adopt(selected) }
                    }
                    .keyboardShortcut(.defaultAction).modifier(DialogActionStyle(prominent: true))
                    .disabled(!model.canInstall(selected.package))
                } else if (error != nil || candidates != nil) && !model.catalogNeedsReload {
                    Button("Scan Again") { scan += 1 }.modifier(DialogActionStyle())
                }
            }
            .disabled(adopting)
        }
        .padding(20).frame(width: 480, height: 430)
        .interactiveDismissDisabled(adopting)
        .task(id: scan) {
            selected = nil
            error = nil
            candidates = nil
            do {
                let matches = try await model.adoptionCandidates()
                try Task.checkCancellation()
                candidates = matches.sorted { $0.package.name < $1.package.name }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    @ViewBuilder private func choices(_ matches: [BrewAdoption]) -> some View {
        if matches.isEmpty {
            ContentUnavailableView("No apps to adopt", systemImage: "app.dashed",
                description: Text("CloakTools looks for matching apps in both Applications folders. Apps managed by Homebrew or the App Store are excluded."))
        } else {
            WorkbenchSearchField(query: $query, prompt: "Search apps or casks")
                .fixedSize(horizontal: false, vertical: true)
            let groups = Dictionary(grouping: matches, by: \.app)
            let apps = groups.keys.filter { app in
                query.isEmpty || app.lastPathComponent.localizedCaseInsensitiveContains(query) ||
                    groups[app]?.contains { $0.package.name.localizedCaseInsensitiveContains(query) } == true
            }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            if apps.isEmpty {
                ContentUnavailableView.search(text: query).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(apps, id: \.self) { app in
                    if let choices = groups[app], let first = choices.first {
                        Button {
                            selected = choices.first { $0.package.name.localizedCaseInsensitiveCompare(query) == .orderedSame }
                                ?? choices.first { $0.package.name.localizedCaseInsensitiveContains(query) }
                                ?? first
                        } label: {
                            HStack(spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                                    .resizable().frame(width: 32, height: 32).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(first.name).fontWeight(.medium)
                                    Text((app.path as NSString).abbreviatingWithTildeInPath)
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Text(first.installed).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 4).contentShape(.rect)
                        }
                        .buttonStyle(.plain).listRowSeparator(.hidden)
                        .accessibilityHint("Review the matching Homebrew cask")
                    }
                }
                .listStyle(.inset).scrollContentBackground(.hidden)
            }
        }
    }

    @ViewBuilder private func review(_ match: BrewAdoption) -> some View {
        let choices = candidates?.filter { $0.app == match.app } ?? []
        DialogHeading(title: "Adopt \(match.name)?", subtitle: (match.app.path as NSString).abbreviatingWithTildeInPath,
                      symbol: "plus.app", appIcon: NSWorkspace.shared.icon(forFile: match.app.path))
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                LabeledContent("Cask") {
                    if choices.count > 1 {
                        Picker("Cask", selection: Binding(get: { match.id }, set: { id in
                            selected = choices.first { $0.id == id }
                            error = nil
                        })) {
                            ForEach(choices) { Text($0.package.name).tag($0.id) }
                        }
                        .labelsHidden().pickerStyle(.menu).fixedSize().disabled(adopting)
                    } else {
                        Text(match.package.name).textSelection(.enabled)
                    }
                }
                if !match.summary.isEmpty { Text(match.summary).foregroundStyle(.secondary) }
                Link(destination: match.caskURL) { Label("View Cask", systemImage: "arrow.up.right.square") }
                    .font(.callout)
                BrewVersionSummary(installedLabel: "On this Mac", installed: match.installed, latest: match.version)
                Text("Homebrew downloads a copy to check the app and its version. If they match, your app stays in place and you can update it in Maintenance.")
                if match.helpers {
                    Text("This cask also links command-line tools or supporting files.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        if adopting {
            OperationFeedback(activity: model.activityLabel ?? "Verifying adoption…")
        } else if let error {
            ScrollView {
                Text(error).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 76).scrollBounceBehavior(.basedOnSize)
        }
    }

    private func adopt(_ match: BrewAdoption) async {
        await model.perform(.adopt(match))
        adopting = false
        if let failure = model.packageFailure {
            error = failure.guidance ?? failure.detail
        } else if model.catalog.map({ match.package.isInstalled(in: $0.installed) }) == true {
            dismiss()
        } else {
            error = "The package list changed. Scan again to review the current matches."
        }
    }
}
