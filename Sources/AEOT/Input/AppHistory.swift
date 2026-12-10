import Foundation
import AEOTCore

/// AEOT's own per-folder command history (for autocomplete), kept private (0600).
@MainActor
enum AppHistory {
    private static var fileURL: URL { AppEnvironments.supportDirectory.appendingPathComponent("history.json") }

    static private(set) var history: CommandHistory = {
        guard let data = try? Data(contentsOf: fileURL) else { return CommandHistory() }
        return (try? JSONDecoder().decode(CommandHistory.self, from: data)) ?? CommandHistory()
    }()

    private static let saveQueue = DispatchQueue(label: "aeot.history", qos: .utility)
    private static var saveScheduled = false

    static func record(_ command: String, directory: String?) {
        guard let directory else { return }
        history.record(command, directory: directory, at: Date().timeIntervalSince1970)
        scheduleSave()
    }

    /// Commands in quick succession share one write; writes run in order on one queue.
    private static func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            saveScheduled = false
            let snapshot = history
            let url = fileURL
            saveQueue.async {
                guard let data = try? JSONEncoder().encode(snapshot) else { return }
                try? PrivateFile.write(data, to: url)
            }
        }
    }

    /// Writes pending history now (at quit).
    static func saveNow() {
        guard saveScheduled else {
            saveQueue.sync {}  // let a write in progress finish
            return
        }
        saveScheduled = false
        guard let data = try? JSONEncoder().encode(history) else { return }
        let url = fileURL
        saveQueue.sync { try? PrivateFile.write(data, to: url) }
    }
}
