import CoreServices
import Foundation

/// Compares public Mac catalog versions. The App Store makes the final eligibility decision.
public struct AppStoreUpdates: Sendable {
    public struct Update: Identifiable, Sendable {
        public let id: URL
        public let storeID: Int64
        public let installed: String
        public let latest: String
        public var name: String { id.deletingPathExtension().lastPathComponent }
        public var productURL: URL { URL(string: "macappstore://apps.apple.com/app/id\(storeID)")! }
    }

    struct Local: Sendable {
        let url: URL
        let bundleID: String
        let version: String
        let storeID: Int64?

        static func scan() -> [Self] {
            let folders = InstalledApplication.roots.filter { $0 != InstalledApplication.systemFolder }
            return InstalledApplication.scan(roots: folders).filter(\.hasReceipt).map { app in
                let item = MDItemCreateWithURL(kCFAllocatorDefault, app.url as CFURL)
                let number = item.flatMap { MDItemCopyAttribute($0, "kMDItemAppStoreAdamID" as CFString) as? NSNumber }
                return Self(url: app.url, bundleID: app.bundleID, version: app.shortVersion, storeID: number?.int64Value)
            }
        }
    }

    private struct Listing: Decodable, Sendable {
        let trackId: Int64
        let bundleId: String?
        let kind: String?
        let version: String?
        let minimumOsVersion: String?
    }

    private struct Response: Decodable {
        let resultCount: Int
        let results: [Listing]
    }

    public enum Status: CaseIterable, Sendable {
        case available, current, incompatible, unverified, unchecked
    }

    public let available: [Update]
    public let total: Int
    public let unverifiedApps: Set<URL>
    public let incompatibleApps: Set<URL>
    public var unverified: Int { unverifiedApps.count }
    public var incompatible: Int { incompatibleApps.count }
    public let checked: Date
    private let listings: [Int64: Listing]
    private let checkedVersions: [URL: String]
    private let updatesByURL: [URL: Update]

    public func status(for url: URL, version: String) -> Status {
        guard checkedVersions[url] == version else { return .unchecked }
        if updatesByURL[url] != nil { return .available }
        if unverifiedApps.contains(url) { return .unverified }
        if incompatibleApps.contains(url) { return .incompatible }
        return .current
    }

    public func update(for url: URL, version: String) -> Update? {
        guard let update = updatesByURL[url], update.installed == version else { return nil }
        return update
    }

    public static func check(storefront: String?) async throws -> Self {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        return try await check(apps: Local.scan(), storefront: storefront, os: ProcessInfo.processInfo.operatingSystemVersion) { url in
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 8_388_608 else {
                throw URLError(.badServerResponse)
            }
            return data
        }
    }

    /// Rescan after leaving the App Store without repeating the network request.
    public func refreshingInstalledApps() -> Self {
        Self(apps: Local.scan(), listings: listings, os: ProcessInfo.processInfo.operatingSystemVersion, checked: checked)
    }

    static func check(apps: [Local], storefront: String?, os: OperatingSystemVersion,
                      fetch: (URL) async throws -> Data) async throws -> Self {
        let region = storefront.flatMap { Locale(identifier: "und_" + $0).region?.identifier }
        let country = region ?? Locale.current.region?.identifier ?? "US"
        let ids = Set(apps.compactMap(\.storeID).filter { $0 > 0 }).sorted()
        var listings: [Int64: Listing] = [:]
        for start in stride(from: 0, to: ids.count, by: 50) {
            try Task.checkCancellation()
            let batch = ids[start...].prefix(50)
            var parts = URLComponents(string: "https://itunes.apple.com/lookup")!
            parts.queryItems = [
                URLQueryItem(name: "country", value: country),
                URLQueryItem(name: "entity", value: "macSoftware"),
                URLQueryItem(name: "id", value: batch.map(String.init).joined(separator: ","))
            ]
            let data = try await fetch(parts.url!)
            let response = try JSONDecoder().decode(Response.self, from: data)
            guard response.resultCount == response.results.count else { throw URLError(.cannotParseResponse) }
            for row in response.results where row.kind == "mac-software" && batch.contains(row.trackId) {
                listings[row.trackId] = row
            }
        }
        return Self(apps: apps, listings: listings, os: os, checked: Date())
    }

    private init(apps: [Local], listings: [Int64: Listing], os: OperatingSystemVersion, checked: Date) {
        var updates: [Update] = []
        var unknown: Set<URL> = [], unsupported: Set<URL> = []
        let system = [os.majorVersion, os.minorVersion, os.patchVersion]
        for app in apps {
            guard let id = app.storeID, let entry = listings[id],
                  !app.bundleID.isEmpty, entry.bundleId == app.bundleID,
                  let latest = entry.version, let new = Self.components(latest),
                  let current = Self.components(app.version) else {
                unknown.insert(app.url)
                continue
            }
            guard current.lexicographicallyPrecedes(new) else { continue }
            if let minimum = entry.minimumOsVersion {
                guard let required = Self.components(minimum) else { unknown.insert(app.url); continue }
                if system.lexicographicallyPrecedes(required) { unsupported.insert(app.url); continue }
            }
            updates.append(Update(id: app.url, storeID: id, installed: app.version, latest: latest))
        }
        self.listings = listings
        self.checked = checked
        total = apps.count
        available = updates
        checkedVersions = Dictionary(apps.map { ($0.url, $0.version) }, uniquingKeysWith: { _, last in last })
        updatesByURL = Dictionary(updates.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        unverifiedApps = unknown
        incompatibleApps = unsupported
    }

    // Build numbers, prerelease tags and unknown formats are not comparable with store versions.
    private static func components(_ value: String) -> [Int]? {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard !fields.isEmpty, fields.count <= 10 else { return nil }
        var parts: [Int] = []
        for field in fields {
            guard field.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(field) else { return nil }
            parts.append(number)
        }
        while parts.last == 0 { parts.removeLast() }
        return parts
    }
}
