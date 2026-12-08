import AppKit
import CloakToolsCore
import StoreKit
import SwiftUI

@MainActor @Observable
final class AppStoreUpdateModel {
    private(set) var report: AppStoreUpdates?
    private(set) var checking = false
    private(set) var failed = false
    private var returningFromStore = false
    private let lookup: () async throws -> AppStoreUpdates

    init(lookup: @escaping () async throws -> AppStoreUpdates = {
        let country = await Storefront.current?.countryCode
        return try await AppStoreUpdates.check(storefront: country)
    }) {
        self.lookup = lookup
    }

    func check() async {
        guard !checking else { return }
        checking = true
        failed = false
        defer { checking = false }
        do { report = try await lookup() }
        catch is CancellationError { return }
        catch { failed = true }
    }

    func update(for app: BrewLocalApp) -> AppStoreUpdates.Update? {
        guard app.source == .appStore else { return nil }
        return report?.available.first { $0.id.path == app.url.path && $0.installed == app.version }
    }

    func open(_ update: AppStoreUpdates.Update? = nil) {
        let updates = URL(string: "macappstore://showUpdatesPage")!
        if let update, NSWorkspace.shared.open(update.productURL) {
            returningFromStore = true
        } else {
            returningFromStore = NSWorkspace.shared.open(updates)
        }
    }

    func reconcileOnReturn() async -> Bool {
        guard returningFromStore else { return false }
        returningFromStore = false
        if let report, !checking {
            let refreshed = await Task.detached(priority: .utility) { report.refreshingInstalledApps() }.value
            if self.report?.checked == report.checked && !checking { self.report = refreshed }
        }
        return true
    }
}

struct AppStoreUpdatesSection: View {
    let store: AppStoreUpdateModel

    var body: some View {
        Section("App Store updates") {
            AppStoreUpdateStatus(store: store)
                .padding(.vertical, 4)
            if let report = store.report, !report.available.isEmpty {
                if report.available.count <= 4 {
                    rows(report)
                } else {
                    DisclosureGroup("Review individual updates") { rows(report) }
                }
            }
        }
    }

    private func rows(_ report: AppStoreUpdates) -> some View {
        ForEach(report.available) { update in
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: update.id.path))
                    .resizable().frame(width: 34, height: 34).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(update.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text("\(update.installed) → \(update.latest)")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                InlineActionButton("View \(update.name) in the App Store", systemImage: "arrow.up.right.square") {
                    store.open(update)
                }
            }
        }
    }
}

struct AppStoreUpdateStatus: View {
    let store: AppStoreUpdateModel

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if store.checking {
                    OperationFeedback(activity: "Checking the App Store…")
                } else if store.failed {
                    InlineError(message: "Couldn’t check the App Store.")
                    Text(store.report == nil ? "Check your connection and retry." : "Showing the last check. Retry to refresh.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if let report = store.report {
                    Label(summary(report), systemImage: symbol(report)).font(.headline)
                    Text(detail(report)).font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("Check installed apps against Apple’s catalog.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 164, maxWidth: .infinity, alignment: .leading)
            if store.report == nil || store.failed {
                Button(store.failed ? "Retry" : "Check App Store") { Task { await store.check() } }
                    .modifier(DialogActionStyle()).disabled(store.checking)
                    .help("Send App Store IDs to Apple to check available versions")
            } else {
                InlineActionButton("Check the App Store again", systemImage: "arrow.clockwise") {
                    Task { await store.check() }
                }
                .disabled(store.checking)
            }
            if store.report?.available.isEmpty == false && !store.failed {
                Button("Open Updates", systemImage: "arrow.up.right.square") { store.open() }
                    .modifier(DialogActionStyle())
                    .help("Open the App Store to update individually or choose Update All")
            } else {
                InlineActionButton("Open Updates in the App Store", systemImage: "arrow.up.right.square") { store.open() }
            }
        }
    }

    private func summary(_ report: AppStoreUpdates) -> String {
        if report.total == 0 { return "No App Store apps found" }
        if report.unverified == report.total { return "No versions verified" }
        let count = report.available.count
        if count == 0 { return report.unverified + report.incompatible > 0 ? "No confirmed updates" : "No available updates" }
        return count == 1 ? "1 update available" : "\(count.formatted()) updates available"
    }

    private func symbol(_ report: AppStoreUpdates) -> String {
        if !report.available.isEmpty { return "arrow.down.circle" }
        return report.unverified + report.incompatible > 0 || report.total == 0 ? "info.circle" : "checkmark.circle"
    }

    private func detail(_ report: AppStoreUpdates) -> String {
        var messages = ["Checked \(report.checked.formatted(date: .omitted, time: .shortened))"]
        if report.unverified > 0 { messages.append("\(report.unverified) unverified") }
        if report.incompatible > 0 { messages.append("\(report.incompatible) require newer macOS") }
        if !report.available.isEmpty { messages.append("Update in the App Store") }
        return messages.joined(separator: " · ")
    }
}
