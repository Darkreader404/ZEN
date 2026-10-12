import Combine
import Foundation

@MainActor
public final class LauncherStore: ObservableObject {
    @Published public var apps: [AppRecord] = []
    @Published public var selectedAppID: UUID?
    @Published public private(set) var activeAppIDs: Set<UUID> = []
    @Published public private(set) var log = ""
    @Published public private(set) var status = "Ready"
    @Published public var settings: RuntimeSettings
    public var thermalStatus: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
    private let repository: CatalogRepository
    private var catalogReadable = true
    private let bridge = RuntimeBridge()
    private var thermalObserver: NSObjectProtocol?

    public convenience init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.init(fileURL: support.appendingPathComponent("ZEN/catalog.json"))
    }

    public init(fileURL: URL) {
        repository = CatalogRepository(fileURL: fileURL)
        settings = Self.defaultSettings()
        do {
            let catalogExists = FileManager.default.fileExists(atPath: fileURL.path)
            let catalog = try repository.load()
            apps = catalog.apps
            // Defaults apply only to first launch, not to intentionally blank saved paths.
            if catalogExists { settings = catalog.settings }
            selectedAppID = apps.first?.id
        } catch {
            catalogReadable = false
            status = "Catalog could not be read"
            log = "\(error.localizedDescription)\nExisting catalog is preserved. Repair it before saving changes.\n"
        }
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.objectWillChange.send() } }
    }

    @discardableResult public func add(_ record: AppRecord) -> Bool {
        guard !apps.contains(where: { $0.id == record.id }) else {
            return rejectCatalogChange("An app with this identifier already exists.")
        }
        var candidate = apps
        candidate.append(record)
        guard persist(CatalogDocument(apps: candidate, settings: settings)) else { return false }
        apps = candidate; selectedAppID = record.id; status = "Added: \(record.name)"
        return true
    }
    @discardableResult public func update(_ record: AppRecord) -> Bool {
        guard !activeAppIDs.contains(record.id) else {
            return rejectCatalogChange("Wait for this app's runtime job to finish before editing it.")
        }
        guard let index = apps.firstIndex(where: { $0.id == record.id }) else {
            return rejectCatalogChange("This app entry no longer exists.")
        }
        var candidate = apps
        candidate[index] = record
        guard persist(CatalogDocument(apps: candidate, settings: settings)) else { return false }
        apps = candidate; status = "Saved: \(record.name)"
        return true
    }
    @discardableResult public func remove(_ id: UUID) -> Bool {
        guard !activeAppIDs.contains(id) else {
            return rejectCatalogChange("Wait for this app's runtime job to finish before removing its entry.")
        }
        guard apps.contains(where: { $0.id == id }) else {
            return rejectCatalogChange("This app entry no longer exists.")
        }
        let candidate = apps.filter { $0.id != id }
        // Catalog only: never remove a prefix or game directory.
        guard persist(CatalogDocument(apps: candidate, settings: settings)) else { return false }
        apps = candidate
        if selectedAppID == id { selectedAppID = apps.first?.id }
        status = "Removed from library"
        return true
    }
    @discardableResult public func saveSettings(_ value: RuntimeSettings) -> Bool {
        guard persist(CatalogDocument(apps: apps, settings: value)) else { return false }
        settings = value; status = "Settings saved"
        return true
    }
    public func clearLog() { log = "" }
    @discardableResult public func importExecutable(_ url: URL) -> AppRecord? {
        guard url.pathExtension.lowercased() == "exe" else {
            status = "Choose an EXE for the library"; return nil
        }
        let id = UUID()
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let record = AppRecord(id: id, name: url.deletingPathExtension().lastPathComponent,
                               executablePath: url.path,
                               prefixPath: support.appendingPathComponent("ZEN/Prefixes/\(id.uuidString)").path)
        return add(record) ? record : nil
    }
    public func initialize(_ record: AppRecord) { start(record, operation: .initialize, label: "Create prefix") }
    public func checkEngine(_ record: AppRecord) { start(record, operation: .check, label: "Verify engine") }
    public func launch(_ record: AppRecord, dryRun: Bool = false) {
        start(record, operation: .launch(dryRun: dryRun), label: dryRun ? "Preview launch" : "Runtime active")
    }
    public func install(_ url: URL, for record: AppRecord) { start(record, operation: .install(url), label: "Installer active") }

    private func start(_ record: AppRecord, operation: RuntimeOperation, label: String) {
        guard !activeAppIDs.contains(record.id) else { return }
        // A prefix cannot be installed/launched concurrently through two catalog entries.
        let canonicalPrefix = URL(fileURLWithPath: record.prefixPath).standardizedFileURL.resolvingSymlinksInPath().path
        guard !apps.contains(where: { activeAppIDs.contains($0.id) &&
            URL(fileURLWithPath: $0.prefixPath).standardizedFileURL.resolvingSymlinksInPath().path == canonicalPrefix }) else {
            status = "This prefix already has an active operation"; return
        }
        do {
            let request = try RuntimeCommand.request(settings: settings, record: record, operation: operation)
            activeAppIDs.insert(record.id); status = "\(label): \(record.name)"
            appendLog("\n\(label): \(record.name)\n")
            Task {
                do {
                    let code = try await bridge.execute(request) { [weak self] chunk in
                        await self?.appendLog(chunk)
                    }
                    activeAppIDs.remove(record.id)
                    status = code == 0 ? "Finished: \(record.name)" : "Failed: \(record.name) (\(code))"
                    appendLog("\nExit status: \(code)\n")
                } catch {
                    activeAppIDs.remove(record.id); status = "Could not start \(record.name)"
                    appendLog("\(error.localizedDescription)\n")
                }
            }
        } catch { status = error.localizedDescription; appendLog("\(status)\n") }
    }

    private func appendLog(_ value: String) {
        log.append(value)
        if log.count > 100_000 { log = String(log.suffix(100_000)) }
    }
    private func persist(_ document: CatalogDocument) -> Bool {
        guard catalogReadable else {
            return rejectCatalogChange("The existing catalog could not be read. Repair it before saving changes.")
        }
        do {
            try repository.save(document)
            return true
        } catch {
            return rejectCatalogChange("Could not save catalog: \(error.localizedDescription)")
        }
    }
    private func rejectCatalogChange(_ message: String) -> Bool {
        status = message
        appendLog(message + "\n")
        return false
    }
    private static func defaultSettings() -> RuntimeSettings {
        let candidates = ["/usr/local/bin/python3", "/opt/homebrew/bin/python3"]
        let python = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) ?? ""
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("starter/zen_runtime.py")
        let development = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("starter/zen_runtime.py")
        let manager = [bundled, development].compactMap { $0 }.first {
            FileManager.default.fileExists(atPath: $0.path)
        }?.path ?? ""
        return RuntimeSettings(pythonExecutablePath: python, managerScriptPath: manager)
    }
}
