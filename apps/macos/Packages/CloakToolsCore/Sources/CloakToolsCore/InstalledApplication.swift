import Foundation

/// One local inventory for the Homebrew browser and the independent App Store check.
struct InstalledApplication: Sendable {
    static let systemFolder = URL(fileURLWithPath: "/System/Applications", isDirectory: true)
    static let roots = [
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        systemFolder
    ]

    let root: URL
    let url: URL
    let bundleID: String
    let shortVersion: String
    let build: String
    let hasReceipt: Bool
    var version: String { shortVersion.isEmpty ? build : shortVersion }

    static func scan(roots: [URL]) -> [Self] {
        let fm = FileManager.default
        var result: [Self] = []
        for root in roots {
            guard let files = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in files where url.pathExtension.lowercased() == "app" {
                guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      values.isDirectory == true, values.isSymbolicLink != true else { continue }
                let plist = url.appendingPathComponent("Contents/Info.plist")
                guard let data = try? Data(contentsOf: plist),
                      let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                      info["CFBundlePackageType"] as? String == "APPL" else { continue }
                result.append(Self(root: root, url: url, bundleID: info["CFBundleIdentifier"] as? String ?? "",
                                   shortVersion: info["CFBundleShortVersionString"] as? String ?? "",
                                   build: info["CFBundleVersion"] as? String ?? "",
                                   hasReceipt: fm.fileExists(atPath: url.appendingPathComponent("Contents/_MASReceipt/receipt").path)))
            }
        }
        return result.sorted { $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending }
    }
}
