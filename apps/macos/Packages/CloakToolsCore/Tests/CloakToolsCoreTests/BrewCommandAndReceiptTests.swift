import Foundation
import Testing
@testable import CloakToolsCore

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
