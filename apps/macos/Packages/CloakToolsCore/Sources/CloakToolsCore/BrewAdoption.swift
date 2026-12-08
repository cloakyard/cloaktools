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

    fileprivate struct Record: Decodable {
        let filename, scope, token, installed, version, summary, stamp: String
        let helpers: Bool
    }

    fileprivate static func matches(_ records: [Record]) throws -> [Self] {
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

/// Homebrew owns a particular application path. A second copy with the same
/// filename must not inherit that status or be offered the same installed cask.
public struct BrewAppInventory: Sendable {
    public let managed: [String: BrewPackageID]
    public let matches: [BrewAdoption]

    public init(output: String) throws {
        struct Response: Decodable {
            let managed: [String: String]
            let matches: [BrewAdoption.Record]
        }
        let response = try JSONDecoder().decode(Response.self, from: Data(output.utf8))
        managed = response.managed.compactMapValues { BrewPackageID(name: $0, kind: .cask) }
        matches = try BrewAdoption.matches(response.matches)
    }

    public func apps(in catalog: BrewCatalog) -> [BrewLocalApp] {
        apps(in: catalog, roots: InstalledApplication.roots, system: InstalledApplication.systemFolder)
    }

    func apps(in catalog: BrewCatalog, roots: [URL], system: URL) -> [BrewLocalApp] {
        let byPath = Dictionary(grouping: matches.filter {
            catalog.contains($0.package) && !$0.package.isInstalled(in: catalog.installed)
        }, by: { $0.app.path })
        return InstalledApplication.scan(roots: roots).map { app in
            classify(app.url, version: app.version, system: app.root == system, store: app.hasReceipt,
                     choices: byPath[app.url.path, default: []])
        }
    }

    func classify(_ url: URL, version: String, system: Bool, store: Bool, choices: [BrewAdoption]) -> BrewLocalApp {
        let owner = managed[url.path]
        let eligible = owner == nil && !store && !system ? choices.filter { $0.app.path == url.path } : []
        return BrewLocalApp(url: url, version: version, owner: owner, isSystem: system,
                            isAppStore: store, choices: eligible.sorted { $0.package.name < $1.package.name })
    }
}

public struct BrewLocalApp: Identifiable, Sendable {
    public enum Source: Sendable, CaseIterable { case homebrew, adoptable, appStore, system, other }

    public let url: URL
    public let version: String
    public let owner: BrewPackageID?
    let isSystem: Bool
    let isAppStore: Bool
    public let choices: [BrewAdoption]

    public var id: URL { url }
    public var name: String { url.deletingPathExtension().lastPathComponent }
    public var source: Source {
        if owner != nil { return .homebrew }
        if isSystem { return .system }
        if isAppStore { return .appStore }
        return choices.isEmpty ? .other : .adoptable
    }

    public func matches(_ query: String, source filter: Source?) -> Bool {
        if let filter, source != filter { return false }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || name.localizedCaseInsensitiveContains(term) ||
            owner?.name.localizedCaseInsensitiveContains(term) == true ||
            choices.contains { $0.package.name.localizedCaseInsensitiveContains(term) }
    }
}
