import Foundation
import ZenCore

@MainActor final class CoreChecks {
    var cleanups: [() -> Void] = []
    func addTeardownBlock(_ cleanup: @escaping () -> Void) { cleanups.append(cleanup) }
    func cleanup() { cleanups.reversed().forEach { $0() }; cleanups.removeAll() }
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ZEN tests \(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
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
