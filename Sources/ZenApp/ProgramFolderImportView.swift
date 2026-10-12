import SwiftUI
import ZenCore

struct ProgramFolderRequest: Identifiable {
    let id = UUID()
    let folder: URL
    let preferredAppID: UUID?
}

/// Keeps discovery and the editor in one sheet, so Cancel never creates an entry.
struct ProgramFolderImportView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: LauncherStore
    let request: ProgramFolderRequest
    @State private var scan: ProgramFolderScan?
    @State private var selectedExecutable: String?
    @State private var draft: AppRecord?
    @State private var preparing = true
    @State private var errorMessage: String?
    @State private var discoveryJob: Task<ProgramFolderScan, Error>?
    @State private var preparationJob: Task<AppRecord, Error>?
    @State private var didStartDiscovery = false

    var body: some View {
        Group {
            if let draft {
                AppEditorView(record: draft, isNew: true,
                              failureMessage: { store.status }) { record in
                    store.add(record)
                }
            } else {
                selectionView
            }
        }
        .task {
            guard !didStartDiscovery else { return }
            didStartDiscovery = true
            await discover()
        }
        .onDisappear {
            discoveryJob?.cancel()
            preparationJob?.cancel()
        }
    }

    private var selectionView: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Select Program").font(.title2).fontWeight(.semibold)
            Text(request.folder.path).font(.callout).foregroundStyle(.secondary)
                .lineLimit(2).textSelection(.enabled)
            if preparing {
                Spacer()
                HStack { Spacer(); ProgressView(scan == nil ? "Finding Windows programs…" : "Filling app details…"); Spacer() }
                Spacer()
            } else if let scan, !scan.executables.isEmpty {
                Text("Choose the program you want to launch.")
                List(scan.executables, selection: $selectedExecutable) { executable in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(executable.url.lastPathComponent).fontWeight(.medium)
                            if executable.isLikelyHelper {
                                Text("Installer or helper").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text(executable.relativePath).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .tag(executable.id)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                if scan.wasLimited {
                    Text("This folder is large or contains folders ZEN could not read. You can choose another .exe inside it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("No Windows .exe was found. Choose an executable inside this folder, or cancel and select a different folder.")
                    .foregroundStyle(.secondary)
                Spacer()
            }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red).font(.callout)
            }
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if !preparing {
                    Button("Choose Another EXE…") {
                        if let url = FileDialogs.executable(in: scan?.folder ?? request.folder) {
                            Task { await prepare(url) }
                        }
                    }
                }
                Spacer()
                Button("Continue") {
                    if let selectedExecutable { Task { await prepare(URL(fileURLWithPath: selectedExecutable)) } }
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled(preparing || selectedExecutable == nil)
            }
        }
        .padding(24).frame(width: 660, height: 540)
    }

    private func discover() async {
        let folder = request.folder
        let job = Task.detached(priority: .userInitiated) { try ProgramFolderImporter.scan(folder) }
        discoveryJob = job
        do {
            let result = try await withTaskCancellationHandler(operation: { try await job.value }, onCancel: { job.cancel() })
            try Task.checkCancellation()
            scan = result
            if let executable = result.suggestedExecutable {
                await prepare(executable)
            } else {
                preparing = false
            }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
            preparing = false
        }
    }

    private func prepare(_ executable: URL) async {
        preparing = true; errorMessage = nil
        let folder = scan?.folder ?? request.folder
        let apps = store.apps
        let preferredID = request.preferredAppID
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let root = support.appendingPathComponent("ZEN/Prefixes")
        let job = Task.detached(priority: .userInitiated) {
            try ProgramFolderImporter.makeDraft(executable: executable, folder: folder,
                apps: apps, preferredAppID: preferredID, prefixesRoot: root)
        }
        preparationJob = job
        do {
            let result = try await withTaskCancellationHandler(operation: { try await job.value }, onCancel: { job.cancel() })
            try Task.checkCancellation()
            draft = result
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
            preparing = false
        }
    }
}
