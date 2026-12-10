import Foundation
import AEOTCore

enum AIClientError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let m): m
        }
    }
}

/// Streams an answer (text deltas) from the connection's provider. Cancelling the
/// consuming task stops the request (Claude Code's process is terminated).
enum AIClient {
    static func stream(_ request: AIRequest, connection: AIConnection, model: String,
                       emptyDirectory: URL) -> AsyncThrowingStream<String, Error> {
        #if DEBUG
        if ProcessInfo.processInfo.environment["AEOT_AI_FAKE"] == "1" { return fake(request) }
        #endif
        switch connection.kind {
        case .claudeCode: return claudeCode(request, connection: connection, model: model, cwd: emptyDirectory)
        case .anthropic: return anthropic(request, connection: connection, model: model)
        case .openAICompatible: return openAI(request, connection: connection, model: model)
        }
    }

    // MARK: Claude Code

    private static func claudeCode(_ request: AIRequest, connection: AIConnection, model: String,
                                   cwd: URL) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            guard let path = connection.executablePath, FileManager.default.isExecutableFile(atPath: path) else {
                continuation.finish(throwing: AIClientError.message("Claude Code wasn\u{2019}t found. Check Settings \u{2192} AI."))
                return
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = ClaudeCodeWire.arguments(systemPrompt: request.system, model: model)
            process.currentDirectoryURL = cwd
            var env = ProcessInfo.processInfo.environment
            env["NO_COLOR"] = "1"
            process.environment = env
            let input = Pipe(), output = Pipe(), errors = Pipe()
            process.standardInput = input
            process.standardOutput = output
            process.standardError = errors

            let stderr = LockedData()
            errors.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty { handle.readabilityHandler = nil } else { stderr.append(chunk) }
            }
            do {
                try process.run()
            } catch {
                continuation.finish(throwing: AIClientError.message("Couldn\u{2019}t start Claude Code: \(error.localizedDescription)"))
                return
            }
            continuation.onTermination = { _ in if process.isRunning { process.terminate() } }

            let prompt = Data(request.flattened().utf8)
            DispatchQueue.global(qos: .userInitiated).async {
                // No SIGPIPE if claude exits before reading everything (it would kill AEOT).
                PipeWriter.writeAll(fd: input.fileHandleForWriting.fileDescriptor, data: prompt)
                try? input.fileHandleForWriting.close()
            }
            DispatchQueue.global(qos: .userInitiated).async {
                var buffer = Data()
                var outcome: AIStreamEvent?
                let handle = output.fileHandleForReading
                reading: while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    while let newline = buffer.firstIndex(of: 0x0A) {
                        let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
                        buffer.removeSubrange(buffer.startIndex...newline)
                        for event in ClaudeCodeWire.decode(line: line) {
                            switch event {
                            case .text(let t): continuation.yield(t)
                            case .done, .failed: outcome = event
                            }
                        }
                        if outcome != nil { break reading }
                    }
                }
                process.waitUntilExit()
                switch outcome {
                case .done: continuation.finish()
                case .failed(let message):
                    continuation.finish(throwing: AIClientError.message(ClaudeCodeWire.friendlyError(message)))
                default:
                    let tail = String(decoding: stderr.data.suffix(600), as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.finish(throwing: AIClientError.message(
                            tail.isEmpty ? "Claude Code stopped (exit \(process.terminationStatus))." : ClaudeCodeWire.friendlyError(tail)))
                }
            }
        }
    }

    // MARK: HTTP APIs

    private static func anthropic(_ request: AIRequest, connection: AIConnection, model: String) -> AsyncThrowingStream<String, Error> {
        var urlRequest = URLRequest(url: AnthropicWire.endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.setValue(AnthropicWire.version, forHTTPHeaderField: "anthropic-version")
        urlRequest.setValue(AIKeychain.key(for: connection.id) ?? "", forHTTPHeaderField: "x-api-key")
        urlRequest.httpBody = AnthropicWire.body(model: model.isEmpty ? AnthropicWire.models[1] : model, request: request)
        return sse(urlRequest, requireDone: true, decode: { AnthropicWire.decode(event: $0, data: $1) },
                   errorMessage: { AnthropicWire.errorMessage($0) })
    }

    private static func openAI(_ request: AIRequest, connection: AIConnection, model: String) -> AsyncThrowingStream<String, Error> {
        guard let url = OpenAIWire.endpoint(baseURL: connection.baseURL ?? "", path: "/chat/completions") else {
            return AsyncThrowingStream { $0.finish(throwing: AIClientError.message("Set the base URL in Settings \u{2192} AI.")) }
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        if let key = AIKeychain.key(for: connection.id), !key.isEmpty {
            urlRequest.setValue("Bearer \(key)", forHTTPHeaderField: "authorization")
        }
        urlRequest.httpBody = OpenAIWire.body(model: model, request: request)
        return sse(urlRequest, requireDone: false, decode: { _, data in OpenAIWire.decode(data: data) },
                   errorMessage: { OpenAIWire.errorMessage($0) })
    }

    private static func sse(_ request: URLRequest, requireDone: Bool, decode: @escaping @Sendable (String?, String) -> [AIStreamEvent],
                            errorMessage: @escaping @Sendable (Data) -> String?) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            var request = request
            request.timeoutInterval = 120
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                    if status >= 400 {
                        var body = Data()
                        for try await byte in bytes {
                            body.append(byte)
                            if body.count > 65_536 { break }
                        }
                        throw AIClientError.message(errorMessage(body) ?? "The provider answered HTTP \(status).")
                    }
                    var decoder = SSEDecoder()
                    var sawText = false
                    // `lines` skips blank lines, so each data line is dispatched right away.
                    for try await line in bytes.lines {
                        _ = decoder.feed(line: line)
                        guard line.hasPrefix("data:"), let event = decoder.feed(line: "") else { continue }
                        for e in decode(event.event, event.data) {
                            switch e {
                            case .text(let t): sawText = true; continuation.yield(t)
                            case .done:
                                if let problem = AIStreamCompletion.problem(sawDone: true, sawText: sawText, requireDone: requireDone) {
                                    throw AIClientError.message(problem)
                                }
                                continuation.finish(); return
                            case .failed(let m): throw AIClientError.message(m)
                            }
                        }
                    }
                    // The body ended without the provider's end marker (HTML page, non-streaming
                    // server, dropped connection).
                    if let problem = AIStreamCompletion.problem(sawDone: false, sawText: sawText, requireDone: requireDone) {
                        throw AIClientError.message(problem)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let error as URLError where error.code == .cancelled {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Debug

    #if DEBUG
    /// Deterministic answers for scripted tests (`AEOT_AI_FAKE=1`): no network, no quota.
    private static func fake(_ request: AIRequest) -> AsyncThrowingStream<String, Error> {
        let last = request.messages.last?.text ?? ""
        let shared = ["recent": "Recent blocks", "blocks": "question is about:", "selection": "selected by the user", "none": "No terminal output is shared"]
            .filter { last.contains($0.value) }.keys.sorted().joined(separator: ",")
        let text = "FAKE[\(last.count) chars; shared=\(shared)]: " + String(last.suffix(200))
        return AsyncThrowingStream { continuation in
            let task = Task {
                let third = max(text.count / 3, 1)
                var rest = Substring(text)
                while !rest.isEmpty {
                    try? await Task.sleep(for: .milliseconds(100))
                    if Task.isCancelled { break }
                    continuation.yield(String(rest.prefix(third)))
                    rest = rest.dropFirst(third)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
    #endif
}

/// Data appended from another thread.
private final class LockedData: @unchecked Sendable {
    private var storage = Data()
    private let lock = NSLock()
    func append(_ d: Data) { lock.lock(); storage.append(d); lock.unlock() }
    var data: Data { lock.lock(); defer { lock.unlock() }; return storage }
}
