import Foundation

/// Picks the shell to launch for a new tab.
public enum ShellResolver {
    public static let fallbackShell = "/bin/zsh"

    /// `$SHELL` when it points to an executable, otherwise `/bin/zsh`.
    public static func resolve(environment: [String: String], isExecutable: (String) -> Bool) -> String {
        if let shell = environment["SHELL"], !shell.isEmpty, isExecutable(shell) {
            return shell
        }
        return fallbackShell
    }

    /// argv[0] that makes the shell behave as a login shell, e.g. "-zsh".
    public static func loginArgv0(for shellPath: String) -> String {
        "-" + (shellPath as NSString).lastPathComponent
    }
}
