import AppKit
import SwiftUI
import ZenCore

@main
struct ZENApplication: App {
    @StateObject private var store = LauncherStore()

    var body: some Scene {
        WindowGroup("ZEN", id: "library") {
            LauncherView(store: store)
                .frame(minWidth: 900, minHeight: 620)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Select Program Folder…") {
                    NotificationCenter.default.post(name: .zenSelectProgramFolder, object: nil)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Add Windows App…") {
                    NotificationCenter.default.post(name: .zenAddExecutable, object: nil)
                }
                .keyboardShortcut("n")
            }
        }

        MenuBarExtra("ZEN", systemImage: "square.stack.3d.up") {
            ZENMenuBarView(store: store)
        }

        Settings {
            PreferencesView(store: store)
        }
    }
}

private struct ZENMenuBarView: View {
    @ObservedObject var store: LauncherStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Library") {
            openWindow(id: "library")
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
        Text(store.activeAppIDs.isEmpty ? "No active runtime jobs" : "\(store.activeAppIDs.count) active runtime job(s)")
        Text("Thermal state: \(store.thermalStatus)")
        Divider()
        ForEach(store.apps.prefix(8)) { app in
            Button(app.name) { store.launch(app) }
                .disabled(store.activeAppIDs.contains(app.id) || app.executablePath.isEmpty ||
                          app.engineManifestPath.isEmpty || app.prefixPath.isEmpty)
        }
        if !store.apps.isEmpty { Divider() }
        SettingsLink { Text("Settings…") }
        Button("Quit ZEN") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}

extension Notification.Name {
    static let zenAddExecutable = Notification.Name("ZEN.AddExecutable")
    static let zenSelectProgramFolder = Notification.Name("ZEN.SelectProgramFolder")
}
