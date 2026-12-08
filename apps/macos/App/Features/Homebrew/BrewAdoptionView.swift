import AppKit
import CloakToolsCore
import SwiftUI

struct BrewAdoptionView: View {
    let model: HomebrewModel
    let choices: [BrewAdoption]
    @Environment(\.dismiss) private var dismiss
    @State private var match: BrewAdoption
    @State private var failure: HomebrewModel.Failure?
    @State private var adopting = false

    init?(model: HomebrewModel, choices: [BrewAdoption], query: String) {
        guard let first = choices.first else { return nil }
        self.model = model
        self.choices = choices
        let preferred = choices.first { $0.package.name.localizedCaseInsensitiveCompare(query) == .orderedSame }
            ?? choices.first { $0.package.name.localizedCaseInsensitiveContains(query) }
        _match = State(initialValue: preferred ?? first)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DialogHeading(title: "Adopt \(match.name)?", subtitle: (match.app.path as NSString).abbreviatingWithTildeInPath,
                          symbol: "plus.app", appIcon: NSWorkspace.shared.icon(forFile: match.app.path))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        if choices.count > 1 {
                            Picker("Cask", selection: Binding(get: { match.id }, set: { id in
                                if let selected = choices.first(where: { $0.id == id }) {
                                    match = selected
                                    failure = nil
                                }
                            })) {
                                ForEach(choices) { Text($0.package.name).tag($0.id) }
                            }
                            .pickerStyle(.menu).fixedSize().disabled(adopting)
                        } else {
                            Text(match.package.name).fontWeight(.medium).textSelection(.enabled)
                        }
                        Spacer()
                        Link(destination: match.caskURL) { Label("View Cask", systemImage: "arrow.up.right.square") }
                            .font(.callout)
                    }
                    if !match.summary.isEmpty { Text(match.summary).foregroundStyle(.secondary) }
                    BrewVersionSummary(installedLabel: "On this Mac", installed: match.installed, latest: match.version)
                    if let failure {
                        if failure.needsAppManagement {
                            Label("Check App Management access", systemImage: "lock.shield").font(.headline)
                            Text(failure.guidance ?? "")
                            DisclosureGroup("Homebrew details") {
                                Text(failure.detail).font(.caption.monospaced()).textSelection(.enabled)
                            }
                        } else {
                            HomebrewFailureView(failure: failure)
                        }
                    } else {
                        Text("Homebrew downloads a copy to verify the match. Your app stays in place and future updates appear in Maintenance.")
                        if match.helpers {
                            Text("This cask also links command-line tools or supporting files.").font(.callout).foregroundStyle(.secondary)
                        }
                        if !adopting {
                            Text("If macOS asks, allow CloakTools to update apps.").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            if adopting { OperationFeedback(activity: model.activityLabel ?? "Verifying adoption…") }
            DialogFooter {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).modifier(DialogActionStyle())
            } actions: {
                if !adopting && (failure == nil || failure?.needsAppManagement == true) {
                    Button("App Management…") { NSWorkspace.shared.open(AppLinks.appManagement) }
                        .modifier(DialogActionStyle())
                        .help("Open Privacy & Security → App Management in System Settings")
                }
                if let failure, failure.requiresAppRefresh || !model.canInstall(match.package) {
                    Button("Refresh Apps") {
                        dismiss()
                        Task { await model.perform(.apps) }
                    }.modifier(DialogActionStyle(prominent: true))
                } else {
                    Button(adopting ? "Adopting…" : failure == nil ? "Adopt" : "Retry") {
                        adopting = true
                        failure = nil
                        Task { await adopt() }
                    }
                    .keyboardShortcut(.defaultAction).modifier(DialogActionStyle(prominent: true))
                    .disabled(!model.canInstall(match.package))
                }
            }
            .disabled(adopting)
        }
        .padding(20).frame(width: 480, height: 400)
        .interactiveDismissDisabled(adopting)
    }

    private func adopt() async {
        await model.perform(.adopt(match))
        adopting = false
        if let issue = model.appFailure {
            failure = issue
        } else if model.apps?.contains(where: { $0.url.path == match.app.path && $0.owner == match.package }) == true {
            dismiss()
        } else {
            failure = .init(action: .adopt(match), detail: "Refresh Apps to review the current match.")
        }
    }
}
