import CloakToolsCore
import SwiftUI

extension BrewUpdateReceipt {
    var summary: String {
        let outcomes = entries.map(\.outcome)
        let labels: [(Outcome, String)] = [(.updated, "updated"), (.installed, "installed"), (.removed, "removed"),
                                           (.needsAttention, "need attention"), (.unverified, "unverified"), (.unchanged, "unchanged")]
        let counts = labels.compactMap { outcome, label -> String? in
            let count = outcomes.count { $0 == outcome }
            guard count > 0 else { return nil }
            if outcome == .needsAttention && count == 1 { return "1 needs attention" }
            return "\(count) \(label)"
        }
        return counts.isEmpty ? "No version changes recorded" : counts.joined(separator: " · ")
    }
}

struct BrewUpdateReceiptView: View {
    let receipt: BrewUpdateReceipt
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DialogHeading(title: "Update receipt", subtitle: receipt.summary, symbol: "list.bullet.rectangle")
            if receipt.interrupted {
                Label("Homebrew stopped before finishing Update All.", systemImage: "exclamationmark.circle")
                    .font(.callout)
            }
            if !receipt.checkedRemaining {
                Text("The final check for remaining updates was unavailable.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            List(receipt.entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(entry.id.name).fontWeight(.medium).textSelection(.enabled)
                        Spacer()
                        Text(status(entry.outcome)).font(.callout)
                    }
                    Text("\(entry.id.kind == .formula ? "Formula" : "Cask") · \(versions(entry))")
                        .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
                .padding(.vertical, 3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(entry.id.name), \(entry.id.kind == .formula ? "Formula" : "Cask"), \(Text(status(entry.outcome))), \(versions(entry))"))
                .listRowSeparator(.hidden)
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            DialogFooter {} actions: { DialogDoneButton(action: done) }
        }
        .padding(20).frame(width: 470, height: 380)
    }

    private func status(_ outcome: BrewUpdateReceipt.Outcome) -> LocalizedStringKey {
        switch outcome {
        case .updated: "Updated"
        case .installed: "Installed"
        case .removed: "Removed"
        case .needsAttention: "Needs attention"
        case .unverified: "Unverified"
        case .unchanged: "Unchanged"
        }
    }

    private func versions(_ entry: BrewUpdateReceipt.Entry) -> String {
        let old = entry.before?.joined(separator: ", ")
        let new = entry.after?.joined(separator: ", ")
        if let old, !old.isEmpty, let new, !new.isEmpty { return old == new ? new : "\(old) → \(new)" }
        if let new, !new.isEmpty { return new }
        if let old, !old.isEmpty { return "Previously \(old)" }
        return "Version unavailable"
    }
}
