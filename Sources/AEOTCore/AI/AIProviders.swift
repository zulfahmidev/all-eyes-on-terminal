import Foundation

/// What a provider stream produced.
public enum AIStreamEvent: Equatable {
    case text(String)
    case done
    case failed(String)
}

private func json(_ text: String) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
}

private func json(_ data: Data) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

/// Server-sent events, one line at a time.
public struct SSEDecoder {
    private var event: String?
    private var data: [String] = []

    public init() {}

    /// Returns a dispatched event at a blank line.
    public mutating func feed(line: String) -> (event: String?, data: String)? {
        if line.isEmpty {
            defer { event = nil; data = [] }
            return data.isEmpty ? nil : (event, data.joined(separator: "\n"))
        }
        if line.hasPrefix(":") { return nil }
        let (field, value) = Self.split(line)
        switch field {
        case "event": event = value
        case "data": data.append(value)
        default: break
        }
        return nil
    }

    private static func split(_ line: String) -> (String, String) {
        guard let colon = line.firstIndex(of: ":") else { return (line, "") }
        var value = line[line.index(after: colon)...]
        if value.first == " " { value = value.dropFirst() }
        return (String(line[..<colon]), String(value))
    }
}

// MARK: - Anthropic Messages API

public enum AnthropicWire {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let version = "2023-06-01"
    public static let models = ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]

    public static func body(model: String, request: AIRequest, maxTokens: Int = 8192) -> Data {
        let messages = request.messages.map { ["role": $0.role == .user ? "user" : "assistant", "content": $0.text] }
        let object: [String: Any] = ["model": model, "max_tokens": maxTokens, "stream": true,
                                     "system": request.system, "messages": messages]
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    public static func decode(event: String?, data: String) -> [AIStreamEvent] {
        guard let object = json(data) else { return [] }
        switch event ?? object["type"] as? String {
        case "content_block_delta":
            if let delta = object["delta"] as? [String: Any], let text = delta["text"] as? String { return [.text(text)] }
            return []
        case "message_stop":
            return [.done]
        case "error":
            return [.failed(((object["error"] as? [String: Any])?["message"] as? String) ?? "The provider returned an error.")]
        default:
            return []
        }
    }

    /// The message of an error response body, if any.
    public static func errorMessage(_ data: Data) -> String? {
        (json(data)?["error"] as? [String: Any])?["message"] as? String
    }
}

// MARK: - OpenAI-compatible Chat Completions

public enum OpenAIWire {
    public static func endpoint(baseURL: String, path: String) -> URL? {
        let base = baseURL.trimmingCharacters(in: .whitespaces)
        guard !base.isEmpty else { return nil }
        return URL(string: (base.hasSuffix("/") ? String(base.dropLast()) : base) + path)
    }

    public static func body(model: String, request: AIRequest) -> Data {
        var messages: [[String: String]] = [["role": "system", "content": request.system]]
        messages += request.messages.map { ["role": $0.role == .user ? "user" : "assistant", "content": $0.text] }
        let object: [String: Any] = ["model": model, "stream": true, "messages": messages]
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    public static func decode(data: String) -> [AIStreamEvent] {
        if data.trimmingCharacters(in: .whitespaces) == "[DONE]" { return [.done] }
        guard let object = json(data) else { return [] }
        if let error = object["error"] as? [String: Any] {
            return [.failed(error["message"] as? String ?? "The provider returned an error.")]
        }
        guard let choice = (object["choices"] as? [[String: Any]])?.first,
              let delta = choice["delta"] as? [String: Any],
              let text = delta["content"] as? String, !text.isEmpty else { return [] }
        return [.text(text)]
    }

    public static func errorMessage(_ data: Data) -> String? {
        let object = json(data)
        if let error = object?["error"] as? [String: Any] { return error["message"] as? String }
        return object?["error"] as? String
    }

    public static func parseModels(_ data: Data) -> [String] {
        ((json(data)?["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }.sorted()
    }
}

// MARK: - Claude Code (headless `claude -p`)

public enum ClaudeCodeWire {
    /// "" = Claude Code's default model.
    public static let models = ["", "haiku", "sonnet", "opus"]

    /// Locked down: no tools, no MCP servers, skills, settings, hooks or plugins of the
    /// user's, no saved session. The prompt comes on stdin.
    public static func arguments(systemPrompt: String, model: String) -> [String] {
        var args = ["-p", "--tools", "", "--no-session-persistence",
                    "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                    "--strict-mcp-config", "--disable-slash-commands", "--setting-sources", "",
                    "--system-prompt", systemPrompt]
        // A saved name that isn't valid (e.g. starting with "-") is left out, not passed on.
        if !model.isEmpty, AIModelName.isValid(model) { args += ["--model", model] }
        return args
    }

    public static func decode(line: String) -> [AIStreamEvent] {
        guard let object = json(line) else { return [] }
        switch object["type"] as? String {
        case "stream_event":
            guard let event = object["event"] as? [String: Any], event["type"] as? String == "content_block_delta",
                  let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String else { return [] }
            return [.text(text)]
        case "result":
            let isError = object["is_error"] as? Bool ?? false
            let subtype = object["subtype"] as? String ?? "error"
            if !isError && subtype == "success" { return [.done] }
            return [.failed((isError ? object["result"] as? String : nil) ?? subtype)]
        default:
            return []
        }
    }

    /// Claude Code's own wording points at its `/login` command; in AEOT, sign-in is in Settings.
    public static func friendlyError(_ message: String) -> String {
        let m = message.lowercased()
        if m.contains("/login") || m.contains("not logged in") || m.contains("invalid api key") {
            return "Claude Code isn\u{2019}t signed in. Sign in from Settings \u{2192} AI."
        }
        return message
    }

    public static func locate(home: String, fileExists: (String) -> Bool) -> String? {
        ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
            .first(where: fileExists)
    }

    /// `claude auth status --json` → loggedIn (nil if it can't be read).
    public static func isLoggedIn(statusJSON: Data) -> Bool? {
        json(statusJSON)?["loggedIn"] as? Bool
    }
}
