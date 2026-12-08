import AppKit
import CloakToolsCore
import SwiftUI
import Testing
@testable import CloakTools

@MainActor @Test func inlineActionsKeepTheirHitAreaAsStateAndAppearanceChange() throws {
    let examples = [
        ("Add files…", "plus"), ("Refresh", "arrow.clockwise"), ("Edit", "pencil"),
        ("Pin", "pin"), ("Pinned", "pin.fill"), ("Remove", "minus.circle"),
        ("Remove from favorites", "star.fill"), ("Add to favorites", "star"),
        ("Use a recipe with a long name…", "play.circle"), ("Try example text", "text.badge.plus"),
        ("Clear input", "xmark.circle"), ("Show in Finder", "folder"),
        ("Compare PDF", "rectangle.split.2x1"), ("Check security advisories", "shield.lefthalf.filled"),
        ("Manage destinations", "slider.horizontal.3"), ("Storage", "chart.pie")
    ]
    var baseline: NSSize?
    for (title, symbol) in examples {
        #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil)
        for dark in [false, true] {
            let content = InlineActionButton(title, systemImage: symbol, secondary: dark) {}
                .disabled(dark).environment(\.colorScheme, dark ? .dark : .light)
            let size = NSHostingView(rootView: content).fittingSize
            #expect(size.width >= 28 && size.height >= 28)
            if let baseline { #expect(size == baseline) }
            else { baseline = size }
        }
    }
}

@MainActor @Test func orderedListActionsRespectLimitsAndSelectionBoundaries() {
    for limit in [PDFAssembly.maximumFiles, MarkdownDigest.maximumFiles, FileListExport.maximumItems] {
        for index: Int? in [nil, -1, 0, 1, limit - 1, limit] {
            let controls = OrderedListActions(count: limit, selection: index, limit: limit, add: {}, move: { _ in }, remove: {})
            let buttons = MoveSelectionButtons(selection: index, count: limit, move: { _ in })
            #expect(!controls.canAdd)
            #expect(controls.canRemove == (index == 0 || index == 1 || index == limit - 1))
            #expect(buttons.canMove(-1) == (index == 1 || index == limit - 1))
            #expect(buttons.canMove(1) == (index == 0 || index == 1))
        }
    }
    let empty = OrderedListActions(count: 0, selection: nil, limit: 32, add: {}, move: { _ in }, remove: {})
    #expect(empty.canAdd && !empty.canRemove)
    let fullPDF = OrderedListActions(count: 1, selection: 0, limit: PDFAssembly.maximumFiles, isAtPageLimit: true,
                                     add: {}, move: { _ in }, remove: {})
    #expect(!fullPDF.canAdd && fullPDF.canRemove)
}
