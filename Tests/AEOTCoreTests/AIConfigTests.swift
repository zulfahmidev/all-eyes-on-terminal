import Foundation
import Testing
@testable import AEOTCore

private func tempFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("aeot-ai-\(UUID().uuidString)/ai.json")
}

@Test func aiConfigPersistsAndReloads() throws {
    let url = tempFile()
    let s = AIConfigStore(fileURL: url)
    let c = try s.add(kind: .openAICompatible, name: "OpenAI", baseURL: "https://api.openai.com/v1")
    s.setChoice(.chat, AIFeatureChoice(connectionID: c.id, model: "gpt-4o-mini"))
    let r = AIConfigStore(fileURL: url)
    #expect(r.connections == s.connections)
    #expect(r.choice(.chat) == AIFeatureChoice(connectionID: c.id, model: "gpt-4o-mini"))
    #expect(r.connection(c.id)?.baseURL == "https://api.openai.com/v1")
}
@Test func claudeCodeIsBuiltInFirstAndUndeletable() throws {
    let s = AIConfigStore(fileURL: tempFile())
    _ = try s.add(kind: .anthropic, name: "Anthropic", baseURL: nil)
    s.ensureClaudeCode(path: "/x/claude")
    s.ensureClaudeCode(path: "/y/claude")
    #expect(s.connections.filter { $0.kind == .claudeCode }.count == 1)
    #expect(s.connections[0].kind == .claudeCode && s.connections[0].isBuiltIn)
    #expect(s.connections[0].executablePath == "/y/claude")
    s.delete(s.connections[0].id)
    #expect(s.connections[0].kind == .claudeCode)
    // The built-in becomes the default for features without a choice.
    #expect(s.choice(.chat).connectionID == s.connections[0].id)
    #expect(s.choice(.commitMessage).connectionID == s.connections[0].id)
}
@Test func noClaudeCodeWithoutPath() {
    let s = AIConfigStore(fileURL: tempFile())
    s.ensureClaudeCode(path: nil)
    #expect(s.connections.isEmpty)
}
@Test func deletingAConnectionClearsChoices() throws {
    let s = AIConfigStore(fileURL: tempFile())
    let c = try s.add(kind: .openAICompatible, name: "Ollama", baseURL: "http://localhost:11434/v1")
    s.setChoice(.commitMessage, AIFeatureChoice(connectionID: c.id, model: "qwen"))
    s.delete(c.id)
    #expect(s.choice(.commitMessage).connectionID == nil)
    #expect(s.connection(c.id) == nil)
}
@Test func connectionNamesAreUniqueAndNotBlank() throws {
    let s = AIConfigStore(fileURL: tempFile())
    let a = try s.add(kind: .anthropic, name: "  Work  ", baseURL: nil)
    #expect(a.name == "Work")
    #expect(throws: AIConfigError.nameTaken) { try s.add(kind: .anthropic, name: "work", baseURL: nil) }
    #expect(throws: AIConfigError.blankName) { try s.add(kind: .anthropic, name: "  ", baseURL: nil) }
    let b = try s.add(kind: .anthropic, name: "Other", baseURL: nil)
    #expect(throws: AIConfigError.nameTaken) { try s.rename(b.id, to: "WORK") }
    try s.rename(b.id, to: "Personal")
    #expect(s.connection(b.id)?.name == "Personal")
}
@Test func aiConfigFileIsPrivate() throws {
    let url = tempFile()
    _ = try AIConfigStore(fileURL: url).add(kind: .anthropic, name: "A", baseURL: nil)
    let perms = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
    #expect(perms?.intValue == 0o600)
}
@Test func presetsHaveLocalContextSizes() {
    #expect(OpenAIPreset.all.first { $0.name == "Ollama" }?.contextChars == 24_000)
    #expect(OpenAIPreset.all.first { $0.name == "LM Studio" }?.contextChars == 24_000)
    #expect(OpenAIPreset.all.first { $0.name == "OpenAI" }?.contextChars == 60_000)
    #expect(OpenAIPreset.all.first { $0.name == "OpenAI" }?.baseURL == "https://api.openai.com/v1")
}
@Test func newConnectionsGetDefaultContextSize() throws {
    let s = AIConfigStore(fileURL: tempFile())
    #expect(try s.add(kind: .anthropic, name: "A", baseURL: nil).contextChars == 60_000)
    #expect(try s.add(kind: .openAICompatible, name: "L", baseURL: "http://localhost:11434/v1").contextChars == 24_000)
}

@Test func modelNamesAreValidated() {
    for ok in ["", "claude-sonnet-5-5", "gpt-4o-mini", "llama3.1:8b", "org/model@v2", "us.anthropic.claude-opus-5-5"] {
        #expect(AIModelName.isValid(ok), "\(ok)")
    }
    for bad in ["has space", "a\nb", "--model", "x;rm", "ünï", String(repeating: "a", count: 201)] {
        #expect(!AIModelName.isValid(bad), "\(bad)")
    }
}
@Test func invalidSavedModelIsNotPassedToClaudeCode() {
    #expect(!ClaudeCodeWire.arguments(systemPrompt: "s", model: "--tools=Bash").contains("--tools=Bash"))
    #expect(ClaudeCodeWire.arguments(systemPrompt: "s", model: "sonnet").suffix(2) == ["--model", "sonnet"])
}
