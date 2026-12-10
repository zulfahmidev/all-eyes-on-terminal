import Darwin
import Foundation
import Testing
@testable import AEOTCore

private let M = Redactor.mask

@Test func writingToAClosedPipeFailsInsteadOfKillingTheApp() {
    var fds: [Int32] = [0, 0]
    #expect(pipe(&fds) == 0)
    close(fds[0])  // the reader is gone (e.g. claude exited early)
    let ok = PipeWriter.writeAll(fd: fds[1], data: Data(repeating: 0x61, count: 200_000))
    close(fds[1])
    #expect(ok == false)  // and the test process is still alive (no SIGPIPE)
}
@Test func writingToAnOpenPipeSucceeds() {
    var fds: [Int32] = [0, 0]
    #expect(pipe(&fds) == 0)
    let ok = PipeWriter.writeAll(fd: fds[1], data: Data("hello".utf8))
    close(fds[1])
    var buf = [UInt8](repeating: 0, count: 16)
    let n = read(fds[0], &buf, 16)
    close(fds[0])
    #expect(ok && n == 5)
}
@Test func onlyWebLinksMayOpen() {
    #expect(SafeLinks.canOpen(URL(string: "https://example.com")!))
    #expect(SafeLinks.canOpen(URL(string: "HTTP://example.com/x")!))
    for bad in ["file:///Applications/Calculator.app", "smb://host/share", "x-app://do", "javascript:alert(1)", "mailto:a@b.c"] {
        #expect(!SafeLinks.canOpen(URL(string: bad)!), "\(bad)")
    }
}
@Test func redactsJSONHeaderAndPrefixedTokens() {
    #expect(Redactor.redact(#"{"access_token": "gho_abcdef123456", "password": "hunter22"}"#, secrets: [])
            == #"{"access_token": "\#(M)", "password": "\#(M)"}"#)
    #expect(Redactor.redact("x-api-key: sk-ant-api03-abcdef", secrets: []) == "x-api-key: \(M)")
    #expect(Redactor.redact("Authorization: token ghp_abcdefghijklmnop", secrets: []) == "Authorization: token \(M)")
    #expect(Redactor.redact(#"PASSWORD="my secret pass" next"#, secrets: []) == #"PASSWORD="\#(M)" next"#)
    #expect(Redactor.redact("use ghp_1234567890abcdefABCD and github_pat_11AAAA_bbbb", secrets: []) == "use \(M) and \(M)")
    #expect(Redactor.redact("key sk-proj-abc123def456ghi789 here", secrets: []) == "key \(M) here")
    #expect(Redactor.redact("slack xoxb-1234-5678-abcdef", secrets: []) == "slack \(M)")
    #expect(Redactor.redact("task-list ask-me risk-free", secrets: []) == "task-list ask-me risk-free")
}
@Test func redactsTruncatedPrivateKeys() {
    #expect(Redactor.redact("a\n-----BEGIN RSA PRIVATE KEY-----\nMIIEow\nAAAA", secrets: []) == "a\n\(M)")
    #expect(Redactor.redact("MIIEow\nAAAA\n-----END RSA PRIVATE KEY-----\nafter", secrets: []) == "\(M)\nafter")
}
@Test func streamCompletionRules() {
    #expect(AIStreamCompletion.problem(sawDone: true, sawText: true, requireDone: true) == nil)
    #expect(AIStreamCompletion.problem(sawDone: false, sawText: false, requireDone: false) != nil)
    #expect(AIStreamCompletion.problem(sawDone: false, sawText: true, requireDone: false) == nil)
    #expect(AIStreamCompletion.problem(sawDone: false, sawText: true, requireDone: true) == "The answer was cut off.")
}
@Test func claudeLoginErrorIsFriendly() {
    #expect(ClaudeCodeWire.friendlyError("Invalid API key · Please run /login").contains("Settings"))
    #expect(ClaudeCodeWire.friendlyError("Not logged in · Please run /login").contains("isn\u{2019}t signed in"))
    #expect(ClaudeCodeWire.friendlyError("Overloaded") == "Overloaded")
}
