import Darwin
import Foundation
import Testing
@testable import AEOTCore

@Test func noIntegrationForBash() {
    #expect(ShellIntegration.environment(for: "/bin/bash", integrationDirectory: URL(fileURLWithPath: "/tmp/x"), userZdotdir: nil, nonce: "n").isEmpty)
}
@Test func zshEnvironment() {
    let env = ShellIntegration.environment(for: "/bin/zsh", integrationDirectory: URL(fileURLWithPath: "/tmp/x"), userZdotdir: "/Users/z", nonce: "n1")
    #expect(env == ["ZDOTDIR": "/tmp/x", "AEOT_USER_ZDOTDIR": "/Users/z", "AEOT_SHELL_INTEGRATION": "1", "AEOT_NONCE": "n1"])
}

@Test func zshIntegrationKeepsUserHistoryAndEmitsMarkers() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("aeot-it-\(UUID().uuidString)")
    let home = root.appendingPathComponent("home")
    let integration = root.appendingPathComponent("integration")
    try fm.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    try "echo from-user-rc\n".write(to: home.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
    try ShellIntegration.installZsh(in: integration)

    var master: Int32 = 0, slave: Int32 = 0
    #expect(openpty(&master, &slave, nil, nil, nil) == 0)
    let slaveHandle = FileHandle(fileDescriptor: slave, closeOnDealloc: true)

    var env = ["HOME": home.path, "PATH": "/usr/bin:/bin", "TERM": "xterm-256color", "USER": NSUserName()]
    for (k, v) in ShellIntegration.environment(for: "/bin/zsh", integrationDirectory: integration, userZdotdir: home.path, nonce: "k3y") { env[k] = v }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/zsh")
    process.arguments = ["-i"]
    process.environment = env
    process.standardInput = slaveHandle
    process.standardOutput = slaveHandle
    process.standardError = slaveHandle
    try process.run()

    var output: [UInt8] = []
    func pump(_ seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        var buf = [UInt8](repeating: 0, count: 4096)
        while Date() < end {
            var pfd = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            if poll(&pfd, 1, 50) > 0 {
                let n = read(master, &buf, buf.count)
                if n <= 0 { return }
                output += buf[0..<n]
            }
        }
    }
    pump(2)
    for cmd in ["echo hi\r", "\r", "false\r", "echo é\r", "echo )\r", "print $HISTFILE\r", "print \"nonce=[$AEOT_NONCE]\"\r", "exit\r"] {
        _ = cmd.utf8CString.withUnsafeBufferPointer { write(master, $0.baseAddress, cmd.utf8.count) }
        pump(1)
    }
    process.waitUntilExit()
    close(master)

    let text = String(decoding: output, as: UTF8.self)
    #expect(text.contains("from-user-rc"))
    #expect(text.contains("\u{1b}]6973;k3y;A\u{07}"))
    #expect(text.contains("\u{1b}]6973;k3y;C;echo%20hi\u{07}"))
    #expect(text.contains("\u{1b}]6973;k3y;C;echo%20%C3%A9\u{07}"))
    #expect(text.contains("\u{1b}]6973;k3y;D;1\u{07}"))
    #expect(text.contains("\u{1b}]6973;k3y;P;"))
    #expect(!text.contains("\u{1b}]133;"))
    #expect(text.contains("\u{1b}]6973;k3y;T;node;"))
    // Parse error: the line is reported as submitted, then as aborted (it never ran).
    #expect(text.contains("\u{1b}]6973;k3y;S;echo%20%29\u{07}"))
    #expect(text.contains("\u{1b}]6973;k3y;E;1\u{07}"))
    #expect(text.contains("\(home.path)/.zsh_history"))
    // The nonce isn't visible to programs the shell runs.
    #expect(text.contains("nonce=[]"))
    #expect(!text.contains("\u{1b}]6973;A\u{07}"))
}


@Test func zshAppliesTabEnvironmentFileBeforeEachCommand() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("aeot-envit-\(UUID().uuidString)")
    let home = root.appendingPathComponent("home")
    let integration = root.appendingPathComponent("integration")
    try fm.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    try "export KEEP=from-rc\n".write(to: home.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
    try ShellIntegration.installZsh(in: integration)
    let envFile = root.appendingPathComponent("tab.zsh")
    try EnvScript.script(effective: ["FOO": "one", "KEEP": "aeot", "content": "c1"], previouslyApplied: []).write(to: envFile, atomically: true, encoding: .utf8)

    var master: Int32 = 0, slave: Int32 = 0
    #expect(openpty(&master, &slave, nil, nil, nil) == 0)
    let handle = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
    var env = ["HOME": home.path, "PATH": "/usr/bin:/bin", "TERM": "xterm-256color", "AEOT_ENV_FILE": envFile.path]
    for (k, v) in ShellIntegration.environment(for: "/bin/zsh", integrationDirectory: integration, userZdotdir: home.path, nonce: "k3y") { env[k] = v }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/zsh")
    process.arguments = ["-i"]
    process.environment = env
    process.standardInput = handle; process.standardOutput = handle; process.standardError = handle
    try process.run()

    var output: [UInt8] = []
    func pump(_ seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        var buf = [UInt8](repeating: 0, count: 4096)
        while Date() < end {
            var pfd = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            if poll(&pfd, 1, 50) > 0 {
                let n = read(master, &buf, buf.count)
                if n <= 0 { return }
                output += buf[0..<n]
            }
        }
    }
    func send(_ s: String) { _ = s.utf8CString.withUnsafeBufferPointer { write(master, $0.baseAddress, s.utf8.count) }; pump(0.8) }
    pump(2)
    send("echo \"A=$FOO/$KEEP/$content\"\r")
    try EnvScript.script(effective: ["FOO": "two"], previouslyApplied: ["FOO", "KEEP"]).write(to: envFile, atomically: true, encoding: .utf8)
    send("echo \"B=$FOO/$KEEP\"\r")
    // An alias added while idle at the prompt must work for the very next line.
    try (EnvScript.script(effective: ["FOO": "two"], previouslyApplied: ["FOO", "KEEP", "content"])
         + AliasScript.script(aliases: ["jtgreet": "echo alias-ok"], previouslyApplied: []))
        .write(to: envFile, atomically: true, encoding: .utf8)
    send("jtgreet\r")
    send("exit\r")
    process.waitUntilExit()
    close(master)
    let text = String(decoding: output, as: UTF8.self)
    #expect(text.contains("A=one/aeot/c1"))
    #expect(text.contains("B=two/from-rc"))
    #expect(text.contains("alias-ok"))
}
