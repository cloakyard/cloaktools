import CloakToolsCore
import Foundation
import Testing
@testable import CloakTools

@MainActor
struct HomebrewModelTests {
    let location = URL(fileURLWithPath: "/fixture/bin/brew")
    let empty = #"{"formulae":[],"casks":[]}"#
    let pending = #"{"formulae":[{"name":"demo","installed_versions":["1"],"current_version":"2"}],"casks":[]}"#

    @Test func detectsInstallAndRefreshesAfterUpgrade() async {
        var installed: URL?
        var calls: [BrewCommand] = []
        var list = pending
        let model = HomebrewModel(locate: { installed }) { command, _ in
            calls.append(command)
            if command == .upgrade { list = empty }
            if command == .versionInventory {
                let version = list == empty ? "2" : "1"
                return #"{"formulae":[{"full_name":"demo","installed":[{"version":"\#(version)"}]}],"casks":[]}"#
            }
            return command == .outdated ? list : ""
        }
        await model.open()
        #expect(model.hasLoaded && model.executable == nil && calls.isEmpty)
        installed = location
        await model.open()
        await model.perform(.check)
        #expect(model.updates?.availableCount == 1 && model.checked != nil)
        await model.perform(.upgrade)
        await model.perform(.upgrade)
        #expect(model.updates?.availableCount == 0 && model.didUpgrade && model.maintenanceFailure == nil)
        #expect(calls == [.outdated, .update, .outdated, .outdated, .versionInventory, .upgrade, .versionInventory, .outdated])
        #expect(model.updateReceipt?.entries.first?.outcome == .updated && model.updateReceipt?.entries.first?.after == ["2"])
        #expect(WorkbenchTool.matching("brew", developerEnabled: false) == [.homebrew])
    }

    @Test func cleanupRequiresCurrentReviewAndCanBeCancelled() async {
        var calls: [BrewCommand] = []
        var preview = "Would remove: archive\n==> This operation would free approximately 2MB of disk space."
        let model = HomebrewModel(locate: { location }) { command, _ in
            calls.append(command)
            switch command {
            case .outdated: return empty
            case .previewCleanup: return preview
            case .cleanup: return "==> This operation has freed approximately 2MB of disk space."
            default: return ""
            }
        }
        await model.open()
        await model.perform(.clean)
        await model.perform(.preview)
        #expect(model.review?.estimate == "2MB")
        model.review = nil
        await model.perform(.clean)
        #expect(calls == [.outdated, .previewCleanup])
        await model.perform(.preview)
        await model.perform(.clean)
        #expect(model.review == nil && model.cleanupResult == "Freed approximately 2MB.")
        preview = ""
        await model.perform(.preview)
        await model.perform(.clean)
        #expect(model.review == nil && model.cleanupResult == "Nothing to clean up.")
        #expect(calls.filter { $0 == .cleanup }.count == 1)
    }

    @Test func managesSelectedPackageThroughAnIsolatedBrewExecutable() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let brew = folder.appendingPathComponent("brew")
        try Data("""
        #!/bin/sh
        cd "${0%/*}" || exit 1
        case "$*" in
          formulae) echo same ;;
          casks) echo same ;;
          'list --formula --full-name -1') echo same ;;
          'list --cask --full-name -1') if test -f cask; then echo same; fi ;;
          'outdated --json=v2') echo '{"formulae":[],"casks":[]}' ;;
          'install --cask -- same') touch cask; echo install >> actions ;;
          'uninstall --cask -- same') rm cask; echo uninstall >> actions ;;
          'uninstall --formula -- same') echo 'Required by another package' >&2; exit 1 ;;
          *) exit 2 ;;
        esac
        """.utf8).write(to: brew)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: brew.path)
        let model = HomebrewModel(locate: { brew })
        let app = try #require(BrewPackageID(name: "same", kind: .cask))
        let tool = try #require(BrewPackageID(name: "same", kind: .formula))
        await model.open()
        await model.perform(.install(app))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("actions").path))
        await model.perform(.packages)
        #expect(model.catalog?.matching("").count == 1)
        await model.perform(.install(app))
        #expect(model.catalog?.installed == [tool, app] && model.packageFailure == nil)
        await model.perform(.install(app))
        await model.perform(.uninstall(tool))
        #expect(model.packageFailure?.detail.contains("Required by another package") == true)
        #expect(model.catalog?.installed.contains(tool) == true)
        await model.perform(.uninstall(app))
        await model.perform(.uninstall(app))
        #expect(model.catalog?.installed == [tool] && model.packageFailure == nil)
        #expect(try String(contentsOf: folder.appendingPathComponent("actions"), encoding: .utf8) == "install\nuninstall\n")

        // A separate Terminal session installed the same cask after the list was read.
        try Data().write(to: folder.appendingPathComponent("cask"))
        await model.perform(.install(app))
        #expect(model.catalog?.installed.contains(app) == true)
        #expect(try String(contentsOf: folder.appendingPathComponent("actions"), encoding: .utf8) == "install\nuninstall\n")
    }

    @Test func failedCatalogRetainsSnapshotAndRetriesWithoutUpdatingHomebrew() async throws {
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        var calls: [BrewCommand] = []
        var failReload = false
        let model = HomebrewModel(locate: { location }) { command, _ in
            calls.append(command)
            switch command {
            case .outdated: return empty
            case .installed(.formula):
                if failReload {
                    started.continuation.finish()
                    for await _ in release.stream {}
                    throw CocoaError(.fileReadNoPermission)
                }
                return "demo"
            case .available(.formula): return "demo"
            default: return ""
            }
        }
        await model.open()
        await model.perform(.packages)
        failReload = true
        let refresh = Task { await model.perform(.packages) }
        for await _ in started.stream {}
        #expect(model.catalog?.matching("").first?.name == "demo")
        release.continuation.finish()
        await refresh.value
        #expect(model.catalog?.matching("").first?.name == "demo" && model.catalogNeedsReload)
        #expect(model.packageFailure?.action == .packages && model.maintenanceFailure == nil)
        let package = try #require(model.catalog?.installed.first)
        let previous = calls
        await model.perform(.uninstall(package))
        #expect(!model.canChangePackages && calls == previous)
        failReload = false
        await model.perform(.packages)
        #expect(model.canChangePackages && model.packageFailure == nil && !calls.contains(.update))
        await model.perform(.refreshCatalog)
        #expect(calls.filter { $0 == .update }.count == 1)
    }

    @Test func aPackageInstallCanOnlyBeSubmittedOnce() async throws {
        let candidate = try #require(BrewPackageID(name: "example", kind: .cask))
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        var installs = 0
        var installed = false
        let model = HomebrewModel(locate: { location }) { command, _ in
            switch command {
            case .outdated: return empty
            case .available(.cask): return candidate.name
            case .installed(.cask): return installed ? candidate.name : ""
            case .install(candidate):
                installs += 1
                started.continuation.finish()
                for await _ in release.stream {}
                installed = true
                return ""
            default: return ""
            }
        }
        await model.open()
        await model.perform(.packages)
        #expect(model.canInstall(candidate))
        let first = Task { await model.perform(.install(candidate)) }
        for await _ in started.stream {}
        #expect(!model.canInstall(candidate))
        await model.perform(.install(candidate))
        release.continuation.finish()
        await first.value
        await model.perform(.install(candidate))
        #expect(installs == 1 && !model.canInstall(candidate) && model.catalog?.installed == [candidate])
    }

    @Test func excludesOverlappingActionsAndReconcilesPartialUpgrades() async {
        var calls: [BrewCommand] = []
        let gate = AsyncStream<Void>.makeStream()
        let model = HomebrewModel(locate: { location }) { command, _ in
            calls.append(command)
            if command == .upgrade {
                for await _ in gate.stream { break }
                throw CocoaError(.fileWriteNoPermission)
            }
            return calls.contains(.upgrade) ? empty : pending
        }
        await model.open()
        let task = Task { await model.perform(.upgrade) }
        while model.activity == nil { await Task.yield() }
        await model.perform(.preview)
        await model.perform(.upgrade)
        gate.continuation.finish()
        await task.value
        #expect(calls == [.outdated, .outdated, .versionInventory, .upgrade, .versionInventory, .outdated])
        #expect(model.maintenanceFailure != nil && model.updates?.availableCount == 0)
    }
}

extension HomebrewModelTests {
    @Test func installerRequestsApprovalOnlyAfterASudoFailureAndReconcilesCancellation() async throws {
        let candidate = try #require(BrewPackageID(name: "demo", kind: .cask))
        let digest = String(repeating: "a", count: 64)
        let metadata = #"{"casks":[{"token":"demo","version":"1","tap":"homebrew/cask","url":"https://example.org/demo.pkg","sha256":"\#(digest)","depends_on":{},"artifacts":[{"pkg":["demo.pkg"]}]}]}"#
        var failure = "download interrupted", approved = false, installed = false
        var prompts = 0
        let model = HomebrewModel(locate: { location }) { command, _ in
            switch command {
            case .outdated: return empty
            case .available(.cask): return "demo"
            case .installed(.cask): return installed ? "demo" : ""
            case .install(candidate):
                throw NSError(domain: "QA", code: 1, userInfo: [NSLocalizedDescriptionKey: failure])
            case .info(candidate): return metadata
            case .authorizedInstaller(let plan, let upgrading):
                #expect(plan.id == candidate && !upgrading)
                prompts += 1
                guard approved else { throw CancellationError() }
                installed = true
                return ""
            default: return ""
            }
        }
        await model.open()
        await model.perform(.packages)
        await model.perform(.install(candidate))
        #expect(prompts == 0 && model.packageFailure != nil)
        failure = "The pkg artifact requires sudo, but sudo is unavailable or HOMEBREW_NO_SUDO is set."
        await model.perform(.install(candidate))
        #expect(prompts == 1 && model.packageFailure == nil && model.packageNotice?.contains("cancelled") == true)
        #expect(model.canInstall(candidate))
        approved = true
        await model.perform(.install(candidate))
        await model.perform(.install(candidate))
        #expect(prompts == 2 && model.catalog?.installed == [candidate])
    }
}

extension HomebrewModelTests {
    @Test func bulkApprovalOnlyRetriesTheNamedOutdatedInstallerAndKeepsTheReceipt() async throws {
        let named = try #require(BrewPackageID(name: "big-demo", kind: .cask))
        let digest = String(repeating: "a", count: 64)
        var observed: [BrewPackageID] = []
        var upgraded = false
        let model = HomebrewModel(locate: { location }) { command, _ in
            switch command {
            case .outdated:
                let namedRow = upgraded ? "" : #",{"name":"big-demo","installed_versions":["1"],"current_version":"2"}"#
                return #"{"formulae":[],"casks":[{"name":"demo","installed_versions":["1"],"current_version":"2"}\#(namedRow)]}"#
            case .versionInventory:
                let version = upgraded ? "2" : "1"
                return #"{"formulae":[],"casks":[{"full_token":"demo","installed":"1"},{"full_token":"big-demo","installed":"\#(version)"}]}"#
            case .upgrade:
                throw NSError(domain: "QA", code: 1, userInfo: [NSLocalizedDescriptionKey: "Error: big-demo: The pkg artifact requires sudo, but sudo is unavailable."])
            case .info(let id):
                observed.append(id)
                return #"{"casks":[{"token":"\#(id.name)","version":"2","tap":"homebrew/cask","url":"https://example.org/demo.pkg","sha256":"\#(digest)","depends_on":{},"artifacts":[{"pkg":["demo.pkg"]}]}]}"#
            case .authorizedInstaller(let plan, let upgrading):
                #expect(plan.id == named && upgrading)
                upgraded = true
                return ""
            default: return ""
            }
        }
        await model.open()
        await model.perform(.upgrade)
        #expect(observed == [named] && model.maintenanceFailure != nil)
        #expect(model.updateReceipt?.entries.map(\.outcome) == [.updated, .needsAttention])
    }
}
