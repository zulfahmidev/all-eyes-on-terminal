import Testing
@testable import AEOTCore

private func b(_ s: String) -> [UInt8] { Array(s.utf8) }

@Test func singleLineAtPrompt() { #expect(SubmitEncoder.encode("ls -la", atPrompt: true) == b("ls -la\r")) }
@Test func emptyAtPrompt() { #expect(SubmitEncoder.encode("", atPrompt: true) == [13]) }
@Test func encodesUnicodeAsUTF8() { #expect(SubmitEncoder.encode("echo 'héllo 👋'", atPrompt: true) == b("echo 'héllo 👋'\r")) }
@Test func multiLineAtPromptUsesBracketedPaste() { #expect(SubmitEncoder.encode("echo a\necho b", atPrompt: true) == b("\u{1b}[200~echo a\necho b\u{1b}[201~\r")) }
@Test func normalizesCRLF() { #expect(SubmitEncoder.encode("echo a\r\necho b", atPrompt: true) == b("\u{1b}[200~echo a\necho b\u{1b}[201~\r")) }
@Test func trimsTrailingNewlines() { #expect(SubmitEncoder.encode("echo a\necho b\n\n", atPrompt: true) == b("\u{1b}[200~echo a\necho b\u{1b}[201~\r")) }
@Test func stripsEscapeInsideBracketedPaste() { #expect(SubmitEncoder.encode("a\u{1b}[201~b\nc", atPrompt: true) == b("\u{1b}[200~a[201~b\nc\u{1b}[201~\r")) }
@Test func lineForRunningProgram() { #expect(SubmitEncoder.encode("y", atPrompt: false) == b("y\r")) }
@Test func multiLineForRunningProgramSendsLines() { #expect(SubmitEncoder.encode("a\nb", atPrompt: false) == b("a\rb\r")) }

@Test func singleLineWithTabIsPastedLiterally() {
    // A raw TAB would trigger zsh completion and mangle the command.
    #expect(SubmitEncoder.encode("printf 'a\tb'", atPrompt: true) == b("\u{1b}[200~printf 'a\tb'\u{1b}[201~\r"))
}
