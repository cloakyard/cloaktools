import Foundation

/// Only a single executable name can become a Homebrew argument.
public struct BrewCommandQuery: Equatable, Hashable, Sendable {
    public let name: String
    public let isDiagnostic: Bool

    public init?(_ input: String) {
        guard input.utf8.count <= 512 else { return nil }
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let original = text
        if text.hasPrefix("zsh: command not found: ") {
            text = String(text.dropFirst("zsh: command not found: ".count))
        } else if text.hasPrefix("fish: Unknown command: ") {
            text = String(text.dropFirst("fish: Unknown command: ".count))
        } else if text.hasPrefix("bash: "), text.hasSuffix(": command not found") {
            text = String(text.dropFirst("bash: ".count).dropLast(": command not found".count))
        }
        guard text.utf8.count <= 128,
              text.range(of: #"\A[A-Za-z0-9][A-Za-z0-9+_.@-]*\z"#, options: .regularExpression) != nil else { return nil }
        name = text
        isDiagnostic = text != original
    }
}
