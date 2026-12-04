import Foundation

/// Only declared artifacts can become graphical actions.
public struct BrewCaskWorkflow: Equatable, Sendable {
    public let version: String
    public let userApp, manual: Bool
    public let manualInstaller, graphicalUninstaller: String?
    public let receiptIDs, bundleIDs: [String]
    public let homepage: URL?

    public init?(metadata: String, for id: BrewPackageID) {
        guard id.kind == .cask,
              let json = try? JSONSerialization.jsonObject(with: Data(metadata.utf8)) as? [String: Any],
              let casks = json["casks"] as? [[String: Any]], casks.count == 1, let cask = casks.first,
              let tap = cask["tap"] as? String, cask["token"] as? String == id.displayName,
              !id.name.contains("/") || id.name == tap + "/" + id.displayName,
              let version = cask["version"] as? String, !version.isEmpty,
              let artifacts = cask["artifacts"] as? [[String: Any]] else { return nil }
        self.version = version
        let official = tap == "homebrew/cask"
        let keys = Set(artifacts.flatMap { artifact in artifact.keys.filter { $0 != "target" || artifact["app"] == nil } })
        let apps = artifacts.compactMap { $0["app"] as? [Any] }
        let app = apps.first
        userApp = apps.count == 1 && keys.isSubset(of: ["app", "uninstall", "zap"]) && app?.count == 1 &&
            (app?.first as? String)?.lowercased().hasSuffix(".app") == true
        let entries = artifacts.flatMap { $0["installer"] as? [[String: Any]] ?? [] }
        let removal = artifacts.flatMap { $0["uninstall"] as? [[String: Any]] ?? [] }
        let manualPath = entries.compactMap { $0["manual"] as? String }.first
        let installApp = entries.compactMap { ($0["script"] as? [String: Any])?["executable"] as? String }.first
        manual = manualPath != nil
        manualInstaller = official ? Self.gui(manualPath, manual: true) ?? Self.gui(installApp, manual: false) : nil
        let executable = removal.compactMap { ($0["script"] as? [String: Any])?["executable"] as? String }.first
        let removalApp = Self.gui(executable, manual: false)
        graphicalUninstaller = official && removalApp.map { Self.isUninstaller($0) } == true ? removalApp : nil
        func identifiers(_ key: String) -> [String] {
            removal.flatMap { entry -> [String] in
                if let name = entry[key] as? String { return [name] }
                return entry[key] as? [String] ?? []
            }.filter { $0.range(of: #"\A[A-Za-z0-9][A-Za-z0-9-]*(?:\.[A-Za-z0-9_-]+)+\z"#, options: .regularExpression) != nil }
        }
        receiptIDs = identifiers("pkgutil")
        bundleIDs = identifiers("quit")
        homepage = (cask["homepage"] as? String).flatMap(URL.init(string:)).flatMap {
            $0.scheme == "https" && $0.host != nil && $0.user == nil ? $0 : nil
        }
    }

    private static func isUninstaller(_ path: String) -> Bool {
        let name = URL(fileURLWithPath: path).lastPathComponent.lowercased()
        return ["uninstall", "deinstall", "remover"].contains(where: name.contains)
    }

    private static func gui(_ path: String?, manual: Bool) -> String? {
        guard let path, !path.isEmpty, path.utf8.count < 1024, !path.contains(".."),
              !path.contains("$"), !path.contains(":"), !path.contains("\\"),
              path.rangeOfCharacter(from: .controlCharacters) == nil,
              !path.hasPrefix("/") || path.hasPrefix("/Applications/") || path.hasPrefix("/Library/Application Support/") else { return nil }
        if manual && [".app", ".pkg"].contains(where: { path.lowercased().hasSuffix($0) }) { return path }
        guard let end = path.range(of: ".app/Contents/MacOS/"), !path[end.upperBound...].contains("/") else { return nil }
        return String(path[..<end.lowerBound]) + ".app"
    }
}

public struct BrewInstalledCaskPlan: Decodable, Equatable, Sendable {
    public let version: String
    public let uninstaller: String?
    public let needsRemoval: Bool
    public let receiptIDs: [String]
}
