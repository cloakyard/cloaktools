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

    public var availableCount: Int { (formulae + casks).count { $0.pinned != true } }

    public init(output: String) throws {
        do { self = try JSONDecoder().decode(Self.self, from: Data(output.utf8)) }
        catch { throw BrewError("Homebrew returned an unreadable package list. Try Check for Updates again.") }
    }
}

public enum BrewCommand: Equatable, Sendable {
    case outdated, update, upgrade, previewCleanup, cleanup, storageSizes, advisories

    case authorizedInstaller(BrewInstallerPackage, upgrading: Bool)
    case providers(BrewCommandQuery), keepDependency(BrewPackageID), versionInventory
    case available(BrewPackageKind), installed(BrewPackageKind)
    case install(BrewPackageID), uninstall(BrewPackageID)
    case info(BrewPackageID), dependents(BrewPackageID), upgradePackage(BrewPackageID)
    case previewDependencies, removeDependencies([BrewPackageID])
    case services, service(BrewServiceAction, BrewPackageID)
    case taps, exportTaps, requestedFormulae, addTap(BrewTap)

    var arguments: [String] {
        switch self {
        case .authorizedInstaller(let package, let upgrading):
            ["ruby", "--", Bundle.module.url(forResource: "CloakToolsCask", withExtension: "rb")?.path ?? "",
             upgrading ? "upgrade" : "install", package.id.displayName, package.version, package.digest]
        case .providers(let query): ["which-formula", query.name]
        case .keepDependency(let p): ["tab", "--installed-on-request", "--formula", "--", p.name]
        case .versionInventory: ["info", "--installed", "--json=v2"]
        case .info(let p): ["info", "--json=v2", p.kind.flag, "--", p.name]
        case .dependents(let p): ["uses", "--installed", "--", p.name]
        case .upgradePackage(let p): ["upgrade", p.kind.flag, "--", p.name]
        case .previewDependencies: ["autoremove", "--dry-run"]
        case .removeDependencies(let packages): ["uninstall", "--formula", "--"] + packages.map(\.name)
        case .services: ["services", "list", "--json"]
        case .service(let action, let p): ["services", action.rawValue, p.name]
        case .taps: ["tap"]
        case .exportTaps: ["bundle", "dump", "--taps", "--no-describe", "--file=-"]
        case .requestedFormulae: ["list", "--formula", "--installed-on-request", "--full-name", "-1"]
        case .addTap(let tap): ["tap", "--", tap.name] + [tap.remote].compactMap { $0 }
        case .available(let kind): [kind == .formula ? "formulae" : "casks"]
        case .installed(let kind): ["list", kind.flag, "--full-name", "-1"]
        case .install(let package): ["install", package.kind.flag, "--", package.name]
        case .uninstall(let package): ["uninstall", package.kind.flag, "--", package.name]
        case .outdated: ["outdated", "--json=v2"]
        case .storageSizes: ["info", "--sizes"]
        case .advisories: ["vulns", "--json"]
        case .update: ["update"]
        case .upgrade: ["upgrade"]
        case .previewCleanup: ["cleanup", "--scrub", "--dry-run"]
        case .cleanup: ["cleanup", "--scrub"]
        }
    }

    var outputLimit: Int {
        switch self {
        case .versionInventory: 32 * 1024 * 1024
        case .advisories, .storageSizes, .outdated, .available, .installed, .info, .dependents, .previewDependencies, .services,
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
        let result = try await capture(command, at: executable)
        if case .authorizedInstaller = command, result.status == 125 { throw CancellationError() }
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
        if case .authorizedInstaller = command, arguments[2].isEmpty { throw BrewError("The bundled cask installer is missing.") }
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
        if case .authorizedInstaller = command {
            guard env["HOMEBREW_NO_SUDO", default: ""].isEmpty else {
                throw BrewError("Your Homebrew environment disables administrator operations.")
            }
            env["SUDO_ASKPASS"] = "/usr/bin/false"
            env["HOMEBREW_DEV_CMD_RUN"] = "1"
            env["HOMEBREW_NO_ASK"] = "1"
        }
        env["HOMEBREW_NO_SUDO"] = "1"
        if case .install = command {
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
