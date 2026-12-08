import AppKit
import CloakToolsCore
import SwiftUI
import Testing
@testable import CloakTools

@MainActor @Test func appAndPackageFiltersKeepSearchAndEmptyResultsInPlace() async throws {
    let model = HomebrewModel(locate: { URL(fileURLWithPath: "/fixture/bin/brew") }) { command, _ in
        switch command {
        case .outdated: #"{"formulae":[],"casks":[]}"#
        case .installed(.formula), .available(.formula): "demo"
        default: ""
        }
    }
    await model.open()
    await model.perform(.packages)
    func browser(_ kind: BrewPackageKind?, query: String = "") -> some View {
        HomebrewPackagesView(model: model, query: .constant(query), kind: .constant(kind), searchRequest: 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    let host = NSHostingView(rootView: browser(nil))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 360),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host

    func control<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for child in view.subviews {
            if let match = control(type, in: child) { return match }
        }
        return nil
    }

    var initialFrames: [NSRect]?
    let states: [(BrewPackageKind?, String, Int)] = [(nil, "", 0), (.formula, "", 1), (.cask, "", 2), (nil, "missing package", 0)]
    for (kind, query, index) in states {
        host.rootView = browser(kind, query: query)
        window.displayIfNeeded()
        host.layoutSubtreeIfNeeded()
        let search = try #require(control(NSSearchField.self, in: host))
        let filter = try #require(control(NSPopUpButton.self, in: host))
        let frames = [search.convert(search.bounds, to: host), filter.convert(filter.bounds, to: host)]
        #expect(filter.indexOfSelectedItem == index)
        #expect(frames.allSatisfy { $0.width > 0 && $0.height > 0 })
        if let initialFrames { #expect(frames == initialFrames) }
        else { initialFrames = frames }
    }

    let state = HomebrewBrowserState(appStore: AppStoreUpdateModel {
        throw URLError(.notConnectedToInternet)
    })
    let appHost = NSHostingView(rootView: BrewAppsView(model: model, browser: state))
    window.contentView = appHost
    let sources: [BrewLocalApp.Source?] = [nil] + BrewLocalApp.Source.allCases.map(Optional.some)
    for (index, source) in sources.enumerated() {
        state.appSource = source
        state.appQuery = index.isMultiple(of: 2) ? "" : "missing app"
        appHost.rootView = BrewAppsView(model: model, browser: state)
        window.displayIfNeeded()
        appHost.layoutSubtreeIfNeeded()
        let search = try #require(control(NSSearchField.self, in: appHost))
        let filter = try #require(control(NSPopUpButton.self, in: appHost))
        #expect(filter.indexOfSelectedItem == index)
        #expect(search.stringValue == state.appQuery)
        #expect([search.convert(search.bounds, to: appHost), filter.convert(filter.bounds, to: appHost)] == initialFrames)
        if source == .appStore {
            await state.appStore.check()
            appHost.rootView = BrewAppsView(model: model, browser: state)
            window.displayIfNeeded()
            appHost.layoutSubtreeIfNeeded()
            let checkedSearch = try #require(control(NSSearchField.self, in: appHost))
            let checkedFilter = try #require(control(NSPopUpButton.self, in: appHost))
            #expect([checkedSearch.convert(checkedSearch.bounds, to: appHost),
                     checkedFilter.convert(checkedFilter.bounds, to: appHost)] == initialFrames)
        }
    }
}

@MainActor @Test func packageRowActionsHaveStableSizesAndNamedSymbols() throws {
    let package = try #require(BrewPackageID(name: "example", kind: .cask))
    let actions = BrewPackageActionButton.Kind.allCases
    #expect(Set(actions.map(\.symbol)).count == actions.count)
    var size: NSSize?
    for kind in actions {
        #expect(NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil) != nil)
        #expect(kind.title(for: package).contains(package.name))
        let button = NSHostingView(rootView: BrewPackageActionButton(kind, package: package) {})
        let fit = button.fittingSize
        #expect(fit.width >= 28 && fit.height >= 28)
        if let size { #expect(fit == size) }
        else { size = fit }
    }
}

@MainActor @Test func managedCaskDetailsUseTheSameFootprintFromBothBrowsers() async throws {
    let model = HomebrewModel(locate: { URL(fileURLWithPath: "/fixture/bin/brew") }) { command, _ in
        switch command {
        case .outdated: #"{"formulae":[],"casks":[]}"#
        case .installed(.cask), .available(.cask): "demo"
        default: ""
        }
    }
    await model.open()
    await model.perform(.packages)
    let package = try #require(BrewPackageID(name: "demo", kind: .cask))
    let sizes = [true, false].map { offersInstall in
        NSHostingView(rootView: BrewPackageDetailsView(model: model, package: package, offersInstall: offersInstall) {}
            .frame(width: 460)).fittingSize
    }
    #expect(sizes[0] == sizes[1])
    #expect(sizes[0].height > 240 && sizes[0].height < 380)
}
