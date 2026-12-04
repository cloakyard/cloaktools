import CloakToolsCore
import Foundation
import Testing
@testable import CloakTools

@MainActor private func waitForRename(_ review: SmartRenameReview) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(8))
    while review.task.busy && clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    try #require(!review.task.busy)
}

@MainActor @Test func smartRenameReviewsSuggestionsAndRetriesOnlyUnfinishedFiles() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let urls = ["one", "two", "three"].map { folder.appendingPathComponent($0).appendingPathExtension("txt") }
    for url in urls { try Data(url.lastPathComponent.utf8).write(to: url) }
    let review = SmartRenameReview(urls) { file, style in "\(style) \(file.originalStem)" }
    try await waitForRename(review)
    review.style = "Reviewed"
    review.rows[2].included = false
    review.generate()
    try await waitForRename(review)
    #expect(review.rows.map(\.stem) == ["Reviewed one", "Reviewed two", "three"])
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3)
    #expect(urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    review.rows[0].stem = "Reviewed two"
    #expect(review.validationError != nil)
    review.apply()
    #expect(!review.task.busy)
    review.rows[0].stem = "Chosen"
    try Data("already here".utf8).write(to: folder.appendingPathComponent("Reviewed two.txt"))
    review.apply()
    try await waitForRename(review)
    #expect(review.renamedCount == 1 && review.rows[1].error != nil)
    #expect(try Data(contentsOf: folder.appendingPathComponent("Chosen.txt")) == Data("one.txt".utf8))
    review.rows[1].stem = "Invoice"
    review.apply()
    try await waitForRename(review)
    #expect(review.renamedCount == 2 && review.changes.isEmpty)
    #expect(try Data(contentsOf: folder.appendingPathComponent("Invoice.txt")) == Data("two.txt".utf8))
    #expect(try Data(contentsOf: folder.appendingPathComponent("Reviewed two.txt")) == Data("already here".utf8))
    #expect(FileManager.default.fileExists(atPath: urls[2].path))
}

@MainActor @Test func cancellingSmartRenameSuggestionsLeavesOriginalNamesAndAllowsRetry() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("Original.txt")
    try Data("fixture".utf8).write(to: file)
    let review = SmartRenameReview([file]) { _, style in
        if style.isEmpty { try await Task.sleep(for: .seconds(20)) }
        return style
    }
    try await waitForRename(review)
    review.generate()
    review.task.cancel()
    try await waitForRename(review)
    #expect(review.changes.isEmpty && review.task.notice != nil)
    review.style = "../invalid"
    review.generate()
    try await waitForRename(review)
    #expect(review.changes.isEmpty && review.rows[0].error != nil)
    review.style = "Corrected"
    review.generate()
    try await waitForRename(review)
    #expect(review.rows[0].stem == "Corrected" && review.rows[0].error == nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Original.txt"])
}
