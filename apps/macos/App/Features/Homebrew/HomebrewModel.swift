import CloakToolsCore
import Foundation
import AppKit
import Observation

struct BrewCleanupReview: Identifiable {
    let id = UUID()
    let output: String

    var estimate: String? {
        Self.space(in: output, after: "This operation would free approximately ")
    }

    static func space(in output: String, after prefix: String) -> String? {
        guard let line = output.components(separatedBy: .newlines).last(where: { $0.contains(prefix) }),
              let start = line.range(of: prefix)?.upperBound,
              let end = line.range(of: " of disk space", range: start..<line.endIndex)?.lowerBound else { return nil }
        return String(line[start..<end])
    }
}

@MainActor @Observable
final class HomebrewModel {
    enum Action: Equatable {
        case load, check, upgrade, preview, clean, packages, refreshCatalog, storage, advisories
        case install(BrewPackageID), uninstall(BrewPackageID)
        case apps, adopt(BrewAdoption)
        case upgradePackage(BrewPackageID), previewDependencies, removeDependencies, keepDependency(BrewPackageID)
        case service(BrewServiceAction, BrewPackageID)
        case importBrewfile(URL), exportBrewfile(URL), restore

        enum Area { case updates, cleanup, brewfile, services, packages, reports }
        var area: Area {
            switch self {
            case .load, .check, .upgrade, .upgradePackage: .updates
            case .preview, .clean, .previewDependencies, .removeDependencies, .keepDependency: .cleanup
            case .importBrewfile, .exportBrewfile, .restore: .brewfile
            case .service: .services
            case .storage, .advisories: .reports
            case .packages, .refreshCatalog, .install, .uninstall, .apps, .adopt: .packages
            }
        }

        var isAppAction: Bool {
            switch self {
            case .apps, .adopt: true
            default: false
            }
        }

        var label: String {
            switch self {
            case .upgradePackage(let p): "Updating \(p.name)…"
            case .keepDependency(let p): "Keeping \(p.name) installed…"
            case .previewDependencies: "Checking unused dependencies…"
            case .removeDependencies: "Removing reviewed dependencies…"
            case .service(_, let p): "Updating the \(p.name) service…"
            case .importBrewfile: "Comparing Brewfile with this Mac…"
            case .exportBrewfile: "Exporting Brewfile…"
            case .restore: "Restoring missing items…"
            case .storage: "Measuring package files…"
            case .advisories: "Checking installed formulae…"
            case .load: "Reading installed packages…"
            case .check: "Refreshing Homebrew and checking for updates…"
            case .upgrade: "Updating packages…"
            case .preview: "Estimating cleanup…"
            case .clean: "Cleaning up…"
            case .apps: "Matching installed apps with Homebrew…"
            case .packages: "Reading the package catalog…"
            case .refreshCatalog: "Refreshing the Homebrew catalog…"
            case .install(let package): "Installing \(package.name)…"
            case .adopt(let match): "Downloading and verifying \(match.name)…"
            case .uninstall(let package): "Uninstalling \(package.name)…"
            }
        }

        var failure: String {
            switch self {
            case .upgradePackage(let p): "Couldn’t update \(p.name)."
            case .keepDependency(let p): "Couldn’t finish keeping \(p.name) installed."
            case .previewDependencies, .removeDependencies: "Couldn’t finish dependency cleanup."
            case .service(_, let p): "Couldn’t change the \(p.name) service."
            case .importBrewfile: "Couldn’t read this Brewfile."
            case .exportBrewfile: "Couldn’t export the Brewfile."
            case .restore: "Restore stopped. Import the Brewfile again to review what remains."
            case .storage: "Couldn’t measure package storage."
            case .advisories: "Couldn’t check security advisories."
            case .load: "Couldn’t read the package list."
            case .check: "Couldn’t check for updates."
            case .upgrade: "Homebrew couldn’t finish Update All."
            case .apps: "Couldn’t check installed apps."
            case .packages: "Couldn’t read the package catalog."
            case .refreshCatalog: "Couldn’t refresh the Homebrew catalog."
            case .install(let package): "Couldn’t install \(package.name)."
            case .adopt(let match): "Couldn’t adopt \(match.name)."
            case .uninstall(let package): "Couldn’t uninstall \(package.name)."
            case .preview: "Couldn’t preview cleanup."
            case .clean: "Homebrew couldn’t finish cleanup. Preview again to see what remains."
            }
        }
    }

    struct Failure {
        let action: Action
        let detail: String
        var title: String { action.failure }
        var needsAppManagement: Bool {
            guard case .adopt(let match) = action else { return false }
            let text = detail.lowercased()
            return text.contains("app management") ||
                ((text.contains("operation not permitted") || text.contains("permission denied")) &&
                 (text.contains(match.app.path.lowercased()) || text.contains("chgrp:") || text.contains("chmod:")))
        }

        private var adoptionIssue: String? {
            guard case .adopt = action else { return nil }
            if detail.contains("versions differ") {
                return "Update the app from its developer, then refresh Apps to compare versions again."
            }
            if detail.contains("different bundle identifier") || detail.contains("developer signatures") {
                return "The downloaded app’s identity didn’t match this copy. Check the source before trying again."
            }
            if detail.contains("cask changed") || detail.contains("already manages") || detail.contains("Refresh Apps") {
                return "Refresh Apps to check the current app and cask before continuing."
            }
            if detail.contains("already has files") {
                return "Homebrew already has files for this cask. Check its status in Packages."
            }
            return nil
        }

        var requiresAppRefresh: Bool { !needsAppManagement && adoptionIssue != nil }

        var guidance: String? {
            if needsAppManagement {
                return "Allow CloakTools in System Settings → Privacy & Security → App Management, then retry. If access is already on, check that your account can modify this app."
            }
            if let adoptionIssue { return adoptionIssue }
            if detail.contains("macOS could not verify the installer signature") {
                return "macOS couldn’t verify this installer. Installation stopped before approval."
            }
            if detail.contains("disables administrator operations") {
                return "Your Homebrew configuration disables administrator operations."
            }
            let reason = detail.lowercased()
            if reason.contains("requires sudo") || reason.contains("sudo is unavailable") ||
                reason.contains("additional uninstall steps") || reason.contains("normal homebrew upgrade steps") ||
                reason.contains("outside the supported installer") {
                return "This package needs additional administrator steps. Review the package options to continue."
            }
            return nil
        }
    }

    private let vendorEvidence: (BrewCaskWorkflow) async -> Set<String>
    private let locate: () -> URL?
    private let scanAdvisories: (URL) async throws -> BrewAdvisoryReport
    private let run: (BrewCommand, URL) async throws -> String
    private(set) var executable: URL?
    private(set) var hasLoaded = false
    private(set) var activity: Action?
    private(set) var updates: BrewUpdates?
    private(set) var authorizingPackage: BrewPackageID?
    private var preparingRemoval: BrewPackageID?
    var activityLabel: String? {
        if let preparingRemoval { return "Checking removal options for \(preparingRemoval.displayName)…" }
        return authorizingPackage.map { activity == .uninstall($0) ? "Removing \($0.displayName) with macOS…" : "Installing \($0.displayName) with macOS…" } ?? activity?.label
    }
    private(set) var guided: [BrewGuidedAction] = []
    private var batchBaseline: (BrewUpdates, BrewVersionInventory?)?
    private var vendorInFlight: BrewPackageID?
    private var vendorChecks: [BrewPackageID: (BrewGuidedAction.Operation, BrewCaskWorkflow, Set<String>)] = [:]
    private(set) var vendorMessages: [BrewPackageID: String] = [:]
    private(set) var updateReceipt: BrewUpdateReceipt?
    private(set) var didUpgrade = false
    private(set) var checked: Date?
    private(set) var maintenanceFailure: Failure?
    private(set) var apps: [BrewLocalApp]?
    private(set) var appFailure: Failure?
    private(set) var appNotice: String?
    private(set) var packageFailure: Failure?
    private(set) var catalogNeedsReload = true

    var canChangePackages: Bool { activity == nil && !catalogNeedsReload && catalog != nil }

    func canInstall(_ package: BrewPackageID) -> Bool {
        guard canChangePackages, let catalog else { return false }
        return catalog.contains(package) && !package.isInstalled(in: catalog.installed)
    }
    private(set) var cleanupResult: String?
    private(set) var catalog: BrewCatalog?
    private(set) var packageNotice: String?
    private(set) var storage: BrewStorageReport?
    private(set) var cleanupEstimate: Int64?
    private(set) var advisoryReport: BrewAdvisoryReport?
    var review: BrewCleanupReview?
    var dependencyReview: BrewDependencyReview?
    var restoreReview: BrewRestoreReview?
    private(set) var maintenanceNotice: String?
    private(set) var restoreProgress: String?
    private(set) var noticeArea: Action.Area?
    private(set) var services: [BrewService] = []
    private(set) var serviceError: String?
    private var serviceRead = UUID()

    init(scanAdvisories: @escaping (URL) async throws -> BrewAdvisoryReport = Homebrew.checkAdvisories,
         vendorEvidence: @escaping (BrewCaskWorkflow) async -> Set<String> = BrewVendorStatus.evidence,
         locate: @escaping () -> URL? = Homebrew.executable,
         run: @escaping (BrewCommand, URL) async throws -> String = Homebrew.run) {
        self.vendorEvidence = vendorEvidence
        self.locate = locate
        self.scanAdvisories = scanAdvisories
        self.run = run
    }

    func open() async {
        if !hasLoaded || executable != locate() { await perform(.load) }
    }

    func perform(_ action: Action) async {
        guard activity == nil else { return }
        let location = locate()
        let changed = executable != location
        if changed {
            guided = []; batchBaseline = nil; vendorChecks = [:]; vendorMessages = [:]
            updateReceipt = nil
            storage = nil
            cleanupEstimate = nil
            advisoryReport = nil
            services = []
            serviceRead = UUID()
            serviceError = nil
            dependencyReview = nil
            restoreReview = nil
            review = nil
            maintenanceNotice = nil
            catalog = nil
            apps = nil
            appFailure = nil
            appNotice = nil
            catalogNeedsReload = true
            maintenanceFailure = nil
            packageFailure = nil
            packageNotice = nil
            didUpgrade = false
            updates = nil
            checked = nil
            cleanupResult = nil
        }
        executable = location
        hasLoaded = true
        guard let location else { review = nil; return }
        let action = changed ? .load : action
        if action == .clean && review == nil { return }
        if action == .upgrade && (updates?.availableCount ?? 0) == 0 { return }
        if case .upgradePackage(let p) = action, !canUpgrade(p) { return }
        let dependencies = dependencyReview?.packages
        let missing = restoreReview?.missing
        if case .keepDependency(let id) = action, id.kind != .formula || dependencies?.contains(id) != true { return }
        if action == .removeDependencies && dependencies?.isEmpty != false { return }
        if action == .restore && missing?.isEmpty != false { return }
        if case .service(_, let p) = action,
           !services.contains(where: { $0.package == p && ($0.user == nil || $0.user == NSUserName()) }) { return }
        if case .install(let package) = action {
            guard canInstall(package) else { return }
        }
        if case .adopt(let match) = action, !canInstall(match.package) { return }
        if case .uninstall(let package) = action {
            guard canChangePackages, catalog?.installed.contains(package) == true else { return }
        }
        switch action {
        case .preview, .clean: review = nil
        case .previewDependencies, .removeDependencies: dependencyReview = nil
        case .importBrewfile, .restore: restoreReview = nil
        default: break
        }
        if action.isAppAction {
            appFailure = nil
            appNotice = nil
        } else if action.area == .packages {
            packageFailure = nil
            packageNotice = nil
        } else {
            maintenanceFailure = nil
            maintenanceNotice = nil
            noticeArea = action.area
        }
        activity = action
        defer { activity = nil; restoreProgress = nil }
        do {
            switch action {
            case .load, .check:
                didUpgrade = false
                updates = nil
                checked = nil
                if action == .check { _ = try await run(.update, location) }
                catalogNeedsReload = true
                updates = try await readUpdates(at: location)
                if action == .check { checked = Date() }
            case .upgrade:
                try await upgradeAll(at: location)
            case .upgradePackage(let p):
                updates = try await readUpdates(at: location)
                guard canUpgrade(p) else { maintenanceNotice = "\(p.name) no longer needs an update."; return }
                catalogNeedsReload = true
                didUpgrade = false
                cleanupResult = nil
                do { try await changeWithApproval(.upgradePackage(p), package: p, at: location) }
                catch {
                    updates = try? await readUpdates(at: location)
                    throw error
                }
                updates = nil
                activity = .load
                updates = try await readUpdates(at: location)
                if canUpgrade(p) { maintenanceNotice = "Homebrew still reports an update for \(p.name)." }
                else { didUpgrade = true }
            case .storage:
                storage = nil
                cleanupEstimate = nil
                storage = try await BrewStorageReport(output: run(.storageSizes, location))
                if let preview = try? await run(.previewCleanup, location) {
                    cleanupEstimate = preview.isEmpty ? 0 : BrewCleanupReview(output: preview).estimate.flatMap(BrewStorageReport.byteCount(in:))
                }
            case .advisories:
                advisoryReport = nil
                advisoryReport = try await scanAdvisories(location)
                updates = try? await readUpdates(at: location)
            case .refreshCatalog:
                _ = try await run(.update, location)
                activity = .packages
                try await reloadCatalog(at: location)
                activity = .load
                updates = try await readUpdates(at: location)
                checked = Date()
                didUpgrade = false
            case .packages:
                try await reloadCatalog(at: location)
            case .apps:
                try await reloadCatalog(at: location)
                _ = try await readApps(at: location)
            case .adopt(let match):
                try await adopt(match, at: location)
            case .install(let package), .uninstall(let package):
                try await change(package, installing: action == .install(package), at: location)
            case .preview:
                cleanupResult = nil
                let output = try await run(.previewCleanup, location)
                if output.isEmpty { cleanupResult = "Nothing to clean up." }
                else { review = BrewCleanupReview(output: output) }
            case .clean:
                let output = try await run(.cleanup, location)
                if let space = BrewCleanupReview.space(in: output, after: "This operation has freed approximately ") {
                    cleanupResult = "Freed approximately \(space)."
                } else { cleanupResult = "Cleanup finished." }
            case .previewDependencies:
                showDependencyReview(try await unusedDependencies(at: location), changed: false)
            case .keepDependency(let package):
                try await keepDependency(package, at: location)
            case .removeDependencies:
                let current = try await unusedDependencies(at: location)
                guard current == dependencies else {
                    showDependencyReview(current, changed: true)
                    return
                }
                try await reconcileChanges(at: location) {
                    _ = try await self.run(.removeDependencies(current), location)
                }
                let installed = try await readInventory(at: location)
                let remaining = current.filter { $0.isInstalled(in: installed) }
                maintenanceNotice = remaining.isEmpty ? "Removed \(current.count) unused \(current.count == 1 ? "dependency" : "dependencies")." :
                    "Still installed after cleanup: " + remaining.map(\.name).joined(separator: ", ")
            case .service(let operation, let p):
                do { _ = try await run(.service(operation, p), location) }
                catch { await refreshServices(); throw error }
                await refreshServices()
            case .exportBrewfile(let url):
                let taps = try await run(.exportTaps, location)
                let formulae = try await run(.requestedFormulae, location)
                let casks = try await run(.installed(.cask), location)
                let file = try Brewfile(tapDeclarations: taps, formulae: formulae, casks: casks)
                try file.text.write(to: url, atomically: true, encoding: .utf8)
                maintenanceNotice = "Exported \(url.lastPathComponent)."
            case .importBrewfile(let url):
                let file = try await Task.detached(priority: .userInitiated) { try Brewfile.read(url) }.value
                let inventory = try await readInventory(at: location)
                let taps = try await tapNames(at: location)
                restoreReview = BrewRestoreReview(filename: url.lastPathComponent, entries: file.entries, packages: inventory, taps: taps)
            case .restore:
                guard let missing else { return }
                try await reconcileChanges(at: location) {
                    try await self.installMissing(missing, at: location)
                }
                let inventory = try await readInventory(at: location)
                let taps = try await tapNames(at: location)
                let remaining = missing.filter { !$0.isPresent(packages: inventory, taps: taps) }
                maintenanceNotice = remaining.isEmpty ? "Brewfile restore finished." :
                    "Homebrew finished, but these items are still missing: " + remaining.map(\.name).joined(separator: ", ")
            }
        } catch is GuidedDecision {
            return
        } catch is CancellationError {
            let message = action == .restore ? "Restore stopped when approval was cancelled. Import the Brewfile again to review the remaining items." : "Administrator approval was cancelled."
            if action.isAppAction { appNotice = "App check cancelled." }
            else if action.area == .packages { packageNotice = message } else { maintenanceNotice = message }
        } catch {
            let failure = Failure(action: activity ?? action, detail: error.localizedDescription)
            if action.isAppAction { appFailure = Failure(action: action, detail: failure.detail) }
            else if action.area == .packages { packageFailure = failure }
            else { maintenanceFailure = failure }
        }
    }

    private struct GuidedDecision: Error {}

    private func deferAction(_ package: BrewPackageID, _ operation: BrewGuidedAction.Operation,
                             _ choice: BrewGuidedAction.Choice, _ detail: String, batch: Bool) throws -> Never {
        guided.removeAll { $0.package == package && $0.operation == operation }
        guided.append(.init(package: package, operation: operation, choice: choice, detail: detail, batch: batch))
        throw GuidedDecision()
    }

    private func changeWithApproval(_ command: BrewCommand, package: BrewPackageID, at location: URL,
                                    batch: Bool = false, confirmedVersion: String? = nil) async throws {
        guard package.kind == .cask else { _ = try await run(command, location); return }
        let op: BrewGuidedAction.Operation = command == .uninstall(package) ? .uninstall :
            command == .upgradePackage(package) ? .update : .install
        let metadata = try await run(.info(package), location)
        let info = BrewCaskWorkflow(metadata: metadata, for: package)
        let installer = BrewInstallerPackage(metadata: metadata, for: package)
        var installedPlan: BrewInstalledCaskPlan?
        if op != .install {
            let json = try await run(.installedPlan(package), location)
            let old = try JSONDecoder().decode(BrewInstalledCaskPlan.self, from: Data(json.utf8))
            installedPlan = old
            if op == .uninstall, old.uninstaller != nil && old.receiptIDs.isEmpty {
                try offerVendor(package, op, info, old: old, batch: batch)
            }
            if old.needsRemoval && confirmedVersion != old.version {
                if !old.receiptIDs.isEmpty, installer != nil || op == .uninstall,
                   let text = try? await run(.reviewReceipts(package, old.version), location),
                   let review = try? JSONDecoder().decode(BrewReceiptSelection.self, from: Data(text.utf8)),
                   !review.bundles.isEmpty {
                    let names = review.bundles.formatted(.list(type: .and))
                    if op == .uninstall {
                        try deferAction(package, op, .remove(old.version, review), "Remove " + names + " and its installer receipts from this Mac.", batch: batch)
                    } else if let installer {
                        try deferAction(package, op, .replace(installer, old.version, review), "Updating requires removing version " + old.version + " (" + names + ") first. macOS will ask for approval.", batch: batch)
                    }
                }
                if installer != nil && (op == .update || !old.receiptIDs.isEmpty) {
                    try offerVendor(package, op, info, old: old, batch: batch)
                }
                if op == .update {
                    try deferAction(package, op, .confirmUpdate(old.version), "Homebrew must remove version " + old.version + " before installing the update.", batch: batch)
                }
            }
        }
        do {
            _ = try await run(command, location)
        } catch {
            let message = error.localizedDescription.lowercased()
            let appdirDenied = message.contains("/applications") &&
                ["permission", "not writable", "operation not permitted", "sudo"].contains(where: message.contains)
            if op == .install, info?.userApp == true, appdirDenied ||
                (BrewInstallerPackage.requiresApproval(error) && !FileManager.default.isWritableFile(atPath: "/Applications")) {
                try deferAction(package, op, .userInstall, "Homebrew couldn’t write to Applications. Install this app just for your account.", batch: batch)
            }
            guard BrewInstallerPackage.requiresApproval(error) || message.contains("sudo:") else { throw error }
            if let installer, op != .uninstall, confirmedVersion == nil {
                if batch { try deferAction(package, op, .approve(installer), "macOS approval is required for this installer.", batch: true) }
                authorizingPackage = package
                defer { authorizingPackage = nil }
                _ = try await run(.authorizedInstaller(installer, upgrading: op == .update), location)
                return
            }
            try offerVendor(package, op, info, old: installedPlan, batch: batch)
        }
        if op != .uninstall, info?.manual == true { try offerVendor(package, op, info, old: nil, batch: batch) }
    }

    private func offerVendor(_ package: BrewPackageID, _ op: BrewGuidedAction.Operation, _ info: BrewCaskWorkflow?,
                             old: BrewInstalledCaskPlan?, batch: Bool) throws -> Never {
        if let info, let path = op == .uninstall ? old?.uninstaller ?? info.graphicalUninstaller : info.manualInstaller {
            try deferAction(package, op, .vendor(op == .uninstall ? old?.version ?? info.version : info.version, path),
                            "Continue in the developer’s graphical " + (op == .uninstall ? "uninstaller." : "installer."), batch: batch)
        }
        try deferAction(package, op, .developer(info?.homepage), "This package requires the developer’s installation or removal instructions.", batch: batch)
    }

    private func upgradeAll(at location: URL) async throws {
        let planned = try await readUpdates(at: location)
        updates = planned
        guard planned.availableCount > 0 else { return }
        guided.removeAll { $0.batch }
        updateReceipt = nil
        didUpgrade = false
        cleanupResult = nil
        catalogNeedsReload = true
        batchBaseline = (planned, try? await BrewVersionInventory(output: run(.versionInventory, location)))
        for (kind, packages) in [(BrewPackageKind.formula, planned.formulae), (.cask, planned.casks)] {
            for item in packages where item.pinned != true {
                guard let id = BrewPackageID(name: item.name, kind: kind) else { continue }
                do { try await changeWithApproval(.upgradePackage(id), package: id, at: location, batch: true) }
                catch is GuidedDecision { continue }
                catch {
                    guided.append(.init(package: id, operation: .update, choice: .retry,
                                        detail: "Homebrew couldn’t finish this update. " + String(error.localizedDescription.prefix(while: { !$0.isNewline }).prefix(240)), batch: true))
                }
            }
        }
        try await refreshBatch(at: location)
    }

    private func refreshBatch(at location: URL) async throws {
        guard let (planned, before) = batchBaseline else { return }
        let after = try? await BrewVersionInventory(output: run(.versionInventory, location))
        var failure: Error?
        do { updates = try await readUpdates(at: location) } catch { updates = nil; failure = error }
        if updates != nil { guided.removeAll { $0.batch && !canUpgrade($0.package) && vendorChecks[$0.package] == nil && !isVendorChoice($0.choice) } }
        let incomplete = updates?.availableCount != 0 || guided.contains(where: \.batch)
        updateReceipt = BrewUpdateReceipt(planned: planned, before: before, after: after,
                                          remaining: updates, interrupted: incomplete)
        didUpgrade = !incomplete
        if let failure { throw failure }
    }

    private func isVendorChoice(_ choice: BrewGuidedAction.Choice) -> Bool {
        if case .vendor = choice { return true }
        return false
    }

    func commandProviders(for query: BrewCommandQuery) async throws -> [BrewPackageID] {
        guard let executable, let catalog else { return [] }
        return try await catalog.commandProviders(in: run(.providers(query), executable))
    }

    private func readApps(at location: URL) async throws -> BrewAppInventory {
        let output = try await run(.appInventory, location)
        let inventory = try BrewAppInventory(output: output)
        if let catalog {
            apps = await Task.detached(priority: .userInitiated) { inventory.apps(in: catalog) }.value
        }
        return inventory
    }

    private func adopt(_ match: BrewAdoption, at location: URL) async throws {
        let inventory = try await readInventory(at: location)
        let alreadyManaged = match.package.isInstalled(in: inventory)
        catalogNeedsReload = true
        var failure: Error?
        if !alreadyManaged {
            do { _ = try await run(.adopt(match), location) }
            catch { failure = error }
        }
        activity = .apps
        didUpgrade = false
        updates = nil
        // Preserve the original denial if a follow-up inventory read also fails.
        if let failure {
            try? await reloadCatalog(at: location)
            if !catalogNeedsReload { _ = try? await readApps(at: location) }
            updates = try? await readUpdates(at: location)
            throw failure
        }
        try await reloadCatalog(at: location)
        updates = try? await readUpdates(at: location)
        let current = try await readApps(at: location)
        guard let catalog, match.package.isInstalled(in: catalog.installed),
              current.managed[match.app.path] == match.package else {
            throw NSError(domain: "Homebrew", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Homebrew didn’t confirm this copy of the app. Refresh Apps to check its status."
            ])
        }
        vendorMessages[match.package] = nil
        vendorChecks[match.package] = nil
        appNotice = alreadyManaged ? "Homebrew already manages \(match.package.name)." :
            "Homebrew now manages \(match.name). Check for updates in Maintenance."
    }

    /// The receipt review replaces the generic uninstall confirmation when available.
    func prepareRemoval(_ p: BrewPackageID) async -> Bool {
        guard p.kind == .cask, activity == nil, let location = executable, locate() == location,
              catalog?.installed.contains(p) == true else { return false }
        activity = .uninstall(p)
        preparingRemoval = p
        defer { activity = nil; preparingRemoval = nil }
        guard let text = try? await run(.installedPlan(p), location),
              let old = try? JSONDecoder().decode(BrewInstalledCaskPlan.self, from: Data(text.utf8)),
              !old.receiptIDs.isEmpty, let data = try? await run(.reviewReceipts(p, old.version), location),
              let review = try? JSONDecoder().decode(BrewReceiptSelection.self, from: Data(data.utf8)),
              !review.bundles.isEmpty else { return false }
        guided.removeAll { $0.package == p && $0.operation == .uninstall }
        guided.append(.init(package: p, operation: .uninstall, choice: .remove(old.version, review),
                            detail: "Remove " + review.bundles.formatted(.list(type: .and)) + " and its installer receipts from this Mac.", batch: false))
        return true
    }

    func skip(_ step: BrewGuidedAction) {
        guard activity == nil else { return }
        guided.removeAll { $0.id == step.id }
    }

    /// Returns feedback for the requesting sheet when there is no installer to present.
    func offerStagedInstaller(_ package: BrewPackageID) async -> String? {
        guard activity == nil else { return "Try again when the current Homebrew operation finishes." }
        guard let location = executable, locate() == location else { return "Homebrew is unavailable." }
        guard !guided.contains(where: { $0.package == package }) else { return nil }
        activity = .packages
        defer { activity = nil }
        guard let json = try? await run(.info(package), location) else {
            return "Couldn’t read the installer details. Try again."
        }
        guard let info = BrewCaskWorkflow(metadata: json, for: package), info.manual, let path = info.manualInstaller else {
            return "This package no longer provides a graphical installer."
        }
        guard let text = try? await run(.installedPlan(package), location),
              let staged = try? JSONDecoder().decode(BrewInstalledCaskPlan.self, from: Data(text.utf8)) else {
            return "Couldn’t verify the installed version. Try again."
        }
        guard staged.version == info.version else { return "Check for updates before reopening this installer." }
        guided.append(.init(package: package, operation: .install, choice: .vendor(info.version, path),
                            detail: "Continue in the developer’s graphical installer.", batch: false))
        return nil
    }

    func continueWith(_ step: BrewGuidedAction) async {
        guard activity == nil, let location = executable, location == locate(),
              guided.contains(where: { $0.id == step.id }) else { return }
        let p = step.package
        let action: Action = switch step.operation {
        case .install: .install(p)
        case .update: .upgradePackage(p)
        case .uninstall: .uninstall(p)
        }
        activity = action
        defer { activity = nil; authorizingPackage = nil }
        packageFailure = nil
        maintenanceFailure = nil
        if action.area == .packages { packageNotice = nil } else { maintenanceNotice = nil }
        noticeArea = action.area
        var completed = false
        var message: String?
        do {
            let inventory = try await readInventory(at: location)
            let installed = p.isInstalled(in: inventory)
            let vendor = isVendorChoice(step.choice)
            if step.operation == .update && !vendor {
                updates = try await readUpdates(at: location)
                guard canUpgrade(p) else { throw ObsoleteDecision() }
            }
            switch step.choice {
            case .userInstall:
                guard !installed else { throw ObsoleteDecision() }
                let json = try await run(.info(p), location)
                guard BrewCaskWorkflow(metadata: json, for: p)?.userApp == true else { throw ObsoleteDecision() }
                _ = try await run(.installForMe(p), location)
            case .approve(let plan):
                authorizingPackage = p
                _ = try await run(.authorizedInstaller(plan, upgrading: true), location)
            case .confirmUpdate(let version):
                try await changeWithApproval(.upgradePackage(p), package: p, at: location,
                                             batch: step.batch, confirmedVersion: version)
            case .replace(let plan, let version, let review):
                authorizingPackage = p
                _ = try await run(.replaceInstaller(plan, previous: version, stamp: review.stamp), location)
            case .remove(let version, let review):
                guard installed else { throw ObsoleteDecision() }
                _ = try await run(.previewUninstall(p), location)
                authorizingPackage = p
                _ = try await run(.removeReceipts(p, version, review.stamp), location)
                do { _ = try await run(.uninstall(p), location) }
                catch {
                    try deferAction(p, .uninstall, .finishUninstall, "The installer payload was removed. Ask Homebrew to finish its remaining uninstall steps.", batch: false)
                }
            case .finishUninstall:
                guard installed else { throw ObsoleteDecision() }
                _ = try await run(.uninstall(p), location)
                vendorMessages[p] = nil
            case .vendor(let version, let path):
                let json = try await run(.info(p), location)
                guard let info = BrewCaskWorkflow(metadata: json, for: p) else { throw ObsoleteDecision() }
                let before = await vendorEvidence(info)
                vendorChecks[p] = (step.operation, info, before)
                vendorInFlight = p
                defer { vendorInFlight = nil }
                do {
                    _ = try await run(.vendor(p, version: version, path: path, uninstall: step.operation == .uninstall), location)
                } catch {
                    vendorChecks[p] = nil
                    guard let site = info.homepage else { throw error }
                    try deferAction(p, step.operation, .developer(site),
                                    "The verified vendor installer could not be opened. Visit the developer for support or a current signed installer.",
                                    batch: step.batch)
                }
                try await checkVendor(p, at: location)
                message = vendorMessages[p]
            case .developer(let url):
                let json = try await run(.info(p), location)
                guard let info = BrewCaskWorkflow(metadata: json, for: p), info.homepage == url else { throw ObsoleteDecision() }
                vendorChecks[p] = (step.operation, info, await vendorEvidence(info))
                if let url {
                    guard NSWorkspace.shared.open(url) else { throw CocoaError(.fileReadUnknown) }
                    message = "Check the installation when you return from the developer’s website."
                    vendorMessages[p] = message
                } else { try await checkVendor(p, at: location); message = vendorMessages[p] }
            case .retry:
                try await changeWithApproval(.upgradePackage(p), package: p, at: location, batch: true)
            }
            completed = true
        } catch is ObsoleteDecision {
            completed = true
            message = "The package changed. Review its current status before continuing."
        } catch is GuidedDecision {
            // The newly prepared decision replaces this one.
        } catch is CancellationError {
            message = "Administrator approval was cancelled."
        } catch {
            let issue = Failure(action: action, detail: error.localizedDescription)
            if action.area == .packages { packageFailure = issue } else { maintenanceFailure = issue }
            if step.batch, let i = guided.firstIndex(where: { $0.id == step.id }) {
                guided[i] = .init(package: p, operation: step.operation, choice: .retry, detail: issue.detail, batch: true)
            }
        }
        if completed { guided.removeAll { $0.id == step.id } }
        catalogNeedsReload = true
        do {
            try await reloadCatalog(at: location)
            if step.batch { try await refreshBatch(at: location) }
            else { updates = try await readUpdates(at: location) }
            if completed && message == nil {
                let installed = catalog.map { p.isInstalled(in: $0.installed) } ?? false
                switch step.operation {
                case .install: message = installed ? "\(p.displayName) is installed." : "Homebrew could not confirm installation."
                case .uninstall: message = installed ? "Homebrew still lists \(p.displayName) as installed." : "\(p.displayName) was uninstalled."
                case .update: message = canUpgrade(p) ? "\(p.displayName) still needs an update." : "\(p.displayName) is up to date."
                }
            }
        } catch {
            let issue = Failure(action: .load, detail: error.localizedDescription)
            if action.area == .packages { packageFailure = packageFailure ?? issue } else { maintenanceFailure = maintenanceFailure ?? issue }
        }
        if let message, message != vendorMessages[p] {
            if action.area == .packages { packageNotice = message } else { maintenanceNotice = message }
        }
    }

    private struct ObsoleteDecision: Error {}

    func needsVendorCheck(_ id: BrewPackageID) -> Bool { vendorChecks[id] != nil }

    var hasVendorChecks: Bool { !vendorChecks.isEmpty }

    func recheckVendorOperations() async {
        guard let location = executable, locate() == location else { return }
        if activity != nil {
            if let p = vendorInFlight { try? await checkVendor(p, at: location) }
            return
        }
        activity = .packages
        defer { activity = nil }
        for p in Array(vendorChecks.keys) {
            do { try await checkVendor(p, at: location) }
            catch { vendorMessages[p] = "Couldn’t verify \(p.displayName). Check again." }
        }
        catalogNeedsReload = true
        try? await reloadCatalog(at: location)
        updates = try? await readUpdates(at: location)
    }

    private func checkVendor(_ p: BrewPackageID, at location: URL) async throws {
        guard let (op, info, before) = vendorChecks[p] else { return }
        let managed = try await p.isInstalled(in: readInventory(at: location))
        let after = await vendorEvidence(info)
        let verified = op == .uninstall ? !before.isEmpty && after.isEmpty :
            !after.isEmpty && (op == .install || after != before)
        if verified {
            if op == .uninstall {
                vendorMessages[p] = "Vendor removal verified."
                if managed {
                    guided.removeAll { $0.package == p && $0.operation == .uninstall }
                    guided.append(.init(package: p, operation: .uninstall, choice: .finishUninstall,
                                        detail: "Homebrew still lists this cask. Finish its remaining uninstall steps.", batch: false))
                }
            } else { vendorMessages[p] = managed ? "Vendor installation verified." : "Installed outside Homebrew." }
            vendorChecks[p] = nil
        } else {
            vendorMessages[p] = managed ? "Homebrew has a package record. The vendor change is still unverified." :
                "The vendor change is still unverified."
        }
    }

    private func keepDependency(_ package: BrewPackageID, at location: URL) async throws {
        let current = try await unusedDependencies(at: location)
        guard current.contains(package) else {
            showDependencyReview(current, changed: true)
            return
        }
        _ = try await run(.keepDependency(package), location)
        // Keeping a formula can also keep dependencies it needs.
        let remaining: [BrewPackageID]
        do { remaining = try await unusedDependencies(at: location) }
        catch { dependencyReview = nil; throw error }
        showDependencyReview(remaining, changed: false)
        maintenanceNotice = remaining.contains(package) ? "Homebrew still lists \(package.name) as unused." :
            "\(package.name) will stay installed."
    }

    private func readInventory(at location: URL) async throws -> Set<BrewPackageID> {
        let formulae = try await run(.installed(.formula), location)
        let casks = try await run(.installed(.cask), location)
        return try BrewCatalog.inventory(formulae: formulae, casks: casks)
    }

    private func reloadCatalog(at location: URL) async throws {
        catalogNeedsReload = true
        let installed = try await readInventory(at: location)
        let formulae = try await run(.available(.formula), location)
        let casks = try await run(.available(.cask), location)
        catalog = try BrewCatalog(formulae: formulae, casks: casks, installed: installed)
        catalogNeedsReload = false
    }

    private func change(_ package: BrewPackageID, installing: Bool, at location: URL) async throws {
        // The user can also change packages in Terminal while this view is open.
        catalogNeedsReload = true
        let installed = try await readInventory(at: location)
        var commandError: Error?
        let needsChange = installing ? !package.isInstalled(in: installed) : installed.contains(package)
        if needsChange {
            do {
                if installing { try await changeWithApproval(.install(package), package: package, at: location) }
                else { try await changeWithApproval(.uninstall(package), package: package, at: location) }
            }
            catch { commandError = error }
        }
        didUpgrade = false
        updates = nil
        do {
            activity = .packages
            try await reloadCatalog(at: location)
            if commandError == nil, let current = catalog {
                let completed = installing ? package.isInstalled(in: current.installed) : !current.installed.contains(package)
                if completed {
                    packageNotice = installing ? "\(package.name) is installed." : "\(package.name) is uninstalled."
                } else {
                    packageNotice = "Homebrew finished, but the installed status of \(package.name) hasn’t changed."
                }
            }
            activity = .load
            updates = try await readUpdates(at: location)
        } catch {
            if commandError == nil { throw error }
        }
        if let commandError {
            activity = installing ? .install(package) : .uninstall(package)
            throw commandError
        }
    }

    private func readUpdates(at location: URL) async throws -> BrewUpdates {
        try await BrewUpdates(output: run(.outdated, location))
    }
}


struct BrewDependencyReview: Identifiable {
    let id: UUID
    let packages: [BrewPackageID]
    let changed: Bool
}

struct BrewRestoreReview: Identifiable {
    let id = UUID()
    let filename: String
    let missing: [BrewfileEntry]
    let present: [BrewfileEntry]

    init(filename: String, entries: [BrewfileEntry], packages: Set<BrewPackageID>, taps: Set<String>) {
        self.filename = filename
        missing = entries.filter { !$0.isPresent(packages: packages, taps: taps) }
        present = entries.filter { $0.isPresent(packages: packages, taps: taps) }
    }
}

extension HomebrewModel {
    private func canUpgrade(_ package: BrewPackageID) -> Bool {
        let list = package.kind == .formula ? updates?.formulae : updates?.casks
        return list?.contains { $0.name == package.name && $0.pinned != true } == true
    }

    func updateAndRecheckAdvisories(_ package: BrewPackageID) async -> String? {
        guard activity == nil, package.kind == .formula, canUpgrade(package),
              advisoryReport?.affected.contains(where: { $0.formula == package.name }) == true else { return nil }
        await perform(.upgradePackage(package))
        let problem = maintenanceFailure.map { $0.title + " " + $0.detail }
        // Even a partial upgrade can change the installed versions.
        await perform(.advisories)
        return problem
    }

    func details(for package: BrewPackageID) async throws -> BrewPackageDetails {
        guard let location = executable else { throw CocoaError(.fileNoSuchFile) }
        return try await BrewPackageDetails(output: run(.info(package), location), for: package)
    }

    func dependents(of package: BrewPackageID) async throws -> [String] {
        guard let location = executable else { throw CocoaError(.fileNoSuchFile) }
        let output = try await run(.dependents(package), location)
        return output.split(whereSeparator: \.isWhitespace).map(String.init).sorted()
    }

    func refreshServices() async {
        guard let location = executable else { return }
        let request = UUID()
        serviceRead = request
        do {
            let list = try await BrewService.list(from: run(.services, location))
            guard serviceRead == request else { return }
            services = list
            serviceError = nil
        } catch {
            guard serviceRead == request else { return }
            services = []
            serviceError = error.localizedDescription
        }
    }

    private func unusedDependencies(at location: URL) async throws -> [BrewPackageID] {
        try await BrewDependencies.unused(in: run(.previewDependencies, location))
    }

    private func showDependencyReview(_ packages: [BrewPackageID], changed: Bool) {
        if packages.isEmpty {
            dependencyReview = nil
            maintenanceNotice = "No unused dependencies."
        } else {
            dependencyReview = BrewDependencyReview(id: dependencyReview?.id ?? UUID(), packages: packages, changed: changed)
        }
    }

    private func tapNames(at location: URL) async throws -> Set<String> {
        Set(try await run(.taps, location).split(whereSeparator: \.isNewline).map(String.init))
    }

    private func installMissing(_ entries: [BrewfileEntry], at location: URL) async throws {
        for (index, entry) in entries.enumerated() {
            restoreProgress = "\(entry.name) (\(index + 1) of \(entries.count))"
            do {
                switch entry {
                case .tap(let tap):
                    if !(try await tapNames(at: location)).contains(tap.name) {
                        _ = try await run(.addTap(tap), location)
                    }
                case .package(let package):
                    if !package.isInstalled(in: try await readInventory(at: location)) {
                        try await changeWithApproval(.install(package), package: package, at: location)
                    }
                }
            } catch is GuidedDecision { continue }
            catch is CancellationError { throw CancellationError() }
            catch {
                throw NSError(domain: "Homebrew", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(entry.name)\n\(error.localizedDescription)"])
            }
        }
    }

    private func reconcileChanges(at location: URL, operation: () async throws -> Void) async throws {
        catalogNeedsReload = true
        updates = nil
        didUpgrade = false
        do { try await operation() }
        catch {
            updates = try? await readUpdates(at: location)
            await refreshServices()
            throw error
        }
        updates = try await readUpdates(at: location)
        await refreshServices()
    }
}
