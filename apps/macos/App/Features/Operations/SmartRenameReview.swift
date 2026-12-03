import CloakToolsCore
import SwiftUI

@MainActor @Observable
final class SmartRenameReview {
    struct Row: Identifiable, Sendable {
        let file: SmartRenameFile
        var stem: String
        var included = true
        var renamed: URL?
        var error: String?
        var id: URL { file.source }
        var pending: Bool { included && renamed == nil }
        var changed: Bool { pending && stem != file.originalStem }
    }

    let task = FolderTask()
    var rows: [Row] = []
    var style = ""
    var currentFile: String?
    var attemptedSuggestions = false
    private let suggest: @Sendable (SmartRenameFile, String) async throws -> String

    init(_ files: [URL], suggest: @escaping @Sendable (SmartRenameFile, String) async throws -> String = SmartRenameSuggestions.suggest) {
        self.suggest = suggest
        task.run("Reading selection…", work: { try SmartRenameFile.capture(files) }) { files in
            self.rows = files.map { Row(file: $0, stem: $0.originalStem) }
        }
    }

    var changes: [Row] { rows.filter(\.changed) }
    var renamedCount: Int { rows.filter { $0.renamed != nil }.count }

    var validationError: String? {
        var targets = Set<String>()
        for row in changes {
            do {
                let url = try row.file.destination(for: row.stem)
                guard targets.insert(row.file.destinationKey(url)).inserted else { return "Two files have the same proposed name in one folder." }
            } catch { return "“\(row.file.source.lastPathComponent)” — \(error.localizedDescription)" }
        }
        return nil
    }

    func generate() {
        guard !task.busy else { return }
        let pending = rows.filter(\.pending)
        guard !pending.isEmpty else { return }
        let style = style, suggest = suggest
        attemptedSuggestions = true
        task.run("Suggesting names…", work: {
            var reserved = Set<String>()
            for (index, row) in pending.enumerated() {
                try Task.checkCancellation()
                await self.updateProgress(index, of: pending.count, file: row.id)
                do {
                    let proposed = try await suggest(row.file, style)
                    try Task.checkCancellation()
                    let stem = try row.file.suggestedStem(proposed, reserving: reserved)
                    reserved.insert(row.file.destinationKey(try row.file.destination(for: stem)))
                    await self.record(row.id, stem: stem)
                } catch {
                    try Task.checkCancellation()
                    await self.record(row.id, error: error.localizedDescription)
                }
            }
        }, success: { }, finished: { self.currentFile = nil })
    }

    func apply() {
        let changes = changes
        guard !task.busy, !changes.isEmpty, validationError == nil else { return }
        task.run("Renaming files…", work: {
            for (index, row) in changes.enumerated() {
                try Task.checkCancellation()
                await self.updateProgress(index, of: changes.count, file: row.id)
                do {
                    let result = try row.file.rename(to: row.stem)
                    // Publish each completed move even if Cancel arrives at the same time.
                    await self.record(row.id, renamed: result)
                } catch {
                    try Task.checkCancellation()
                    await self.record(row.id, error: error.localizedDescription)
                }
            }
        }, success: { }, finished: { self.currentFile = nil })
    }

    private func updateProgress(_ index: Int, of count: Int, file: URL) {
        currentFile = "\(index + 1) of \(count) · \(file.lastPathComponent)"
    }

    private func record(_ id: URL, stem: String? = nil, renamed: URL? = nil, error: String? = nil) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        if let stem { rows[index].stem = stem }
        if let renamed { rows[index].renamed = renamed }
        rows[index].error = error
    }
}
