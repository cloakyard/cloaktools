import CloakToolsCore
import SwiftUI

/// Keep the same hit area when a package changes state in a search result.
struct BrewPackageActionButton: View {
    enum Kind: CaseIterable {
        case install, uninstall, update, review, keep

        var symbol: String {
            switch self {
            case .install: "arrow.down.circle"
            case .uninstall: "trash"
            case .update: "arrow.up.circle"
            case .review: "doc.text.magnifyingglass"
            case .keep: "checkmark.shield"
            }
        }

        func title(for package: BrewPackageID) -> String {
            switch self {
            case .install: String(localized: "Install \(package.name) \(package.kind.rawValue)")
            case .uninstall: String(localized: "Uninstall \(package.name) \(package.kind.rawValue)…")
            case .update: String(localized: "Update \(package.name)")
            case .review: String(localized: "Review action for \(package.name)…")
            case .keep: String(localized: "Keep \(package.name) installed during future cleanups")
            }
        }
    }

    let kind: Kind
    let package: BrewPackageID
    let action: () -> Void

    init(_ kind: Kind, package: BrewPackageID, action: @escaping () -> Void) {
        self.kind = kind
        self.package = package
        self.action = action
    }

    var body: some View {
        let title = kind.title(for: package)
        Button(action: action) {
            Label(title, systemImage: kind.symbol)
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(width: 28, height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(kind == .uninstall ? Color.secondary : Color.accentColor)
        .help(title)
        .accessibilityLabel(Text(title))
    }
}
