import Foundation

public enum BrewPackageKind: String, Sendable {
    case formula, cask

    var flag: String { "--" + rawValue }
}

public struct BrewPackageID: Hashable, Identifiable, Sendable {
    public let name: String
    public let kind: BrewPackageKind
    public var id: Self { self }
    public var displayName: String { name.split(separator: "/").last.map(String.init) ?? name }

    // Brew prints short names and user/tap/name references. Accept only those
    // records as command operands, including versioned names such as python@3.14.
    private static let pattern = try! NSRegularExpression(
        pattern: #"\A(?:[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*/)?[A-Za-z0-9][A-Za-z0-9+_.@-]*\z"#
    )

    public init?(name: String, kind: BrewPackageKind) {
        let range = NSRange(name.startIndex..., in: name)
        guard Self.pattern.firstMatch(in: name, range: range) != nil else { return nil }
        self.name = name
        self.kind = kind
    }

    // An unqualified install can be recorded using its tap-qualified name.
    public func isInstalled(in inventory: Set<Self>) -> Bool {
        if inventory.contains(self) { return true }
        if let officialShortAlias { return inventory.contains(officialShortAlias) }
        guard !name.contains("/") else { return false }
        return inventory.contains { $0.kind == kind && $0.name.hasSuffix("/" + name) }
    }

    fileprivate var officialShortAlias: Self? {
        let prefix = kind == .formula ? "homebrew/core/" : "homebrew/cask/"
        return name.hasPrefix(prefix) ? shortAlias : nil
    }

    fileprivate var shortAlias: Self? {
        guard name.contains("/"), let token = name.split(separator: "/").last else { return nil }
        return Self(name: String(token), kind: kind)
    }

    static func parse(_ output: String, kind: BrewPackageKind) throws -> Set<Self> {
        try Set(output.split(whereSeparator: \.isNewline).map { line in
            guard let item = Self(name: String(line), kind: kind) else {
                throw BrewError("Homebrew returned an unreadable package name. Refresh Packages to try again.")
            }
            return item
        })
    }
}

public struct BrewCatalog: Sendable {
    private let packages: [BrewPackageID]
    public let installed: Set<BrewPackageID>

    public init(formulae: String, casks: String, installed: Set<BrewPackageID>) throws {
        let available = try BrewPackageID.parse(formulae, kind: .formula)
            .union(BrewPackageID.parse(casks, kind: .cask))
        self.installed = installed
        // A package remains removable even if its tap no longer advertises it.
        // Offer one removal action using the installed tap's exact name.
        let installedAliases = Set(installed.compactMap(\.shortAlias))
        let candidates = available.filter { package in
            if installedAliases.contains(package) { return false }
            if let alias = package.officialShortAlias, installed.contains(alias) { return false }
            return true
        }
        packages = candidates.union(installed).sorted {
            $0.name == $1.name ? $0.kind.rawValue < $1.kind.rawValue : $0.name < $1.name
        }
    }

    public static func inventory(formulae: String, casks: String) throws -> Set<BrewPackageID> {
        try BrewPackageID.parse(formulae, kind: .formula).union(BrewPackageID.parse(casks, kind: .cask))
    }

    public func contains(_ package: BrewPackageID) -> Bool { packages.contains(package) }

    public func commandProviders(in output: String) throws -> [BrewPackageID] {
        let reported = try BrewPackageID.parse(output, kind: .formula)
        return packages.filter { item in
            reported.contains(item) || item.officialShortAlias.map(reported.contains) == true ||
                reported.contains { $0.officialShortAlias == item }
        }
    }

    public func matching(_ query: String, kind: BrewPackageKind? = nil) -> [BrewPackageID] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: "-")
        let candidates = packages.lazy.filter { kind == nil || $0.kind == kind }
        guard !term.isEmpty else { return candidates.filter { installed.contains($0) } }
        var exact: [BrewPackageID] = [], prefix: [BrewPackageID] = [], other: [BrewPackageID] = []
        for package in candidates {
            let name = package.name.lowercased()
            if name == term { exact.append(package) }
            else if name.hasPrefix(term) { prefix.append(package) }
            else if name.contains(term) { other.append(package) }
        }
        return exact + prefix + other
    }
}
