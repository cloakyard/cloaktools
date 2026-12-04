import CloakToolsCore
import Foundation
import Observation

struct BrewCleanupReview: Identifiable {
    let id = UUID()
    let output: String

    var estimate: String? {
        Self.space(in: output, after: "This operation would free approximately ")
    }

    static func space(in output: String, after prefix: String) -> String? {
        guard let line = output.components(separatedBy: .newlines).last(where: { $0.contains(prefix) }),
              let start = line.range(of: prefix)?.upperBound,
              let end = line.range(of: " of disk space", range: start..<line.endIndex)?.lowerBound else { return nil }
        return String(line[start..<end])
    }
}

@MainActor @Observable
final class HomebrewModel {
    enum Action: String {
        case load = "Reading installed packages…"
        case check = "Refreshing Homebrew and checking for updates…"
        case upgrade = "Updating packages…"
        case preview = "Estimating cleanup…"
        case clean = "Cleaning up…"

        var failure: String {
            switch self {
            case .load: "Couldn’t read the package list."
            case .check: "Couldn’t check for updates."
            case .upgrade: "Homebrew couldn’t finish updating. If a package needs administrator approval, run brew upgrade in Terminal."
            case .preview: "Couldn’t preview cleanup."
            case .clean: "Homebrew couldn’t finish cleanup. Preview again to see what remains."
            }
        }
    }

    private let locate: () -> URL?
    private let run: (BrewCommand, URL) async throws -> String
    private(set) var executable: URL?
    private(set) var hasLoaded = false
    private(set) var activity: Action?
    private(set) var updates: BrewUpdates?
    private(set) var didUpgrade = false
    private(set) var checked: Date?
    private(set) var errorTitle: String?
    private(set) var errorDetail = ""
    private(set) var cleanupResult: String?
    var review: BrewCleanupReview?

    init(locate: @escaping () -> URL? = Homebrew.executable,
         run: @escaping (BrewCommand, URL) async throws -> String = Homebrew.run) {
        self.locate = locate
        self.run = run
    }

    func open() async {
        if !hasLoaded || executable != locate() { await perform(.load) }
    }

    func perform(_ action: Action) async {
        guard activity == nil else { return }
        let location = locate()
        let changed = executable != location
        if changed {
            didUpgrade = false
            updates = nil
            checked = nil
            cleanupResult = nil
        }
        executable = location
        hasLoaded = true
        errorTitle = nil
        errorDetail = ""
        guard let location else { review = nil; return }
        let action = changed ? .load : action
        if action == .clean && review == nil { return }
        if action == .upgrade && (updates?.availableCount ?? 0) == 0 { return }
        review = nil
        activity = action
        defer { activity = nil }
        do {
            switch action {
            case .load, .check:
                didUpgrade = false
                updates = nil
                checked = nil
                if action == .check { _ = try await run(.update, location) }
                updates = try await readUpdates(at: location)
                if action == .check { checked = Date() }
            case .upgrade:
                didUpgrade = false
                cleanupResult = nil
                do { _ = try await run(.upgrade, location) }
                catch {
                    // Some packages can succeed before a later package fails.
                    updates = try? await readUpdates(at: location)
                    throw error
                }
                updates = nil
                activity = .load
                updates = try await readUpdates(at: location)
                didUpgrade = true
            case .preview:
                cleanupResult = nil
                let output = try await run(.previewCleanup, location)
                if output.isEmpty { cleanupResult = "Nothing to clean up." }
                else { review = BrewCleanupReview(output: output) }
            case .clean:
                let output = try await run(.cleanup, location)
                if let space = BrewCleanupReview.space(in: output, after: "This operation has freed approximately ") {
                    cleanupResult = "Freed approximately \(space)."
                } else { cleanupResult = "Cleanup finished." }
            }
        } catch {
            errorTitle = (activity ?? action).failure
            errorDetail = error.localizedDescription
        }
    }

    private func readUpdates(at location: URL) async throws -> BrewUpdates {
        try await BrewUpdates(output: run(.outdated, location))
    }
}
