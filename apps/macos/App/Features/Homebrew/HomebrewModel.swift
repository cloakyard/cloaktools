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
        case load, check, upgrade, preview, clean, packages
        case install(BrewPackageID), uninstall(BrewPackageID)

        var label: String {
            switch self {
            case .load: "Reading installed packages…"
            case .check: "Refreshing Homebrew and checking for updates…"
            case .upgrade: "Updating packages…"
            case .preview: "Estimating cleanup…"
            case .clean: "Cleaning up…"
            case .packages: "Reading the package catalog…"
            case .install(let package): "Installing \(package.name)…"
            case .uninstall(let package): "Uninstalling \(package.name)…"
            }
        }

        var failure: String {
            switch self {
            case .load: "Couldn’t read the package list."
            case .check: "Couldn’t check for updates."
            case .upgrade: "Homebrew couldn’t finish updating. If a package needs administrator approval, run brew upgrade in Terminal."
            case .packages: "Couldn’t read the package catalog. Try Refresh Catalog again."
            case .install(let package): "Couldn’t install \(package.name)."
            case .uninstall(let package): "Couldn’t uninstall \(package.name)."
            case .preview: "Couldn’t preview cleanup."
            case .clean: "Homebrew couldn’t finish cleanup. Preview again to see what remains."
            }
        }
    }

    private let locate: () -> URL?
    private let run: (BrewCommand, URL) async throws -> String
    private(set) var executable: URL?
    private(set) var hasLoaded = false
    private(set) var activity: Action?
    private(set) var updates: BrewUpdates?
    private(set) var didUpgrade = false
    private(set) var checked: Date?
    private(set) var errorTitle: String?
    private(set) var errorDetail = ""
    private(set) var cleanupResult: String?
    private(set) var catalog: BrewCatalog?
    private(set) var packageNotice: String?
    var review: BrewCleanupReview?

    init(locate: @escaping () -> URL? = Homebrew.executable,
         run: @escaping (BrewCommand, URL) async throws -> String = Homebrew.run) {
        self.locate = locate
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
            catalog = nil
            packageNotice = nil
            didUpgrade = false
            updates = nil
            checked = nil
            cleanupResult = nil
        }
        executable = location
        hasLoaded = true
        errorTitle = nil
        errorDetail = ""
        guard let location else { review = nil; return }
        let action = changed ? .load : action
        if action == .clean && review == nil { return }
        if action == .upgrade && (updates?.availableCount ?? 0) == 0 { return }
        if case .install(let package) = action {
            guard let catalog, catalog.contains(package), !catalog.installed.contains(package) else { return }
        }
        if case .uninstall(let package) = action {
            guard catalog?.installed.contains(package) == true else { return }
        }
        review = nil
        packageNotice = nil
        activity = action
        defer { activity = nil }
        do {
            switch action {
            case .load, .check:
                didUpgrade = false
                updates = nil
                checked = nil
                if action == .check { _ = try await run(.update, location) }
                catalog = nil
                updates = try await readUpdates(at: location)
                if action == .check { checked = Date() }
            case .upgrade:
                catalog = nil
                didUpgrade = false
                cleanupResult = nil
                do { _ = try await run(.upgrade, location) }
                catch {
                    // Some packages can succeed before a later package fails.
                    updates = try? await readUpdates(at: location)
                    throw error
                }
                updates = nil
                activity = .load
                updates = try await readUpdates(at: location)
                didUpgrade = true
            case .packages:
                catalog = try await readCatalog(at: location)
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
            }
        } catch {
            if action == .packages { catalog = nil }
            errorTitle = (activity ?? action).failure
            errorDetail = error.localizedDescription
        }
    }

    private func readInventory(at location: URL) async throws -> Set<BrewPackageID> {
        let formulae = try await run(.installed(.formula), location)
        let casks = try await run(.installed(.cask), location)
        return try BrewCatalog.inventory(formulae: formulae, casks: casks)
    }

    private func readCatalog(at location: URL) async throws -> BrewCatalog {
        let installed = try await readInventory(at: location)
        let formulae = try await run(.available(.formula), location)
        let casks = try await run(.available(.cask), location)
        return try BrewCatalog(formulae: formulae, casks: casks, installed: installed)
    }

    private func change(_ package: BrewPackageID, installing: Bool, at location: URL) async throws {
        // The user can also change packages in Terminal while this view is open.
        let installed = try await readInventory(at: location)
        var commandError: Error?
        let needsChange = installing ? !package.isInstalled(in: installed) : installed.contains(package)
        if needsChange {
            do { _ = try await run(installing ? .install(package) : .uninstall(package), location) }
            catch { commandError = error }
        }
        didUpgrade = false
        updates = nil
        do {
            activity = .packages
            let current = try await readCatalog(at: location)
            catalog = current
            if commandError == nil {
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
            if activity == .packages { catalog = nil }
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
