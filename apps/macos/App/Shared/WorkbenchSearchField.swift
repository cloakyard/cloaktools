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
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.searchChanged(_:))
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.binding = $query
        if field.stringValue != query { field.stringValue = query }
    }

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        var binding: Binding<String>
        init(query: Binding<String>) { binding = query }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            searchChanged(field)
        }

        @objc func searchChanged(_ field: NSSearchField) {
            if binding.wrappedValue != field.stringValue { binding.wrappedValue = field.stringValue }
        }
    }
}
