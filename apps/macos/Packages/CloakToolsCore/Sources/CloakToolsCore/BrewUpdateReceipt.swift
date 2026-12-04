import Foundation

public struct BrewVersionInventory: Sendable {
    fileprivate var packages: [BrewPackageID: [String]] = [:]

    public init(output: String) throws {
        struct Keg: Decodable { let version: String }
        struct Formula: Decodable { let full_name: String; let installed: [Keg] }
        struct Cask: Decodable { let full_token: String; let installed: String? }
        struct Inventory: Decodable { let formulae: [Formula]; let casks: [Cask] }
        let data = try JSONDecoder().decode(Inventory.self, from: Data(output.utf8))
        for formula in data.formulae {
            try record(formula.full_name, kind: .formula, versions: formula.installed.map(\.version))
        }
        for cask in data.casks {
            try record(cask.full_token, kind: .cask, versions: cask.installed.map { [$0] } ?? [])
        }
    }

    private mutating func record(_ name: String, kind: BrewPackageKind, versions: [String]) throws {
        guard let id = BrewPackageID(name: name, kind: kind), packages[id] == nil,
              !versions.contains(where: \.isEmpty) else { throw BrewError("Homebrew returned an unreadable installed version.") }
        packages[id] = versions.sorted()
    }
}

public struct BrewUpdateReceipt: Identifiable, Sendable {
    public enum Outcome: Sendable { case updated, installed, removed, needsAttention, unchanged, unverified }
    public struct Entry: Identifiable, Sendable {
        public let id: BrewPackageID
        public let before, after: [String]?
        public let outcome: Outcome
    }

    public let id = UUID()
    public let entries: [Entry]
    public let interrupted: Bool
    public let checkedRemaining: Bool

    public init(planned: BrewUpdates, before: BrewVersionInventory?, after: BrewVersionInventory?,
                remaining: BrewUpdates?, interrupted: Bool) {
        self.interrupted = interrupted
        checkedRemaining = remaining != nil
        let knownIDs = Set(before?.packages.keys.map { $0 } ?? []).union(after?.packages.keys.map { $0 } ?? [])
        // Outdated can report a short name while the installed receipt names a tap.
        func resolve(_ id: BrewPackageID) -> BrewPackageID {
            guard !knownIDs.contains(id), !id.name.contains("/") else { return id }
            let matching = knownIDs.filter { $0.kind == id.kind && $0.name.hasSuffix("/" + id.name) }
            if matching.count == 1, let match = matching.first { return match }
            return id
        }
        func packages(_ updates: BrewUpdates?) -> [BrewPackageID: BrewPackage] {
            var result: [BrewPackageID: BrewPackage] = [:]
            for (kind, items) in [(BrewPackageKind.formula, updates?.formulae ?? []), (.cask, updates?.casks ?? [])] {
                for item in items where item.pinned != true {
                    if let id = BrewPackageID(name: item.name, kind: kind) { result[resolve(id)] = item }
                }
            }
            return result
        }
        let targets = packages(planned), pending = packages(remaining)
        entries = knownIDs.union(targets.keys).compactMap { id -> Entry? in
            let old = before?.packages[id] ?? targets[id]?.installedVersions.sorted()
            let new = after?.packages[id] ?? pending[id]?.installedVersions.sorted()
            let target = targets[id] != nil
            if !target && (before == nil || after == nil || old == new) { return nil }
            let outcome: Outcome
            if pending[id] != nil { outcome = .needsAttention }
            else if after == nil || new?.isEmpty == true { outcome = .unverified }
            else if new == nil { outcome = target ? .needsAttention : .removed }
            else if old == nil { outcome = .installed }
            else if let new, let old, !Set(new).isSubset(of: old) { outcome = .updated }
            else if interrupted || remaining == nil { outcome = .unverified }
            else { outcome = .unchanged }
            return Entry(id: id, before: old, after: new, outcome: outcome)
        }.sorted { ($0.id.name, $0.id.kind.rawValue) < ($1.id.name, $1.id.kind.rawValue) }
    }
}
