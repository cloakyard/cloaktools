import CloakToolsCore
import Foundation
import Testing
@testable import CloakTools

@MainActor
struct HomebrewMaintenanceTests {
    private let executable = URL(fileURLWithPath: "/fixture/bin/brew")
    private let empty = #"{"formulae":[],"casks":[]}"#

    @Test func storeCheckIsExplicitAndFailureDoesNotBlockRetry() async {
        var calls = 0
        let store = AppStoreUpdateModel {
            calls += 1
            throw URLError(.notConnectedToInternet)
        }
        #expect(calls == 0 && !store.checking && !store.failed && store.report == nil)
        await store.check()
        #expect(store.failed && !store.checking && store.report == nil)
        await store.check()
        #expect(calls == 2 && !store.checking)
    }

    @Test func appsToolbarOnlyRepeatsAnExplicitStoreCheckInTheStoreFilter() async {
        var checks = 0
        var scans = 0
        let browser = HomebrewBrowserState(appStore: AppStoreUpdateModel {
            checks += 1
            throw URLError(.notConnectedToInternet)
        })
        let model = HomebrewModel(locate: { executable }) { command, _ in
            switch command {
            case .outdated: return empty
            case .services: return "[]"
            case .appInventory:
                scans += 1
                return #"{"managed":{},"matches":[]}"#
            default: return ""
            }
        }
        await model.open()
        browser.appSource = .appStore
        await browser.refreshApps(using: model)
        #expect(scans == 1 && checks == 0)
        await browser.appStore.check()
        #expect(browser.refreshesAppStore && browser.appStore.failed)
        await browser.refreshApps(using: model)
        #expect(scans == 2 && checks == 2)
        browser.appSource = nil
        await browser.refreshApps(using: model)
        #expect(scans == 3 && checks == 2 && !browser.refreshesAppStore)
    }

    @Test func updatesOnlyTheReviewedKindAndSkipsPinnedOrExternallyUpdatedItems() async throws {
        let tool = try #require(BrewPackageID(name: "demo", kind: .formula))
        let app = try #require(BrewPackageID(name: "demo", kind: .cask))
        var report = #"{"formulae":[{"name":"demo","current_version":"2","installed_versions":["1"],"pinned":true}],"casks":[{"name":"demo","current_version":"2","installed_versions":["1"]}]}"#
        var changes: [BrewCommand] = []
        let model = HomebrewModel(locate: { executable }) { command, _ in
            if command == .outdated { return report }
            changes.append(command)
            if case .installedPlan = command { return #"{"version":"1","needsRemoval":false,"receiptIDs":[]}"# }
            return ""
        }
        await model.open()
        await model.perform(.upgradePackage(tool))
        await model.perform(.upgradePackage(app))
        report = empty
        await model.perform(.upgradePackage(app))
        #expect(changes == [.info(app), .installedPlan(app), .upgradePackage(app)])
        #expect(model.updates?.availableCount == 0)
    }

    @Test func rechecksDependenciesAndUninstallsOnlyConfirmedNames() async throws {
        var candidates = "==> Would autoremove 1 unneeded formula:\none"
        var removals: [[String]] = []
        let model = HomebrewModel(locate: { executable }) { command, _ in
            switch command {
            case .outdated: return empty
            case .services: return "[]"
            case .installed, .available: return ""
            case .previewDependencies: return candidates
            case .removeDependencies(let packages): removals.append(packages.map(\.name)); return ""
            default: throw CocoaError(.fileReadUnknown)
            }
        }
        await model.open()
        await model.perform(.removeDependencies)
        await model.perform(.previewDependencies)
        let review = try #require(model.dependencyReview)
        await model.perform(.packages)
        #expect(model.dependencyReview?.id == review.id && removals.isEmpty)
        model.dependencyReview = nil
        await model.perform(.removeDependencies)
        #expect(removals.isEmpty)
        await model.perform(.previewDependencies)
        candidates = "==> Would autoremove 2 unneeded formulae:\none\ntwo"
        await model.perform(.removeDependencies)
        #expect(removals.isEmpty && model.dependencyReview?.changed == true)
        await model.perform(.removeDependencies)
        #expect(removals == [["one","two"]] && model.dependencyReview == nil)
        candidates = ""
        await model.perform(.previewDependencies)
        #expect(model.maintenanceNotice == "No unused dependencies.")
    }

    @Test func exportsPreviewsAndRetriesOnlyMissingSetupItems() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("Brewfile")
        var installed = Set(["one"])
        var casks = Set<String>()
        var changes: [String] = []
        var fail = true
        let model = HomebrewModel(locate: { executable }) { command, _ in
            switch command {
            case .outdated: return empty
            case .services: return "[]"
            case .info: return #"{"casks":[{"token":"app","tap":"homebrew/cask","version":"1","artifacts":[]}]}"#
            case .exportTaps: return #"tap "owner/tap""#
            case .requestedFormulae: return "one\ntwo"
            case .installed(.formula): return installed.sorted().joined(separator: "\n")
            case .installed(.cask): return casks.sorted().joined(separator: "\n")
            case .available: return ""
            case .taps: return "owner/tap"
            case .install(let package):
                changes.append(package.name)
                if package.kind == .cask {
                    if fail { throw CocoaError(.fileWriteNoPermission) }
                    casks.insert(package.name)
                } else { installed.insert(package.name) }
                return ""
            default: throw CocoaError(.fileReadUnknown)
            }
        }
        await model.open()
        await model.perform(.exportBrewfile(url))
        #expect(try String(contentsOf: url, encoding: .utf8).contains("brew \"two\""))
        try (try String(contentsOf: url, encoding: .utf8) + "cask \"app\"\nbrew \"external\"\n").write(to: url, atomically: true, encoding: .utf8)
        await model.perform(.importBrewfile(url))
        let review = try #require(model.restoreReview)
        await model.perform(.packages)
        #expect(model.restoreReview?.id == review.id)
        #expect(model.restoreReview?.present.map(\.name) == ["owner/tap","one"])
        #expect(model.restoreReview?.missing.map(\.name) == ["two","app","external"])
        #expect(changes.isEmpty)
        installed.insert("external")
        await model.perform(.restore)
        #expect(model.maintenanceFailure?.detail.contains("app") == true && changes == ["two","app"])
        fail = false
        await model.perform(.importBrewfile(url))
        #expect(model.restoreReview?.missing.map(\.name) == ["app"])
        await model.perform(.restore)
        #expect(changes == ["two","app","app"] && model.maintenanceFailure == nil)
        await model.perform(.importBrewfile(url))
        #expect(model.restoreReview?.missing.isEmpty == true)
    }

    @Test func managesOnlyListedUserServicesAndRefreshesStatus() async throws {
        let tool = try #require(BrewPackageID(name: "demo", kind: .formula))
        let other = try #require(BrewPackageID(name: "other", kind: .formula))
        var status = "none"
        var changes: [BrewServiceAction] = []
        let model = HomebrewModel(locate: { executable }) { command, _ in
            switch command {
            case .outdated: return empty
            case .services: return #"[{"name":"demo","status":"\#(status)"},{"name":"other","status":"started","user":"different-account"}]"#
            case .service(let action, _):
                changes.append(action)
                status = action == .stop ? "none" : "started"
                return ""
            default: throw CocoaError(.fileReadUnknown)
            }
        }
        await model.open()
        await model.refreshServices()
        await model.perform(.service(.stop, other))
        await model.perform(.service(.start, tool))
        #expect(model.services.first?.status == "started")
        await model.perform(.service(.restart, tool))
        await model.perform(.service(.stop, tool))
        #expect(model.services.first?.status == "none" && changes == [.start,.restart,.stop])
    }
}

extension HomebrewMaintenanceTests {
    @Test func storageIsOnDemandAndASeparateCleanupFailurePreservesSizes() async throws {
        var calls: [BrewCommand] = []
        var estimateFails = false
        let model = HomebrewModel(locate: { executable }) { command, _ in
            calls.append(command)
            switch command {
            case .outdated: return empty
            case .storageSizes: return "==> Formulae sizes:\none 20KB\nTotal 20KB"
            case .previewCleanup:
                if estimateFails { throw CocoaError(.fileReadUnknown) }
                return "This operation would free approximately 5MB of disk space."
            default: throw CocoaError(.fileReadUnknown)
            }
        }
        await model.open()
        #expect(calls == [.outdated])
        await model.perform(.storage)
        #expect(model.storage?.totalBytes == 20_000 && model.cleanupEstimate == 5_000_000)
        estimateFails = true
        await model.perform(.storage)
        #expect(model.storage?.packages.first?.id.name == "one" && model.cleanupEstimate == nil)
        #expect(model.maintenanceFailure == nil && !calls.contains(.cleanup))
    }

    @Test func advisoryCheckIsOnDemandAndRechecksAfterPartialUpgrade() async throws {
        var scans = 0
        var upgrades = 0
        let formula = try #require(BrewPackageID(name: "demo", kind: .formula))
        let pinned = try #require(BrewPackageID(name: "pinned", kind: .formula))
        let updates = #"{"formulae":[{"name":"demo","installed_versions":["1"],"current_version":"2"},{"name":"pinned","installed_versions":["1"],"current_version":"2","pinned":true}],"casks":[]}"#
        let model = HomebrewModel(scanAdvisories: { _ in
            scans += 1
            let findings = scans == 1 ? #"[{"formula":"demo","version":"1","vulnerabilities":[{"id":"A","severity":"HIGH"}]},{"formula":"pinned","version":"1","vulnerabilities":[{"id":"B","severity":"MEDIUM"}]}]"# : "[]"
            return try BrewAdvisoryReport(output: """
                {"complete":true,"checked":2,"findings":\(findings),"skipped_formulae":[],"outdated_without_sbom":[],"unscanned_formulae":{}}
                """, diagnostic: "", status: scans == 1 ? 1 : 0)
        }, locate: { executable }) { command, _ in
            switch command {
            case .outdated: return updates
            case .upgradePackage: upgrades += 1; throw CocoaError(.fileWriteNoPermission)
            default: throw CocoaError(.fileReadUnknown)
            }
        }
        await model.open()
        #expect(scans == 0 && model.advisoryReport == nil)
        await model.perform(.advisories)
        #expect(model.advisoryReport?.affected.count == 2)
        #expect(await model.updateAndRecheckAdvisories(pinned) == nil)
        #expect(upgrades == 0 && scans == 1)
        #expect(await model.updateAndRecheckAdvisories(formula) != nil)
        #expect(upgrades == 1 && scans == 2 && model.advisoryReport?.affected.isEmpty == true)
    }
}

extension HomebrewMaintenanceTests {
    @Test func keepingAnUnusedFormulaRefreshesItsWholeReviewBeforeRemoval() async throws {
        let tool = try #require(BrewPackageID(name: "tool", kind: .formula))
        let others = try #require(BrewPackageID(name: "other", kind: .formula))
        var candidates = "tool\nlib\nother"
        var changed: [BrewCommand] = []
        let model = HomebrewModel(locate: { executable }) { command, _ in
            switch command {
            case .outdated: return empty
            case .previewDependencies: return candidates
            case .keepDependency(tool): changed.append(command); candidates = "other"; return ""
            case .removeDependencies: changed.append(command); candidates = ""; return ""
            case .installed, .available: return ""
            case .services: return "[]"
            default: throw CocoaError(.fileReadUnknown)
            }
        }
        await model.open()
        await model.perform(.keepDependency(tool))
        #expect(changed.isEmpty)
        await model.perform(.previewDependencies)
        let review = try #require(model.dependencyReview)
        await model.perform(.keepDependency(tool))
        #expect(model.dependencyReview?.id == review.id && model.dependencyReview?.packages == [others])
        await model.perform(.keepDependency(tool))
        await model.perform(.removeDependencies)
        #expect(changed == [.keepDependency(tool), .removeDependencies([others])])
    }

    @Test func externalChangePreventsKeepingAStaleCandidate() async throws {
        var candidates = "tool"
        var writes = 0
        let model = HomebrewModel(locate: { executable }) { command, _ in
            switch command {
            case .outdated: return empty
            case .previewDependencies: return candidates
            case .keepDependency: writes += 1; return ""
            default: throw CocoaError(.fileReadUnknown)
            }
        }
        await model.open()
        await model.perform(.previewDependencies)
        let tool = try #require(model.dependencyReview?.packages.first)
        candidates = ""
        await model.perform(.keepDependency(tool))
        #expect(writes == 0 && model.dependencyReview == nil)
    }
}
