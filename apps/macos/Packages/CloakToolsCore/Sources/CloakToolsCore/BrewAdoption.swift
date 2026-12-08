import Foundation

/// A single reviewed pairing. The runner resolves paths from the cask and scope again.
public struct BrewAdoption: Identifiable, Equatable, Sendable {
    public let package: BrewPackageID
    public let app: URL
    public let installed: String
    public let version: String
    public let summary: String
    public let helpers: Bool
    public let id: String
    let scope: String

    public var name: String { app.deletingPathExtension().lastPathComponent }
    public var caskURL: URL { URL(string: "https://formulae.brew.sh/cask/")!.appendingPathComponent(package.name) }

    public static func matches(from output: String) throws -> [Self] {
        struct Record: Decodable {
            let filename, scope, token, installed, version, summary, stamp: String
            let helpers: Bool
        }
        let records = try JSONDecoder().decode([Record].self, from: Data(output.utf8))
        return try records.map { item in
            guard let package = BrewPackageID(name: item.token, kind: .cask), !item.token.contains("/"),
                  ["shared", "personal"].contains(item.scope),
                  item.filename.hasSuffix(".app"), !item.filename.contains("/"), !item.filename.hasPrefix("."),
                  item.filename.rangeOfCharacter(from: .controlCharacters) == nil,
                  item.stamp.range(of: #"\A[a-f0-9]{64}\z"#, options: .regularExpression) != nil else {
                throw BrewError("Homebrew returned an invalid app match. Scan again.")
            }
            let root = item.scope == "personal" ? FileManager.default.homeDirectoryForCurrentUser : URL(fileURLWithPath: "/")
            let app = root.appendingPathComponent("Applications").appendingPathComponent(item.filename, isDirectory: true)
            return Self(package: package, app: app, installed: item.installed, version: item.version,
                        summary: item.summary, helpers: item.helpers, id: item.stamp, scope: item.scope)
        }
    }
}
