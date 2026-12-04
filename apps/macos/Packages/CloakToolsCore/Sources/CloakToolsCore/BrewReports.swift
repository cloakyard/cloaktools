import Foundation

public struct BrewStorageReport: Sendable {
    public struct Item: Identifiable, Sendable {
        public let id: BrewPackageID
        public let bytes: Int64
    }

    public let packages: [Item]
    public let totalBytes: Int64

    public init(output: String) throws {
        var items: [Item] = []
        var kind: BrewPackageKind?
        var total: Int64 = 0
        let invalid = BrewError("Homebrew returned an incomplete storage breakdown.")
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let header = line.hasPrefix("==> ") ? String(line.dropFirst(4)) : line
            if header == "Formulae sizes:" || header == "Casks sizes:" {
                guard kind == nil else { throw invalid }
                kind = header == "Formulae sizes:" ? .formula : .cask
                continue
            }
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard let currentKind = kind, fields.count == 2,
                  let bytes = Self.byteCount(in: String(fields[1])) else { throw invalid }
            if fields[0] == "Total" {
                let (sum, overflow) = total.addingReportingOverflow(bytes)
                guard !overflow else { throw invalid }
                total = sum
                kind = nil
            } else {
                guard let id = BrewPackageID(name: String(fields[0]), kind: currentKind) else { throw invalid }
                items.append(Item(id: id, bytes: bytes))
            }
        }
        guard kind == nil, Set(items.map(\.id)).count == items.count else { throw invalid }
        totalBytes = total
        packages = items.sorted {
            if $0.bytes != $1.bytes { return $0.bytes > $1.bytes }
            if $0.id.name != $1.id.name { return $0.id.name < $1.id.name }
            return $0.id.kind.rawValue < $1.id.kind.rawValue
        }
    }

    public static func byteCount(in field: String) -> Int64? {
        guard let match = field.wholeMatch(of: /(\d+(?:\.\d+)?)\s*(B|KB|MB|GB|TB)/),
              let number = Double(match.1) else { return nil }
        let scale: Double = switch match.2 {
        case "KB": 1e3
        case "MB": 1e6
        case "GB": 1e9
        case "TB": 1e12
        default: 1
        }
        return Int64(exactly: (number * scale).rounded())
    }
}

public struct BrewAdvisoryReport: Decodable, Sendable {
    public struct Advisory: Decodable, Identifiable, Sendable {
        public let id: String
        public let summary: String?
        public let severity: String

        public var url: URL? {
            guard id.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9._-]*/) != nil else { return nil }
            return URL(string: "https://osv.dev/vulnerability/" + id)
        }

        fileprivate var rank: Int {
            switch severity.lowercased() {
            case "critical": 4
            case "high": 3
            case "medium", "moderate": 2
            case "low": 1
            default: 0
            }
        }
    }

    public struct Finding: Decodable, Identifiable, Sendable {
        public let formula: String
        public let version: String
        public let vulnerabilities: [Advisory]
        public var id: String { formula }
        public var advisories: [Advisory] {
            vulnerabilities.sorted { $0.rank == $1.rank ? $0.id < $1.id : $0.rank > $1.rank }
        }
        fileprivate var rank: Int { vulnerabilities.map(\.rank).max() ?? 0 }
    }

    public let findings: [Finding]
    public let checked: Int
    public let complete: Bool
    public let skippedFormulae, outdatedWithoutSbom: [String]
    public let unscannedFormulae: [String: String]
    public private(set) var diagnostic = ""

    private enum CodingKeys: String, CodingKey {
        case findings, checked, complete
        case skippedFormulae = "skipped_formulae"
        case outdatedWithoutSbom = "outdated_without_sbom"
        case unscannedFormulae = "unscanned_formulae"
    }

    public var affected: [Finding] {
        findings.filter { !$0.vulnerabilities.isEmpty }
            .sorted { $0.rank == $1.rank ? $0.formula < $1.formula : $0.rank > $1.rank }
    }

    public var hasCompleteCoverage: Bool {
        complete && skippedFormulae.isEmpty && outdatedWithoutSbom.isEmpty && unscannedFormulae.isEmpty
    }

    public init(output: String, diagnostic: String, status: Int32) throws {
        do {
            self = try JSONDecoder().decode(Self.self, from: Data(output.utf8))
            guard checked >= 0, Set(findings.map(\.formula)).count == findings.count else { throw CocoaError(.coderInvalidValue) }
        } catch {
            if diagnostic.localizedCaseInsensitiveContains("unknown command") {
                throw BrewError("This version of Homebrew doesn’t support advisory checks. Update Homebrew and try again.")
            }
            throw BrewError(diagnostic.isEmpty ? "Homebrew didn’t return a readable advisory report." : diagnostic)
        }
        // Homebrew also exits with status 1 for findings or incomplete coverage.
        if status != 0 && !(status == 1 && (!affected.isEmpty || !hasCompleteCoverage)) {
            throw BrewError(diagnostic.isEmpty ? "Homebrew couldn’t finish the advisory check." : diagnostic)
        }
        self.diagnostic = diagnostic
    }
}
