import Foundation

/// Valid alias names: letters, digits and `_ . : -`, not starting with `-`.
public enum AliasName {
    public static func isValid(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first != "-" else { return false }
        return name.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "_.:-".unicodeScalars.contains($0)) }
    }
}

/// Arguments in an alias: typed after the alias they go at the end of the command (plain
/// zsh alias). With `$1`…`$9`, `${N}`, `$@` or `$*` in the command (outside single quotes)
/// they go where those are: AEOT then defines a function and points the alias at it.
public enum AliasArgs {
    public static func usesArguments(_ command: String) -> Bool {
        var inSingle = false
        var escaped = false
        let chars = Array(command)
        for (i, c) in chars.enumerated() {
            if escaped { escaped = false; continue }
            if inSingle { if c == "'" { inSingle = false }; continue }
            switch c {
            case "\\": escaped = true
            case "'": inSingle = true
            case "$":
                guard i + 1 < chars.count else { continue }
                let next = chars[i + 1]
                if next.isASCII && (next.isNumber || next == "@" || next == "*") { return true }
                if next == "{", i + 2 < chars.count, chars[i + 2].isASCII,
                   chars[i + 2].isNumber || chars[i + 2] == "@" || chars[i + 2] == "*" { return true }
            default: break
            }
        }
        return false
    }

    /// The function an alias with arguments runs.
    public static func functionName(for alias: String) -> String { "_aeot_a_" + alias }
}

/// The zsh snippet that applies a tab's aliases. Like `EnvScript`, the first time AEOT
/// defines a name it remembers the shell's own alias (e.g. from .zshrc) and restores it —
/// or removes the alias — when the name leaves the tab. Aliases that place their arguments
/// (`$1`, `$@`…) point at a function `_aeot_a_<name>` whose body is the command; the
/// body is assigned as a single-quoted string, so nothing runs when it is defined.
public enum AliasScript {
    public static func script(aliases: [String: String], previouslyApplied: Set<String>) -> String {
        var lines = ["(( ${+_aeot_asaved} )) || typeset -gA _aeot_asaved _aeot_aorig", "zmodload zsh/parameter 2>/dev/null"]
        for name in aliases.keys.sorted() where AliasName.isValid(name) {
            let command = aliases[name]!
            let fn = AliasArgs.functionName(for: name)
            let define = AliasArgs.usesArguments(command)
                ? "functions[\(fn)]=\(ShellQuote.quote(command)); alias -- \(name)=\(fn)"
                : "unset 'functions[\(fn)]' 2>/dev/null; alias -- \(name)=\(ShellQuote.quote(command))"
            lines.append("{ if (( ! ${+_aeot_asaved[\(name)]} )); then _aeot_asaved[\(name)]=1; "
                + "if (( ${+aliases[\(name)]} )); then _aeot_aorig[\(name)]=\"${aliases[\(name)]}\"; fi; fi; "
                + define + "; } always { TRY_BLOCK_ERROR=0 }")
        }
        for name in previouslyApplied.subtracting(aliases.keys).sorted() where AliasName.isValid(name) {
            lines.append("{ unset 'functions[\(AliasArgs.functionName(for: name))]' 2>/dev/null; "
                + "if (( ${+_aeot_asaved[\(name)]} )); then "
                + "if (( ${+_aeot_aorig[\(name)]} )); then alias -- \(name)=\"${_aeot_aorig[\(name)]}\"; else unalias -- \(name) 2>/dev/null; fi; "
                + "unset '_aeot_asaved[\(name)]' '_aeot_aorig[\(name)]'; fi; } always { TRY_BLOCK_ERROR=0 }")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
