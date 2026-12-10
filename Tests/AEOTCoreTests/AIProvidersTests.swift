import Foundation
import Testing
@testable import AEOTCore

private let req = AIRequest(system: "sys", messages: [AIMessage(role: .user, text: "hi"), AIMessage(role: .assistant, text: "yo"),
                                                       AIMessage(role: .user, text: "q")])

@Test func claudeCodeArgumentsAreLockedDown() {
    let args = ClaudeCodeWire.arguments(systemPrompt: "S", model: "")
    for flag in ["-p", "--tools", "--no-session-persistence", "--strict-mcp-config", "--disable-slash-commands",
                 "--setting-sources", "--verbose", "--output-format", "--include-partial-messages", "--system-prompt"] {
        #expect(args.contains(flag), "\(flag)")
    }
    #expect(args[args.firstIndex(of: "--tools")! + 1] == "")
    #expect(args[args.firstIndex(of: "--setting-sources")! + 1] == "")
    #expect(args[args.firstIndex(of: "--output-format")! + 1] == "stream-json")
    #expect(args[args.firstIndex(of: "--system-prompt")! + 1] == "S")
    #expect(!args.contains("--bare") && !args.contains("--model"))
    let withModel = ClaudeCodeWire.arguments(systemPrompt: "S", model: "haiku")
    #expect(withModel[withModel.firstIndex(of: "--model")! + 1] == "haiku")
}
@Test func claudeCodeDecodesStream() {
    let lines = [
        #"{"type":"system","subtype":"init","tools":[]}"#,
        #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"pong"}}}"#,
        #"{"type":"assistant","message":{"content":[{"type":"text","text":"pong"}]}}"#,
        #"{"type":"result","subtype":"success","is_error":false,"result":"pong"}"#,
    ]
    #expect(lines.flatMap(ClaudeCodeWire.decode(line:)) == [.text("pong"), .done])
    #expect(ClaudeCodeWire.decode(line: "not json") == [])
}
@Test func claudeCodeErrorResult() {
    #expect(ClaudeCodeWire.decode(line: #"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in"}"#)
            == [.failed("Not logged in")])
    #expect(ClaudeCodeWire.decode(line: #"{"type":"result","subtype":"error_max_turns","is_error":false}"#)
            == [.failed("error_max_turns")])
}
@Test func anthropicBodyAndSSE() throws {
    let body = try JSONSerialization.jsonObject(with: AnthropicWire.body(model: "claude-haiku-5-5", request: req)) as! [String: Any]
    #expect(body["model"] as? String == "claude-haiku-5-5" && body["stream"] as? Bool == true && body["system"] as? String == "sys")
    #expect((body["messages"] as? [[String: Any]])?.map { $0["role"] as? String } == ["user", "assistant", "user"])
    #expect(AnthropicWire.decode(event: "content_block_delta", data: #"{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hel"}}"#) == [.text("Hel")])
    #expect(AnthropicWire.decode(event: "message_stop", data: #"{"type":"message_stop"}"#) == [.done])
    #expect(AnthropicWire.decode(event: "ping", data: "{}") == [])
}
@Test func anthropicErrorEvent() {
    #expect(AnthropicWire.decode(event: "error", data: #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)
            == [.failed("Overloaded")])
    #expect(AnthropicWire.errorMessage(Data(#"{"type":"error","error":{"message":"invalid x-api-key"}}"#.utf8)) == "invalid x-api-key")
}
@Test func openAIStreamAndDone() throws {
    let body = try JSONSerialization.jsonObject(with: OpenAIWire.body(model: "gpt", request: req)) as! [String: Any]
    #expect((body["messages"] as? [[String: Any]])?.map { $0["role"] as? String } == ["system", "user", "assistant", "user"])
    #expect(body["stream"] as? Bool == true)
    #expect(OpenAIWire.decode(data: #"{"choices":[{"delta":{"content":"Hi"}}]}"#) == [.text("Hi")])
    #expect(OpenAIWire.decode(data: #"{"choices":[{"delta":{}}]}"#) == [])
    #expect(OpenAIWire.decode(data: "[DONE]") == [.done])
}
@Test func openAIErrorPayload() {
    #expect(OpenAIWire.decode(data: #"{"error":{"message":"Incorrect API key"}}"#) == [.failed("Incorrect API key")])
    #expect(OpenAIWire.errorMessage(Data(#"{"error":{"message":"model not found"}}"#.utf8)) == "model not found")
}
@Test func openAIModelsParsed() {
    #expect(OpenAIWire.parseModels(Data(#"{"data":[{"id":"b"},{"id":"a"}]}"#.utf8)) == ["a", "b"])
}
@Test func sseMultilineData() {
    var d = SSEDecoder()
    #expect(d.feed(line: "event: x") == nil)
    #expect(d.feed(line: "data: one") == nil)
    #expect(d.feed(line: "data: two") == nil)
    let e = d.feed(line: "")
    #expect(e?.event == "x" && e?.data == "one\ntwo")
    #expect(d.feed(line: ": comment") == nil)
    #expect(d.feed(line: "data: solo") == nil)
    #expect(d.feed(line: "")?.event == nil)
}
@Test func locatesClaudeInKnownPaths() {
    #expect(ClaudeCodeWire.locate(home: "/Users/z", fileExists: { $0 == "/Users/z/.local/bin/claude" }) == "/Users/z/.local/bin/claude")
    #expect(ClaudeCodeWire.locate(home: "/Users/z", fileExists: { $0 == "/opt/homebrew/bin/claude" }) == "/opt/homebrew/bin/claude")
    #expect(ClaudeCodeWire.locate(home: "/Users/z", fileExists: { _ in false }) == nil)
}
@Test func parsesAuthStatus() {
    #expect(ClaudeCodeWire.isLoggedIn(statusJSON: Data(#"{"loggedIn":true,"email":"x"}"#.utf8)) == true)
    #expect(ClaudeCodeWire.isLoggedIn(statusJSON: Data(#"{"loggedIn":false}"#.utf8)) == false)
    #expect(ClaudeCodeWire.isLoggedIn(statusJSON: Data("garbage".utf8)) == nil)
}
