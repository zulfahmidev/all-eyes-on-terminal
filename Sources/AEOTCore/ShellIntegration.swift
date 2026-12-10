import Foundation

/// zsh integration: a ZDOTDIR whose startup files load the user's own files, then add
/// precmd/preexec hooks that report prompt/command boundaries, the command line and the
/// working directory through AEOT's private OSC 6973 (see `ShellEventParser`), and hide
/// the zsh prompt (AEOT draws its own).
public enum ShellIntegration {
    /// `nonce` authenticates the markers (see `ShellEventParser`); the shell keeps it in
    /// an unexported variable and removes it from the environment its programs inherit.
    public static func environment(for shellPath: String, integrationDirectory: URL, userZdotdir: String?,
                                   nonce: String) -> [String: String] {
        guard (shellPath as NSString).lastPathComponent == "zsh" else { return [:] }
        return [
            "ZDOTDIR": integrationDirectory.path,
            "AEOT_USER_ZDOTDIR": userZdotdir ?? NSHomeDirectory(),
            "AEOT_SHELL_INTEGRATION": "1",
            "AEOT_NONCE": nonce,
        ]
    }

    /// A fresh random marker nonce (hex, no separators).
    public static func makeNonce() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    public static func installZsh(in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (name, contents) in zshFiles {
            let url = directory.appendingPathComponent(name)
            if (try? String(contentsOf: url, encoding: .utf8)) != contents {
                try contents.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }

    /// Sources the user's copy of `file` with the user's ZDOTDIR, then switches back to
    /// AEOT's so zsh keeps reading AEOT's startup files.
    private static func sourceUser(_ file: String) -> String {
        """
        ZDOTDIR="${AEOT_USER_ZDOTDIR:-$HOME}"
        if [[ -f "$ZDOTDIR/\(file)" ]]; then source "$ZDOTDIR/\(file)"; fi
        AEOT_USER_ZDOTDIR="$ZDOTDIR"
        ZDOTDIR="$AEOT_ZDOTDIR"

        """
    }

    static let zshFiles: [String: String] = [
        ".zshenv": """
        # AEOT shell integration — loads the user's .zshenv.
        AEOT_ZDOTDIR="$ZDOTDIR"
        # Marker nonce: kept in the shell only, so programs can't forge AEOT's markers.
        typeset -g _aeot_nonce="$AEOT_NONCE"
        unset AEOT_NONCE
        \(sourceUser(".zshenv"))
        """,
        ".zprofile": """
        # AEOT shell integration — loads the user's .zprofile.
        \(sourceUser(".zprofile"))
        """,
        ".zshrc": """
        # AEOT shell integration — loads the user's .zshrc, then adds AEOT hooks.
        \(sourceUser(".zshrc"))
        if [[ "$HISTFILE" == "$AEOT_ZDOTDIR/.zsh_history" ]]; then
          HISTFILE="$AEOT_USER_ZDOTDIR/.zsh_history"
        fi

        typeset -g _aeot_running=
        typeset -g _aeot_submitted=

        # Percent-encodes $1 byte by byte into $REPLY (no subshells).
        _aeot_urlencode() {
          emulate -L zsh
          setopt localoptions nomultibyte
          local s="$1" out="" c hex
          local -i i code
          for (( i = 1; i <= ${#s}; i++ )); do
            c="${s[i]}"
            case "$c" in
              [a-zA-Z0-9._~/-]) out+="$c" ;;
              *) code=$(( #c & 255 )); builtin printf -v hex '%%%02X' $code; out+="$hex" ;;
            esac
          done
          REPLY="$out"
        }
        # Runs first, before the user's precmd hooks, so their output isn't part of the block.
        _aeot_precmd_end() {
          local ec=$?
          if [[ -n "$_aeot_running" ]]; then
            builtin printf '\\e]6973;%s;D;%s\\a' "$_aeot_nonce" "$ec"
          elif [[ -n "$_aeot_submitted" ]]; then
            # A line was accepted but never ran (parse error, cancelled continuation).
            builtin printf '\\e]6973;%s;E;%s\\a' "$_aeot_nonce" "$ec"
          fi
          _aeot_running=
          _aeot_submitted=
          return $ec
        }
        # Runs last: reports the directory, marks the prompt, hides the zsh prompt.
        _aeot_precmd_prompt() {
          _aeot_urlencode "$PWD"
          builtin printf '\\e]6973;%s;P;%s\\a' "$_aeot_nonce" "$REPLY"
          # Which node this tab runs (nvm switches it per shell); hash lookup, no fork.
          _aeot_urlencode "${commands[node]}"
          builtin printf '\\e]6973;%s;T;node;%s\\a' "$_aeot_nonce" "$REPLY"
          builtin printf '\\e]6973;%s;A\\a' "$_aeot_nonce"
          PS1=''
          RPS1=''
          PROMPT_EOL_MARK=''
        }
        # Applies the tab's environment file (written by AEOT) when its content changed.
        typeset -g _aeot_env_cache=
        _aeot_load_env() {
          [[ -n "$AEOT_ENV_FILE" && -r "$AEOT_ENV_FILE" ]] || return 0
          local _aeot_content="$(<"$AEOT_ENV_FILE")"
          [[ "$_aeot_content" == "$_aeot_env_cache" ]] && return 0
          _aeot_env_cache="$_aeot_content"
          source "$AEOT_ENV_FILE"
        }
        # Reports each line the line editor accepts, so a line that fails to parse or
        # needs more input (unclosed quote) still shows up.
        _aeot_line_finish() {
          # Before the line is parsed, so aliases changed while idle apply to it.
          _aeot_load_env
          _aeot_urlencode "$BUFFER"
          builtin printf '\\e]6973;%s;S;%s\\a' "$_aeot_nonce" "$REPLY"
          _aeot_submitted=1
        }
        _aeot_preexec() {
          _aeot_load_env
          _aeot_submitted=
          _aeot_running=1
          _aeot_urlencode "$1"
          builtin printf '\\e]6973;%s;C;%s\\a' "$_aeot_nonce" "$REPLY"
        }
        autoload -Uz add-zsh-hook
        precmd_functions=(_aeot_precmd_end ${precmd_functions:#_aeot_precmd_end})
        add-zsh-hook precmd _aeot_precmd_prompt
        add-zsh-hook preexec _aeot_preexec
        autoload -Uz add-zle-hook-widget
        add-zle-hook-widget line-finish _aeot_line_finish
        # The tab's values win over the user's startup files.
        _aeot_load_env
        # Non-login shells never read .zlogin, so hand ZDOTDIR back here.
        if [[ ! -o login ]]; then ZDOTDIR="$AEOT_USER_ZDOTDIR"; fi

        """,
        ".zlogin": """
        # AEOT shell integration — loads the user's .zlogin, then hands ZDOTDIR back.
        \(sourceUser(".zlogin"))
        ZDOTDIR="$AEOT_USER_ZDOTDIR"

        """,
    ]
}
