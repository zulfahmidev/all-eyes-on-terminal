import Foundation

/// Block header durations, Warp style: "0.037s", "1m 3s", "1h 2m".
public enum DurationFormat {
    public static func string(_ seconds: TimeInterval) -> String {
        if seconds < 60 { return String(format: "%.3fs", seconds) }
        let total = Int(seconds.rounded(.down))
        if total < 3600 { return "\(total / 60)m \(total % 60)s" }
        return "\(total / 3600)h \((total % 3600) / 60)m"
    }
}
