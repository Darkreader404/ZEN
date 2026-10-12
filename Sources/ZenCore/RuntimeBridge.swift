import Foundation

public enum RuntimeOperation: Sendable {
    case check, initialize, launch(dryRun: Bool), install(URL)
}

public struct RuntimeRequest: Sendable {
    public var executable: URL
    public var arguments: [String]
    public init(executable: URL, arguments: [String]) {
        self.executable = executable; self.arguments = arguments
    }
}

public enum RuntimeCommand {
    public static func request(settings: RuntimeSettings, record: AppRecord,
                               operation: RuntimeOperation) throws -> RuntimeRequest {
        let python = try path(settings.pythonExecutablePath, label: "Python executable")
        guard FileManager.default.isExecutableFile(atPath: python.path) else {
            throw ZenError.invalid("Choose an existing Python 3 executable in Settings.")
        }
        let manager = try path(settings.managerScriptPath, label: "Runtime manager")
        guard FileManager.default.fileExists(atPath: manager.path) else {
            throw ZenError.invalid("Choose zen_runtime.py in Settings.")
        }
        _ = try path(record.engineManifestPath, label: "Engine manifest")
        var argv = [manager.path, "--engine", record.engineManifestPath]
        switch operation {
        case .check: argv += ["check"]
        case .initialize:
            _ = try path(record.prefixPath, label: "Prefix")
            argv += ["init", "--prefix", record.prefixPath]
        case .launch(let dryRun):
            _ = try path(record.prefixPath, label: "Prefix")
            _ = try path(record.executablePath, label: "Windows executable")
            argv += ["launch", "--prefix", record.prefixPath, "--exe", record.executablePath]
            if dryRun { argv += ["--dry-run"] } else { argv += ["--wait-for-exit"] }
            try appendOptions(record, into: &argv)
            argv += ["--"] + record.arguments
        case .install(let url):
            _ = try path(record.prefixPath, label: "Prefix")
            _ = try path(url.path, label: "Installer")
            let ext = url.pathExtension.lowercased()
            guard ["exe", "msi"].contains(ext) else { throw ZenError.invalid("Choose an EXE or MSI installer.") }
            argv += [ext == "msi" ? "install-msi" : "launch", "--prefix", record.prefixPath,
                     ext == "msi" ? "--msi" : "--exe", url.path, "--wait-for-exit"]
            // An installer uses its own parent directory and arguments, not the game's.
            if let profile = record.profilePath, !profile.isEmpty {
                _ = try path(profile, label: "Graphics profile"); argv += ["--profile", profile]
            }
        }
        guard argv.allSatisfy({ !$0.contains("\0") }) else { throw ZenError.invalid("Arguments contain a NUL byte.") }
        return RuntimeRequest(executable: python, arguments: argv)
    }

    private static func appendOptions(_ record: AppRecord, into argv: inout [String]) throws {
        if let profile = record.profilePath, !profile.isEmpty {
            _ = try path(profile, label: "Graphics profile"); argv += ["--profile", profile]
        }
        if let cwd = record.workingDirectoryPath, !cwd.isEmpty {
            _ = try path(cwd, label: "Working directory"); argv += ["--cwd", cwd]
        }
    }

    private static func path(_ value: String, label: String) throws -> URL {
        guard value.hasPrefix("/"), !value.contains("\0") else {
            throw ZenError.invalid("\(label) needs an absolute path.")
        }
        return URL(fileURLWithPath: value)
    }
}

public struct RuntimeBridge: Sendable {
    public init() {}
    public func execute(_ request: RuntimeRequest,
                        output: @escaping @Sendable (String) async -> Void) async throws -> Int32 {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = request.executable
            process.arguments = request.arguments
            let pipe = Pipe()
            process.standardOutput = pipe; process.standardError = pipe
            try process.run()
            try? pipe.fileHandleForWriting.close()
            // Drain both streams through one pipe; never block the main actor waiting for Wine.
            defer { try? pipe.fileHandleForReading.close() }
            while true {
                let chunk = pipe.fileHandleForReading.readData(ofLength: 4096)
                if chunk.isEmpty { break }
                // Await consumption so a verbose child cannot queue unbounded UI tasks.
                await output(String(decoding: chunk, as: UTF8.self))
            }
            process.waitUntilExit()
            return process.terminationStatus
        }.value
    }
}
