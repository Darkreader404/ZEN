import SwiftUI
import ZenCore

struct AppEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AppRecord
    @State private var argumentsText: String
    @State private var saveError: String?
    let isNew: Bool
    let isBusy: Bool
    let failureMessage: () -> String
    let save: (AppRecord) -> Bool

    init(record: AppRecord, isNew: Bool, isBusy: Bool = false,
         failureMessage: @escaping () -> String = { "The app entry could not be saved." },
         save: @escaping (AppRecord) -> Bool) {
        _draft = State(initialValue: record)
        _argumentsText = State(initialValue: record.arguments.joined(separator: "\n"))
        self.isNew = isNew
        self.isBusy = isBusy
        self.failureMessage = failureMessage
        self.save = save
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(isNew ? "New Windows App" : "Edit App Profile")
                    .font(.title2).fontWeight(.semibold)
                Spacer()
            }
            .padding(24)
            Divider()
            Form {
                Section("App") {
                    TextField("Name", text: $draft.name)
                    pathField("Executable", text: $draft.executablePath) {
                        FileDialogs.executable()
                    }
                }
                Section("Compatibility runtime") {
                    pathField("Engine manifest", text: $draft.engineManifestPath) {
                        FileDialogs.manifest()
                    }
                    pathField("Prefix folder", text: $draft.prefixPath) {
                        FileDialogs.directory(title: "Choose a prefix folder")
                    }
                    Text("A new prefix path is allowed. Create the prefix from the app's main view.")
                        .font(.caption).foregroundStyle(.secondary)
                    pathField("Graphics profile (optional)", text: optionalPath(\.profilePath)) {
                        FileDialogs.profile()
                    }
                }
                Section("Launch options") {
                    pathField("Working folder (optional)", text: optionalPath(\.workingDirectoryPath)) {
                        FileDialogs.directory(title: "Choose a working folder")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Arguments — one per line").font(.callout)
                        TextEditor(text: $argumentsText)
                            .font(.system(.body, design: .monospaced))
                            .frame(height: 78)
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(.separator))
                        Text("Each line is passed as one argument. Quotes are passed literally.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .textFieldStyle(.roundedBorder)
            .disabled(isBusy)
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if isBusy {
                    Text("Wait for the runtime job to finish before saving.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Save") {
                    draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    draft.arguments = argumentsText.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
                    if save(draft) { dismiss() } else { saveError = failureMessage() }
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled(isBusy || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(20)
        }
        .frame(width: 660, height: 680)
        .alert("Could Not Save App", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK") { saveError = nil }
        } message: { Text(saveError ?? "") }
    }

    private func optionalPath(_ keyPath: WritableKeyPath<AppRecord, String?>) -> Binding<String> {
        Binding(
            get: { draft[keyPath: keyPath] ?? "" },
            set: { draft[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )
    }

    private func pathField(_ label: String, text: Binding<String>, choose: @escaping () -> URL?) -> some View {
        LabeledContent(label) {
            HStack {
                TextField(label, text: text).labelsHidden()
                Button("Choose…") {
                    if let url = choose() { text.wrappedValue = url.path }
                }
            }
        }
    }
}
