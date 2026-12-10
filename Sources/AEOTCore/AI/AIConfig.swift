import Foundation
import Observation

public enum AIProviderKind: String, Codable, CaseIterable {
    case claudeCode, anthropic, openAICompatible

    public var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .anthropic: "Anthropic API"
        case .openAICompatible: "OpenAI-compatible API"
        }
    }
}

/// A way to reach an AI model. API keys are not stored here (they live in the Keychain).
public struct AIConnection: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var kind: AIProviderKind
    /// OpenAI-compatible base URL (e.g. `https://api.openai.com/v1`).
    public var baseURL: String?
    /// Claude Code binary.
    public var executablePath: String?
    /// How much text (characters) one request may carry, chat history included.
    public var contextChars: Int
    public var isEnabled: Bool

    /// Claude Code is created by AEOT and can't be deleted (only disabled).
    public var isBuiltIn: Bool { kind == .claudeCode }

    public init(id: UUID = UUID(), name: String, kind: AIProviderKind, baseURL: String? = nil,
                executablePath: String? = nil, contextChars: Int, isEnabled: Bool = true) {
        self.id = id; self.name = name; self.kind = kind; self.baseURL = baseURL
        self.executablePath = executablePath; self.contextChars = contextChars; self.isEnabled = isEnabled
    }

    public static let defaultContextChars = 60_000
    public static let localContextChars = 24_000

    /// Local model servers usually have small context windows.
    public static func defaultContext(kind: AIProviderKind, baseURL: String?) -> Int {
        guard kind == .openAICompatible, let host = baseURL.flatMap(URL.init(string:))?.host?.lowercased() else {
            return defaultContextChars
        }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" ? localContextChars : defaultContextChars
    }
}

public enum AIFeature: String, CaseIterable, Codable {
    case chat, commitMessage

    public var title: String {
        switch self {
        case .chat: "Chat"
        case .commitMessage: "Commit messages"
        }
    }
}

/// Which connection and model a feature uses ("" = the provider's default model).
public struct AIFeatureChoice: Codable, Equatable {
    public var connectionID: UUID?
    public var model: String

    public init(connectionID: UUID? = nil, model: String = "") {
        self.connectionID = connectionID
        self.model = model
    }
}

public struct OpenAIPreset: Equatable {
    public var name: String
    public var baseURL: String
    public var contextChars: Int

    public static let all: [OpenAIPreset] = [
        OpenAIPreset(name: "OpenAI", baseURL: "https://api.openai.com/v1", contextChars: 60_000),
        OpenAIPreset(name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", contextChars: 60_000),
        OpenAIPreset(name: "Groq", baseURL: "https://api.groq.com/openai/v1", contextChars: 60_000),
        OpenAIPreset(name: "DeepSeek", baseURL: "https://api.deepseek.com/v1", contextChars: 60_000),
        OpenAIPreset(name: "Google Gemini", baseURL: "https://generativelanguage.googleapis.com/v1beta/openai", contextChars: 60_000),
        OpenAIPreset(name: "Ollama", baseURL: "http://localhost:11434/v1", contextChars: 24_000),
        OpenAIPreset(name: "LM Studio", baseURL: "http://localhost:1234/v1", contextChars: 24_000),
        OpenAIPreset(name: "Custom", baseURL: "", contextChars: 60_000),
    ]
}

public enum AIConfigError: Error, Equatable {
    case blankName, nameTaken
}

/// AI connections and per-feature choices, persisted as `ai.json` (0600).
@Observable
public final class AIConfigStore {
    public private(set) var connections: [AIConnection] = []
    private var choices: [AIFeature: AIFeatureChoice] = [:]

    @ObservationIgnored private let fileURL: URL

    private struct FileContents: Codable {
        var version: Int
        var connections: [AIConnection]
        var chat: AIFeatureChoice
        var commitMessage: AIFeatureChoice
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
        load()
    }

    public func connection(_ id: UUID?) -> AIConnection? {
        guard let id else { return nil }
        return connections.first { $0.id == id }
    }

    public func choice(_ feature: AIFeature) -> AIFeatureChoice {
        choices[feature] ?? AIFeatureChoice()
    }

    public func setChoice(_ feature: AIFeature, _ choice: AIFeatureChoice) {
        choices[feature] = choice
        commit()
    }

    @discardableResult
    public func add(kind: AIProviderKind, name: String, baseURL: String?) throws -> AIConnection {
        let clean = try validated(name, excluding: nil)
        let connection = AIConnection(name: clean, kind: kind, baseURL: baseURL,
                                      contextChars: AIConnection.defaultContext(kind: kind, baseURL: baseURL))
        connections.append(connection)
        commit()
        return connection
    }

    public func rename(_ id: UUID, to name: String) throws {
        guard let i = connections.firstIndex(where: { $0.id == id }) else { return }
        connections[i].name = try validated(name, excluding: id)
        commit()
    }

    /// Replaces a connection's settings (matched by id; the name is kept unique by `rename`).
    public func update(_ connection: AIConnection) {
        guard let i = connections.firstIndex(where: { $0.id == connection.id }) else { return }
        var c = connection
        c.kind = connections[i].kind
        c.name = connections[i].name
        connections[i] = c
        commit()
    }

    /// Deletes a connection (never the built-in) and clears features that used it.
    public func delete(_ id: UUID) {
        guard let c = connection(id), !c.isBuiltIn else { return }
        connections.removeAll { $0.id == id }
        for feature in AIFeature.allCases where choices[feature]?.connectionID == id {
            choices[feature] = AIFeatureChoice()
        }
        commit()
    }

    /// Creates (or updates the path of) the built-in Claude Code connection. Features
    /// without a connection start out using it.
    public func ensureClaudeCode(path: String?) {
        if let i = connections.firstIndex(where: { $0.kind == .claudeCode }) {
            if let path, connections[i].executablePath != path {
                connections[i].executablePath = path
                commit()
            }
            return
        }
        guard let path else { return }
        let builtIn = AIConnection(name: "Claude Code", kind: .claudeCode, executablePath: path,
                                   contextChars: AIConnection.defaultContextChars)
        connections.insert(builtIn, at: 0)
        for feature in AIFeature.allCases where choices[feature]?.connectionID == nil {
            choices[feature] = AIFeatureChoice(connectionID: builtIn.id, model: choices[feature]?.model ?? "")
        }
        commit()
    }

    // MARK: - Private

    private func validated(_ name: String, excluding id: UUID?) throws -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw AIConfigError.blankName }
        guard !connections.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(clean) == .orderedSame }) else {
            throw AIConfigError.nameTaken
        }
        return clean
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let contents = try? JSONDecoder().decode(FileContents.self, from: data) else { return }
        connections = contents.connections
        choices = [.chat: contents.chat, .commitMessage: contents.commitMessage]
        sortBuiltInFirst()
    }

    private func sortBuiltInFirst() {
        connections = connections.filter(\.isBuiltIn) + connections.filter { !$0.isBuiltIn }
    }

    private func commit() {
        sortBuiltInFirst()
        let contents = FileContents(version: 1, connections: connections,
                                    chat: choice(.chat), commitMessage: choice(.commitMessage))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(contents) else { return }
        try? PrivateFile.write(data, to: fileURL)
    }
}

/// A model name typed in Settings (sent as JSON / an argument, never through a shell):
/// empty (the provider's default) or letters, digits and `. _ - : / @`, at most 200, not
/// starting with "-" (it goes after `--model` on Claude Code's command line).
public enum AIModelName {
    public static func isValid(_ name: String) -> Bool {
        name.count <= 200 && !name.hasPrefix("-") && name.unicodeScalars.allSatisfy {
            $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "._-:/@".unicodeScalars.contains($0))
        }
    }
}
