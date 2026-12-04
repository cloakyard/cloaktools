import AppKit
import SwiftUI

struct WorkbenchSearchField: NSViewRepresentable {
    @Binding var query: String
    let prompt: String

    func makeCoordinator() -> Coordinator { Coordinator(query: $query) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = prompt
        field.setAccessibilityLabel(prompt)
        field.controlSize = .large
        field.sendsSearchStringImmediately = true
        field.target = context.coordinator
        field.action = #selector(Coordinator.searchChanged(_:))
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != query { field.stringValue = query }
    }

    @MainActor final class Coordinator: NSObject {
        @Binding var query: String
        init(query: Binding<String>) { _query = query }

        @objc func searchChanged(_ field: NSSearchField) { query = field.stringValue }
    }
}
