import Foundation

/// A checksummed installer from the official cask catalog. Both the
/// unprivileged cask runner and the privileged installer verify this identity.
public struct BrewInstallerPackage: Equatable, Sendable {
    public let id: BrewPackageID
    public let version: String
    public let digest: String

    public init?(metadata: String, for id: BrewPackageID) {
        guard id.kind == .cask, !id.name.contains("/") || id.name.hasPrefix("homebrew/cask/"),
              let json = try? JSONSerialization.jsonObject(with: Data(metadata.utf8)) as? [String: Any],
              let casks = json["casks"] as? [[String: Any]], casks.count == 1, let cask = casks.first,
              cask["token"] as? String == id.displayName,
              cask["tap"] as? String == "homebrew/cask", let version = cask["version"] as? String,
              version.range(of: #"\A[A-Za-z0-9][A-Za-z0-9+._,:@-]{0,99}\z"#, options: .regularExpression) != nil,
              let digest = cask["sha256"] as? String,
              digest.range(of: #"\A[0-9a-f]{64}\z"#, options: .regularExpression) != nil,
              let address = cask["url"] as? String, let url = URL(string: address),
              url.scheme == "https", ["pkg", "dmg", "zip"].contains(url.pathExtension.lowercased()),
              let dependencies = cask["depends_on"] as? [String: Any],
              dependencies["formula"] == nil, dependencies["cask"] == nil,
              let artifacts = cask["artifacts"] as? [[String: Any]],
              artifacts.allSatisfy({ $0.count == 1 && $0.keys.allSatisfy { ["pkg", "uninstall", "zap"].contains($0) } }),
              artifacts.filter({ $0["pkg"] != nil }).count == 1,
              let pkg = artifacts.compactMap({ $0["pkg"] as? [String] }).first,
              pkg.count == 1, !pkg[0].hasPrefix("/"), !pkg[0].split(separator: "/").contains(".."), pkg[0].lowercased().hasSuffix(".pkg") else { return nil }
        self.id = id
        self.version = version
        self.digest = digest
    }

    public static func requiresApproval(_ error: Error) -> Bool {
        let message = error.localizedDescription.lowercased()
        return message.contains("requires sudo") || message.contains("sudo is unavailable or disabled by homebrew_no_sudo")
    }

    /// An interrupted batch can include unrelated packages with similar names.
    public static func reportedInstallerTokens(in error: Error) -> Set<String> {
        Set(error.localizedDescription.split(whereSeparator: \.isNewline).compactMap { line in
            guard let marker = line.range(of: ": The pkg artifact requires sudo"),
                  let name = line[..<marker.lowerBound].split(whereSeparator: \.isWhitespace).last,
                  let id = BrewPackageID(name: String(name), kind: .cask),
                  !id.name.contains("/") || id.name.hasPrefix("homebrew/cask/") else { return nil }
            return id.displayName
        })
    }
}
