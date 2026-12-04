import Darwin
import Foundation

/// A Finder selection is captured once. Both the preview and the eventual move refer to this file.
public struct SmartRenameFile: Identifiable, Sendable {
    public static let maximumFiles = 32
    public let source: URL
    public let originalStem: String
    public let suffix: String
    private let stamp: WatchedMedia.Stamp
    private let caseSensitive: Bool
    public var id: URL { source }

    public static func capture(_ urls: [URL]) throws -> [Self] {
        guard (1...maximumFiles).contains(urls.count) else { throw SmartRenameError.selection }
        var seen = Set<URL>()
        return try urls.map { url in
            try Task.checkCancellation()
            guard url.isFileURL, [nil, "", "localhost"].contains(url.host),
                  !url.lastPathComponent.hasPrefix("."), !url.lastPathComponent.isEmpty,
                  seen.insert(url.standardizedFileURL).inserted,
                  let stamp = try? WatchedMedia.stamp(url) else { throw SmartRenameError.selection }
            let name = url.lastPathComponent
            let compound = [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst"].first { name.lowercased().hasSuffix($0) }
            let suffix = compound.map { String(name.suffix($0.count)) } ?? (url.pathExtension.isEmpty ? "" : "." + url.pathExtension)
            let caseSensitive = try url.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames
            return Self(source: url, originalStem: String(name.dropLast(suffix.count)), suffix: suffix,
                        stamp: stamp, caseSensitive: caseSensitive == true)
        }
    }

    public func destination(for stem: String) throws -> URL {
        try SafeOutput.validate(stem: stem)
        guard (stem + suffix).utf8.count <= Int(NAME_MAX),
              !suffix.isEmpty || !stem.contains(".") else { throw SmartRenameError.extensionChange }
        return source.deletingLastPathComponent().appendingPathComponent(stem + suffix, isDirectory: false)
    }

    /// Compare names using the source volume's case behavior, including proposals that do not exist yet.
    public func destinationKey(_ url: URL) -> String {
        let path = url.standardizedFileURL.path
        return caseSensitive ? path : path.lowercased()
    }

    /// Number colliding model suggestions before showing them. User edits are always applied verbatim.
    public func suggestedStem(_ proposed: String, reserving reserved: Set<String>) throws -> String {
        _ = try destination(for: proposed)
        let sourceKey = destinationKey(source)
        for index in 1...1000 {
            try Task.checkCancellation()
            let number = index == 1 ? "" : " \(index)"
            var base = proposed
            while (base + number).utf8.count > 120 { base.removeLast() }
            let stem = base + number
            let target = try destination(for: stem)
            let key = destinationKey(target)
            guard !reserved.contains(key) else { continue }
            if key == sourceKey { return stem }
            var info = stat()
            if lstat(target.path, &info) != 0 {
                let code = errno
                guard code == ENOENT else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
                return stem
            }
        }
        throw SmartRenameError.occupied
    }

    public func checkUnchanged() throws {
        guard (try? WatchedMedia.stamp(source)) == stamp else { throw SmartRenameError.changed }
    }

    /// Never substitute a numbered name after review. RENAME_EXCL protects even dangling links
    /// and destinations that appear between review and confirmation.
    public func rename(to stem: String) throws -> URL {
        let target = try destination(for: stem)
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var result: Result<URL, Error>?
        coordinator.coordinate(writingItemAt: source, options: .forMoving, writingItemAt: target, options: [],
                               error: &coordinationError) { from, to in
            result = Result {
                try Task.checkCancellation()
                guard from.path == source.path, to.path == target.path else { throw SmartRenameError.changed }
                try checkUnchanged()
                guard stem != originalStem else { return source }
                let status = from.withUnsafeFileSystemRepresentation { old in
                    to.withUnsafeFileSystemRepresentation { new in renamex_np(old!, new!, UInt32(RENAME_EXCL)) }
                }
                guard status == 0 else {
                    let code = errno
                    if code == EEXIST { throw SmartRenameError.occupied }
                    throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
                }
                coordinator.item(at: from, didMoveTo: to)
                return target
            }
        }
        if let result { return try result.get() }
        throw coordinationError ?? CocoaError(.fileWriteUnknown) as NSError
    }
}

public enum SmartRenameError: LocalizedError {
    case selection, extensionChange, changed, occupied
    public var errorDescription: String? {
        switch self {
        case .selection: "Choose 1–32 distinct regular files. Hidden filenames, folders and symbolic links are excluded."
        case .extensionChange: "Choose a shorter name that keeps the original extension."
        case .changed: "This file moved or changed. Select it again in Finder to start a new review."
        case .occupied: "That name is already in use in this folder. Edit the proposed name and try again."
        }
    }
}
