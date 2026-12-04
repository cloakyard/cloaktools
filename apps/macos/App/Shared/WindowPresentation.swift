import AppKit

@MainActor
enum WindowPresentation {
    static var owner: NSWindow? {
        guard let window = NSApp.keyWindow, window.isVisible, window.canBecomeKey,
              window.level < .popUpMenu else { return nil }
        return window
    }
}

extension NSSavePanel {
    func present(for owner: NSWindow? = WindowPresentation.owner,
                 completion: @escaping (NSApplication.ModalResponse) -> Void) {
        if let owner {
            beginSheetModal(for: owner, completionHandler: completion)
        } else {
            begin(completionHandler: completion)
        }
    }

    func chooseURL(for owner: NSWindow? = WindowPresentation.owner, _ selected: @escaping (URL) -> Void) {
        present(for: owner) { response in
            if response == .OK, let url = self.url { selected(url) }
        }
    }
}

extension NSOpenPanel {
    func chooseURLs(_ selected: @escaping ([URL]) -> Void) {
        present { response in
            if response == .OK { selected(self.urls) }
        }
    }
}

extension NSAlert {
    @discardableResult
    func present(for owner: NSWindow?) async -> NSApplication.ModalResponse {
        if let owner { return await beginSheetModal(for: owner) }
        return runModal()
    }
}
