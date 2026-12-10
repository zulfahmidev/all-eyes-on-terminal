import Foundation

/// How a tab takes keyboard input and what it shows:
/// - `input`: the input box (shell at its prompt, or a short command still finishing);
/// - `running`: a long-running command (e.g. a dev server) — blocks stay on screen, the input
///   box is hidden and keystrokes go straight to the program;
/// - `direct`: a full-screen/raw program (vim, ssh, REPLs) — the full terminal is shown.
public enum TerminalMode: Equatable {
    case input, running, direct
}

/// The PTY state that decides the mode.
public struct TerminalSnapshot: Equatable {
    public var foregroundProcessGroup: pid_t
    public var shellPid: pid_t
    public var canonical: Bool
    public var echo: Bool
    public var alternateScreen: Bool

    public init(foregroundProcessGroup: pid_t, shellPid: pid_t, canonical: Bool, echo: Bool, alternateScreen: Bool) {
        self.foregroundProcessGroup = foregroundProcessGroup
        self.shellPid = shellPid
        self.canonical = canonical
        self.echo = echo
        self.alternateScreen = alternateScreen
    }

    /// The shell itself owns the terminal (or the owner is unknown).
    public var shellAtPrompt: Bool {
        foregroundProcessGroup <= 0 || foregroundProcessGroup == shellPid
    }
}

public enum ModeDetector {
    /// How long a command may run before the input box gives way to it.
    public static let longRunningAfter: TimeInterval = 0.4

    /// Like `mode(for:)`, plus: a command that has been running (per shell integration)
    /// longer than `longRunningAfter` takes the keyboard (e.g. a dev server).
    public static func mode(for s: TerminalSnapshot, commandRunningFor running: TimeInterval?) -> TerminalMode {
        let base = mode(for: s)
        if base == .direct { return .direct }
        if let running, running >= longRunningAfter { return .running }
        return base
    }

    /// At the prompt the shell runs its line editor in raw mode, so termios is only
    /// consulted when another program owns the terminal.
    public static func mode(for s: TerminalSnapshot) -> TerminalMode {
        if s.shellAtPrompt { return .input }
        if !s.canonical || !s.echo || s.alternateScreen { return .direct }
        return .input
    }
}

/// Switches mode only after the new mode has held steady, so brief termios changes
/// don't make the input box flicker. By default the switch *to* direct mode is
/// immediate: keys typed into a password prompt must never land in the input box.
public struct ModeDebouncer {
    private let toDirectDelay: TimeInterval
    private let toInputDelay: TimeInterval
    public private(set) var current: TerminalMode
    private var candidate: TerminalMode?
    private var candidateSince: TimeInterval = 0

    public init(toDirectDelay: TimeInterval = 0, toInputDelay: TimeInterval = 0.1, initial: TerminalMode = .input) {
        self.toDirectDelay = toDirectDelay
        self.toInputDelay = toInputDelay
        self.current = initial
    }

    public mutating func update(_ raw: TerminalMode, now: TimeInterval) -> TerminalMode {
        guard raw != current else {
            candidate = nil
            return current
        }
        if candidate != raw {
            candidate = raw
            candidateSince = now
        }
        let delay = raw == .input ? toInputDelay : toDirectDelay
        if now - candidateSince >= delay {
            current = raw
            candidate = nil
        }
        return current
    }
}
