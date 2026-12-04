import AppKit
import SwiftUI
import Testing
@testable import CloakTools

@MainActor
private func withEditor(_ initial: String, editable: Bool = true, limit: Int = 1_048_576,
                        check: (NSTextView, () -> String, () -> Int) throws -> Void) throws {
    var value = initial, rejections = 0
    let binding = Binding<String>(get: { value }, set: { value = $0 })
    let host = NSHostingView(rootView: PlainTextEditor(text: binding, editable: editable, label: "Editor",
                                                       rejectLargeInput: { rejections += 1 }, maximumInputBytes: limit))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 180),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    window.contentView = host
    window.displayIfNeeded()
    host.layoutSubtreeIfNeeded()
    func findEditor(_ view: NSView) -> NSTextView? {
        if let editor = view as? NSTextView { return editor }
        return view.subviews.lazy.compactMap { findEditor($0) }.first
    }
    let editor = try #require(findEditor(host))
    #expect(editor.textLayoutManager != nil)
    window.makeFirstResponder(editor)
    try check(editor, { value }, { rejections })
}

@MainActor @Test func plainTextEditorPreservesIndentationWrappingAndReadOnlySelection() throws {
    let lines = ["{", "  \"items\": [", "    \"café 🧰\"", "  ]", "}", String(repeating: "wrapped word ", count: 18)]
    let source = lines.joined(separator: "\n")
    try withEditor(source, editable: false) { editor, value, _ in
        #expect(!editor.isEditable && editor.isSelectable)
        var offset = 0
        let frames = lines.map { line in
            defer { offset += line.utf16.count + 1 }
            return editor.firstRect(forCharacterRange: NSRange(location: offset + line.prefix { $0 == " " }.count, length: 1),
                                    actualRange: nil)
        }
        for (before, after) in zip(frames, frames.dropFirst()) {
            #expect(before.minY > after.minY)
        }
        #expect(frames[0].minX < frames[1].minX && frames[1].minX < frames[2].minX)
        let end = editor.firstRect(forCharacterRange: NSRange(location: source.utf16.count - 1, length: 1), actualRange: nil)
        #expect(end.minY < frames[5].minY)
        #expect(end.minX < frames[5].minX + editor.bounds.width)
        let selection = (source as NSString).range(of: "café 🧰")
        editor.setSelectedRange(selection)
        #expect(editor.selectedRange() == selection && value() == source)
    }
}

@MainActor @Test func plainTextEditorCommitsMarkedInputAndUndoesSelectedReplacement() throws {
    try withEditor("café") { editor, value, _ in
        let append = NSRange(location: 4, length: 0)
        editor.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0), replacementRange: append)
        #expect(editor.hasMarkedText())
        editor.insertText("仮名", replacementRange: editor.markedRange())
        #expect(!editor.hasMarkedText() && value() == "café仮名")
        editor.breakUndoCoalescing()
        let selection = NSRange(location: 0, length: 4)
        editor.setSelectedRange(selection)
        let undo = try #require(editor.undoManager)
        while undo.groupingLevel > 0 { undo.endUndoGrouping() }
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        editor.insertText("🍵", replacementRange: editor.selectedRange())
        undo.endUndoGrouping()
        #expect(value() == "🍵仮名")
        undo.undo()
        #expect(value() == editor.string && value() == "café仮名")
        undo.redo()
        #expect(value() == editor.string && value() == "🍵仮名")
    }
}

@MainActor @Test func plainTextEditorPastesUpToItsUTF8LimitAndRejectsOverflow() throws {
    try withEditor("") { editor, value, rejections in
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let text = String(repeating: "é", count: 524_288)
        board.setString(text, forType: .string)
        #expect(editor.readSelection(from: board, type: .string))
        #expect(value().utf8.count == 1_048_576)
        editor.insertText("x", replacementRange: NSRange(location: text.utf16.count, length: 0))
        #expect(value() == text && rejections() > 0)
        editor.insertText("a", replacementRange: NSRange(location: 0, length: 1))
        #expect(value().utf8.count == 1_048_575)
    }
}
