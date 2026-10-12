import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ZenCore

private struct EditorRequest: Identifiable {
    let record: AppRecord
    let isNew: Bool
    var id: UUID { record.id }
}

struct LauncherView: View {
    @ObservedObject var store: LauncherStore
    @State private var editor: EditorRequest?
    @State private var programFolder: ProgramFolderRequest?
    @State private var pendingRemoval: AppRecord?
    @State private var notice: String?
    @State private var dropTargeted = false

    private var selectedApp: AppRecord? {
        store.apps.first { $0.id == store.selectedAppID }
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(selection: $store.selectedAppID) {
                    ForEach(store.apps) { app in
                        HStack(spacing: 10) {
                            Image(systemName: "app")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(app.name).lineLimit(1)
                                Text(store.activeAppIDs.contains(app.id) ? "Runtime active" : "Windows app")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if store.activeAppIDs.contains(app.id) {
                                ProgressView().controlSize(.small)
                                    .accessibilityLabel("Runtime active")
                            }
                        }
                        .padding(.vertical, 3)
                        .tag(app.id)
                        .contextMenu {
                            Button("Edit…") { editor = .init(record: app, isNew: false) }
                                .disabled(store.activeAppIDs.contains(app.id))
                            Button("Remove from Library…", role: .destructive) { pendingRemoval = app }
                                .disabled(store.activeAppIDs.contains(app.id))
                        }
                    }
                }
                .overlay {
                    if store.apps.isEmpty {
                        Text("Your Windows apps appear here")
                            .font(.callout).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).padding(24)
                    }
                }
                Divider()
                HStack {
                    Image(systemName: "thermometer.medium")
                    Text(store.thermalStatus).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.caption).foregroundStyle(.secondary).padding(12)
            }
            .navigationTitle("Library")
            .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
        } detail: {
            VStack(spacing: 0) {
                if let app = selectedApp {
                    AppDetailView(
                        app: app, store: store,
                        edit: { editor = .init(record: app, isNew: false) },
                        remove: { pendingRemoval = app }
                    )
                } else {
                    emptyDetail
                }
                Divider()
                ActivityLogView(store: store)
                    .frame(height: 190)
            }
            .navigationTitle(selectedApp?.name ?? "ZEN")
        }
        .toolbar {
            ToolbarItemGroup {
                Button(action: chooseProgramFolder) {
                    Label("Select Program Folder", systemImage: "folder.badge.plus")
                }
                .help("Choose a program folder and fill its app details automatically")
                Button(action: chooseExecutable) {
                    Label("Add Windows App", systemImage: "plus")
                }
                .help("Add a Windows .exe to your library")
                SettingsLink { Label("Settings", systemImage: "gearshape") }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .zenAddExecutable)) { _ in
            chooseExecutable()
        }
        .onReceive(NotificationCenter.default.publisher(for: .zenSelectProgramFolder)) { _ in
            chooseProgramFolder()
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTargeted, perform: receiveDrop)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(8).allowsHitTesting(false)
            }
        }
        .sheet(item: $editor) { request in
            AppEditorView(record: request.record, isNew: request.isNew,
                          isBusy: store.activeAppIDs.contains(request.record.id),
                          failureMessage: { store.status }) { record in
                let saved = request.isNew ? store.add(record) : store.update(record)
                if saved { store.selectedAppID = record.id }
                return saved
            }
        }
        .sheet(item: $programFolder) { request in
            ProgramFolderImportView(store: store, request: request)
        }
        .alert("Remove from Library?", isPresented: Binding(
            get: { pendingRemoval != nil },
            set: { if !$0 { pendingRemoval = nil } }
        )) {
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
            Button("Remove", role: .destructive) {
                if let app = pendingRemoval, !store.remove(app.id) { notice = store.status }
                pendingRemoval = nil
            }
        } message: {
            Text("This removes the launcher entry. The app, prefix, and installed files stay on disk.")
        }
        .alert("ZEN", isPresented: Binding(
            get: { notice != nil },
            set: { if !$0 { notice = nil } }
        )) {
            Button("OK") { notice = nil }
        } message: { Text(notice ?? "") }
    }

    private var emptyDetail: some View {
        VStack(spacing: 16) {
            brandMark
            Text(store.apps.isEmpty ? "Your Windows apps, on your Mac" : "Choose an app")
                .font(.title2).fontWeight(.semibold)
            Text(store.apps.isEmpty
                 ? "Select your program's folder to fill its app details. You can also add an .exe or drop a folder, .exe, or .msi here."
                 : "Select an app from the library to check its runtime, edit its profile, or launch it.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 390)
            HStack {
                Button("Select Program Folder…", action: chooseProgramFolder)
                    .buttonStyle(.borderedProminent)
                Button("Add Windows App…", action: chooseExecutable)
                Button("Create Entry…", action: createEntry)
            }
            Text("Compatibility runtimes are supplied separately.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(32)
    }

    @ViewBuilder private var brandMark: some View {
        if let url = Bundle.main.url(forResource: "ZENLogo", withExtension: "png"),
           let logo = NSImage(contentsOf: url) {
            Image(nsImage: logo)
                .resizable().scaledToFit().frame(width: 96, height: 96)
                .accessibilityLabel("ZEN")
        } else {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 48, weight: .light)).foregroundStyle(.tint)
                .accessibilityLabel("ZEN")
        }
    }

    private func chooseExecutable() {
        guard let url = FileDialogs.executable() else { return }
        importExecutable(url)
    }

    private func chooseProgramFolder() {
        guard let url = FileDialogs.programFolder() else { return }
        programFolder = .init(folder: url, preferredAppID: store.selectedAppID)
    }

    private func createEntry() {
        var record = AppRecord()
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        record.prefixPath = support.appendingPathComponent("ZEN/Prefixes/\(record.id.uuidString)").path
        editor = .init(record: record, isNew: true)
    }

    private func importExecutable(_ url: URL) {
        if let existing = store.apps.first(where: { $0.executablePath == url.path }),
           store.activeAppIDs.contains(existing.id) {
            store.selectedAppID = existing.id
            notice = "This app already has an active runtime job. Finish it before changing its entry."
            return
        }
        if let imported = store.importExecutable(url) {
            store.selectedAppID = imported.id
            editor = .init(record: imported, isNew: false)
        } else {
            notice = store.status
        }
    }

    private func receiveDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        // File providers resolve asynchronously. Keep the drop's original app/prefix target
        // even if the user selects a different library row before the URL becomes available.
        let installerTarget = selectedApp
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let itemURL = item as? URL {
                url = itemURL
            } else if let string = item as? String {
                url = URL(string: string)
            } else {
                url = nil
            }
            guard let url else { return }
            Task { @MainActor in
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    programFolder = .init(folder: url, preferredAppID: installerTarget?.id)
                    return
                }
                switch url.pathExtension.lowercased() {
                case "exe": importExecutable(url)
                case "msi":
                    guard let app = installerTarget else {
                        notice = "Select an app entry before dropping an .msi installer. Create an entry first if your library is empty."
                        return
                    }
                    guard store.apps.contains(app) else {
                        notice = "The selected app entry changed or was removed before the installer was ready. Drop the installer again."
                        return
                    }
                    guard !store.activeAppIDs.contains(app.id) else {
                        notice = "This app has an active runtime job. Finish it before installing into its prefix."
                        return
                    }
                    store.install(url, for: app)
                default:
                    notice = "Choose a program folder, Windows .exe, or .msi file."
                }
            }
        }
        return true
    }
}

private struct AppDetailView: View {
    let app: AppRecord
    @ObservedObject var store: LauncherStore
    let edit: () -> Void
    let remove: () -> Void

    private var busy: Bool { store.activeAppIDs.contains(app.id) }
    private var runtimeConfigured: Bool { !app.engineManifestPath.isEmpty && !app.prefixPath.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 16) {
                    Image(systemName: "app.fill")
                        .font(.system(size: 36)).foregroundStyle(.tint)
                        .frame(width: 64, height: 64)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(app.name).font(.title).fontWeight(.semibold)
                        Text(busy ? "Runtime job active" : "Ready to configure or launch")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Edit…", action: edit).disabled(busy)
                }

                GroupBox("Runtime profile") {
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 13) {
                        pathRow("Executable", app.executablePath)
                        pathRow("Engine manifest", app.engineManifestPath)
                        pathRow("Prefix", app.prefixPath)
                        pathRow("Graphics profile", app.profilePath ?? "Default")
                        pathRow("Working folder", app.workingDirectoryPath ?? "Executable folder")
                        GridRow {
                            Text("Arguments").foregroundStyle(.secondary)
                            Text(app.arguments.isEmpty ? "None" : app.arguments.joined(separator: " · "))
                                .font(.callout.monospaced()).textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }

                HStack(spacing: 10) {
                    Button("Verify Engine") { store.checkEngine(app) }
                        .disabled(busy || app.engineManifestPath.isEmpty)
                    Button("Create Prefix") { store.initialize(app) }
                        .disabled(busy || !runtimeConfigured)
                    Button("Dry Run") { store.launch(app, dryRun: true) }
                        .disabled(busy || !runtimeConfigured || app.executablePath.isEmpty)
                    Spacer()
                    Button { store.launch(app) } label: { Label("Launch", systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || !runtimeConfigured || app.executablePath.isEmpty)
                }

                HStack {
                    Button("Install into Prefix…") {
                        if let installer = FileDialogs.installer() { store.install(installer, for: app) }
                    }
                    .disabled(busy || !runtimeConfigured)
                    Button("Reveal Executable") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.executablePath)])
                    }
                    .disabled(app.executablePath.isEmpty)
                    Spacer()
                    Button("Remove from Library…", role: .destructive, action: remove)
                        .disabled(busy)
                }
                .controlSize(.small)

                if !runtimeConfigured {
                    Label("Choose an engine manifest and prefix in Edit, then verify the engine and create the prefix.", systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if busy {
                    Label("Profile changes and installation are available after the runtime job finishes.", systemImage: "clock")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(26).frame(maxWidth: 850, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func pathRow(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value.isEmpty ? "Choose in Edit…" : value)
                .font(.callout.monospaced()).textSelection(.enabled)
                .lineLimit(2).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ActivityLogView: View {
    @ObservedObject var store: LauncherStore
    private var visibleLog: String { String(store.log.suffix(24_000)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Activity").fontWeight(.medium)
                Text(store.status).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(visibleLog, forType: .string)
                }
                .disabled(store.log.isEmpty)
                Button("Clear") { store.clearLog() }.disabled(store.log.isEmpty)
            }
            .font(.caption).controlSize(.mini).padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(visibleLog.isEmpty ? "Engine checks, installation progress, and launch output appear here." : visibleLog)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(visibleLog.isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(height: 1).id("activity-end")
                    }
                    .padding(14)
                }
                .onChange(of: store.log) { _, _ in proxy.scrollTo("activity-end", anchor: .bottom) }
            }
        }
        .background(.background)
    }
}
