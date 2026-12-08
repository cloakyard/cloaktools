import Foundation

public struct BrewPackage: Decodable, Equatable, Sendable {
    public let name: String
    public let installedVersions: [String]
    public let currentVersion: String
    public let pinned: Bool?

    enum CodingKeys: String, CodingKey {
        case name, pinned
        case installedVersions = "installed_versions"
        case currentVersion = "current_version"
    }
}

public struct BrewUpdates: Decodable, Equatable, Sendable {
    public let formulae: [BrewPackage]
    public let casks: [BrewPackage]

    public var pinnedCount: Int { (formulae + casks).count { $0.pinned == true } }
    public var availableCount: Int { formulae.count + casks.count - pinnedCount }

    public init(output: String) throws {
        do { self = try JSONDecoder().decode(Self.self, from: Data(output.utf8)) }
        catch { throw BrewError("Homebrew returned an unreadable package list. Try Check for Updates again.") }
    }
}

public enum BrewCommand: Equatable, Sendable {
    case outdated, update, upgrade, previewCleanup, cleanup, storageSizes, advisories

    case authorizedInstaller(BrewInstallerPackage, upgrading: Bool)
    case installedPlan(BrewPackageID), reviewReceipts(BrewPackageID, String), removeReceipts(BrewPackageID, String, String)
    case replaceInstaller(BrewInstallerPackage, previous: String, stamp: String)
    case vendor(BrewPackageID, version: String, path: String, uninstall: Bool)
    case installForMe(BrewPackageID), previewUninstall(BrewPackageID)
    case adoptionCandidates, adopt(BrewAdoption)
    case providers(BrewCommandQuery), keepDependency(BrewPackageID), versionInventory
    case available(BrewPackageKind), installed(BrewPackageKind)
    case install(BrewPackageID), uninstall(BrewPackageID)
    case info(BrewPackageID), dependents(BrewPackageID), upgradePackage(BrewPackageID)
    case previewDependencies, removeDependencies([BrewPackageID])
    case services, service(BrewServiceAction, BrewPackageID)
    case taps, exportTaps, requestedFormulae, addTap(BrewTap)

    private var runner: [String] {
        let resource = switch self {
        case .adoptionCandidates, .adopt: "BrewAdoption"
        default: "CloakToolsCask"
        }
        return ["ruby", "--", Bundle.module.url(forResource: resource, withExtension: "rb")?.path ?? ""]
    }

    var arguments: [String] {
        switch self {
        case .adoptionCandidates: return runner + ["list"]
        case .adopt(let match): return runner + ["adopt", match.package.name, match.scope, match.id]
        case .installedPlan(let p): return runner + ["plan", p.name]
        case .reviewReceipts(let p, let version): return runner + ["review", p.name, version]
        case .removeReceipts(let p, let version, let stamp): return runner + ["remove", p.name, version, stamp]
        case .replaceInstaller(let p, let old, let stamp):
            return runner + ["replace", p.id.displayName, p.version, p.digest, stamp, old]
        case .vendor(let p, let version, let path, let uninstall):
            return runner + [uninstall ? "vendor-uninstall" : "vendor-install", p.name, version, path]
        case .installForMe(let p):
            return ["install", "--cask", "--appdir=" + FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path, "--", p.name]
        case .previewUninstall(let p): return ["uninstall", "--dry-run", p.kind.flag, "--", p.name]
        case .authorizedInstaller(let package, let upgrading):
            return runner + [
             upgrading ? "upgrade" : "install", package.id.displayName, package.version, package.digest]
        case .providers(let query): return ["which-formula", query.name]
        case .keepDependency(let p): return ["tab", "--installed-on-request", "--formula", "--", p.name]
        case .versionInventory: return ["info", "--installed", "--json=v2"]
        case .info(let p): return ["info", "--json=v2", p.kind.flag, "--", p.name]
        case .dependents(let p): return ["uses", "--installed", "--", p.name]
        case .upgradePackage(let p): return ["upgrade", p.kind.flag, "--", p.name]
        case .previewDependencies: return ["autoremove", "--dry-run"]
        case .removeDependencies(let packages): return ["uninstall", "--formula", "--"] + packages.map(\.name)
        case .services: return ["services", "list", "--json"]
        case .service(let action, let p): return ["services", action.rawValue, p.name]
        case .taps: return ["tap"]
        case .exportTaps: return ["bundle", "dump", "--taps", "--no-describe", "--file=-"]
        case .requestedFormulae: return ["list", "--formula", "--installed-on-request", "--full-name", "-1"]
        case .addTap(let tap): return ["tap", "--", tap.name] + [tap.remote].compactMap { $0 }
        case .available(let kind): return [kind == .formula ? "formulae" : "casks"]
        case .installed(let kind): return ["list", kind.flag, "--full-name", "-1"]
        case .install(let package): return ["install", package.kind.flag, "--", package.name]
        case .uninstall(let package): return ["uninstall", package.kind.flag, "--", package.name]
        case .outdated: return ["outdated", "--json=v2"]
        case .storageSizes: return ["info", "--sizes"]
        case .advisories: return ["vulns", "--json"]
        case .update: return ["update"]
        case .upgrade: return ["upgrade"]
        case .previewCleanup: return ["cleanup", "--scrub", "--dry-run"]
        case .cleanup: return ["cleanup", "--scrub"]
        }
    }

    var usesCaskRunner: Bool {
        switch self {
        case .installedPlan, .reviewReceipts, .removeReceipts, .replaceInstaller, .vendor, .authorizedInstaller,
             .adoptionCandidates, .adopt: true
        default: false
        }
    }

    var requestsAdministrator: Bool {
        switch self {
        case .removeReceipts, .replaceInstaller, .authorizedInstaller: true
        default: false
        }
    }

    var isInstall: Bool {
        switch self {
        case .install, .installForMe, .adopt: true
        default: false
        }
    }

    var outputLimit: Int {
        switch self {
        case .versionInventory: 32 * 1024 * 1024
        case .adoptionCandidates, .advisories, .storageSizes, .outdated, .available, .installed, .info, .dependents, .previewDependencies, .services,
             .taps, .exportTaps, .requestedFormulae: 4_194_304
        default: 32_768
        }
    }
}

struct BrewError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

public enum Homebrew {
    public static func executable() -> URL? {
        let env = ProcessInfo.processInfo.environment
        var paths = ["/opt/homebrew/bin", "/usr/local/bin"]
        if let prefix = env["HOMEBREW_PREFIX"], prefix.hasPrefix("/") { paths.append(prefix + "/bin") }
        paths += (env["PATH"] ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return executable(in: paths)
    }

    static func executable(in directories: [String]) -> URL? {
        for directory in directories {
            let file = URL(fileURLWithPath: directory).appendingPathComponent("brew")
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory),
               !isDirectory.boolValue, FileManager.default.isExecutableFile(atPath: file.path) { return file }
        }
        return nil
    }

    /// Keep subprocess output in memory. Drain both pipes even after the display limit
    /// so a long upgrade or a noisy tap cannot block waiting for a pipe reader.
    public static func run(_ command: BrewCommand, at executable: URL) async throws -> String {
        if case .installForMe = command {
            let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard folder.resolvingSymlinksInPath().standardizedFileURL.path == folder.standardizedFileURL.path else {
                throw BrewError("Your personal Applications folder points to another location.")
            }
        }
        let result = try await capture(command, at: executable)
        if command.usesCaskRunner, result.status == 125 { throw CancellationError() }
        if case .providers = command, result.status == 1, result.output.isEmpty, result.diagnostic.isEmpty { return "" }
        guard result.status == 0 else {
            let detail = result.diagnostic.isEmpty ? result.output : result.diagnostic
            throw BrewError(detail.isEmpty ? "Homebrew stopped with exit code \(result.status)." : String(detail.suffix(2_000)))
        }
        return result.output
    }

    public static func checkAdvisories(at executable: URL) async throws -> BrewAdvisoryReport {
        let result = try await capture(.advisories, at: executable)
        return try BrewAdvisoryReport(output: result.output, diagnostic: result.diagnostic, status: result.status)
    }

    private static func capture(_ command: BrewCommand, at executable: URL) async throws
        -> (output: String, diagnostic: String, status: Int32) {
        let process = Process()
        process.executableURL = executable
        let arguments = command.arguments
        if command.usesCaskRunner, arguments[2].isEmpty { throw BrewError("The bundled cask installer is missing.") }
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = executable.deletingLastPathComponent().path + ":" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        env["LC_ALL"] = "en_US.UTF-8"
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["HOMEBREW_NO_ANALYTICS"] = "1"
        env["HOMEBREW_NO_AUTOREMOVE"] = "1"
        env["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["HOMEBREW_NO_COLOR"] = "1"
        if command.requestsAdministrator {
            guard env["HOMEBREW_NO_SUDO", default: ""].isEmpty else {
                throw BrewError("Your Homebrew environment disables administrator operations.")
            }
            env["SUDO_ASKPASS"] = "/usr/bin/false"

            env["HOMEBREW_NO_ASK"] = "1"
        }
        if command.usesCaskRunner { env["HOMEBREW_DEV_CMD_RUN"] = "1" }
        env["HOMEBREW_NO_SUDO"] = "1"
        if command.isInstall {
            env["HOMEBREW_NO_INSTALL_UPGRADE"] = "1"
            env["HOMEBREW_NO_ASK"] = "1"
        }
        env["GIT_TERMINAL_PROMPT"] = "0"
        process.environment = env
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        let exit = AsyncStream<Int32>.makeStream()
        process.terminationHandler = { child in
            exit.continuation.yield(child.terminationStatus)
            exit.continuation.finish()
        }
        try process.run()
        async let stdout = readTail(out.fileHandleForReading, limit: command.outputLimit)
        async let stderr = readTail(err.fileHandleForReading, limit: 4_096)
        var status: Int32 = -1
        for await code in exit.stream { status = code }
        let (output, diagnostic) = try await (stdout, stderr)
        return (output, diagnostic, status)
    }

    private static func readTail(_ handle: FileHandle, limit: Int) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                defer { try? handle.close() }
                do {
                    var data = Data()
                    var truncated = false
                    while let chunk = try handle.read(upToCount: 32_768), !chunk.isEmpty {
                        data.append(chunk)
                        if data.count > limit {
                            truncated = true
                            data.removeFirst(data.count - limit)
                        }
                    }
                    let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: truncated ? "…\n" + text : text)
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
}
