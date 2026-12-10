import Foundation

public enum EnvError: Error, Equatable {
    case invalidName, nameTaken, blankName
}

/// Shell-valid, non-reserved variable names.
public enum EnvName {
    public static func isValid(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first.isASCII,
              first == "_" || CharacterSet.letters.contains(first) else { return false }
        let ok = name.unicodeScalars.allSatisfy { $0.isASCII && ($0 == "_" || CharacterSet.alphanumerics.contains($0)) }
        return ok && !isReserved(name)
    }

    /// Names AEOT's own shell integration relies on, and zsh special parameters that
    /// can't (or mustn't) be exported (e.g. `GID`, `UID` from docker-style .env files).
    public static func isReserved(_ name: String) -> Bool {
        name == "ZDOTDIR" || name.hasPrefix("AEOT_") || name.hasPrefix("_aeot_")
            || zshSpecials.contains(name) || zshHooks.contains(name)
    }

    /// Setting these from a variable would replace AEOT's hooks (or the shell's whole
    /// search path array) instead of exporting a value.
    static let zshHooks: Set<String> = [
        "precmd_functions", "preexec_functions", "chpwd_functions", "periodic_functions",
        "zshaddhistory_functions", "zshexit_functions", "path", "fpath", "cdpath", "manpath", "module_path",
        // The exported twins of the arrays above that load code: functions (FPATH) and
        // modules (MODULE_PATH) would come from wherever an imported .env points.
        "FPATH", "MODULE_PATH",
    ]

    static let zshSpecials: Set<String> = [
        "_", "ARGC", "argv", "EGID", "EUID", "ERRNO", "GID", "HISTCMD", "LINENO", "PPID", "RANDOM",
        "SECONDS", "SHLVL", "status", "pipestatus", "TTYIDLE", "UID", "USERNAME", "ZSH_SUBSHELL", "PWD", "OLDPWD",
    ]
}

/// A variable with one or more candidate values, one of which is active.
public struct EnvVariable: Codable, Equatable, Identifiable {
    public var name: String
    public var values: [String]
    public var selectedIndex: Int

    public var id: String { name }

    public init(name: String, values: [String], selectedIndex: Int = 0) {
        self.name = name
        self.values = values.isEmpty ? [""] : values
        self.selectedIndex = min(max(selectedIndex, 0), self.values.count - 1)
    }

    /// The active value.
    public var value: String? { values.indices.contains(selectedIndex) ? values[selectedIndex] : values.first }

    public mutating func select(_ index: Int) {
        if values.indices.contains(index) { selectedIndex = index }
    }

    /// Adds a value (unless already present); optionally makes it (or the existing copy) active.
    public mutating func add(value: String, select: Bool) {
        if let existing = values.firstIndex(of: value) {
            if select { selectedIndex = existing }
            return
        }
        values.append(value)
        if select { selectedIndex = values.count - 1 }
    }

    public mutating func setValue(_ value: String, at index: Int) {
        if values.indices.contains(index) { values[index] = value }
    }

    /// Removes a value; a variable always keeps at least one.
    public mutating func remove(valueAt index: Int) {
        guard values.count > 1, values.indices.contains(index) else { return }
        values.remove(at: index)
        if selectedIndex > index || selectedIndex >= values.count { selectedIndex = max(0, selectedIndex - 1) }
    }
}

/// Insert / rename / remove variables by name with validation.
public protocol EnvVariableList {
    var variables: [EnvVariable] { get set }
}

public extension EnvVariableList {
    func variable(named name: String) -> EnvVariable? { variables.first { $0.name == name } }

    /// Replaces the variable with the same name, or appends it. `isValid` checks the name
    /// (environment variable rules by default; aliases pass `AliasName.isValid`).
    mutating func upsert(_ v: EnvVariable, isValid: (String) -> Bool = EnvName.isValid) throws {
        guard isValid(v.name) else { throw EnvError.invalidName }
        if let i = variables.firstIndex(where: { $0.name == v.name }) { variables[i] = v } else { variables.append(v) }
    }

    mutating func removeVariable(_ name: String) {
        variables.removeAll { $0.name == name }
    }

    mutating func renameVariable(from old: String, to new: String, isValid: (String) -> Bool = EnvName.isValid) throws {
        guard isValid(new) else { throw EnvError.invalidName }
        if old == new { return }
        guard variable(named: new) == nil else { throw EnvError.nameTaken }
        if let i = variables.firstIndex(where: { $0.name == old }) { variables[i].name = new }
    }
}

/// A named, global set of variables (Settings → Environments).
public struct EnvironmentSet: Codable, Identifiable, Equatable, EnvVariableList {
    public var id: UUID
    public var name: String
    public var variables: [EnvVariable]
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: UUID, name: String, variables: [EnvVariable], createdAt: Date, updatedAt: Date) {
        self.id = id; self.name = name; self.variables = variables; self.createdAt = createdAt; self.updatedAt = updatedAt
    }
}

/// Where a tab's variable comes from.
public enum VariableOrigin: Equatable {
    case inherited, overridden, tabOnly
}

public struct ResolvedVariable: Equatable, Identifiable {
    public var variable: EnvVariable
    public var origin: VariableOrigin
    public var id: String { variable.name }
}

/// A tab's environment: an optional global set it inherits, plus its own variables,
/// which override inherited ones of the same name.
public struct TabEnvironment: Codable, Equatable, EnvVariableList {
    public var inheritsFrom: UUID?
    public var variables: [EnvVariable]

    public init(inheritsFrom: UUID? = nil, variables: [EnvVariable] = []) {
        self.inheritsFrom = inheritsFrom
        self.variables = variables
    }

    /// `global` is the set this tab inherits (nil if none or it no longer exists).
    public func resolved(global: EnvironmentSet?) -> [ResolvedVariable] {
        let inherited = applicable(global)?.variables ?? []
        var result: [ResolvedVariable] = inherited.map { g in
            if let own = variable(named: g.name) { return ResolvedVariable(variable: own, origin: .overridden) }
            return ResolvedVariable(variable: g, origin: .inherited)
        }
        let inheritedNames = Set(inherited.map(\.name))
        result += variables.filter { !inheritedNames.contains($0.name) }.map { ResolvedVariable(variable: $0, origin: .tabOnly) }
        return result
    }

    /// Name → active value, as exported to the shell.
    public func effective(global: EnvironmentSet?) -> [String: String] {
        var map: [String: String] = [:]
        for r in resolved(global: global) { map[r.variable.name] = r.variable.value ?? "" }
        return map
    }

    /// Sets the tab's own copy of a variable (an override if the global has it).
    public mutating func override(_ v: EnvVariable, isValid: (String) -> Bool = EnvName.isValid) {
        try? upsert(v, isValid: isValid)
    }

    /// Edits a variable as seen in this tab; an inherited one is copied into the tab first.
    public mutating func edit(_ name: String, global: EnvironmentSet?, isValid: (String) -> Bool = EnvName.isValid,
                              _ change: (inout EnvVariable) -> Void) {
        guard var current = variable(named: name) ?? applicable(global)?.variable(named: name) else { return }
        change(&current)
        override(current, isValid: isValid)
    }

    /// Drops the tab's override so the inherited value applies again.
    public mutating func reset(_ name: String) {
        removeVariable(name)
    }

    /// Drops every override; variables that exist only in this tab are kept.
    public mutating func resetAll(global: EnvironmentSet?) {
        let inherited = Set(applicable(global)?.variables.map(\.name) ?? [])
        variables.removeAll { inherited.contains($0.name) }
    }

    private func applicable(_ global: EnvironmentSet?) -> EnvironmentSet? {
        guard let global, global.id == inheritsFrom else { return nil }
        return global
    }
}
