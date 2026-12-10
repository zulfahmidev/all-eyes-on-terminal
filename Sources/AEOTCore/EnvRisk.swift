import Foundation

/// Variables an imported .env could use to make programs run something else. They are
/// flagged (and left unchecked) in the import preview; the user can still take them.
public enum EnvRisk {
    static let exact: [String: String] = [
        "PATH": "changes which programs run",
        "NODE_OPTIONS": "loads code into node",
        "NODE_PATH": "changes which modules node loads",
        "LD_PRELOAD": "loads code into programs",
        "LD_LIBRARY_PATH": "loads code into programs",
        "BASH_ENV": "runs a script in new shells",
        "ENV": "runs a script in new shells",
        "PROMPT_COMMAND": "runs a command at each prompt",
        "PYTHONPATH": "changes which modules Python loads",
        "PYTHONSTARTUP": "runs a script in Python",
        "RUBYOPT": "loads code into Ruby",
        "RUBYLIB": "changes which libraries Ruby loads",
        "PERL5OPT": "loads code into Perl",
        "PERL5LIB": "changes which libraries Perl loads",
        "JAVA_TOOL_OPTIONS": "loads code into Java",
        "_JAVA_OPTIONS": "loads code into Java",
        "GIT_SSH": "runs a program for git",
        "GIT_SSH_COMMAND": "runs a command for git",
        "GIT_EXEC_PATH": "changes which git programs run",
        "GIT_ASKPASS": "runs a program for git",
        "SSH_ASKPASS": "runs a program for ssh",
        "EDITOR": "program other tools open",
        "VISUAL": "program other tools open",
        "GIT_EDITOR": "program git opens",
        "PAGER": "program other tools open",
        "GIT_PAGER": "program git opens",
        "HOME": "changes where tools read their settings",
        "SHELL": "changes the shell tools start",
    ]

    /// Why `name` is risky, or nil.
    public static func reason(for name: String) -> String? {
        if let r = exact[name] { return r }
        if name.hasPrefix("DYLD_") { return "loads code into programs" }
        if name.lowercased().hasPrefix("npm_config_") { return "changes npm settings (e.g. its shell)" }
        if name.hasPrefix("GIT_CONFIG") { return "changes git settings" }
        return nil
    }
}
