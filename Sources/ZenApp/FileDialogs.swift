import AppKit
import UniformTypeIdentifiers

@MainActor
enum FileDialogs {
    static func executable() -> URL? {
        file(title: "Choose a Windows executable", extensions: ["exe"])
    }

    static func installer() -> URL? {
        file(title: "Choose a Windows installer", extensions: ["exe", "msi"])
    }

    static func manifest() -> URL? {
        file(title: "Choose an engine manifest", extensions: ["json"])
    }

    static func profile() -> URL? {
        file(title: "Choose a graphics profile", extensions: ["json"])
    }

    static func script() -> URL? {
        file(title: "Choose the runtime manager script", extensions: ["py"])
    }

    static func pythonExecutable() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose a Python executable"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func directory(title: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func file(title: String, extensions: [String]) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url : nil
    }
}
