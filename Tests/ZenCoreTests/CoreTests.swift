import Foundation
import CryptoKit
import ZenCore

@MainActor final class CoreChecks {
    var cleanups: [() -> Void] = []
    func addTeardownBlock(_ cleanup: @escaping () -> Void) { cleanups.append(cleanup) }
    func cleanup() { cleanups.reversed().forEach { $0() }; cleanups.removeAll() }
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ZEN tests \(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url.standardizedFileURL.resolvingSymlinksInPath()
    }
    private func fixture() throws -> (RuntimeSettings, AppRecord) {
        let base = try directory()
        let manager = base.appendingPathComponent("manager.py")
        try Data().write(to: manager)
        return (RuntimeSettings(pythonExecutablePath: "/usr/bin/true", managerScriptPath: manager.path),
                AppRecord(name: "Game", executablePath: base.appendingPathComponent("Game $(literal).exe").path,
                          engineManifestPath: base.appendingPathComponent("engine.json").path,
                          prefixPath: base.appendingPathComponent("prefix").path,
                          arguments: ["two words", "; literal", "日本語"]))
    }
    func testCatalogRoundTripAndPermissions() throws {
        let root = try directory()
        let repo = CatalogRepository(fileURL: root.appendingPathComponent("support/catalog.json"))
        let document = CatalogDocument(apps: [AppRecord(name: "日本語 app", arguments: ["a b"])],
                                       settings: .init(pythonExecutablePath: "/python", managerScriptPath: "/manager"))
        try repo.save(document)
        expectEqual(try repo.load(), document)
        let attributes = try FileManager.default.attributesOfItem(atPath: repo.fileURL.path)
        expectEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }
    func testUnknownCatalogAndDuplicateIDsAreRejected() throws {
        let root = try directory()
        let repo = CatalogRepository(fileURL: root.appendingPathComponent("catalog.json"))
        var document = CatalogDocument(); document.schemaVersion = 2
        try repo.save(document)
        expectThrows(try repo.load())
        let record = AppRecord(); document = CatalogDocument(apps: [record, record])
        try repo.save(document)
        expectThrows(try repo.load())
    }
    func testLaunchPreservesArgvAndWaitsForPrefix() throws {
        let (settings, record) = try fixture()
        let command = try RuntimeCommand.request(settings: settings, record: record, operation: .launch(dryRun: false))
        expectEqual(command.executable.path, "/usr/bin/true")
        expectTrue(command.arguments.contains(record.executablePath))
        expectTrue(command.arguments.contains("--wait-for-exit"))
        expectEqual(Array(command.arguments.suffix(4)), ["--", "two words", "; literal", "日本語"])
    }
    func testDryRunDoesNotRequestRuntimeWait() throws {
        let (settings, record) = try fixture()
        let command = try RuntimeCommand.request(settings: settings, record: record, operation: .launch(dryRun: true))
        expectTrue(command.arguments.contains("--dry-run"))
        expectFalse(command.arguments.contains("--wait-for-exit"))
    }
    func testInstallerDoesNotInheritGameArgumentsOrWorkingDirectory() throws {
        let (settings, original) = try fixture()
        var record = original; record.workingDirectoryPath = "/Game working directory"
        let command = try RuntimeCommand.request(settings: settings, record: record, operation: .install(URL(fileURLWithPath: "/Installer folder/setup.msi")))
        expectTrue(command.arguments.contains("install-msi"))
        expectTrue(command.arguments.contains("/Installer folder/setup.msi"))
        expectFalse(command.arguments.contains("--cwd"))
        expectFalse(command.arguments.contains("two words"))
    }
    func testRelativeAndNULPathsAreRefused() throws {
        let (settings, original) = try fixture()
        var record = original; record.prefixPath = "relative"
        expectThrows(try RuntimeCommand.request(settings: settings, record: record, operation: .initialize))
        record = original; record.arguments = ["bad\0argument"]
        expectThrows(try RuntimeCommand.request(settings: settings, record: record, operation: .launch(dryRun: false)))
    }
    @MainActor func testCorruptCatalogIsNotOverwritten() throws {
        let file = try directory().appendingPathComponent("catalog.json")
        let original = Data("broken catalog".utf8); try original.write(to: file)
        let store = LauncherStore(fileURL: file)
        let originalSettings = store.settings
        expectFalse(store.add(AppRecord(name: "New app")))
        expectFalse(store.saveSettings(.init(pythonExecutablePath: "/python", managerScriptPath: "/manager")))
        expectEqual(try Data(contentsOf: file), original)
        expectTrue(store.apps.isEmpty)
        expectEqual(store.settings, originalSettings)
    }
    @MainActor func testPartialAndBlankSettingsSurviveReload() throws {
        let file = try directory().appendingPathComponent("catalog.json")
        let repository = CatalogRepository(fileURL: file)
        let partial = RuntimeSettings(pythonExecutablePath: "", managerScriptPath: "/Custom manager/zen_runtime.py")
        try repository.save(CatalogDocument(settings: partial))
        let store = LauncherStore(fileURL: file)
        expectEqual(store.settings, partial)

        let blank = RuntimeSettings()
        store.saveSettings(blank)
        expectEqual(LauncherStore(fileURL: file).settings, blank)
        expectEqual(try repository.load().settings, blank)
    }
    @MainActor func testFailedSavesPreserveStateAndAllowRetry() throws {
        let root = try directory()
        let support = root.appendingPathComponent("support")
        let file = support.appendingPathComponent("catalog.json")
        let store = LauncherStore(fileURL: file)
        let original = AppRecord(name: "Saved app")
        expectTrue(store.add(original))
        let originalSettings = store.settings
        let originalData = try Data(contentsOf: file)

        // Fail writes deterministically, including when tests run with elevated privileges.
        // Replacing the parent with a file is more reliable than changing permissions.
        let preserved = root.appendingPathComponent("preserved support")
        try FileManager.default.moveItem(at: support, to: preserved)
        try Data("not a directory".utf8).write(to: support)

        var changed = original; changed.name = "Unsaved edit"
        let changedSettings = RuntimeSettings(pythonExecutablePath: "/different/python", managerScriptPath: "/different/manager")
        expectFalse(store.add(AppRecord(name: "Unsaved new entry")))
        expectFalse(store.update(changed))
        expectFalse(store.remove(original.id))
        expectFalse(store.saveSettings(changedSettings))
        expectTrue(store.importExecutable(root.appendingPathComponent("new.exe")) == nil)
        expectEqual(store.apps, [original])
        expectEqual(store.selectedAppID, original.id)
        expectEqual(store.settings, originalSettings)
        expectEqual(try Data(contentsOf: preserved.appendingPathComponent("catalog.json")), originalData)

        // After the storage problem is repaired, the same draft can be saved successfully.
        try FileManager.default.removeItem(at: support)
        try FileManager.default.moveItem(at: preserved, to: support)
        expectTrue(store.update(changed))
        expectTrue(store.saveSettings(changedSettings))
        let reloaded = LauncherStore(fileURL: file)
        expectEqual(reloaded.apps, [changed])
        expectEqual(reloaded.settings, changedSettings)
    }
    @MainActor func testRemovingRecordPreservesGameAndPrefix() throws {
        let root = try directory()
        let game = root.appendingPathComponent("game.exe")
        let prefix = root.appendingPathComponent("prefix")
        try Data("game".utf8).write(to: game)
        try FileManager.default.createDirectory(at: prefix, withIntermediateDirectories: true)
        let store = LauncherStore(fileURL: root.appendingPathComponent("catalog.json"))
        let record = AppRecord(executablePath: game.path, prefixPath: prefix.path)
        store.add(record); store.remove(record.id)
        expectTrue(FileManager.default.fileExists(atPath: game.path))
        expectTrue(FileManager.default.fileExists(atPath: prefix.path))
        expectTrue(store.apps.isEmpty)
    }
    private func executable(_ relativePath: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("Windows program fixture".utf8).write(to: url)
        return url
    }
    private func engine(in folder: URL, symlinkEntrypoint: Bool = false) throws -> URL {
        let executable = folder.appendingPathComponent("fake-wine")
        let bytes = Data("#!/bin/sh\nexit 0\n".utf8)
        try bytes.write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let manifest = folder.appendingPathComponent("engine.json")
        let entrypoint = symlinkEntrypoint ? folder.appendingPathComponent("wine-link") : executable
        if symlinkEntrypoint {
            try FileManager.default.createSymbolicLink(at: entrypoint, withDestinationURL: executable)
        }
        let specification: [String: String] = ["path": entrypoint.path, "sha256": hash]
        let json: [String: Any] = ["schema_version": 1, "engine_id": "fixture-engine", "version": "1.0",
                                  "executables": ["wine": specification, "wineserver": specification]]
        try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(to: manifest)
        return manifest
    }
    private func readyMarker(prefix: URL, manifest: URL, state: String = "ready") throws {
        let hash = SHA256.hash(data: try Data(contentsOf: manifest)).map { String(format: "%02x", $0) }.joined()
        let json: [String: Any] = ["schema_version": 1, "engine_id": "fixture-engine",
                                  "manifest_sha256": hash, "state": state]
        try JSONSerialization.data(withJSONObject: json).write(to: prefix.appendingPathComponent(".zen-prefix.json"))
    }
    func testProgramFolderDetectionAndDraftAutofill() throws {
        let root = try directory()
        let folder = root.appendingPathComponent("Portable Game")
        let game = try executable("Game.EXE", in: folder)
        _ = try executable("setup.exe", in: folder)
        _ = try executable("_CommonRedist/VC/install.exe", in: folder)
        let result = try ProgramFolderImporter.scan(folder)
        expectEqual(result.suggestedExecutable, game)
        expectEqual(result.executables.count, 3)
        expectFalse(result.wasLimited)
        let prefixes = root.appendingPathComponent("Prefixes")
        let draft = try ProgramFolderImporter.makeDraft(executable: game, folder: folder,
            apps: [], preferredAppID: nil, prefixesRoot: prefixes)
        let second = try ProgramFolderImporter.makeDraft(executable: game, folder: folder,
            apps: [], preferredAppID: nil, prefixesRoot: prefixes)
        expectEqual(draft.name, "Portable Game")
        expectEqual(draft.executablePath, game.path)
        expectEqual(draft.workingDirectoryPath, folder.path)
        expectEqual(draft.engineManifestPath, "")
        expectEqual(URL(fileURLWithPath: draft.prefixPath).deletingLastPathComponent().path, prefixes.path)
        expectFalse(draft.prefixPath == second.prefixPath)
        expectFalse(FileManager.default.fileExists(atPath: draft.prefixPath))
        let store = LauncherStore(fileURL: root.appendingPathComponent("catalog.json"))
        expectTrue(store.apps.isEmpty)
        expectFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("catalog.json").path))
    }
    func testProgramFolderAmbiguityNeverGuesses() throws {
        let folder = try directory()
        _ = try executable("Main.exe", in: folder)
        _ = try executable("bin/Another.exe", in: folder)
        let result = try ProgramFolderImporter.scan(folder)
        expectEqual(result.executables.count, 2)
        expectTrue(result.suggestedExecutable == nil)
        let helpers = try directory()
        _ = try executable("unins000.exe", in: helpers)
        let helperResult = try ProgramFolderImporter.scan(helpers)
        expectTrue(helperResult.suggestedExecutable == nil)
        expectTrue(helperResult.executables[0].isLikelyHelper)
    }
    func testProgramFolderEmptyMissingAndScanLimits() throws {
        let root = try directory()
        let empty = try ProgramFolderImporter.scan(root)
        expectTrue(empty.executables.isEmpty)
        expectTrue(empty.suggestedExecutable == nil)
        expectThrows(try ProgramFolderImporter.scan(root.appendingPathComponent("missing")))
        let file = try executable("not-a-folder.exe", in: root)
        expectThrows(try ProgramFolderImporter.scan(file))
        _ = try executable("nested/deeper/Game.exe", in: root)
        let depthLimited = try ProgramFolderImporter.scan(root, maximumDepth: 2)
        expectTrue(depthLimited.wasLimited)
        expectTrue(depthLimited.suggestedExecutable == nil)
        let entryLimited = try ProgramFolderImporter.scan(root, maximumEntries: 1)
        expectTrue(entryLimited.wasLimited)
        expectTrue(entryLimited.suggestedExecutable == nil)
        expectThrows(try ProgramFolderImporter.makeDraft(executable: root.appendingPathComponent("missing.exe"),
            folder: root, apps: [], preferredAppID: nil, prefixesRoot: root.appendingPathComponent("Prefixes")))
    }
    func testProgramFolderDoesNotFollowLinksOrPathLookalikes() throws {
        let root = try directory()
        let folder = root.appendingPathComponent("Game")
        let game = try executable("Main.exe", in: folder)
        let outside = root.appendingPathComponent("Game-other")
        let outsider = try executable("Outside.exe", in: outside)
        let fileLink = folder.appendingPathComponent("Linked.exe")
        try FileManager.default.createSymbolicLink(at: fileLink, withDestinationURL: outsider)
        let directoryLink = folder.appendingPathComponent("other-program")
        try FileManager.default.createSymbolicLink(at: directoryLink, withDestinationURL: outside)
        let localLink = folder.appendingPathComponent("LocalLink.exe")
        try FileManager.default.createSymbolicLink(at: localLink, withDestinationURL: game)
        let result = try ProgramFolderImporter.scan(folder)
        expectEqual(result.executables.map(\.url), [game])
        expectEqual(result.suggestedExecutable, game)
        let prefixes = root.appendingPathComponent("Prefixes")
        expectThrows(try ProgramFolderImporter.makeDraft(executable: fileLink, folder: folder,
            apps: [], preferredAppID: nil, prefixesRoot: prefixes))
        expectThrows(try ProgramFolderImporter.makeDraft(executable: localLink, folder: folder,
            apps: [], preferredAppID: nil, prefixesRoot: prefixes))
        expectThrows(try ProgramFolderImporter.makeDraft(executable: directoryLink.appendingPathComponent("Outside.exe"),
            folder: folder, apps: [], preferredAppID: nil, prefixesRoot: prefixes))
        expectThrows(try ProgramFolderImporter.makeDraft(executable: outsider, folder: folder,
            apps: [], preferredAppID: nil, prefixesRoot: prefixes))
    }
    func testFolderAutofillReusesValidEngineWithIndependentPrefix() throws {
        let root = try directory()
        let manifest = try engine(in: root, symlinkEntrypoint: true)
        let folder = root.appendingPathComponent("Portable App")
        let game = try executable("App.exe", in: folder)
        let preferred = AppRecord(name: "Known app", engineManifestPath: manifest.path,
                                  prefixPath: root.appendingPathComponent("other-bottle").path)
        let prefixes = root.appendingPathComponent("Prefixes")
        let draft = try ProgramFolderImporter.makeDraft(executable: game, folder: folder,
            apps: [preferred], preferredAppID: preferred.id, prefixesRoot: prefixes)
        expectEqual(draft.engineManifestPath, manifest.path)
        expectFalse(draft.prefixPath == preferred.prefixPath)
        // Directory execute permission is not a usable host command.
        let originalManifest = try Data(contentsOf: manifest)
        var invalidHostJSON = try JSONSerialization.jsonObject(with: originalManifest) as! [String: Any]
        invalidHostJSON["host_argv_prefix"] = [root.path]
        try JSONSerialization.data(withJSONObject: invalidHostJSON).write(to: manifest)
        let invalidHost = try ProgramFolderImporter.makeDraft(executable: game, folder: folder,
            apps: [preferred], preferredAppID: preferred.id, prefixesRoot: prefixes)
        expectEqual(invalidHost.engineManifestPath, "")
        try originalManifest.write(to: manifest)
        // A changed runtime binary invalidates its pinned manifest for autofill.
        try Data("changed runtime".utf8).write(to: root.appendingPathComponent("fake-wine"))
        let invalid = try ProgramFolderImporter.makeDraft(executable: game, folder: folder,
            apps: [preferred], preferredAppID: preferred.id, prefixesRoot: prefixes)
        expectEqual(invalid.engineManifestPath, "")
    }
    func testFolderAutofillOnlyInfersMatchingReadyManagedPrefix() throws {
        let root = try directory()
        let manifest = try engine(in: root)
        let prefix = root.appendingPathComponent("existing-prefix")
        let folder = prefix.appendingPathComponent("drive_c/Program Files/My App")
        let game = try executable("App.exe", in: folder)
        let owner = AppRecord(name: "Existing app", engineManifestPath: manifest.path, prefixPath: prefix.path)
        try readyMarker(prefix: prefix, manifest: manifest)
        let prefixes = root.appendingPathComponent("Prefixes")
        let draft = try ProgramFolderImporter.makeDraft(executable: game, folder: folder,
            apps: [owner], preferredAppID: nil, prefixesRoot: prefixes)
        expectEqual(draft.prefixPath, prefix.path)
        expectEqual(draft.engineManifestPath, manifest.path)
        try readyMarker(prefix: prefix, manifest: manifest, state: "initializing")
        let unfinished = try ProgramFolderImporter.makeDraft(executable: game, folder: folder,
            apps: [owner], preferredAppID: owner.id, prefixesRoot: prefixes)
        expectFalse(unfinished.prefixPath == prefix.path)
        expectEqual(unfinished.engineManifestPath, manifest.path)
        try readyMarker(prefix: prefix, manifest: manifest)
        var manifestJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as! [String: Any]
        manifestJSON["version"] = "different"
        try JSONSerialization.data(withJSONObject: manifestJSON).write(to: manifest)
        let mismatch = try ProgramFolderImporter.makeDraft(executable: game, folder: folder,
            apps: [owner], preferredAppID: nil, prefixesRoot: prefixes)
        expectFalse(mismatch.prefixPath == prefix.path)
        expectEqual(mismatch.engineManifestPath, "")
    }
    func testExistingEXEImportContractIsPreserved() throws {
        let root = try directory()
        let game = try executable("Game.exe", in: root)
        let store = LauncherStore(fileURL: root.appendingPathComponent("catalog.json"))
        let imported = store.importExecutable(game)
        expectTrue(imported != nil)
        expectEqual(store.apps.count, 1)
        expectEqual(imported?.name, "Game")
        expectEqual(imported?.executablePath, game.path)
        expectEqual(imported?.engineManifestPath, "")
        expectTrue(imported?.workingDirectoryPath == nil)
    }
    func testBridgeDrainsOutputAndPreservesFailureCode() async throws {
        actor Collected {
            var text = ""
            func append(_ value: String) { text += value }
            func result() -> String { text }
        }
        let captured = Collected()
        let request = RuntimeRequest(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "i=0; while [ $i -lt 2000 ]; do echo diagnostic-output; i=$((i+1)); done; echo error-message >&2; exit 7"])
        let code = try await RuntimeBridge().execute(request) { await captured.append($0) }
        let output = await captured.result()
        expectEqual(code, 7)
        expectTrue(output.contains("diagnostic-output"))
        expectTrue(output.contains("error-message"))
    }
    func testBridgeDeliversProgressBeforeChildExit() async throws {
        let acknowledgement = try directory().appendingPathComponent("progress observed")
        let request = RuntimeRequest(executable: URL(fileURLWithPath: "/bin/sh"), arguments: [
            "-c", """
            printf 'live-progress\\n'
            attempts=0
            while [ ! -f "$1" ] && [ "$attempts" -lt 50 ]; do
                sleep 0.04
                attempts=$((attempts + 1))
            done
            test -f "$1"
            """, "ZEN output check", acknowledgement.path
        ])
        let code = try await RuntimeBridge().execute(request) { chunk in
            if chunk.contains("live-progress") { try? Data().write(to: acknowledgement) }
        }
        // The child can succeed only if the bridge delivers its short message before EOF.
        expectEqual(code, 0)
        expectTrue(FileManager.default.fileExists(atPath: acknowledgement.path))
    }
    func testBridgePreservesUTF8AcrossReads() async throws {
        let acknowledgement = try directory().appendingPathComponent("partial scalar observed")
        let captured = BridgeOutputCapture()
        let request = RuntimeRequest(executable: URL(fileURLWithPath: "/bin/sh"), arguments: [
            "-c", """
            printf 'utf8-marker:\\342'
            attempts=0
            while [ ! -f "$1" ] && [ "$attempts" -lt 50 ]; do
                sleep 0.04
                attempts=$((attempts + 1))
            done
            test -f "$1" || exit 9
            printf '\\202\\254:done\\n'
            """, "ZEN UTF8 check", acknowledgement.path
        ])
        let code = try await RuntimeBridge().execute(request) { chunk in
            await captured.append(chunk)
            // Force a read boundary inside the Euro scalar, without depending on a sleep race.
            if chunk.contains("utf8-marker:") { try? Data().write(to: acknowledgement) }
        }
        expectEqual(code, 0)
        expectEqual(await captured.result(), "utf8-marker:€:done\n")
    }
    func testBridgeFlushesIncompleteUTF8AtEOF() async throws {
        let captured = BridgeOutputCapture()
        let request = RuntimeRequest(executable: URL(fileURLWithPath: "/bin/sh"),
                                     arguments: ["-c", "printf '\\342\\202'"])
        let code = try await RuntimeBridge().execute(request) { await captured.append($0) }
        expectEqual(code, 0)
        expectEqual(await captured.result(), "�")
    }
}

private actor BridgeOutputCapture {
    private var text = ""
    func append(_ chunk: String) { text += chunk }
    func result() -> String { text }
}

private func fail(_ message: String, file: StaticString = #filePath, line: UInt = #line) -> Never {
    fputs("FAIL: \(message) (\(file):\(line))\n", stderr)
    exit(1)
}
private func expectTrue(_ value: Bool, file: StaticString = #filePath, line: UInt = #line) {
    if !value { fail("Expected true", file: file, line: line) }
}
private func expectFalse(_ value: Bool, file: StaticString = #filePath, line: UInt = #line) {
    if value { fail("Expected false", file: file, line: line) }
}
private func expectEqual<T: Equatable>(_ lhs: T, _ rhs: T, file: StaticString = #filePath, line: UInt = #line) {
    if lhs != rhs { fail("Values differ: \(lhs) / \(rhs)", file: file, line: line) }
}
private func expectThrows<T>(_ expression: @autoclosure () throws -> T, file: StaticString = #filePath, line: UInt = #line) {
    do { _ = try expression() } catch { return }
    fail("Expected an error", file: file, line: line)
}
@main struct CheckRunner {
    @MainActor static func main() async throws {
        let checks = CoreChecks()
        let cases: [(String, () async throws -> Void)] = [
            ("Catalog round-trip and private permissions", { try checks.testCatalogRoundTripAndPermissions() }),
            ("Unsupported catalog and duplicate IDs", { try checks.testUnknownCatalogAndDuplicateIDsAreRejected() }),
            ("Exact launch arguments and prefix wait", { try checks.testLaunchPreservesArgvAndWaitsForPrefix() }),
            ("Dry-run never requests runtime wait", { try checks.testDryRunDoesNotRequestRuntimeWait() }),
            ("Installer arguments remain independent", { try checks.testInstallerDoesNotInheritGameArgumentsOrWorkingDirectory() }),
            ("Relative paths and NUL arguments refused", { try checks.testRelativeAndNULPathsAreRefused() }),
            ("Corrupt catalog preserved", { try checks.testCorruptCatalogIsNotOverwritten() }),
            ("Partial and blank settings survive reload", { try checks.testPartialAndBlankSettingsSurviveReload() }),
            ("Failed saves preserve state and drafts can retry", { try checks.testFailedSavesPreserveStateAndAllowRetry() }),
            ("Catalog removal preserves files", { try checks.testRemovingRecordPreservesGameAndPrefix() }),
            ("Program folder detection and unsaved autofill", { try checks.testProgramFolderDetectionAndDraftAutofill() }),
            ("Ambiguous program folders require a choice", { try checks.testProgramFolderAmbiguityNeverGuesses() }),
            ("Empty, missing and bounded program folder scans", { try checks.testProgramFolderEmptyMissingAndScanLimits() }),
            ("Program folder links and path lookalikes stay outside", { try checks.testProgramFolderDoesNotFollowLinksOrPathLookalikes() }),
            ("Folder imports reuse valid engines without unrelated bottles", { try checks.testFolderAutofillReusesValidEngineWithIndependentPrefix() }),
            ("Managed prefix inference requires its matching ready marker", { try checks.testFolderAutofillOnlyInfersMatchingReadyManagedPrefix() }),
            ("Direct EXE import preserves its existing contract", { try checks.testExistingEXEImportContractIsPreserved() }),
            ("Process output drains and exit code survives", { try await checks.testBridgeDrainsOutputAndPreservesFailureCode() }),
            ("Progress reaches the consumer before child exit", { try await checks.testBridgeDeliversProgressBeforeChildExit() }),
            ("Split UTF8 scalars survive pipe reads", { try await checks.testBridgePreservesUTF8AcrossReads() }),
            ("Incomplete UTF8 is flushed at EOF", { try await checks.testBridgeFlushesIncompleteUTF8AtEOF() }),
        ]
        for (name, body) in cases {
            do { try await body(); checks.cleanup(); print("PASS: \(name)") }
            catch { checks.cleanup(); fail("\(name): \(error.localizedDescription)") }
        }
        print("\(cases.count) native checks passed")
    }
}
