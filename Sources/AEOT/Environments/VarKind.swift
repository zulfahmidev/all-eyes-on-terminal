import AEOTCore

/// The two kinds of tab variables that share one editor: environment variables and aliases.
@MainActor
enum VarKind {
    case environment, alias

    var store: EnvironmentStore {
        switch self {
        case .environment: AppEnvironments.store
        case .alias: AppAliases.store
        }
    }

    func isValid(_ name: String) -> Bool {
        switch self {
        case .environment: EnvName.isValid(name)
        case .alias: AliasName.isValid(name)
        }
    }

    var sectionTitle: String { self == .environment ? "ENVIRONMENT" : "ALIASES" }
    var noun: String { self == .environment ? "Variable" : "Alias" }
    var nounPlural: String { self == .environment ? "variables" : "aliases" }
    /// What a global set is called.
    var setNoun: String { self == .environment ? "Environment" : "Alias Set" }
    var setNounPlural: String { self == .environment ? "Environments" : "Alias Sets" }
    var namePlaceholder: String { self == .environment ? "API_URL" : "gs" }
    var valuePlaceholder: String { self == .environment ? "value" : "command" }
    var supportsDotEnv: Bool { self == .environment }
    var settingsIcon: String { self == .environment ? "list.bullet.rectangle" : "text.word.spacing" }

    var nameRules: String {
        switch self {
        case .environment: "Letters, digits and underscores; must not start with a digit."
        case .alias: "Letters, digits and _ . : - ; must not start with -."
        }
    }

    var emptyTabText: String {
        switch self {
        case .environment: "No variables. Add one, import a .env file, or inherit an environment."
        case .alias: "No aliases. Add one or inherit an alias set."
        }
    }
}

/// App-wide global alias sets.
@MainActor
enum AppAliases {
    static let store = EnvironmentStore(fileURL: AppEnvironments.supportDirectory.appendingPathComponent("aliases.json"))
}
