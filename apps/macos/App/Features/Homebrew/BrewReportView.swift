import CloakToolsCore
import SwiftUI

enum BrewReportKind: Identifiable {
    case storage, security
    var id: Self { self }
    var action: HomebrewModel.Action { self == .storage ? .storage : .advisories }
}

struct BrewReportView: View {
    let model: HomebrewModel
    let kind: BrewReportKind
    @Environment(\.dismiss) private var dismiss
    @State private var inspecting: BrewPackageID?
    @State private var upgradeProblem: String?

    var body: some View {
        NavigationStack {
            report
                .navigationDestination(item: $inspecting) { package in
                    BrewPackageDetailsView(model: model, package: package) { dismiss() }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .navigationTitle("Package Details")
                }
        }
        .frame(width: 490, height: 420)
        .task { await reload() }
    }

    private var report: some View {
        VStack(alignment: .leading, spacing: 16) {
            if kind == .storage {
                DialogHeading(title: "Storage breakdown", subtitle: "Space used by Homebrew on this Mac", symbol: "internaldrive")
            } else {
                DialogHeading(title: "Security advisories", subtitle: "Known issues in installed formulae · OSV", symbol: "shield")
            }

            if let activity = model.activity {
                ProgressView(activity.label).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let failure = model.maintenanceFailure {
                ContentUnavailableView {
                    Label(failure.title, systemImage: "exclamationmark.circle")
                } description: {
                    ScrollView {
                        VStack(spacing: 8) {
                            if let upgradeProblem { Text(upgradeProblem) }
                            Text(failure.detail)
                        }
                        .textSelection(.enabled)
                    }.frame(maxHeight: 100)
                }
            } else if kind == .storage, let report = model.storage {
                storage(report)
            } else if kind == .security, let report = model.advisoryReport {
                security(report)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            DialogFooter {
                EmptyView()
            } actions: {
                Button(kind == .storage ? "Measure Again" : "Check Again") {
                    Task { await reload() }
                }
                .modifier(DialogActionStyle()).disabled(model.activity != nil)
                DialogDoneButton { dismiss() }
            }
        }
        .padding(20)
    }

    private func storage(_ report: BrewStorageReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                metric("Package files", value: bytes(report.totalBytes))
                metric("Cleanup estimate", value: model.cleanupEstimate.map(bytes) ?? "Unavailable")
            }
            .padding(12).background(.background.secondary, in: .rect(cornerRadius: 12))
            if report.packages.isEmpty {
                ContentUnavailableView("No measured packages", systemImage: "shippingbox")
            } else {
                Text("Largest packages").font(.headline).accessibilityAddTraits(.isHeader)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(report.packages) { item in
                            Button { inspecting = item.id } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: item.id.kind == .formula ? "shippingbox" : "macwindow")
                                        .frame(width: 18).foregroundStyle(.secondary)
                                    Text(item.id.name).lineLimit(1).truncationMode(.middle)
                                    Spacer(minLength: 4)
                                    Text(bytes(item.bytes)).monospacedDigit().foregroundStyle(.secondary)
                                    Image(systemName: "chevron.forward").font(.caption2).foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 6).padding(.horizontal, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(item.id.name), \(item.id.kind.rawValue), \(bytes(item.bytes))")
                            .accessibilityHint("Shows package details")
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                Text("Cask sizes cover files measured in Homebrew’s Caskroom.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func metric(_ title: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .file, spellsOutZero: false))
    }

    private func security(_ report: BrewAdvisoryReport) -> some View {
        let affected = report.affected
        let summary: String = if !affected.isEmpty {
            affected.count == 1 ? "1 formula with advisories" : "\(affected.count) formulae with advisories"
        } else if !report.hasCompleteCoverage {
            report.checked == 0 ? "No formulae could be checked" : "No advisories in checked formulae"
        } else if report.checked == 0 {
            "No formulae to check"
        } else {
            "No known advisories found"
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary).font(.headline)
                    Text("\(report.checked) checked · Formulae only").font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12).background(.background.secondary, in: .rect(cornerRadius: 12))
                .accessibilityElement(children: .combine)

                if let upgradeProblem {
                    Label(upgradeProblem, systemImage: "exclamationmark.circle").font(.callout).textSelection(.enabled)
                }
                if !report.hasCompleteCoverage || !report.diagnostic.isEmpty {
                    DisclosureGroup(report.hasCompleteCoverage ? "Homebrew notes" : "Incomplete coverage") {
                        VStack(alignment: .leading, spacing: 4) {
                            if !report.skippedFormulae.isEmpty {
                                Text("Unsupported sources · \(report.skippedFormulae.sorted().joined(separator: ", "))")
                            }
                            if !report.unscannedFormulae.isEmpty {
                                Text("Couldn’t scan · \(report.unscannedFormulae.keys.sorted().joined(separator: ", "))")
                            }
                            if !report.outdatedWithoutSbom.isEmpty {
                                Text("Only the current recipe could be checked · \(report.outdatedWithoutSbom.sorted().joined(separator: ", "))")
                            }
                            if !report.diagnostic.isEmpty { Text(report.diagnostic) }
                        }
                        .font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                ForEach(affected) { finding in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Checked version · \(finding.version)").font(.callout).foregroundStyle(.secondary)
                            ForEach(finding.advisories) { advisory in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(advisory.severity.capitalized)
                                        if let url = advisory.url {
                                            Link(advisory.id, destination: url)
                                                .accessibilityHint("Opens the advisory on OSV")
                                        } else { Text(advisory.id) }
                                    }
                                    .font(.callout.weight(.semibold))
                                    if let summary = advisory.summary { Text(summary).font(.callout) }
                                }
                                .textSelection(.enabled)
                            }
                            updateStatus(for: finding)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 14).padding(.vertical, 6)
                    } label: {
                        HStack {
                            Text(finding.formula).font(.headline)
                            Spacer()
                            if let highest = finding.advisories.first {
                                Text(highest.severity.capitalized).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder private func updateStatus(for finding: BrewAdvisoryReport.Finding) -> some View {
        if let update = model.updates?.formulae.first(where: { $0.name == finding.formula }),
           let package = BrewPackageID(name: finding.formula, kind: .formula) {
            if update.pinned == true {
                Text("Pinned · \(update.currentVersion) available").font(.callout).foregroundStyle(.secondary)
            } else {
                Button("Update to \(update.currentVersion) & Recheck") {
                    Task {
                        upgradeProblem = await model.updateAndRecheckAdvisories(package)
                    }
                }
                .modifier(DialogActionStyle())
            }
        } else {
            Text(model.updates == nil ? "Update availability couldn’t be checked." : "No update in the local Homebrew catalog.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func reload() async {
        upgradeProblem = nil
        await model.perform(kind.action)
    }
}
