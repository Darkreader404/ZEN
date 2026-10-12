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
            var decoder = UTF8OutputDecoder()
            while true {
                // readData(ofLength:) can wait for the requested length or EOF on a pipe.
                // availableData delivers a short progress message while the child is still running.
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                // Await consumption so a verbose child cannot queue unbounded UI tasks.
                let text = decoder.decode(chunk)
                if !text.isEmpty { await output(text) }
            }
            let finalText = decoder.finish()
            if !finalText.isEmpty { await output(finalText) }
            process.waitUntilExit()
            return process.terminationStatus
        }.value
    }
}

/// Retains only a potentially valid, incomplete UTF-8 scalar between pipe reads.
/// A scalar has at most four bytes, so pending storage never exceeds three bytes.
private struct UTF8OutputDecoder {
    private var pending: [UInt8] = []

    mutating func decode(_ data: Data) -> String {
        var bytes = pending
        bytes.append(contentsOf: data)
        pending.removeAll(keepingCapacity: true)
        guard !bytes.isEmpty else { return "" }

        var completeEnd = bytes.count
        // The only incomplete scalar can start within the final four bytes.
        for index in stride(from: bytes.count - 1, through: max(0, bytes.count - 4), by: -1) {
            let lead = bytes[index]
            if (0x80...0xBF).contains(lead) { continue }
            let width: Int
            switch lead {
            case 0xC2...0xDF: width = 2
            case 0xE0...0xEF: width = 3
            case 0xF0...0xF4: width = 4
            default: width = 0
            }
            let present = bytes.count - index
            if width > present && validPartialScalar(bytes[index...]) {
                pending = Array(bytes[index...])
                completeEnd = index
            }
            break
        }
        return String(decoding: bytes[..<completeEnd], as: UTF8.self)
    }

    mutating func finish() -> String {
        // At EOF an unfinished scalar is malformed output; preserve replacement semantics.
        let result = String(decoding: pending, as: UTF8.self)
        pending.removeAll(keepingCapacity: true)
        return result
    }

    private func validPartialScalar(_ bytes: ArraySlice<UInt8>) -> Bool {
        guard bytes.count > 1 else { return true }
        let lead = bytes[bytes.startIndex]
        let second = bytes[bytes.index(after: bytes.startIndex)]
        // Reject overlong encodings, surrogates, and scalars above U+10FFFF immediately.
        switch lead {
        case 0xE0: return second >= 0xA0
        case 0xED: return second <= 0x9F
        case 0xF0: return second >= 0x90
        case 0xF4: return second <= 0x8F
        default: return true
        }
    }
}
