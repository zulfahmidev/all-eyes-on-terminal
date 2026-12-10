import Foundation
import Observation

/// Global environments, persisted as JSON (`{"version":1,"environments":[…]}`) readable
/// only by the user (0600), since values may hold secrets.
@Observable
public final class EnvironmentStore {
    public private(set) var environments: [EnvironmentSet] = []

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var unreadableFile = false

    private struct FileContents: Codable {
        var version: Int
        var environments: [EnvironmentSet]
    }

    public init(fileURL: URL, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.now = now
        load()
    }

    public func environment(_ id: UUID?) -> EnvironmentSet? {
        guard let id else { return nil }
        return environments.first { $0.id == id }
    }

    @discardableResult
    public func create(name: String, variables: [EnvVariable]) throws -> EnvironmentSet {
        let clean = try validated(name, excluding: nil)
        let date = now()
        let env = EnvironmentSet(id: UUID(), name: clean, variables: variables, createdAt: date, updatedAt: date)
        environments.append(env)
        commit()
        return env
    }

    /// Replaces the variables of an existing environment (matched by id).
    public func update(_ env: EnvironmentSet) {
        guard let i = environments.firstIndex(where: { $0.id == env.id }) else { return }
        environments[i].variables = env.variables
        environments[i].updatedAt = now()
        commit()
    }

    public func rename(_ id: UUID, to name: String) throws {
        guard let i = environments.firstIndex(where: { $0.id == id }) else { return }
        environments[i].name = try validated(name, excluding: id)
        environments[i].updatedAt = now()
        commit()
    }

    @discardableResult
    public func duplicate(_ id: UUID) -> EnvironmentSet? {
        guard let original = environment(id) else { return nil }
        let date = now()
        let copy = EnvironmentSet(id: UUID(), name: uniqueName("\(original.name) copy"), variables: original.variables,
                                  createdAt: date, updatedAt: date)
        environments.append(copy)
        commit()
        return copy
    }

    public func delete(_ id: UUID) {
        environments.removeAll { $0.id == id }
        commit()
    }

    /// `base`, or "<base> 2", "<base> 3"… if taken.
    public func uniqueName(_ base: String) -> String {
        var name = base
        var n = 2
        while isTaken(name, excluding: nil) { name = "\(base) \(n)"; n += 1 }
        return name
    }

    // MARK: - Private

    private func validated(_ name: String, excluding id: UUID?) throws -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw WorkspaceError.blankName }
        guard !isTaken(clean, excluding: id) else { throw WorkspaceError.nameTaken }
        return clean
    }

    private func isTaken(_ name: String, excluding id: UUID?) -> Bool {
        environments.contains { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            environments = try JSONDecoder().decode(FileContents.self, from: data).environments
            sort()
        } catch {
            unreadableFile = true
        }
    }

    private func sort() {
        environments.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func commit() {
        sort()
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if unreadableFile {
                let backup = fileURL.appendingPathExtension("unreadable")
                try? fm.removeItem(at: backup)
                try? fm.copyItem(at: fileURL, to: backup)
                unreadableFile = false
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try PrivateFile.write(encoder.encode(FileContents(version: 1, environments: environments)), to: fileURL)
        } catch {
            // Keep the in-memory state; the next change retries the write.
        }
    }
}

/// Writes files that only the current user can read (0600), atomically. The file is
/// 0600 from the moment it exists (no window where it is readable by others), and its
/// folder is kept at 0700.
public enum PrivateFile {
    /// - Parameter securingFolder: make the folder 0700 (AEOT's own folders). False for a
    ///   folder the user picked (e.g. Export .env): only the file is made private.
    public static func write(_ data: Data, to url: URL, securingFolder: Bool = true) throws {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        if securingFolder {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        }
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw posixError() }
        var written = false
        defer { if !written { unlink(tmp.path) } }
        let ok = data.withUnsafeBytes { buf -> Bool in
            var offset = 0
            while offset < buf.count {
                let n = Foundation.write(fd, buf.baseAddress! + offset, buf.count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    return false
                }
                offset += n
            }
            return true
        }
        let closed = close(fd) == 0
        guard ok, closed else { throw posixError() }
        guard rename(tmp.path, url.path) == 0 else { throw posixError() }
        written = true
    }

    private static func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
