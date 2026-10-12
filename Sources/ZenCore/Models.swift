import Foundation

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
        try encoder.encode(document).write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
