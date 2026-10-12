import CryptoKit
import Foundation

public struct ProgramExecutable: Identifiable, Equatable, Sendable {
    public let url: URL
    public let relativePath: String
    public let isLikelyHelper: Bool
    public var id: String { url.path }
}

public struct ProgramFolderScan: Sendable {
    public let folder: URL
    public let executables: [ProgramExecutable]
    public let suggestedExecutable: URL?
    public let wasLimited: Bool
}

/// Import discovery stays inside the selected folder. It never runs an executable.
public enum ProgramFolderImporter {
    public static func scan(_ selectedFolder: URL, maximumEntries: Int = 12_000,
                            maximumDepth: Int = 6) throws -> ProgramFolderScan {
        let manager = FileManager.default
        let folder = selectedFolder.standardizedFileURL.resolvingSymlinksInPath()
        guard selectedFolder.isFileURL, maximumEntries > 0, maximumDepth > 0,
              (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            throw ZenError.invalid("Choose an existing program folder.")
        }
        var limited = false
        guard let enumerator = manager.enumerator(at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in limited = true; return true }) else {
            throw ZenError.invalid("This program folder could not be read.")
        }
        var found: [ProgramExecutable] = []
        var count = 0
        for case let discovered as URL in enumerator {
            try Task<Never, Never>.checkCancellation()
            count += 1
            if count > maximumEntries { limited = true; break }
            let item = discovered.standardizedFileURL
            guard let values = try? discovered.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]) else {
                limited = true; enumerator.skipDescendants(); continue
            }
            // Directory and EXE links are omitted, including links to another prefix.
            guard values.isSymbolicLink != true, contains(item.resolvingSymlinksInPath(), in: folder) else {
                enumerator.skipDescendants(); continue
            }
            let relative = relativePath(item, in: folder)
            let depth = relative.split(separator: "/").count
            if values.isDirectory == true, depth >= maximumDepth {
                limited = true; enumerator.skipDescendants(); continue
            }
            guard depth <= maximumDepth, values.isRegularFile == true,
                  item.pathExtension.lowercased() == "exe" else { continue }
            found.append(ProgramExecutable(url: item, relativePath: relative,
                                            isLikelyHelper: likelyHelper(relative)))
        }
        found.sort {
            if $0.isLikelyHelper != $1.isLikelyHelper { return !$0.isLikelyHelper }
            let leftDepth = $0.relativePath.split(separator: "/").count
            let rightDepth = $1.relativePath.split(separator: "/").count
            if leftDepth != rightDepth { return leftDepth < rightDepth }
            return $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
        }
        let plausible = found.filter { !$0.isLikelyHelper }
        // An incomplete scan or multiple plausible programs always needs a choice.
        let suggested = !limited && plausible.count == 1 ? plausible[0].url : nil
        return ProgramFolderScan(folder: folder, executables: found,
                                 suggestedExecutable: suggested, wasLimited: limited)
    }

    /// Builds an unsaved draft. The catalog changes only when the editor saves it.
    public static func makeDraft(executable selectedExecutable: URL, folder selectedFolder: URL,
                                 apps: [AppRecord], preferredAppID: UUID?,
                                 prefixesRoot: URL) throws -> AppRecord {
        let lexicalFolder = selectedFolder.standardizedFileURL
        let folder = lexicalFolder.resolvingSymlinksInPath()
        let originalExecutable = selectedExecutable.standardizedFileURL
        let executable = originalExecutable.resolvingSymlinksInPath()
        let values = try? originalExecutable.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        let linkBoundary = contains(originalExecutable, in: lexicalFolder) ? lexicalFolder : folder
        guard originalExecutable.isFileURL, originalExecutable.pathExtension.lowercased() == "exe",
              values?.isRegularFile == true, values?.isSymbolicLink != true,
              contains(executable, in: folder),
              noLinkedComponents(originalExecutable, below: linkBoundary) else {
            throw ZenError.invalid("Choose an existing .exe inside the selected program folder. Linked files and folders are skipped.")
        }
        var record = AppRecord()
        let genericFolderNames = ["bin", "binaries", "x64", "x86", "win64", "win32", "drive_c", "program files", "program files (x86)"]
        record.name = genericFolderNames.contains(folder.lastPathComponent.lowercased())
            ? executable.deletingPathExtension().lastPathComponent : folder.lastPathComponent
        record.executablePath = executable.path
        record.workingDirectoryPath = executable.deletingLastPathComponent().path
        let manager = FileManager.default
        var prefix = prefixesRoot.appendingPathComponent(record.id.uuidString)
        while manager.fileExists(atPath: prefix.path) || apps.contains(where: { $0.prefixPath == prefix.path }) {
            record.id = UUID(); prefix = prefixesRoot.appendingPathComponent(record.id.uuidString)
        }
        record.prefixPath = prefix.path

        // Reuse a bottle only when its ready marker matches a catalog entry's engine.
        // Selection alone must never attach an unrelated portable program to that bottle.
        var engineCache: [String: EngineIdentity] = [:]
        func engine(_ path: String) -> EngineIdentity? {
            if let cached = engineCache[path] { return cached }
            guard let identity = reusableEngine(path) else { return nil }
            engineCache[path] = identity
            return identity
        }
        let matching = apps.compactMap { app -> (AppRecord, URL)? in
            guard absolutePath(app.prefixPath), !app.engineManifestPath.isEmpty else { return nil }
            let prefix = URL(fileURLWithPath: app.prefixPath).standardizedFileURL.resolvingSymlinksInPath()
            guard contains(executable.resolvingSymlinksInPath(), in: prefix),
                  let identity = engine(app.engineManifestPath), readyPrefix(prefix, identity: identity) else { return nil }
            return (app, prefix)
        }
        if Set(matching.map { $0.1.path }).count == 1, let owner = matching.first {
            record.prefixPath = owner.1.path
            record.engineManifestPath = owner.0.engineManifestPath
        } else if let preferred = apps.first(where: { $0.id == preferredAppID }),
                  engine(preferred.engineManifestPath) != nil {
            record.engineManifestPath = preferred.engineManifestPath
        }
        return record
    }

    private static func contains(_ item: URL, in folder: URL) -> Bool {
        let parent = folder.standardizedFileURL.pathComponents
        let child = item.standardizedFileURL.pathComponents
        return child.count > parent.count && child.starts(with: parent)
    }

    private static func relativePath(_ item: URL, in folder: URL) -> String {
        item.pathComponents.dropFirst(folder.pathComponents.count).joined(separator: "/")
    }

    private static func noLinkedComponents(_ executable: URL, below folder: URL) -> Bool {
        guard contains(executable, in: folder) else { return false }
        var current = folder
        for component in executable.pathComponents.dropFirst(folder.pathComponents.count) {
            current.appendPathComponent(component)
            guard (try? current.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return false }
        }
        return true
    }

    private static func likelyHelper(_ relativePath: String) -> Bool {
        let parts = relativePath.lowercased().split(separator: "/").map(String.init)
        let name = URL(fileURLWithPath: relativePath).deletingPathExtension().lastPathComponent.lowercased()
        let helperDirectories = ["redist", "_redist", "_commonredist", "redistributables", "installers", "prerequisites", "prereqs"]
        if parts.dropLast().contains(where: { helperDirectories.contains($0) }) { return true }
        let exact = ["setup", "install", "installer", "update", "updater", "uninstall", "maintenancetool", "dxsetup", "cefsubprocess"]
        return exact.contains(name) || ["unins", "vcredist", "vc_redist", "crashreport", "crashhandler", "unitycrashhandler"].contains(where: name.hasPrefix)
    }

    private struct EngineIdentity {
        let id: String
        let manifestHash: String
    }

    private static func absolutePath(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.contains("\0")
    }

    private static func jsonData(_ url: URL) -> (Data, [String: Any])? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= 1_048_576, let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (data, json)
    }

    private static func reusableEngine(_ path: String) -> EngineIdentity? {
        guard absolutePath(path), let (data, json) = jsonData(URL(fileURLWithPath: path)),
              json["schema_version"] as? Int == 1,
              let id = json["engine_id"] as? String, !id.isEmpty,
              let version = json["version"] as? String, !version.isEmpty else { return nil }
        guard json["provider"] == nil || json["provider"] is String else { return nil }
        let provider = json["provider"] as? String ?? "wine"
        guard ["wine", "crossover"].contains(provider),
              provider != "crossover" || json["bottle_template"] as? String == "win10_64",
              let specs = json["executables"] as? [String: [String: Any]] else { return nil }
        if let prefix = json["host_argv_prefix"] {
            guard let arguments = prefix as? [String], arguments.allSatisfy({ !$0.contains("\0") }) else { return nil }
            if let host = arguments.first {
                guard absolutePath(host), FileManager.default.isExecutableFile(atPath: host),
                      (try? URL(fileURLWithPath: host).resolvingSymlinksInPath()
                        .resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
            }
        }
        if let environment = json["environment"] {
            guard let values = environment as? [String: String], values.allSatisfy({ key, value in
                !key.isEmpty && !key.contains("=") && !key.contains("\0") && !value.contains("\0") &&
                !["WINEPREFIX", "WINEARCH"].contains(key) &&
                (provider != "crossover" || !["CX_BOTTLE", "CX_BOTTLE_PATH", "CX_MANAGED_BOTTLE_PATH", "CX_INITIALIZED", "CX_BOTTLE_LOCKED"].contains(key))
            }) else { return nil }
        }
        let required = provider == "crossover" ? ["wine", "wineserver", "cxbottle"] : ["wine", "wineserver"]
        for name in required {
            guard let spec = specs[name], let executablePath = spec["path"] as? String, absolutePath(executablePath),
                  FileManager.default.isExecutableFile(atPath: executablePath),
                  let expected = spec["sha256"] as? String, expected.count == 64,
                  expected.allSatisfy({ "0123456789abcdef".contains($0) }),
                  fileHash(URL(fileURLWithPath: executablePath)) == expected else { return nil }
        }
        return EngineIdentity(id: id, manifestHash: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }

    private static func fileHash(_ url: URL) -> String? {
        // Runtime entrypoints may be symlinks, just as in the runtime manager.
        let target = url.resolvingSymlinksInPath()
        guard (try? target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let handle = try? FileHandle(forReadingFrom: target) else { return nil }
        defer { try? handle.close() }
        var hash = SHA256()
        do {
            while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty {
                try Task<Never, Never>.checkCancellation()
                hash.update(data: data)
            }
            return hash.finalize().map { String(format: "%02x", $0) }.joined()
        } catch { return nil }
    }

    private static func readyPrefix(_ prefix: URL, identity: EngineIdentity) -> Bool {
        let marker = prefix.appendingPathComponent(".zen-prefix.json")
        guard (try? marker.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let (_, json) = jsonData(marker) else { return false }
        return json.count == 4 && json["schema_version"] as? Int == 1 &&
            json["state"] as? String == "ready" && json["engine_id"] as? String == identity.id &&
            json["manifest_sha256"] as? String == identity.manifestHash
    }
}
