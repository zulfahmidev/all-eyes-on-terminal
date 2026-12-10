import Darwin
import Foundation

/// Writes to a pipe without risking SIGPIPE: if the reader is gone (e.g. a child
/// process exited early), the write fails instead of killing the app. Only this file
/// descriptor is affected — ignoring SIGPIPE app-wide would be inherited by every shell.
public enum PipeWriter {
    @discardableResult
    public static func writeAll(fd: Int32, data: Data) -> Bool {
        _ = fcntl(fd, F_SETNOSIGPIPE, 1)
        return data.withUnsafeBytes { buf -> Bool in
            guard let base = buf.baseAddress else { return true }
            var offset = 0
            while offset < buf.count {
                let n = write(fd, base + offset, buf.count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    return false
                }
                offset += n
            }
            return true
        }
    }
}

/// Links from untrusted text (terminal output, AI answers): only web links may open.
public enum SafeLinks {
    public static func canOpen(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }
}

/// Whether a finished stream is a real answer.
public enum AIStreamCompletion {
    /// nil when fine; otherwise the message to show. `requireDone`: the provider always
    /// ends with an explicit "done" (so its absence means the answer was cut off).
    public static func problem(sawDone: Bool, sawText: Bool, requireDone: Bool) -> String? {
        if !sawText {
            return sawDone ? "The provider sent an empty answer."
                : "The provider sent no answer. Check the base URL and the model."
        }
        if requireDone && !sawDone { return "The answer was cut off." }
        return nil
    }
}
