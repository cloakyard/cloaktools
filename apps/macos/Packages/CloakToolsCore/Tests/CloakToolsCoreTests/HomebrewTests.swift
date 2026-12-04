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
