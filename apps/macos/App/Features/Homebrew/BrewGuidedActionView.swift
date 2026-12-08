import SwiftUI
import CloakToolsCore

/// Both package details and a batch review host the same focused decision.
struct BrewGuidedActionView: View {
    let model: HomebrewModel
    let step: BrewGuidedAction
    var remaining: Int = 0
    let close: () -> Void

    private var heading: (String, String) {
        switch step.choice {
        case .userInstall: ("Install \(step.package.displayName) for your account?", "folder")
        case .remove, .finishUninstall: ("Uninstall \(step.package.displayName)?", "trash")
        case .replace, .confirmUpdate, .approve: ("Update \(step.package.displayName)?", "arrow.triangle.2.circlepath")
        case .vendor: (step.operation == .uninstall ? "Open the uninstaller for \(step.package.displayName)?" : "Open the installer for \(step.package.displayName)?", "arrow.up.forward.app")
        case .developer: ("Developer instructions for \(step.package.displayName)", "safari")
        case .retry: ("Retry \(step.package.displayName)?", "arrow.clockwise")
        }
    }

    private var subtitle: String {
        let kind = step.package.kind == .cask ? "Homebrew cask" : "Homebrew formula"
        if step.batch { return remaining == 1 ? "Update All · Last package to review" : "Update All · \(remaining) packages to review" }
        return kind
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DialogHeading(title: heading.0, subtitle: subtitle, symbol: heading.1)
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            explanation
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let activity = model.activity { OperationFeedback(activity: model.activityLabel ?? activity.label) }
            if let issue = step.operation == .update ? model.maintenanceFailure : model.packageFailure {
                Text(issue.detail.components(separatedBy: .newlines).first ?? issue.title)
                    .font(.callout).textSelection(.enabled)
            }
            DialogFooter {
                Button(step.batch ? "Close" : "Cancel") {
                    if step.batch { close() } else { model.skip(step) }
                }
                .keyboardShortcut(.cancelAction).modifier(DialogActionStyle())
            } actions: {
                if step.batch {
                    Button("Skip for Now") { model.skip(step) }.modifier(DialogActionStyle())
                        .accessibilityLabel("Skip \(step.package.displayName)")
                }
                if step.operation == .uninstall && !isVendor {
                    Button(step.button, role: .destructive, action: perform)
                        .modifier(DialogActionStyle())
                } else {
                    Button(step.button, action: perform)
                        .keyboardShortcut(.defaultAction).modifier(DialogActionStyle(prominent: true))
                        .accessibilityLabel("\(step.button) · \(step.package.displayName)")
                }
            }
            .disabled(model.activity != nil)
        }
        .padding(20).frame(width: 460).fixedSize(horizontal: false, vertical: true)
        .interactiveDismissDisabled(model.activity != nil)
    }

    @ViewBuilder private var explanation: some View {
        switch step.choice {
        case .userInstall:
            VStack(alignment: .leading, spacing: 10) {
                Text("Homebrew can install \(step.package.displayName) in your personal Applications folder and manage its updates.")
                Label("~/Applications", systemImage: "folder").font(.callout).foregroundStyle(.secondary)
            }
        case .replace(let installer, let previous, let review):
            VStack(alignment: .leading, spacing: 12) {
                Text("This update removes \(review.bundles.formatted(.list(type: .and))) first. macOS will ask you to approve the replacement.")
                BrewVersionSummary(installed: previous, latest: installer.version)
            }
        default:
            Text(step.detail).textSelection(.enabled)
        }
    }

    private var isVendor: Bool {
        switch step.choice { case .vendor, .developer: true; default: false }
    }

    private func perform() { Task { await model.continueWith(step) } }
}

struct BrewRemainingUpdatesView: View {
    let model: HomebrewModel
    let done: () -> Void

    var body: some View {
        let remaining = model.guided.filter(\.batch)
        Group {
            if let step = remaining.first {
                BrewGuidedActionView(model: model, step: step, remaining: remaining.count, close: done)
            }
        }
    }
}

struct BrewVendorFeedback: View {
    let model: HomebrewModel
    var package: BrewPackageID?

    var body: some View {
        ForEach(model.vendorMessages.keys.sorted(by: { $0.name < $1.name }).filter { package == nil || $0 == package }, id: \.self) { id in
            HStack {
                Text("\(id.displayName) · \(model.vendorMessages[id] ?? "")").font(.callout)
                if model.needsVendorCheck(id) {
                    Spacer(minLength: 4)
                    InlineActionButton("Check status of \(id.displayName)", systemImage: "arrow.clockwise") {
                        Task { await model.recheckVendorOperations() }
                    }
                    .disabled(model.activity != nil)
                }
            }
        }
    }
}
