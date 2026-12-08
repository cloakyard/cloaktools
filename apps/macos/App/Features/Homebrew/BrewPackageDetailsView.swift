import CloakToolsCore
import SwiftUI

struct BrewPackageDetailsView: View {
    let model: HomebrewModel
    let package: BrewPackageID
    var offersInstall = false
    var embeddedInReport = false
    let done: () -> Void
    @State private var info: BrewPackageDetails?
    @State private var dependents: [String]?
    @State private var problem: String?
    @State private var retry = 0
    @State private var requestedInstall = false
    @State private var checkingInstaller = false
    @State private var installerNotice: String?

    private var installed: Bool { model.catalog.map { package.isInstalled(in: $0.installed) } ?? false }

    var body: some View {
        if let step = model.guided.first(where: { !$0.batch && $0.package == package }) {
            BrewGuidedActionView(model: model, step: step, close: done)
        } else {
            details
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    header
                    if let url = info?.homepage {
                        Link(destination: url) {
                            Label("Homepage", systemImage: "arrow.up.right.square")
                        }
                        .font(.callout).fixedSize()
                    }
                }
                if let info {
                    BrewVersionSummary(installedLabel: info.hasManualInstaller ? "Homebrew version" : "Installed version",
                                       installed: info.installedVersions.isEmpty ? "Not installed" : info.installedVersions.joined(separator: ", "),
                                       latest: info.version)
                }
                DialogDetails {
                    if let info {
                        if let summary = info.summary, !summary.isEmpty {
                            Text(summary).textSelection(.enabled)
                        }
                        if offersInstall && !installed && info.supportsInstallerApproval {
                            Label("macOS may ask you to approve this installer.", systemImage: "lock")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        if package.kind == .formula && !info.installedVersions.isEmpty {
                            installation(info)
                        }
                    } else if problem == nil {
                        ProgressView("Loading package details…").controlSize(.small)
                    }
                    if offersInstall && (requestedInstall || (model.catalogNeedsReload && model.packageFailure != nil)) {
                        if let failure = model.packageFailure {
                            HomebrewFailureView(failure: failure, embeddedInDetails: true)
                            if model.catalogNeedsReload {
                                Button("Retry Package List") { Task { await model.perform(.packages) } }
                                    .disabled(model.activity != nil)
                            }
                        } else if let notice = model.packageNotice {
                            Text(notice).font(.callout)
                        }
                    }
                    BrewVendorFeedback(model: model, package: package)
                    if let problem {
                        VStack(alignment: .leading, spacing: 8) {
                            InlineError(message: problem)
                            Button("Retry") { retry += 1 }
                        }
                    }
                }
                .id(retry)
            }
            .frame(height: embeddedInReport ? nil : (package.kind == .formula && installed ? 286 : 212), alignment: .topLeading)

            if offersInstall && requestedInstall, let activity = model.activity {
                OperationFeedback(activity: model.activityLabel ?? activity.label)
            }
            if checkingInstaller {
                OperationFeedback(activity: "Checking the installer…")
            } else if let installerNotice {
                Label(installerNotice, systemImage: "info.circle").font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            DialogFooter {
                if offersInstall && !installed {
                    Button("Close", action: done)
                        .keyboardShortcut(.cancelAction)
                        .modifier(DialogActionStyle())
                }
            } actions: {
                if let info, info.hasManualInstaller, installed || (!offersInstall && !info.installedVersions.isEmpty),
                   !model.guided.contains(where: { $0.package == package }) {
                    Button("Continue Installation…") {
                        checkingInstaller = true
                        installerNotice = nil
                        Task {
                            installerNotice = await model.offerStagedInstaller(package)
                            checkingInstaller = false
                        }
                    }
                    .modifier(DialogActionStyle())
                    .disabled(checkingInstaller || model.activity != nil)
                }
                if offersInstall && !installed {
                    Button("Install") {
                        requestedInstall = true
                        Task { await model.perform(.install(package)) }
                    }
                    .keyboardShortcut(.defaultAction)
                    .modifier(DialogActionStyle(prominent: true))
                    .disabled(!model.canInstall(package) || model.guided.contains { $0.package == package })
                } else {
                    DialogDoneButton(action: done)
                }
            }
        }
        .padding(20)
        .onChange(of: installed) { retry += 1 }
        .task(id: retry) {
            info = nil
            problem = nil
            dependents = nil
            do {
                let details = try await model.details(for: package)
                try Task.checkCancellation()
                info = details
                if package.kind == .formula && !details.installedVersions.isEmpty {
                    dependents = try await model.dependents(of: package)
                }
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }

    private var header: some View {
        let type = package.kind == .formula ? "Homebrew formula" : "Homebrew cask"
        let tap = package.tapName
        return DialogHeading(title: package.displayName, subtitle: tap.isEmpty ? type : type + " · " + tap,
                             symbol: package.kind == .formula ? "shippingbox" : "macwindow")
            .textSelection(.enabled)
            .help(package.name)
    }

    private func installation(_ info: BrewPackageDetails) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Installation").font(.headline).accessibilityAddTraits(.isHeader)
            if let requested = info.onRequest {
                Text(requested ? "Installed on request." : "Installed as a dependency.")
            }
            if let dependents {
                if dependents.isEmpty {
                    Text("No installed Homebrew packages depend on this formula.")
                        .foregroundStyle(.secondary)
                } else if dependents.count <= 2 {
                    Text("Required by \(dependents.formatted(.list(type: .and))).").textSelection(.enabled)
                } else {
                    DisclosureGroup("Required by \(dependents.count.formatted()) packages") {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(dependents, id: \.self) { Text($0).textSelection(.enabled) }
                        }
                        .padding(.top, 4)
                    }
                }
            } else if problem == nil {
                ProgressView("Checking installed dependents…").controlSize(.small)
            }
        }
    }
}

struct BrewVersionSummary: View {
    var installedLabel: LocalizedStringKey = "Installed version"
    let installed: String
    var latestLabel: LocalizedStringKey = "Available version"
    let latest: String?

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            version(installedLabel, value: installed)
            if let latest { version(latestLabel, value: latest) }
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
    }

    private func version(_ label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().textSelection(.enabled)
                .lineLimit(2).truncationMode(.middle).help(value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

}
