import AppKit
import SwiftUI
import CloakToolsCore
import Testing
@testable import CloakTools

@MainActor @Test func qrReviewSurvivesFieldCommitAndInvalidatesChangedBytes() async throws {
    let operation = QRCodeOperation()
    operation.draft.kind = .contact
    operation.draft.given = "Mina"
    operation.generate()
    operation.draft.given = "Mina"
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(5))
    while operation.busy, clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    #expect(operation.prepared != nil)
    operation.draft.given = "Mina"
    #expect(operation.prepared != nil)
    operation.draft.given = "Mína"
    #expect(operation.prepared == nil)
    operation.draft.kind = .text
    operation.draft.text = "é"
    operation.generate()
    operation.draft.text = "e\u{301}"
    #expect(operation.prepared == nil && operation.payload?.utf8.elementsEqual("e\u{301}".utf8) == true)
}

@MainActor @Test func qrFormsKeepIndependentFieldsNamesAndActionEligibility() throws {
    let operation = QRCodeOperation()
    operation.draft.kind = .wifi
    operation.draft.ssid = "Studio; Guest"
    #expect(operation.payload == nil)
    operation.draft.password = "example-only"
    operation.name = "Guest network"
    operation.draft.kind = .event
    #expect(operation.name == "Calendar event" && operation.payload == nil)
    operation.draft.eventTitle = "Planning"
    let event = try #require(operation.payload)
    operation.draft.eventTitle = "Planning"
    #expect(operation.payload == event)
    operation.draft.eventTitle = "A different event"
    let second = try #require(operation.payload)
    #expect(event.components(separatedBy: "\r\n").first { $0.hasPrefix("UID:") } != second.components(separatedBy: "\r\n").first { $0.hasPrefix("UID:") })
    operation.draft.kind = .wifi
    #expect(operation.name == "Guest network" && operation.payload?.contains("example-only") == true)
    operation.draft.security = .open
    #expect(operation.payload == "WIFI:T:nopass;S:Studio\\; Guest;;")
    #expect(WorkbenchTool.matching("vcard", developerEnabled: false).contains(.createQR))
}

@MainActor @Test func qrWorkspaceRefitsWithoutReplacingTheFocusedTextView() throws {
    let operation = QRCodeOperation()
    operation.draft.text = "Scan this text"
    let workspace = QRCodeWorkspace(operation: operation, reader: QRCodeReadOperation(), close: {})
    let host = NSHostingView(rootView: workspace)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    window.contentView = host
    func textView(in view: NSView) -> NSTextView? {
        if let text = view as? NSTextView { return text }
        return view.subviews.lazy.compactMap { textView(in: $0) }.first
    }
    var original: NSTextView?
    let selection = NSRange(location: 5, length: 4)
    for width: CGFloat in [660, 499, 591] {
        window.setContentSize(NSSize(width: width, height: 600))
        window.displayIfNeeded()
        host.layoutSubtreeIfNeeded()
        let editor = try #require(textView(in: host))
        if let original {
            #expect(editor === original && editor.selectedRange() == selection)
            #expect(window.firstResponder === editor)
        } else {
            original = editor
            window.makeFirstResponder(editor)
            editor.setSelectedRange(selection)
        }
        #expect(host.bounds.width == width)
        let rect = editor.convert(editor.bounds, to: host)
        #expect(rect.minX >= 0 && rect.maxX <= width && rect.width > 0)
    }
    let standalone = QRCodeWindow(operation: operation, reader: QRCodeReadOperation())
    let panel = try #require(standalone.window)
    #expect(panel.contentMinSize == NSSize(width: 600, height: 560))
    #expect(panel.contentView?.bounds.width == 660)
}
