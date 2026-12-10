import Foundation

/// "4.2 MB of output" for the Workspaces page (decimal units, always with a dot).
public enum OutputSize {
    public static func label(bytes: Int64) -> String? {
        guard bytes > 0 else { return nil }
        if bytes < 1000 { return "\(bytes) bytes of output" }
        let units = ["KB", "MB", "GB", "TB"]
        var value = Double(bytes) / 1000
        var unit = 0
        while value >= 999.5, unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let number = value < 10 ? String(format: "%.1f", value) : String(format: "%.0f", value)
        return "\(number) \(units[unit]) of output"
    }
}
