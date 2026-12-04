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
        VStack(alignment: .leading, spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let info {
                        if let summary = info.summary, !summary.isEmpty {
                            Text(summary).textSelection(.enabled)
                        }
                        versions(info)
                        if package.kind == .formula && !info.installedVersions.isEmpty {
                            installation(info)
                        }
                    } else if problem == nil {
                        ProgressView("Loading package details…").controlSize(.small)
                    }
                    if let problem {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(problem).font(.callout).textSelection(.enabled)
                            Button("Try Again") { retry += 1 }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)

            DialogFooter {
                if let url = info?.homepage {
                    Link(destination: url) {
                        Label("Homepage", systemImage: "arrow.up.right.square")
                    }
                }
            } actions: {
                DialogDoneButton { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 460, height: package.kind == .formula && model.catalog?.installed.contains(package) == true ? 350 : 270)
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

    private var header: some View {
        let type = package.kind == .formula ? "Homebrew formula" : "Homebrew cask"
        let tap = package.tapName
        return DialogHeading(title: package.displayName, subtitle: tap.isEmpty ? type : type + " · " + tap,
                             symbol: package.kind == .formula ? "shippingbox" : "macwindow")
            .textSelection(.enabled)
            .help(package.name)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
    }

    private func versions(_ info: BrewPackageDetails) -> some View {
        HStack(alignment: .top, spacing: 16) {
            version("Installed version", value: info.installedVersions.isEmpty ? "Not installed" : info.installedVersions.joined(separator: ", "))
            if let latest = info.version { version("Available version", value: latest) }
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
    }

    private func version(_ label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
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
