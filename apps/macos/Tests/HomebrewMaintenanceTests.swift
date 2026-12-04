import CloakToolsCore
import Foundation
import Testing
@testable import CloakTools

@MainActor
struct HomebrewMaintenanceTests {
    private let executable = URL(fileURLWithPath: "/fixture/bin/brew")
    private let empty = #"{"formulae":[],"casks":[]}"#

    @Test func updatesOnlyTheReviewedKindAndSkipsPinnedOrExternallyUpdatedItems() async throws {
        let tool = try #require(BrewPackageID(name: "demo", kind: .formula))
        let app = try #require(BrewPackageID(name: "demo", kind: .cask))
        var report = #"{"formulae":[{"name":"demo","current_version":"2","installed_versions":["1"],"pinned":true}],"casks":[{"name":"demo","current_version":"2","installed_versions":["1"]}]}"#
        var changes: [BrewCommand] = []
        let model = HomebrewModel(locate: { executable }) { command, _ in
            if command == .outdated { return report }
            changes.append(command)
            return ""
        }
        await model.open()
        await model.perform(.upgradePackage(tool))
        await model.perform(.upgradePackage(app))
        report = empty
        await model.perform(.upgradePackage(app))
        #expect(changes == [.upgradePackage(app)])
        #expect(model.updates?.availableCount == 0)
    }

    @Test func rechecksDependenciesAndUninstallsOnlyConfirmedNames() async throws {
        var candidates = "==> Would autoremove 1 unneeded formula:\none"
        var removals: [[String]] = []
        let model = HomebrewModel(locate: { executable }) { command, _ in
            switch command {
            case .outdated: return empty
            case .services: return "[]"
            case .installed: return ""
            case .previewDependencies: return candidates
            case .removeDependencies(let packages): removals.append(packages.map(\.name)); return ""
            default: throw CocoaError(.fileReadUnknown)
            }
        }
        await model.open()
        await model.perform(.removeDependencies)
        await model.perform(.previewDependencies)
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
            case .exportTaps: return #"tap "owner/tap""#
            case .requestedFormulae: return "one\ntwo"
            case .installed(.formula): return installed.sorted().joined(separator: "\n")
            case .installed(.cask): return casks.sorted().joined(separator: "\n")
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
        #expect(model.restoreReview?.present.map(\.name) == ["owner/tap","one"])
        #expect(model.restoreReview?.missing.map(\.name) == ["two","app","external"])
        #expect(changes.isEmpty)
        installed.insert("external")
        await model.perform(.restore)
        #expect(model.errorDetail.contains("app") && changes == ["two","app"])
        fail = false
        await model.perform(.importBrewfile(url))
        #expect(model.restoreReview?.missing.map(\.name) == ["app"])
        await model.perform(.restore)
        #expect(changes == ["two","app","app"] && model.errorTitle == nil)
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
