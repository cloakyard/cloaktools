import CloakToolsCore
import Foundation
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
            case .packages, .refreshCatalog, .install, .uninstall: .packages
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
            case .packages: "Reading the package catalog…"
            case .refreshCatalog: "Refreshing the Homebrew catalog…"
            case .install(let package): "Installing \(package.name)…"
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
            case .packages: "Couldn’t read the package catalog."
            case .refreshCatalog: "Couldn’t refresh the Homebrew catalog."
            case .install(let package): "Couldn’t install \(package.name)."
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
        var guidance: String? {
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
                return "This package needs additional administrator steps. Use Homebrew in Terminal to finish."
            }
            return nil
        }
    }

    private let locate: () -> URL?
    private let scanAdvisories: (URL) async throws -> BrewAdvisoryReport
    private let run: (BrewCommand, URL) async throws -> String
    private(set) var executable: URL?
    private(set) var hasLoaded = false
    private(set) var activity: Action?
    private(set) var updates: BrewUpdates?
    private(set) var authorizingPackage: BrewPackageID?
    var activityLabel: String? {
        authorizingPackage.map { "Installing \($0.name) with macOS…" } ?? activity?.label
    }
    private(set) var updateReceipt: BrewUpdateReceipt?
    private(set) var didUpgrade = false
    private(set) var checked: Date?
    private(set) var maintenanceFailure: Failure?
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
         locate: @escaping () -> URL? = Homebrew.executable,
         run: @escaping (BrewCommand, URL) async throws -> String = Homebrew.run) {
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
        if case .uninstall(let package) = action {
            guard canChangePackages, catalog?.installed.contains(package) == true else { return }
        }
        switch action {
        case .preview, .clean: review = nil
        case .previewDependencies, .removeDependencies: dependencyReview = nil
        case .importBrewfile, .restore: restoreReview = nil
        default: break
        }
        if action.area == .packages {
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
        } catch is CancellationError {
            let message = action == .restore ? "Restore stopped when approval was cancelled. Import the Brewfile again to review the remaining items." : "Administrator approval was cancelled."
            if action.area == .packages { packageNotice = message } else { maintenanceNotice = message }
        } catch {
            let failure = Failure(action: activity ?? action, detail: error.localizedDescription)
            if action.area == .packages { packageFailure = failure }
            else { maintenanceFailure = failure }
        }
    }

    private func approvedInstaller(for package: BrewPackageID, at location: URL) async throws -> BrewInstallerPackage? {
        guard package.kind == .cask else { return nil }
        return try await BrewInstallerPackage(metadata: run(.info(package), location), for: package)
    }

    private func installWithMacOS(_ installer: BrewInstallerPackage, upgrading: Bool, at location: URL) async throws {
        authorizingPackage = installer.id
        defer { authorizingPackage = nil }
        _ = try await run(.authorizedInstaller(installer, upgrading: upgrading), location)
    }

    private func changeWithApproval(_ command: BrewCommand, package: BrewPackageID, at location: URL) async throws {
        do { _ = try await run(command, location) }
        catch {
            guard package.kind == .cask, BrewInstallerPackage.requiresApproval(error) else { throw error }
            guard let installer = try await approvedInstaller(for: package, at: location) else {
                let message = "This cask requires administrator steps beyond the supported macOS installer.\n" + error.localizedDescription
                throw NSError(domain: "Homebrew", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
            }
            try await installWithMacOS(installer, upgrading: command == .upgradePackage(package), at: location)
        }
    }

    private func upgradeAll(at location: URL) async throws {
        let planned = try await readUpdates(at: location)
        updates = planned
        guard planned.availableCount > 0 else { return }
        updateReceipt = nil
        didUpgrade = false
        cleanupResult = nil
        catalogNeedsReload = true
        let before = try? await BrewVersionInventory(output: run(.versionInventory, location))
        var commandError: Error?
        do { _ = try await run(.upgrade, location) }
        catch {
            commandError = error
            // Only retry named, still-outdated casks from this batch. Each eligible
            // installer gets its own macOS prompt; never elevate the bulk command.
            if BrewInstallerPackage.requiresApproval(error), let outstanding = try? await readUpdates(at: location) {
                let plannedCasks = Set(planned.casks.filter { $0.pinned != true }.map(\.name))
                let reported = BrewInstallerPackage.reportedInstallerTokens(in: error)
                var retried = false
                do {
                    for cask in outstanding.casks where cask.pinned != true && plannedCasks.contains(cask.name) {
                        guard let id = BrewPackageID(name: cask.name, kind: .cask), reported.contains(id.displayName),
                              let installer = try await approvedInstaller(for: id, at: location) else { continue }
                        try await installWithMacOS(installer, upgrading: true, at: location)
                        retried = true
                    }
                    if retried, try await readUpdates(at: location).availableCount == 0 { commandError = nil }
                } catch { commandError = error }
            }
        }
        let after = try? await BrewVersionInventory(output: run(.versionInventory, location))
        var readError: Error?
        do { updates = try await readUpdates(at: location) }
        catch { updates = nil; readError = error }
        updateReceipt = BrewUpdateReceipt(planned: planned, before: before, after: after,
                                          remaining: updates, interrupted: commandError != nil)
        if let commandError { throw commandError }
        if let readError { activity = .load; throw readError }
        didUpgrade = updates?.availableCount == 0
    }

    func commandProviders(for query: BrewCommandQuery) async throws -> [BrewPackageID] {
        guard let executable, let catalog else { return [] }
        return try await catalog.commandProviders(in: run(.providers(query), executable))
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
                else { _ = try await run(.uninstall(package), location) }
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
            } catch is CancellationError { throw CancellationError() }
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
