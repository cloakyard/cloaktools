import Foundation
import Testing
@testable import CloakToolsCore

private func withRenameFiles(_ names: [String], run: ([URL]) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let files = names.map { root.appendingPathComponent($0) }
    for file in files { try Data(file.lastPathComponent.utf8).write(to: file) }
    try run(files)
}

@Test func smartRenameMovesTheReviewedFileWithItsExactSuffixAndBytes() throws {
    try withRenameFiles(["draft.v2.MD", "notes", "logs.TAR.GZ"]) { urls in
        let selection = try SmartRenameFile.capture(urls)
        #expect(selection.map(\.suffix) == [".MD", "", ".TAR.GZ"])
        #expect(selection.map(\.originalStem) == ["draft.v2", "notes", "logs"])
        for (index, file) in selection.enumerated() {
            let stem = "Reviewed \(index)"
            let renamed = try file.rename(to: stem)
            #expect(renamed.lastPathComponent == stem + file.suffix)
            #expect(renamed.deletingLastPathComponent() == file.source.deletingLastPathComponent())
            #expect(try Data(contentsOf: renamed) == Data(file.source.lastPathComponent.utf8))
            #expect(!FileManager.default.fileExists(atPath: file.source.path))
            #expect(throws: SmartRenameError.self) { try file.rename(to: "Again") }
        }
    }
}

@Test func smartRenameRejectsStaleSourcesUnsafeNamesAndOccupiedDestinations() throws {
    try withRenameFiles(["current.txt", "occupied.txt", "extensionless"]) { urls in
        let rows = try SmartRenameFile.capture(urls)
        for name in ["../escape", "sub/file", ".secret", "line\nbreak", "bad:name", ""] {
            #expect(throws: ToolError.self) { try rows[0].rename(to: name) }
        }
        #expect(throws: SmartRenameError.self) { try rows[2].rename(to: "added.txt") }
        #expect(throws: SmartRenameError.self) { try rows[0].rename(to: "occupied") }
        #expect(try Data(contentsOf: urls[1]) == Data("occupied.txt".utf8))
        let link = urls[0].deletingLastPathComponent().appendingPathComponent("broken.txt")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "missing")
        #expect(throws: (any Error).self) { try rows[0].rename(to: "broken") }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "missing")
        try Data("changed since review".utf8).write(to: urls[0])
        #expect(throws: SmartRenameError.self) { try rows[0].rename(to: "New") }
        #expect(try Data(contentsOf: urls[0]) == Data("changed since review".utf8))
    }
}

@Test func smartRenameCaptureEnforcesSelectionAndMenuLimits() throws {
    try withRenameFiles(["one", ".hidden"]) { urls in
        let folder = urls[0].deletingLastPathComponent()
        let link = folder.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: urls[0])
        for invalid in [[], [folder], [urls[0], link], [urls[0], urls[0]], [urls[1]], Array(repeating: urls[0], count: 33)] {
            #expect(throws: SmartRenameError.self) { try SmartRenameFile.capture(invalid) }
        }
        let paths = (1...33).map { folder.appendingPathComponent("item-\($0)") }
        #expect(throws: ToolError.self) { try FinderIntent(url: FinderIntent.smartRename(files: paths).url) }
        #expect(!FinderIntent.reviewActions(for: paths).contains { $0.intent == .smartRename(files: paths) })
    }
}

@Test func smartRenameNumbersConflictingSuggestionsBeforeReview() throws {
    try withRenameFiles(["scan.txt", "scan2.txt", "Receipt.txt"]) { urls in
        let rows = try SmartRenameFile.capture(urls)
        let first = try rows[0].suggestedStem("Receipt", reserving: [])
        let reserved = [rows[0].destinationKey(try rows[0].destination(for: first))]
        #expect(first == "Receipt 2")
        #expect(try rows[1].suggestedStem("Receipt", reserving: Set(reserved)) == "Receipt 3")
        #expect(try rows[2].suggestedStem("Receipt", reserving: []) == "Receipt")
        #expect(try rows[0].rename(to: "Scan").lastPathComponent == "Scan.txt")
        #expect(try Data(contentsOf: urls[0].deletingLastPathComponent().appendingPathComponent("Scan.txt")) == Data("scan.txt".utf8))
    }
}
