import AppKit
import AEOTCore

/// App-wide AI configuration and helpers.
@MainActor
enum AppAI {
    static let store = AIConfigStore(fileURL: AppEnvironments.supportDirectory.appendingPathComponent("ai.json"))

    /// Claude Code runs here (an empty folder), so no project's CLAUDE.md or files are near it.
    static var emptyDirectory: URL {
        let url = AppEnvironments.supportDirectory.appendingPathComponent("ai-empty")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return url
    }

    /// Finds Claude Code and keeps the built-in connection pointing at it.
    static func detectClaudeCode() {
        let path = ClaudeCodeWire.locate(home: NSHomeDirectory(), fileExists: FileManager.default.isExecutableFile(atPath:))
        store.ensureClaudeCode(path: path)
    }

    struct ClaudeStatus: Equatable {
        var version: String?
        var loggedIn: Bool?
    }

    /// Version and sign-in state of a Claude Code binary (read off the main thread).
    nonisolated static func claudeStatus(path: String) async -> ClaudeStatus {
        await Task.detached {
            let version = run(path, ["--version"]).map {
                String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let loggedIn = run(path, ["auth", "status", "--json"]).flatMap(ClaudeCodeWire.isLoggedIn(statusJSON:))
            return ClaudeStatus(version: version, loggedIn: loggedIn)
        }.value
    }

    /// Model names to offer for a connection.
    static func models(for connection: AIConnection) async throws -> [String] {
        switch connection.kind {
        case .claudeCode: return ClaudeCodeWire.models
        case .anthropic: return AnthropicWire.models
        case .openAICompatible:
            guard let url = OpenAIWire.endpoint(baseURL: connection.baseURL ?? "", path: "/models") else {
                throw AIClientError.message("Set the base URL first.")
            }
            var request = URLRequest(url: url, timeoutInterval: 15)
            if let key = AIKeychain.key(for: connection.id), !key.isEmpty {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "authorization")
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            if let status = (response as? HTTPURLResponse)?.statusCode, status >= 400 {
                throw AIClientError.message(OpenAIWire.errorMessage(data) ?? "The server answered HTTP \(status).")
            }
            return OpenAIWire.parseModels(data)
        }
    }

    /// The connection and model a feature uses, if it is set up and usable.
    static func ready(_ feature: AIFeature) -> (connection: AIConnection, model: String)? {
        let choice = store.choice(feature)
        guard let connection = store.connection(choice.connectionID), connection.isEnabled else { return nil }
        switch connection.kind {
        case .claudeCode:
            guard let path = connection.executablePath, FileManager.default.isExecutableFile(atPath: path) else { return nil }
        case .anthropic:
            guard AIKeychain.hasKey(for: connection.id) else { return nil }
        case .openAICompatible:
            guard !(connection.baseURL ?? "").trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        }
        return (connection, choice.model)
    }

    static func stream(_ request: AIRequest, connection: AIConnection, model: String) -> AsyncThrowingStream<String, Error> {
        AIClient.stream(request, connection: connection, model: model, emptyDirectory: emptyDirectory)
    }

    /// Runs a short command and returns stdout (nil on failure or after `timeout`).
    nonisolated private static func run(_ path: String, _ args: [String], timeout: TimeInterval = 10) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 || !data.isEmpty ? data : nil
    }
}
