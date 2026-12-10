import Testing
@testable import AEOTCore

@Test func usesShellEnvWhenExecutable() { #expect(ShellResolver.resolve(environment: ["SHELL": "/opt/homebrew/bin/fish"], isExecutable: { _ in true }) == "/opt/homebrew/bin/fish") }
@Test func fallsBackToZshWhenShellInvalid() {
    #expect(ShellResolver.resolve(environment: ["SHELL": "/nope"], isExecutable: { $0 == "/bin/zsh" }) == "/bin/zsh")
    #expect(ShellResolver.resolve(environment: [:], isExecutable: { _ in true }) == "/bin/zsh")
    #expect(ShellResolver.resolve(environment: ["SHELL": ""], isExecutable: { _ in true }) == "/bin/zsh")
}
@Test func loginArgv0() { #expect(ShellResolver.loginArgv0(for: "/bin/zsh") == "-zsh") }
