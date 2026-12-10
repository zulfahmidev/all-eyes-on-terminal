import Darwin
import Testing
@testable import AEOTCore

private func snap(fg: pid_t = 10, shell: pid_t = 10, canon: Bool = true, echo: Bool = true, alt: Bool = false) -> TerminalSnapshot {
    TerminalSnapshot(foregroundProcessGroup: fg, shellPid: shell, canonical: canon, echo: echo, alternateScreen: alt)
}
@Test func shellAtPromptIsInputEvenInRawMode() { #expect(ModeDetector.mode(for: snap(canon: false, echo: false)) == .input) }
@Test func regularCommandStaysInput() { #expect(ModeDetector.mode(for: snap(fg: 20)) == .input) }
@Test func rawProgramIsDirect() { #expect(ModeDetector.mode(for: snap(fg: 20, canon: false)) == .direct) }
@Test func passwordPromptIsDirect() { #expect(ModeDetector.mode(for: snap(fg: 20, echo: false)) == .direct) }
@Test func alternateScreenIsDirect() { #expect(ModeDetector.mode(for: snap(fg: 20, alt: true)) == .direct) }
@Test func unknownForegroundIsInput() { #expect(ModeDetector.mode(for: snap(fg: -1)) == .input) }
@Test func shellAtPromptFlag() { #expect(snap().shellAtPrompt && !snap(fg: 20).shellAtPrompt && snap(fg: -1).shellAtPrompt) }

@Test func debounceToDirect() {
    var d = ModeDebouncer(toDirectDelay: 0.05)
    #expect(d.update(.direct, now: 0) == .input)
    #expect(d.update(.direct, now: 0.04) == .input)
    #expect(d.update(.direct, now: 0.06) == .direct)
    #expect(d.update(.input, now: 0.07) == .direct)
    #expect(d.update(.input, now: 0.18) == .input)
}
@Test func debounceResetsOnFlicker() {
    var d = ModeDebouncer(toDirectDelay: 0.05)
    _ = d.update(.direct, now: 0)
    _ = d.update(.input, now: 0.03)
    #expect(d.update(.direct, now: 0.06) == .input)
    #expect(d.update(.direct, now: 0.12) == .direct)
}

@Test func defaultSwitchesToDirectImmediately() {
    // A password prompt must take keystrokes at once, never the input box.
    var d = ModeDebouncer()
    #expect(d.update(.direct, now: 0) == .direct)
    #expect(d.update(.input, now: 0.05) == .direct)
    #expect(d.update(.input, now: 0.16) == .input)
}

@Test func longRunningCommandTakesTheKeyboard() {
    // A server (node index.js): after a short grace period the input box goes away, but the
    // output stays in the block list ("running"), unlike full-screen programs ("direct").
    let plain = snap(fg: 20)
    #expect(ModeDetector.mode(for: plain, commandRunningFor: nil) == .input)
    #expect(ModeDetector.mode(for: plain, commandRunningFor: 0.1) == .input)      // short commands don't flicker
    #expect(ModeDetector.mode(for: plain, commandRunningFor: 0.5) == .running)
    #expect(ModeDetector.mode(for: snap(), commandRunningFor: 0.5) == .running)    // builtins like `read` too
    #expect(ModeDetector.mode(for: snap(fg: 20, canon: false), commandRunningFor: 0.5) == .direct)  // vim etc.
}
@Test func debounceSwitchesToRunningImmediately() {
    var d = ModeDebouncer()
    #expect(d.update(.running, now: 0) == .running)
}
