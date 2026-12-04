import CloakToolsCore
import SwiftUI

struct BrewPackageDetailsView: View {
    let model: HomebrewModel
    let package: BrewPackageID
    @Environment(\.dismiss) private var dismiss
    @State private var info: BrewPackageDetails?
    @State private var dependents: [String]?
    @State private var problem: String?
    @State private var retry = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(package.name, systemImage: package.kind == .formula ? "shippingbox" : "macwindow")
                .font(.title2.weight(.semibold)).textSelection(.enabled).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let info {
                        if let summary = info.summary { Text(summary).textSelection(.enabled) }
                        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                            metadata("Package type", value: package.kind == .formula ? "Formula" : "Cask")
                            if let version = info.version { metadata("Available version", value: version) }
                            metadata("Installed version", value: info.installedVersions.isEmpty ? "Not installed" : info.installedVersions.joined(separator: ", "))
                        }
                        .padding(.vertical, 3)
                        if package.kind == .formula && !info.installedVersions.isEmpty {
                            Text("Why is this installed?").font(.headline).accessibilityAddTraits(.isHeader)
                            if let requested = info.onRequest {
                                Text(requested ? "Installed on request." : "Installed as a dependency.")
                            }
                            if let dependents {
                                if dependents.isEmpty { Text("No installed Homebrew packages depend on this formula.") }
                                else {
                                    Text("Required by").font(.subheadline.weight(.semibold))
                                    Text(dependents.joined(separator: ", ")).textSelection(.enabled)
                                }
                            } else if problem == nil {
                                ProgressView("Checking installed dependents…").controlSize(.small)
                            }
                        }
                    } else if problem == nil {
                        ProgressView("Loading package details…")
                    }
                    if let problem {
                        Text(problem).font(.callout).textSelection(.enabled)
                        Button("Try Again") { retry += 1 }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            DialogFooter {
                if let url = info?.homepage { Link("Homepage", destination: url) }
            } actions: {
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction).modifier(DialogActionStyle())
            }
        }
        .padding(20).frame(width: 440, height: 360)
        .onExitCommand { dismiss() }
        .task(id: retry) {
            problem = nil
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

    private func metadata(_ label: LocalizedStringKey, value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}
