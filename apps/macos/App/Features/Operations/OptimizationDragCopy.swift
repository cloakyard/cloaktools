import AppKit
import CloakToolsCore
import SwiftUI
import UniformTypeIdentifiers

/// Accept local file URLs supplied by Finder.
struct OptimizationDropFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .fileURL) { data in
            guard let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
            return Self(url: url)
        }
    }
}

extension View {
    func optimizationFileDrop(isEnabled: Bool = true, targeted: Binding<Bool>,
                              perform: @escaping ([URL]) -> Void) -> some View {
        dropDestination(for: OptimizationDropFile.self, isEnabled: isEnabled) { files, session in
            guard isEnabled, !files.isEmpty, files.count == session.itemsCount else { return }
            perform(files.map(\.url))
        }
        .onDropSessionUpdated { session in
            targeted.wrappedValue = isEnabled && (session.phase == .entering || session.phase == .active)
        }
    }
}

struct OptimizationDragHandle: View {
    let result: OptimizedMedia
    var body: some View {
        Image(systemName: "hand.draw")
            .font(.title3).foregroundStyle(.secondary)
            .frame(width: 28, height: 28).contentShape(.rect)
            .onDrag { Self.copyProvider(for: result) } preview: { Label(result.filename, systemImage: "doc") }
            .help("Drag the optimized copy to Finder or another app")
            .accessibilityLabel("Drag " + result.filename)
    }

    static func copyProvider(for result: OptimizedMedia) -> NSItemProvider {
        let provider = NSItemProvider()
        let type = UTType(filenameExtension: result.previewURL.pathExtension) ?? .data
        provider.suggestedName = result.filename
        provider.registerFileRepresentation(forTypeIdentifier: type.identifier, fileOptions: [], visibility: .all) { completion in
            // Retain the preview lease with the provider. The receiver gets a copy of the measured file.
            completion(result.previewURL, false, nil)
            return nil
        }
        return provider
    }
}
