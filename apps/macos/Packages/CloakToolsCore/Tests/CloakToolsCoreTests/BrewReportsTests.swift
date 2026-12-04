import Foundation
import Testing
@testable import CloakToolsCore

@Test func brewStorageRanksBothKindsWithRoundedHomebrewTotals() throws {
    let report = try BrewStorageReport(output: """
        ==> Formulae sizes:
        owner/tools/demo 900KB
        small            200B
        Total            900.2KB
        ==> Casks sizes:
        demo    1.1GB
        Total   1.1GB
        """)
    #expect(BrewCommand.storageSizes.arguments == ["info", "--sizes"])
    #expect(report.totalBytes == 1_100_900_200)
    #expect(report.packages.map(\.id.name) == ["demo", "owner/tools/demo", "small"])
    #expect(report.packages.first?.id.kind == .cask)
    #expect(try BrewStorageReport(output: "").packages.isEmpty)
    for invalid in ["unavailable", "Formulae sizes:\ndemo 2MB", "Casks sizes:\nfoo NaNGB\nTotal 0B"] {
        #expect(throws: (any Error).self) { try BrewStorageReport(output: invalid) }
    }
}

@Test func brewAdvisoriesPreserveCoverageAndOnlyPresentOpenFindings() throws {
    let report = try BrewAdvisoryReport(output: """
        {"checked":3,"complete":false,"skipped_formulae":["legacy"],"outdated_without_sbom":["demo"],
         "unscanned_formulae":{"external":"untrusted_tap"},"findings":[
         {"formula":"patched","version":"1","vulnerabilities":[],"patched":[{"id":"example"}]},
         {"formula":"demo","version":"1","vulnerabilities":[{"id":"B","severity":"UNKNOWN"},{"id":"A","severity":"HIGH"}]}]}
        """, diagnostic: "coverage note", status: 1)
    #expect(report.affected.map(\.formula) == ["demo"])
    #expect(report.affected.first?.advisories.map(\.id) == ["A", "B"])
    #expect(!report.hasCompleteCoverage && report.diagnostic == "coverage note")
    #expect(report.skippedFormulae == ["legacy"] && report.outdatedWithoutSbom == ["demo"])
    #expect(report.unscannedFormulae == ["external":"untrusted_tap"])
    let empty = #"{"checked":1,"complete":true,"skipped_formulae":[],"outdated_without_sbom":[],"unscanned_formulae":{},"findings":[]}"#
    #expect(try BrewAdvisoryReport(output: empty, diagnostic: "", status: 0).hasCompleteCoverage)
    #expect(throws: (any Error).self) { try BrewAdvisoryReport(output: empty, diagnostic: "failure", status: 1) }
    #expect(throws: (any Error).self) { try BrewAdvisoryReport(output: "{}", diagnostic: "", status: 0) }
    do {
        _ = try BrewAdvisoryReport(output: "", diagnostic: "Error: Unknown command: brew vulns", status: 1)
        Issue.record("Expected unsupported Homebrew error")
    } catch { #expect(error.localizedDescription.contains("Update Homebrew")) }
}

@Test func advisoryProcessAcceptsNonzeroCoverageAndKeepsStandardError() async throws {
    let brew = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: brew) }
    try """
        #!/bin/sh
        test "$*" = 'vulns --json' || exit 9
        echo '{"checked":0,"complete":false,"skipped_formulae":["demo"],"outdated_without_sbom":[],"unscanned_formulae":{},"findings":[]}'
        echo 'test warning' >&2
        exit 1
        """.write(to: brew, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: brew.path)
    let report = try await Homebrew.checkAdvisories(at: brew)
    #expect(report.checked == 0 && !report.hasCompleteCoverage)
    #expect(report.diagnostic == "test warning")
}
