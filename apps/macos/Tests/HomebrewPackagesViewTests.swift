import AppKit
import CloakToolsCore
import SwiftUI
import Testing
@testable import CloakTools

@MainActor @Test func packageTypeChangesKeepSearchAndFilterInPlace() throws {
    let model = HomebrewModel(locate: { nil })
    func browser(_ kind: BrewPackageKind?) -> HomebrewPackagesView {
        HomebrewPackagesView(model: model, query: .constant("demo"), kind: .constant(kind), searchRequest: 0)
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
    for (index, kind) in ([nil, BrewPackageKind.formula, .cask] as [BrewPackageKind?]).enumerated() {
        host.rootView = browser(kind)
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
}
