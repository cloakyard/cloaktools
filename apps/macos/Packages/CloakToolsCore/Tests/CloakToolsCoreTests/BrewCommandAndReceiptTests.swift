import Foundation
import Testing
@testable import CloakToolsCore

@Test func adoptionOnlyPassesTheReviewedCaskScopeAndStampToHomebrew() throws {
    let stamp = String(repeating: "a", count: 64)
    let json = #"{"managed":{},"matches":[{"filename":"Example.app","scope":"personal","token":"example","installed":"1","version":"1,2","summary":"Editor","helpers":false,"stamp":"\#(stamp)"}]}"#
    let item = try #require(BrewAppInventory(output: json).matches.first)
    #expect(item.app.deletingLastPathComponent().lastPathComponent == "Applications")
    #expect(item.name == "Example" && item.package.kind == .cask)
    let command = BrewCommand.adopt(item)
    #expect(command.isInstall && command.usesCaskRunner && !command.requestsAdministrator)
    #expect(command.arguments[2].hasSuffix("/BrewAdoption.rb"))
    #expect(command.arguments.suffix(4) == ["adopt", "example", "personal", stamp])
    for (from, to) in [("Example.app", "../Other.app"), ("personal", "custom"), ("example", "other/tap/token"), (stamp, "bad")] {
        #expect(throws: (any Error).self) { try BrewAppInventory(output: json.replacingOccurrences(of: from, with: to)) }
    }
}

@Test func commandLookupsAcceptOneExecutableAndKeepExactCatalogIdentities() throws {
    for input in ["rg", "zsh: command not found: rg", "bash: rg: command not found", "fish: Unknown command: rg"] {
        let command = try #require(BrewCommandQuery(input))
        #expect(command.name == "rg" && command.isDiagnostic == (input != "rg"))
        #expect(BrewCommand.providers(command).arguments == ["which-formula", "rg"])
    }
    for input in ["--help", "-v", " echo hi ", "rg;ls", "/usr/bin/rg", "ls\nwhoami", "$(rg)", "zsh: command not found: ", "🍺", String(repeating: "a", count: 129)] {
        #expect(BrewCommandQuery(input) == nil)
    }
    let id = try #require(BrewPackageID(name: "ripgrep", kind: .formula))
    let catalog = try BrewCatalog(formulae: "ripgrep\nowner/tools/extra", casks: "ripgrep", installed: [])
    #expect(try catalog.commandProviders(in: "homebrew/core/ripgrep\nripgrep\nextra") == [id])
    #expect(throws: (any Error).self) { try catalog.commandProviders(in: "invalid arguments here") }
    #expect(BrewCommand.keepDependency(id).arguments == ["tab", "--installed-on-request", "--formula", "--", "ripgrep"])
}

@Test func commandLookupDistinguishesNoMatchFromACommandFailure() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let brew = dir.appendingPathComponent("brew")
    try Data("""
    #!/bin/sh
    case "$*" in
      'which-formula rg') echo ripgrep ;;
      'which-formula missing') exit 1 ;;
      *) echo 'index unavailable' >&2; exit 1 ;;
    esac
    """.utf8).write(to: brew)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: brew.path)
    let rg = try #require(BrewCommandQuery("rg"))
    let missing = try #require(BrewCommandQuery("missing"))
    let broken = try #require(BrewCommandQuery("broken"))
    #expect(try await Homebrew.run(.providers(rg), at: brew) == "ripgrep")
    #expect(try await Homebrew.run(.providers(missing), at: brew).isEmpty)
    await #expect(throws: (any Error).self) { try await Homebrew.run(.providers(broken), at: brew) }
}

@Test func receiptUsesObservedVersionsAndSeparatesFormulaeFromCasks() throws {
    let planned = try BrewUpdates(output: #"{"formulae":[{"name":"demo","installed_versions":["1"],"current_version":"2"},{"name":"pinned","installed_versions":["1"],"current_version":"2","pinned":true}],"casks":[{"name":"demo","installed_versions":["1"],"current_version":"2"}]}"#)
    let before = try BrewVersionInventory(output: #"{"formulae":[{"full_name":"owner/tools/demo","installed":[{"version":"1"}]},{"full_name":"pinned","installed":[{"version":"1"}]}],"casks":[{"full_token":"demo","installed":"1"}]}"#)
    let after = try BrewVersionInventory(output: #"{"formulae":[{"full_name":"owner/tools/demo","installed":[{"version":"2_1"},{"version":"1"}]},{"full_name":"pinned","installed":[{"version":"1"}]},{"full_name":"extra","installed":[{"version":"3"}]}],"casks":[{"full_token":"demo","installed":"1"}]}"#)
    let pending = try BrewUpdates(output: #"{"formulae":[],"casks":[{"name":"demo","installed_versions":["1"],"current_version":"2"}]}"#)
    let receipt = BrewUpdateReceipt(planned: planned, before: before, after: after, remaining: pending, interrupted: true)
    #expect(receipt.entries.map(\.outcome) == [.needsAttention, .installed, .updated])
    #expect(receipt.entries.last?.before == ["1"] && receipt.entries.last?.after == ["1","2_1"])
    let unavailable = BrewUpdateReceipt(planned: planned, before: nil, after: nil, remaining: nil, interrupted: false)
    #expect(unavailable.entries.count == 2 && unavailable.entries.allSatisfy { $0.outcome == .unverified && $0.after == nil })
}

@Test func nativeInstallerRequiresTheReviewedOfficialFlatPackage() throws {
    let id = try #require(BrewPackageID(name: "demo", kind: .cask))
    let digest = String(repeating: "a", count: 64)
    let metadata = #"{"casks":[{"token":"demo","version":"1.2","tap":"homebrew/cask","url":"https://example.org/demo.pkg","sha256":"\#(digest)","depends_on":{"macos":{}},"artifacts":[{"pkg":["demo.pkg"]},{"uninstall":[{"pkgutil":"org.example.demo"}]}]}]}"#
    let plan = try #require(BrewInstallerPackage(metadata: metadata, for: id))
    let arguments = BrewCommand.authorizedInstaller(plan, upgrading: false).arguments
    #expect(arguments.prefix(2) == ["ruby","--"] && arguments.suffix(4) == ["install","demo","1.2",digest])
    #expect(FileManager.default.fileExists(atPath: arguments[2]))
    for (old, new) in [("homebrew/cask","other/tap"), ("https://","http://"), ("demo.pkg","demo.dmg"),
                       (digest,"no_check"), (#""macos":{}"#, #""cask":["other"]"#),
                       (#""pkg":["demo.pkg"]"#, #""pkg":["demo.pkg",{"choices":[]}] "#),
                       (#""pkg":["demo.pkg"]"#, #""installer":{"script":"install.sh"}"#)] {
        #expect(BrewInstallerPackage(metadata: metadata.replacingOccurrences(of: old, with: new), for: id) == nil)
    }
    let foreign = try #require(BrewPackageID(name: "other/tap/demo", kind: .cask))
    #expect(BrewInstallerPackage(metadata: metadata, for: foreign) == nil)
}

@Test func guidedCaskActionsUseDeclaredArtifactsAndTypedArguments() throws {
    let p = try #require(BrewPackageID(name: "example", kind: .cask))
    func json(_ artifacts: String, _ version: String = "1") -> String {
        #"{"casks":[{"token":"example","tap":"homebrew/cask","version":"\#(version)","url":"https://example.org/Example.zip","sha256":"\#(String(repeating: "a", count: 64))","depends_on":{},"artifacts":\#(artifacts)}]}"#
    }
    let simple = try #require(BrewCaskWorkflow(metadata: json(#"[{"app":["Example.app"],"target":"/Applications/Example.app"},{"zap":[]}]"#), for: p))
    #expect(simple.userApp)
    #expect(BrewCaskWorkflow(metadata: json(#"[{"app":["Example.app"]},{"binary":["something"]}]"#), for: p)?.userApp == false)
    let path = "/Applications/Example/Example Uninstaller.app"
    let manual = json(#"[{"installer":[{"manual":"Setup.app"}]},{"uninstall":[{"script":{"executable":"\#(path)/Contents/MacOS/start"},"pkgutil":"org.example.app"}]}]"#)
    let workflow = try #require(BrewCaskWorkflow(metadata: manual, for: p))
    #expect(workflow.manualInstaller == "Setup.app" && workflow.graphicalUninstaller == path && workflow.receiptIDs == ["org.example.app"])
    #expect(BrewCaskWorkflow(metadata: manual.replacingOccurrences(of: "Example Uninstaller", with: "Example Installer"), for: p)?.graphicalUninstaller == nil)
    #expect(BrewCaskWorkflow(metadata: manual.replacingOccurrences(of: "Setup.app", with: "../Setup.app"), for: p)?.manualInstaller == nil)
    let enclosed = json(#"[{"pkg":["Nested/Example.pkg"]}]"#)
    #expect(BrewInstallerPackage(metadata: enclosed, for: p) != nil)
    #expect(BrewInstallerPackage(metadata: enclosed.replacingOccurrences(of: ".zip", with: ".dmg"), for: p) != nil)
    #expect(BrewInstallerPackage(metadata: enclosed.replacingOccurrences(of: "Nested/", with: "../"), for: p) == nil)
    #expect(BrewCommand.installForMe(p).arguments == ["install", "--cask", "--appdir=" + FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path, "--", "example"])
}

@Test func appsDistinguishCatalogMatchesFromExactHomebrewOwnership() throws {
    let stamp = String(repeating: "c", count: 64)
    let json = #"{"managed":{"/Applications/Editor.app":"editor@beta"},"matches":[{"filename":"Editor.app","scope":"personal","token":"edit-tool","installed":"1","version":"1","summary":"Edit","helpers":false,"stamp":"\#(stamp)"}]}"#
    let inventory = try BrewAppInventory(output: json)
    let personal = try #require(inventory.matches.first?.app)
    let shared = URL(fileURLWithPath: "/Applications/Editor.app", isDirectory: true)
    let owned = inventory.classify(shared, version: "1", system: false, store: false, choices: inventory.matches)
    #expect(owned.source == .homebrew && owned.choices.isEmpty)
    #expect(owned.matches("@beta", source: .homebrew))
    let match = inventory.classify(personal, version: "1", system: false, store: false, choices: inventory.matches)
    #expect(match.source == .adoptable && match.matches("EDIT-tool", source: .adoptable))
    #expect(!match.matches("editor", source: .homebrew))
    let store = inventory.classify(personal, version: "1", system: false, store: true, choices: inventory.matches)
    #expect(store.source == .appStore && store.choices.isEmpty)
    let system = inventory.classify(personal, version: "1", system: true, store: false, choices: inventory.matches)
    #expect(system.source == .system && system.choices.isEmpty)
    let other = inventory.classify(personal, version: "1", system: false, store: false, choices: [])
    #expect(other.source == .other && other.matches("", source: nil))
}

@Test func appScanFindsNestedAppsButSkipsEmbeddedHelpersAndLinks() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    let editor = root.appendingPathComponent("Utilities/Editor.app", isDirectory: true)
    let helper = editor.appendingPathComponent("Contents/Helpers/Helper.app", isDirectory: true)
    for url in [editor, helper] {
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundlePackageType": "APPL", "CFBundleVersion": "42"],
                                           format: .binary, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
    }
    try fm.createSymbolicLink(at: root.appendingPathComponent("Duplicate.app"), withDestinationURL: editor)
    let inventory = try BrewAppInventory(output: #"{"managed":{},"matches":[]}"#)
    let catalog = try BrewCatalog(formulae: "", casks: "", installed: [])
    let apps = inventory.apps(in: catalog, roots: [root], system: root)
    #expect(apps.map(\.name) == ["Editor"])
    #expect(apps.first?.source == .system && apps.first?.version == "42")
}
