import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct AppRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var executablePath: String
    public var engineManifestPath: String
    public var prefixPath: String
    public var profilePath: String?
    public var arguments: [String]
    public var workingDirectoryPath: String?

    public init(id: UUID = UUID(), name: String = "New app", executablePath: String = "",
                engineManifestPath: String = "", prefixPath: String = "",
                profilePath: String? = nil, arguments: [String] = [],
                workingDirectoryPath: String? = nil) {
        self.id = id; self.name = name; self.executablePath = executablePath
        self.engineManifestPath = engineManifestPath; self.prefixPath = prefixPath
        self.profilePath = profilePath; self.arguments = arguments
        self.workingDirectoryPath = workingDirectoryPath
    }
}

public struct RuntimeSettings: Codable, Equatable, Sendable {
    public var pythonExecutablePath: String
    public var managerScriptPath: String

    public init(pythonExecutablePath: String = "", managerScriptPath: String = "") {
        self.pythonExecutablePath = pythonExecutablePath
        self.managerScriptPath = managerScriptPath
    }
}

public struct CatalogDocument: Codable, Equatable {
    public var schemaVersion: Int
    public var apps: [AppRecord]
    public var settings: RuntimeSettings
    public init(apps: [AppRecord] = [], settings: RuntimeSettings = .init()) {
        schemaVersion = 1; self.apps = apps; self.settings = settings
    }
}

public enum ZenError: LocalizedError {
    case invalid(String)
    public var errorDescription: String? {
        switch self { case .invalid(let message): return message }
    }
}

public struct CatalogRepository {
    public let fileURL: URL
    public init(fileURL: URL) { self.fileURL = fileURL }

    public func load() throws -> CatalogDocument {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .init() }
        let document = try JSONDecoder().decode(CatalogDocument.self, from: Data(contentsOf: fileURL))
        guard document.schemaVersion == 1 else { throw ZenError.invalid("Unsupported catalog version.") }
        guard Set(document.apps.map(\.id)).count == document.apps.count else {
            throw ZenError.invalid("Catalog contains duplicate app identifiers.")
        }
        return document
    }

    public func save(_ document: CatalogDocument) throws {
        let parent = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(document)
        let staged = parent.appendingPathComponent(".zen-catalog-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: staged) }
        guard FileManager.default.createFile(atPath: staged.path, contents: data,
                                             attributes: [.posixPermissions: 0o600]) else {
            throw ZenError.invalid("Could not stage the catalog in \(parent.path).")
        }
        // Complete all fallible file preparation before the atomic commit. A chmod failure
        // must not publish a new document while the store still reports the old state.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staged.path)
        let result = staged.path.withCString { source in
            fileURL.path.withCString { destination in rename(source, destination) }
        }
        guard result == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    }
}
