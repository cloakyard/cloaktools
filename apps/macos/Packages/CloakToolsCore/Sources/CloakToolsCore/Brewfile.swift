import Foundation

public struct BrewTap: Hashable, Sendable {
    public let name: String
    public let remote: String?

    init(name: String, remote: String?) throws {
        guard name.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_.-]*\/[A-Za-z0-9][A-Za-z0-9_.-]*/) != nil else {
            throw BrewError("Invalid tap name.")
        }
        if let remote {
            let url = URLComponents(string: remote)
            let https = url?.scheme == "https" && url?.host != nil && url?.user == nil && url?.password == nil && url?.query == nil && url?.fragment == nil
            let ssh = remote.wholeMatch(of: #/git@[A-Za-z0-9.-]+:[A-Za-z0-9_./-]+/#) != nil
            guard (https || ssh), !remote.contains(where: { $0.isWhitespace || "\"\\#$".contains($0) }) else {
                throw BrewError("Use an HTTPS repository address without credentials or a git@host:path SSH address for this tap.")
            }
        }
        self.name = name
        self.remote = remote
    }
}

public enum BrewfileEntry: Hashable, Identifiable, Sendable {
    case tap(BrewTap)
    case package(BrewPackageID)

    public var id: Self { self }
    public var name: String {
        switch self { case .tap(let tap): tap.name; case .package(let package): package.name }
    }
    public var type: String {
        switch self { case .tap: "Tap"; case .package(let package): package.kind == .formula ? "Formula" : "Cask" }
    }
    public func isPresent(packages: Set<BrewPackageID>, taps: Set<String>) -> Bool {
        switch self {
        case .tap(let tap): taps.contains(tap.name)
        case .package(let package): package.isInstalled(in: packages)
        }
    }
    fileprivate var line: String {
        switch self {
        case .tap(let tap): "tap \"\(tap.name)\"" + (tap.remote.map { ", \"\($0)\"" } ?? "")
        case .package(let package): "\(package.kind == .formula ? "brew" : "cask") \"\(package.name)\""
        }
    }
}

public struct Brewfile: Equatable, Sendable {
    public let entries: [BrewfileEntry]
    public var text: String { entries.map(\.line).joined(separator: "\n") + "\n" }

    // Read a declarative subset without evaluating imported Ruby code.
    public init(_ text: String) throws {
        var seen = Set<BrewfileEntry>()
        var entries: [BrewfileEntry] = []
        var taps: [String: BrewTap] = [:]
        for (index, raw) in text.components(separatedBy: "\n").enumerated() {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let match = line.wholeMatch(of: #/(brew|cask|tap)\s+(["'])([^"']+)\2(?:\s*,\s*(["'])([^"']+)\4)?\s*(?:#.*)?/#) else {
                throw BrewError("Line \(index + 1) uses an unsupported Brewfile instruction. Use quoted brew, cask or tap entries without Ruby expressions or package options.")
            }
            let name = String(match.3)
            let entry: BrewfileEntry
            if match.1 == "tap" {
                let tap = try BrewTap(name: name, remote: match.5.map(String.init))
                if let previous = taps[tap.name], previous != tap { throw BrewError("The Brewfile specifies different sources for \(tap.name).") }
                taps[tap.name] = tap
                entry = .tap(tap)
            } else {
                guard match.5 == nil, let id = BrewPackageID(name: name, kind: match.1 == "brew" ? .formula : .cask) else {
                    throw BrewError("Invalid package on line \(index + 1).")
                }
                entry = .package(id)
            }
            if seen.insert(entry).inserted { entries.append(entry) }
        }
        self.entries = entries.filter { if case .tap = $0 { true } else { false } }
            + entries.filter { if case .package = $0 { true } else { false } }
    }

    public init(tapDeclarations: String, formulae: String, casks: String) throws {
        let taps = try Brewfile(tapDeclarations).entries
        guard taps.allSatisfy({ if case .tap = $0 { true } else { false } }) else { throw BrewError("Homebrew returned an unexpected tap entry.") }
        let tools = try BrewPackageID.parse(formulae, kind: .formula).sorted { $0.name < $1.name }
        let apps = try BrewPackageID.parse(casks, kind: .cask).sorted { $0.name < $1.name }
        entries = taps + (tools + apps).map(BrewfileEntry.package)
    }

    public static func read(_ url: URL) throws -> Self {
        let properties = try url.resourceValues(forKeys: [.isRegularFileKey])
        guard properties.isRegularFile == true else { throw BrewError("Choose a regular Brewfile.") }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let limit = 2 * 1024 * 1024
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit, var text = String(data: data, encoding: .utf8) else {
            throw BrewError("Choose a UTF-8 Brewfile no larger than 2 MB.")
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        return try Brewfile(text)
    }
}
