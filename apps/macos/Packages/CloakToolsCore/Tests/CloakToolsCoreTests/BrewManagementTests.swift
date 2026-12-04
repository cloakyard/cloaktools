import Foundation
import Testing
@testable import CloakToolsCore

@Test func decodesPackageMetadataServiceStatusAndReviewedDependencies() throws {
    let formula = try #require(BrewPackageID(name: "owner/tap/tool", kind: .formula))
    let app = try #require(BrewPackageID(name: "sample", kind: .cask))
    let info = try BrewPackageDetails(output: """
        {"formulae":[{"name":"tool","desc":"A tool","homepage":"https://example.org/tool","versions":{"stable":"2","bottle":true},"installed":[{"version":"1","installed_on_request":false}]}],"casks":[]}
        """, for: formula)
    #expect(info.version == "2" && info.installedVersions == ["1"] && info.onRequest == false)
    #expect(info.homepage?.scheme == "https" && info.summary == "A tool")
    let cask = try BrewPackageDetails(output: """
        {"formulae":[],"casks":[{"token":"sample","version":"latest","homepage":"file:///private/example","installed":null}]}
        """, for: app)
    #expect(cask.version == "latest" && cask.installedVersions.isEmpty && cask.homepage == nil)
    let services = try BrewService.list(from: #"[{"name":"tool","status":"started","user":"me","file":"ignored"}]"#)
    #expect(services.first?.status == "started" && services.first?.package?.kind == .formula)
    #expect(throws: (any Error).self) { try BrewService.list(from: #"[{"name":"--all","status":"started"}]"#) }
    #expect(try BrewDependencies.unused(in: "==> Would autoremove 1 unneeded formula:\nowner/tap/tool") == [formula])
    #expect(try BrewDependencies.unused(in: "").isEmpty)
    #expect(throws: (any Error).self) { try BrewDependencies.unused(in: "==> Would autoremove 2 unneeded formulae:\nonly-one") }
    #expect(throws: (any Error).self) { try BrewDependencies.unused(in: "Unrecognized output!") }
    #expect(BrewCommand.upgradePackage(app).arguments == ["upgrade","--cask","--","sample"])
    #expect(BrewCommand.removeDependencies([formula]).arguments == ["uninstall","--formula","--","owner/tap/tool"])
    #expect(BrewCommand.service(.restart, formula).arguments == ["services","restart","owner/tap/tool"])
}

@Test func previewsLiteralBrewfilesAndRoundTripsExportedPackages() throws {
    let file = try Brewfile(tapDeclarations: #"tap "owner/tap", "https://example.org/repo.git""#,
                            formulae: "one\nowner/tap/tool", casks: "one")
    let imported = try Brewfile("# Packages\r\n" + file.text + "\ncask 'one' # duplicate")
    #expect(imported == file && imported.entries.count == 4)
    let installed = try BrewCatalog.inventory(formulae: "one", casks: "")
    let qualified = try #require(BrewPackageID(name: "homebrew/core/one", kind: .formula))
    #expect(qualified.isInstalled(in: installed))
    #expect(imported.entries.filter { $0.isPresent(packages: installed, taps: ["owner/tap"]) }.map(\.name) == ["owner/tap", "one"])
    for invalid in [#"brew "--help""#, #"brew "one", restart_service: true"#, "system('touch /tmp/ignored')",
                    "if true\nbrew 'one'\nend", #"tap "a/b", "file:///private""#, #"brew "foo' "#] {
        #expect(throws: (any Error).self) { try Brewfile(invalid) }
    }
}
