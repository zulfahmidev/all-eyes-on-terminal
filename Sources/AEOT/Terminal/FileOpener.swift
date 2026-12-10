import AppKit
import Security
import AEOTCore

/// ⌘-click on a file path in a block's output. Paths come from untrusted output, so a file
/// is only ever opened in VS Code (as text, at its line), never with its default app or
/// launched; folders, workspace files and everything without VS Code are revealed in Finder.
@MainActor
enum FileOpener {
    static let editorBundleIDs = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]

    /// True when the path exists (and was opened or revealed).
    static func open(_ ref: FileReference, directory: String?) -> Bool {
        let path = ref.resolved(in: directory, home: NSHomeDirectory())
        var isDirectory: ObjCBool = false
        guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return false }
        let url = URL(fileURLWithPath: path)
        // A workspace file would open a whole workspace (its tasks and settings): reveal it instead.
        let reveal = isDirectory.boolValue || url.pathExtension.lowercased() == "code-workspace"
        #if DEBUG
        if DebugDriver.isRunning {
            print("[driver] open \(reveal ? "reveal" : "editor") \(path):\(ref.line.map(String.init) ?? "-"):\(ref.column.map(String.init) ?? "-")")
            return true
        }
        #endif
        guard !reveal, let cli = editorCLI() else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return true
        }
        var target = path
        if let line = ref.line { target += ":\(line)" + (ref.column.map { ":\($0)" } ?? "") }
        let process = Process()
        process.executableURL = cli
        // An absolute path can't be taken for an option; --goto reads "path:line:column".
        process.arguments = ref.line == nil ? [target] : ["--goto", target]
        // Not the tab's environment (secrets) or AEOT's: just enough to start the editor.
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory()]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        return true
    }

    /// The `code` command inside the installed VS Code app, only if the app is really
    /// Microsoft's (any app can claim VS Code's bundle id).
    private static func editorCLI() -> URL? {
        for id in editorBundleIDs {
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), isSignedByMicrosoft(app) {
                let cli = app.appendingPathComponent("Contents/Resources/app/bin/code")
                if FileManager.default.isExecutableFile(atPath: cli.path) { return cli }
            }
        }
        return nil
    }

    /// Microsoft's Developer ID team.
    static let microsoftTeamID = "UBF8T346G9"
    private static var verifiedApps: [URL: Bool] = [:]

    /// The app's code signature is valid and from Microsoft's team (checked once per app).
    private static func isSignedByMicrosoft(_ app: URL) -> Bool {
        if let known = verifiedApps[app] { return known }
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let text = "anchor apple generic and certificate leaf[subject.OU] = \"\(microsoftTeamID)\"" as CFString
        let ok = SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess
            && SecRequirementCreateWithString(text, [], &requirement) == errSecSuccess
            && code.map { SecStaticCodeCheckValidity($0, [], requirement) == errSecSuccess } == true
        verifiedApps[app] = ok
        return ok
    }
}
