import Foundation

public struct BrewPackageDetails: Sendable {
    public let summary: String?
    public let homepage: URL?
    public let version: String?
    public let installedVersions: [String]
    public let onRequest: Bool?
    public let hasManualInstaller: Bool
    public let supportsInstallerApproval: Bool

    public init(output: String, for package: BrewPackageID) throws {
        let workflow = BrewCaskWorkflow(metadata: output, for: package)
        hasManualInstaller = workflow?.manual == true && workflow?.manualInstaller != nil
        supportsInstallerApproval = BrewInstallerPackage(metadata: output, for: package) != nil
        struct Receipt: Decodable {
            let version: String
            let installed_on_request: Bool?
        }
        struct Versions: Decodable { let stable: String? }
        struct FormulaInfo: Decodable {
            let desc, homepage: String?
            let versions: Versions
            let installed: [Receipt]
        }
        struct Cask: Decodable {
            let desc, homepage, version, installed: String?
        }
        struct Info: Decodable { let formulae: [FormulaInfo]; let casks: [Cask] }
        let info = try JSONDecoder().decode(Info.self, from: Data(output.utf8))
        let site: String?
        switch package.kind {
        case .formula:
            guard info.formulae.count == 1, let entry = info.formulae.first else {
                throw BrewError("Homebrew didn’t return details for this formula.")
            }
            summary = entry.desc
            site = entry.homepage
            version = entry.versions.stable
            installedVersions = entry.installed.map(\.version)
            onRequest = entry.installed.last?.installed_on_request
        case .cask:
            guard let entry = info.casks.first else { throw BrewError("Homebrew didn’t return details for this cask.") }
            summary = entry.desc
            site = entry.homepage
            version = entry.version
            installedVersions = entry.installed.map { [$0] } ?? []
            onRequest = nil
        }
        homepage = site.flatMap(URL.init(string:)).flatMap {
            ["https", "http"].contains($0.scheme?.lowercased() ?? "") && $0.host != nil ? $0 : nil
        }
    }
}

public enum BrewServiceAction: String, Sendable {
    case start, stop, restart
}

public struct BrewService: Decodable, Identifiable, Sendable {
    public let name: String
    public let status: String
    public let user: String?
    public var id: String { name }
    public var package: BrewPackageID? { BrewPackageID(name: name, kind: .formula) }

    public static func list(from output: String) throws -> [Self] {
        let list = try JSONDecoder().decode([Self].self, from: Data(output.utf8))
        guard list.allSatisfy({ $0.package != nil }) else { throw BrewError("Homebrew returned an unreadable service name.") }
        return list.sorted { $0.name < $1.name }
    }
}

public enum BrewDependencies {
    public static func unused(in output: String) throws -> [BrewPackageID] {
        var lines = output.split(whereSeparator: \.isNewline).map(String.init)
        var count: Int?
        if let first = lines.first {
            let header = first.hasPrefix("==> ") ? String(first.dropFirst(4)) : first
            if let match = header.wholeMatch(of: /Would autoremove (\d+) unneeded formul(?:a|ae|as):/) {
                count = Int(match.1)
                lines.removeFirst()
            }
        }
        let items = try BrewPackageID.parse(lines.joined(separator: "\n"), kind: .formula)
        guard count == nil || count == items.count else { throw BrewError("The dependency list is incomplete. Review it again.") }
        return items.sorted { $0.name < $1.name }
    }
}
