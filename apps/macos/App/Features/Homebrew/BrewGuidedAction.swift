import AppKit
import CloakToolsCore
import Foundation

struct BrewReceiptSelection: Decodable, Equatable {
    let stamp: String
    let bundles: [String]
}

struct BrewGuidedAction: Identifiable, Equatable {
    enum Operation: String { case install, update, uninstall }
    enum Choice: Equatable {
        case userInstall, finishUninstall
        case approve(BrewInstallerPackage)
        case replace(BrewInstallerPackage, String, BrewReceiptSelection)
        case remove(String, BrewReceiptSelection)
        case confirmUpdate(String)
        case vendor(String, String)
        case developer(URL?)
        case retry
    }
    let id = UUID()
    let package: BrewPackageID
    let operation: Operation
    let choice: Choice
    let detail: String
    let batch: Bool

    var button: String {
        switch choice {
        case .userInstall: "Install for Me"
        case .approve, .replace, .confirmUpdate: "Update"
        case .remove: "Uninstall"
        case .finishUninstall: "Finish Uninstall"
        case .vendor: operation == .uninstall ? "Open Uninstaller" : "Open Installer"
        case .developer(let url): url == nil ? "Check Status" : "Visit Developer"
        case .retry: "Try Again"
        }
    }
}

enum BrewVendorStatus {
    static func evidence(for info: BrewCaskWorkflow) async -> Set<String> {
        var evidence = Set<String>()
        for identifier in info.bundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier),
               !url.path.contains("/Caskroom/"), let bundle = Bundle(url: url),
               bundle.bundleIdentifier == identifier {
                evidence.insert(identifier + " " + (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))
            }
        }
        let receipts = await Task.detached(priority: .utility) {
            info.receiptIDs.compactMap { id -> String? in
                let task = Process(), out = Pipe()
                task.executableURL = URL(fileURLWithPath: "/usr/sbin/pkgutil")
                task.arguments = ["--pkg-info", id]
                task.standardOutput = out
                task.standardError = FileHandle.nullDevice
                guard (try? task.run()) != nil else { return nil }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                return task.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
            }
        }.value
        evidence.formUnion(receipts)
        return evidence
    }
}
