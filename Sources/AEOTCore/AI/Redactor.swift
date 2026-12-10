import Foundation

/// Hides secrets in text before it is sent to an AI provider.
public enum Redactor {
    public static let mask = "‹redacted›"

    /// Values worth hiding from the given variables (every alternative, not just the
    /// active one), longest first. Short or obviously harmless values are skipped so they
    /// don't blank out ordinary words, numbers and paths.
    public static func secretValues(_ variables: [EnvVariable]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in variables.flatMap(\.values) where isSecretLike(value) && seen.insert(value).inserted {
            result.append(value)
        }
        return result.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }

    public static func redact(_ text: String, secrets: [String]) -> String {
        var out = text
        for secret in secrets where !secret.isEmpty {
            out = out.replacingOccurrences(of: secret, with: mask)
        }
        for (regex, template) in patterns {
            out = regex.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: template)
        }
        return out
    }

    private static func isSecretLike(_ value: String) -> Bool {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard v.count >= 6 else { return false }
        if v.allSatisfy(\.isNumber) { return false }
        if ["true", "false", "yes", "no", "on", "off"].contains(v.lowercased()) { return false }
        if v.hasPrefix("/") || v.hasPrefix("~/") { return false }
        if ["localhost", "127.0.0.1"].contains(v.lowercased()) { return false }
        return true
    }

    private static let maskTemplate = NSRegularExpression.escapedTemplate(for: mask)

    /// (pattern, replacement template), applied in order.
    private static let patterns: [(NSRegularExpression, String)] = {
        func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: []) }
        let m = maskTemplate
        return [
            // Private keys, also when one end was cut off by trimming.
            (re(#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|\z)"#), m),
            (re(#"\A[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"#), m),
            (re(#"(?i)(\bAuthorization:\s*(?:Bearer|Basic|token)\s+)\S+"#), "$1" + m),
            (re(#"(?i)(\bBearer\s+)[A-Za-z0-9._~+/=-]+"#), "$1" + m),
            (re(#"(?i)\b([a-z][a-z0-9+.-]*://[^\s:/@]+:)[^\s@/]+(@)"#), "$1" + m + "$2"),
            (re(#"\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+"#), m),
            (re(#"\bAKIA[0-9A-Z]{16}\b"#), m),
            // Well-known token prefixes (GitHub, OpenAI/Anthropic-style, Slack).
            (re(#"\b(?:gh[pousr]_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{10,}|sk-[A-Za-z0-9_-]{16,}|xox[abpr]-[A-Za-z0-9-]{8,})"#), m),
            // key = value / "key": "value" (quoted values keep their quotes).
            (re(#"(?i)\b([A-Za-z0-9_-]*(?:password|passwd|secret|token|api[-_]?key|access[-_]?key)[A-Za-z0-9_-]*["']?\s*[=:]\s*)(["'])(?:(?!\2).)*\2"#),
             "$1$2" + m + "$2"),
            (re(#"(?i)\b([A-Za-z0-9_-]*(?:password|passwd|secret|token|api[-_]?key|access[-_]?key)[A-Za-z0-9_-]*["']?\s*[=:]\s*)[^\s"',}]+"#),
             "$1" + m),
        ]
    }()
}
