import SwiftUI

/// Selection commands shared by file exports, PDF assembly and page organization.
struct MoveSelectionButtons: View {
    let selection: Int?
    let count: Int
    let move: (Int) -> Void

    var body: some View {
        InlineActionButton("Move selection up", systemImage: "arrow.up") { move(-1) }
            .disabled(!canMove(-1))
        InlineActionButton("Move selection down", systemImage: "arrow.down") { move(1) }
            .disabled(!canMove(1))
    }

    func canMove(_ offset: Int) -> Bool {
        guard let selection, (0..<count).contains(selection) else { return false }
        return (0..<count).contains(selection + offset)
    }
}

struct OrderedListActions: View {
    let count: Int
    let selection: Int?
    var addTitle = "Add files…"
    let limit: Int
    var isAtPageLimit = false
    var summary: String?
    var refresh: (() -> Void)?
    let add: () -> Void
    let move: (Int) -> Void
    let remove: () -> Void

    var canAdd: Bool { count < limit && !isAtPageLimit }
    var canRemove: Bool { selection.map { (0..<count).contains($0) } ?? false }

    var body: some View {
        HStack(spacing: 6) {
            InlineActionButton(addTitle, systemImage: "plus", action: add)
                .disabled(!canAdd)
            if let refresh {
                InlineActionButton("Refresh item metadata", systemImage: "arrow.clockwise", action: refresh)
            }
            if let summary {
                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(summary)
            }
            Spacer(minLength: 0)
            MoveSelectionButtons(selection: selection, count: count, move: move)
            InlineActionButton("Remove selection from list", systemImage: "minus", secondary: true, action: remove)
                .disabled(!canRemove)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }
}
