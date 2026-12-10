import Foundation

/// Config a repository can set that makes even read-only git calls (status, diff, log) run
/// programs: filter drivers (`filter.<name>.clean/smudge/process`, run for tracked files)
/// and signature checks (`log.showSignature` + `gpg.program`). AEOT's background calls
/// switch them off through git's environment config (`GIT_CONFIG_COUNT`/`KEY_n`/`VALUE_n`),
/// which takes keys and values separately, so a driver name containing "=" can't break out.
public enum GitSafety {
    /// Driver names from `git config -z --name-only --get-regexp '^filter\.'` (NUL-separated
    /// keys like `filter.lfs.clean`; the name is everything between the first and last dot).
    public static func filterDrivers(fromConfigNames output: String) -> [String] {
        var names: [String] = []
        for key in output.split(separator: "\0") {
            guard key.hasPrefix("filter."), let last = key.lastIndex(of: "."), last > key.index(key.startIndex, offsetBy: 6) else { continue }
            let name = String(key[key.index(key.startIndex, offsetBy: 7)..<last])
            if !name.isEmpty, !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// Settings for read-only calls: no signature checks, every filter driver emptied.
    public static func readOnlyConfig(filterDrivers: [String]) -> [(key: String, value: String)] {
        var pairs: [(key: String, value: String)] = [("log.showSignature", "false")]
        for name in filterDrivers {
            for part in ["clean", "smudge", "process"] { pairs.append(("filter.\(name).\(part)", "")) }
            pairs.append(("filter.\(name).required", "false"))
        }
        return pairs
    }

    /// The environment variables carrying `pairs` (replacing any inherited ones).
    public static func environment(for pairs: [(key: String, value: String)]) -> [String: String] {
        var env = ["GIT_CONFIG_COUNT": "\(pairs.count)"]
        for (i, pair) in pairs.enumerated() {
            env["GIT_CONFIG_KEY_\(i)"] = pair.key
            env["GIT_CONFIG_VALUE_\(i)"] = pair.value
        }
        return env
    }
}
