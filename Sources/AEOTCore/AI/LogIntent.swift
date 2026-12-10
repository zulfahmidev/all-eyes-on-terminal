import Foundation

/// Guesses whether a chat question is about the terminal's output (so AEOT asks before
/// sharing the tab's blocks). Local and conservative: words about logs, errors or what
/// just ran, or "this / that" with a question word. General questions ("how do I undo a
/// commit?", "apa itu docker?") don't need the output.
public enum LogIntent {
    /// Words that on their own point at the output (English and Indonesian).
    static let strongWords: Set<String> = [
        // English
        "log", "logs", "logging", "output", "outputs", "stdout", "stderr", "error", "errors", "err",
        "fail", "fails", "failed", "failing", "failure", "crash", "crashed", "crashes", "crashing",
        "exception", "exceptions", "stacktrace", "traceback", "trace", "panic", "warning", "warnings",
        "warn", "deprecated", "exit", "terminal", "block", "blocks", "ran", "stuck", "hang", "hangs",
        "hanging", "froze", "frozen", "timeout", "timed", "refused", "denied", "killed", "segfault",
        "enoent", "eaddrinuse", "econnrefused", "eacces", "eperm",
        // Indonesian
        "eror", "gagal", "keluaran", "keluarannya", "outputnya", "hasilnya", "lognya", "errornya",
        "macet", "nyangkut", "barusan", "tadi", "peringatan", "ditolak", "muncul",
    ]

    /// "This / that / above": the question points at something on screen.
    static let deictic: Set<String> = ["this", "that", "these", "those", "above", "ini", "itu", "tersebut", "diatas"]

    /// Question words that, with a deictic word, ask about what's on screen.
    static let asking: Set<String> = [
        "what", "why", "how", "mean", "means", "meaning", "explain", "fix", "solve", "wrong", "happened", "happen",
        "apa", "kenapa", "mengapa", "kok", "gimana", "bagaimana", "maksud", "maksudnya", "arti", "artinya",
        "jelaskan", "jelasin", "perbaiki", "benerin", "solusi", "solusinya", "salah", "masalah", "masalahnya",
    ]

    public static func needsOutput(_ question: String) -> Bool {
        let words = question.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        if words.contains(where: strongWords.contains) { return true }
        // "di atas" (above), "yang terakhir" / "last command"
        let joined = " " + words.joined(separator: " ") + " "
        for phrase in [" di atas ", " last command ", " perintah terakhir ", " command terakhir ", " just now ", " just ran "]
            where joined.contains(phrase) { return true }
        var pointsAtScreen = false
        for (i, word) in words.enumerated() where deictic.contains(word) {
            // "apa itu X" means "what is X": a general question, not "what is that".
            if word == "itu", i > 0, words[i - 1] == "apa", i + 1 < words.count { continue }
            pointsAtScreen = true
        }
        return pointsAtScreen && words.contains(where: asking.contains)
    }
}
