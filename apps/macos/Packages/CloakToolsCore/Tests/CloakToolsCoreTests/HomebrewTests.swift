import Foundation
import Testing
@testable import CloakToolsCore

@Test func brewReadsFormulaeCasksAndPinsAndRejectsIncompleteLists() throws {
    let report = try BrewUpdates(output: """
    {"formulae":[{"name":"tool","installed_versions":["1","2"],"current_version":"3","pinned":true}],
     "casks":[{"name":"editor","installed_versions":["4"],"current_version":"5"}]}
    """)
    #expect(report.formulae.first?.installedVersions == ["1", "2"])
    #expect(report.casks.first?.name == "editor")
    #expect(report.availableCount == 1)
    #expect(report.pinnedCount == 1)
    #expect(throws: (any Error).self) { try BrewUpdates(output: #"{"formulae":[]}"#) }
    #expect(throws: (any Error).self) { try BrewUpdates(output: "Unable to read catalog") }
}

@Test func brewExecutesOnlyRequestedMaintenanceAndDrainsBothPipes() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    #expect(Homebrew.executable(in: [folder.path]) == nil)
    let brew = folder.appendingPathComponent("brew")
    try Data("""
    #!/bin/sh
    test "$HOMEBREW_NO_AUTOREMOVE" = 1 && test "$HOMEBREW_NO_ANALYTICS" = 1 && test "$HOMEBREW_NO_AUTO_UPDATE" = 1 || exit 2
    case "$*" in
        'outdated --json=v2') /usr/bin/head -c 131072 /dev/zero >&2; echo '{"formulae":[],"casks":[]}' ;;
        'cleanup --scrub --dry-run') echo preview ;;
        'cleanup --scrub') echo cleaned ;;
        update) echo refreshed ;;
        upgrade) echo 'fixture upgrade failure' >&2; exit 1 ;;
        *) exit 3 ;;
    esac
    """.utf8).write(to: brew)
    #expect(Homebrew.executable(in: [folder.path]) == nil)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: brew.path)
    let executable = try #require(Homebrew.executable(in: [folder.path]))
    let json = try await Homebrew.run(.outdated, at: executable)
    #expect(try BrewUpdates(output: json).availableCount == 0)
    #expect(try await Homebrew.run(.previewCleanup, at: executable) == "preview")
    #expect(try await Homebrew.run(.cleanup, at: executable) == "cleaned")
    #expect(try await Homebrew.run(.update, at: executable) == "refreshed")
    do {
        _ = try await Homebrew.run(.upgrade, at: executable)
        Issue.record("Expected a failed upgrade")
    } catch { #expect(error.localizedDescription == "fixture upgrade failure") }
}

@Test func packageSearchDistinguishesCasksTapsAndInstalledItems() throws {
    let installed = try BrewCatalog.inventory(formulae: "owner/tap/old-tool\nsame", casks: "visual-studio-code")
    let catalog = try BrewCatalog(formulae: "old-tool\nsame-extra\nsame\ninsame\nruby@3.4\nsame", casks: "same", installed: installed)
    #expect(Set(catalog.matching("  ")) == installed)
    let same = catalog.matching(" SAME ")
    #expect(same.map(\.name) == ["same", "same", "same-extra", "insame"])
    #expect(Set(same.prefix(2).map(\.kind)) == [.formula, .cask])
    #expect(catalog.matching("visual studio").map(\.name) == ["visual-studio-code"])
    #expect(catalog.matching("old-tool").map(\.name) == ["owner/tap/old-tool"])
    let short = try #require(BrewPackageID(name: "old-tool", kind: .formula))
    #expect(short.isInstalled(in: installed))
    #expect(catalog.matching("--force").isEmpty)
    for name in ["", "-v", "--force", "../file", "/tmp/input.rb", "bad name", "a\nb", "user/../x", "bad;command"] {
        #expect(BrewPackageID(name: name, kind: .formula) == nil)
    }
    #expect(throws: (any Error).self) { try BrewCatalog.inventory(formulae: "…\npart", casks: "") }
}

@Test func packageTypeFiltersInstalledInventoryAndRankedSearch() throws {
    let installed = try BrewCatalog.inventory(formulae: "same", casks: "owner/tap/legacy")
    let catalog = try BrewCatalog(formulae: "a-same\nsame-extra\nsame", casks: "same", installed: installed)

    #expect(catalog.matching(" ", kind: .formula).map(\.name) == ["same"])
    #expect(catalog.matching("", kind: .cask).map(\.name) == ["owner/tap/legacy"])
    let formulae = catalog.matching("Same", kind: .formula)
    #expect(formulae.map(\.name) == ["same", "same-extra", "a-same"])
    #expect(formulae.allSatisfy { $0.kind == .formula })
    let cask = try #require(BrewPackageID(name: "same", kind: .cask))
    #expect(catalog.matching("same", kind: .cask) == [cask])
    #expect(catalog.matching("legacy", kind: .formula).isEmpty)
}

@Test func officialTapSearchResultUsesTheExactInstalledIdentityForRemoval() throws {
    let installed = try #require(BrewPackageID(name: "example", kind: .cask))
    let catalog = try BrewCatalog(formulae: "", casks: "homebrew/cask/example\ncustom/tap/example", installed: [installed])
    let matches = catalog.matching("example")
    #expect(matches.filter { $0.isInstalled(in: catalog.installed) } == [installed])
    #expect(matches.contains { $0.name == "custom/tap/example" })
}
