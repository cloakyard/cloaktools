import Foundation
import Testing
@testable import CloakToolsCore

private let mac = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1)

private func local(_ id: Int64?, _ version: String = "1.9", name: String? = nil) -> AppStoreUpdates.Local {
    let filename = name ?? "Example-\(id ?? -99)"
    return .init(url: URL(fileURLWithPath: "/Applications/\(filename).app"), bundleID: "example.app", version: version, storeID: id)
}

@Test func storeLookupSendsOnlyUniqueNumericIDsAndRegionAndComparesVersions() async throws {
    let apps = [local(42, name: "Example"), local(42, "1.10.0", name: "Copy"), local(10, "2.3.1"), local(nil)]
    let report = try await AppStoreUpdates.check(apps: apps, storefront: "IND", os: mac) { url in
        #expect(url.absoluteString == "https://itunes.apple.com/lookup?country=IN&entity=macSoftware&id=10,42")
        return Data(#"""
            {"resultCount":2,"results":[
              {"trackId":42,"bundleId":"example.app","kind":"mac-software","version":"1.10","minimumOsVersion":"27.2.1"},
              {"trackId":10,"bundleId":"example.app","kind":"mac-software","version":"2.3"}
            ]}
            """#.utf8)
    }
    #expect(report.total == 4 && report.unverified == 1 && report.incompatible == 0)
    #expect(report.available.map(\.name) == ["Example"])
    let update = try #require(report.available.first)
    #expect(report.status(for: apps[0].url, version: "1.9") == .available)
    #expect(report.status(for: apps[1].url, version: "1.10.0") == .current)
    #expect(report.status(for: apps[0].url, version: "1.10") == .unchecked)
    #expect(report.status(for: local(123).url, version: "1.9") == .unchecked)
    #expect(report.update(for: apps[0].url, version: "1.10") == nil)
    #expect(report.update(for: apps[0].url, version: "1.9")?.storeID == 42)
    #expect(update.latest == "1.10" && update.installed == "1.9")
    #expect(update.productURL.absoluteString == "macappstore://apps.apple.com/app/id42")
}

@Test func storeLookupRejectsIncorrectAppsUnverifiedVersionsAndIncompatibleUpdates() async throws {
    let apps = [local(1), local(2), local(3), local(4), local(5, "1.0b2"), local(6), local(7)]
    let report = try await AppStoreUpdates.check(apps: apps, storefront: "USA", os: mac) { _ in
        Data(#"""
        {"resultCount":6,"results":[
          {"trackId":1,"bundleId":"different.app","kind":"mac-software","version":"2"},
          {"trackId":2,"bundleId":"example.app","kind":"software","version":"2"},
          {"trackId":3,"bundleId":"example.app","kind":"mac-software","version":"2","minimumOsVersion":"28.0"},
          {"trackId":4,"bundleId":"example.app","kind":"mac-software","version":"2..0"},
          {"trackId":5,"bundleId":"example.app","kind":"mac-software","version":"2"},
          {"trackId":6,"bundleId":"example.app","kind":"mac-software","version":"2","minimumOsVersion":"unknown"}
        ]}
        """#.utf8)
    }
    #expect(report.status(for: apps[2].url, version: "1.9") == .incompatible)
    #expect(report.status(for: apps[1].url, version: "1.9") == .unverified)
    #expect(report.available.isEmpty && report.incompatible == 1 && report.unverified == 6)
}

@Test func storeLookupDoesNotContactAppleWithoutStoreIDs() async throws {
    for apps in [[], [local(nil), local(0), local(-1)]] {
        let report = try await AppStoreUpdates.check(apps: apps, storefront: "USA", os: mac) { _ in
            Issue.record("Unexpected network request")
            return Data()
        }
        #expect(report.total == apps.count && report.unverified == apps.count)
    }
}

@Test func storeLookupBatchesLargeCollectionsAndRejectsIncompleteResponses() async throws {
    var sizes: [Int] = []
    let report = try await AppStoreUpdates.check(apps: (1...101).map { local(Int64($0)) }, storefront: "GBR", os: mac) { url in
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        let ids = try #require(query?.first { $0.name == "id" }?.value)
        sizes.append(ids.split(separator: ",").count)
        return Data(#"{"resultCount":0,"results":[]}"#.utf8)
    }
    #expect(sizes == [50, 50, 1] && report.unverified == 101)
    await #expect(throws: URLError.self) {
        try await AppStoreUpdates.check(apps: [local(1)], storefront: "USA", os: mac) { _ in
            Data(#"{"resultCount":1,"results":[]}"#.utf8)
        }
    }
}
