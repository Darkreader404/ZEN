import SwiftUI
import ZenCore

struct PreferencesView: View {
    @ObservedObject var store: LauncherStore
    @State private var draft: RuntimeSettings
    @State private var saveError: String?

    init(store: LauncherStore) {
        self.store = store
        _draft = State(initialValue: store.settings)
    }

    private var busy: Bool { !store.activeAppIDs.isEmpty }

    var body: some View {
        Form {
            Section("Runtime manager") {
                LabeledContent("Python executable") {
                    HStack {
                        TextField("Absolute path to Python", text: $draft.pythonExecutablePath)
                            .labelsHidden()
                        Button("Choose…") {
                            if let url = FileDialogs.pythonExecutable() { draft.pythonExecutablePath = url.path }
                        }
                    }
                }
                LabeledContent("Manager script") {
                    HStack {
                        TextField("Absolute path to zen_runtime.py", text: $draft.managerScriptPath)
                            .labelsHidden()
                        Button("Choose…") {
                            if let url = FileDialogs.script() { draft.managerScriptPath = url.path }
                        }
                    }
                }
                Text("Choose the Python executable and zen_runtime.py supplied with your ZEN setup. These settings apply to engine checks, installation, and launches.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(busy)
            Section {
                HStack {
                    if busy {
                        Label("Settings are locked while runtime jobs are active.", systemImage: "lock")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(store.status).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Revert") { draft = store.settings }
                        .disabled(busy || draft == store.settings)
                    Button("Save Settings") {
                        if !store.saveSettings(draft) { saveError = store.status }
                    }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || draft == store.settings)
                }
            }
        }
        .formStyle(.grouped).textFieldStyle(.roundedBorder)
        .frame(width: 670, height: 310)
        .onAppear { draft = store.settings }
        .alert("Could Not Save Settings", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK") { saveError = nil }
        } message: { Text(saveError ?? "") }
    }
}
