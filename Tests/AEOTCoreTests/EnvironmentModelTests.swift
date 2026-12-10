import Foundation
import Testing
@testable import AEOTCore

private func v(_ name: String, _ values: [String], _ sel: Int = 0) -> EnvVariable {
    EnvVariable(name: name, values: values, selectedIndex: sel)
}
private func global(_ vars: [EnvVariable]) -> EnvironmentSet {
    EnvironmentSet(id: UUID(), name: "Staging", variables: vars, createdAt: Date(), updatedAt: Date())
}

@Test func variableSelectsAndAddsValues() {
    var x = v("API_URL", ["https://staging", "http://localhost"])
    #expect(x.value == "https://staging")
    x.select(1); #expect(x.value == "http://localhost")
    x.add(value: "https://prod", select: true); #expect(x.values.count == 3 && x.value == "https://prod")
    x.add(value: "https://prod", select: false); #expect(x.values.count == 3)
    x.remove(valueAt: 2); #expect(x.values.count == 2 && x.selectedIndex == 1)
    x.remove(valueAt: 0); x.remove(valueAt: 0)
    #expect(x.values.count == 1)
}
@Test func rejectsInvalidVariableNames() {
    #expect(EnvName.isValid("API_URL") && EnvName.isValid("_x1"))
    #expect(!EnvName.isValid("1ABC") && !EnvName.isValid("A-B") && !EnvName.isValid("") && !EnvName.isValid("A B"))
    var g = global([v("A", ["1"])])
    #expect(throws: EnvError.invalidName) { try g.renameVariable(from: "A", to: "bad-name") }
    #expect(throws: EnvError.invalidName) { try g.upsert(v("9x", ["1"])) }
}
@Test func renameVariableRejectsDuplicates() throws {
    var g = global([v("A", ["1"]), v("B", ["2"])])
    #expect(throws: EnvError.nameTaken) { try g.renameVariable(from: "A", to: "B") }
    try g.renameVariable(from: "A", to: "C")
    #expect(g.variables.map(\.name) == ["C", "B"])
}
@Test func resolutionOrigins() {
    let g = global([v("API_URL", ["s"]), v("DB", ["d"])])
    var t = TabEnvironment(inheritsFrom: g.id, variables: [])
    t.override(v("API_URL", ["s", "local"], 1))
    t.override(v("DEBUG", ["true"]))
    let r = t.resolved(global: g)
    #expect(r.map(\.variable.name) == ["API_URL", "DB", "DEBUG"])
    #expect(r.map(\.origin) == [.overridden, .inherited, .tabOnly])
    #expect(t.effective(global: g) == ["API_URL": "local", "DB": "d", "DEBUG": "true"])
}
@Test func noInheritUsesTabVariablesOnly() {
    let g = global([v("API_URL", ["s"])])
    let t = TabEnvironment(inheritsFrom: nil, variables: [v("X", ["1"])])
    #expect(t.effective(global: g) == ["X": "1"])
    #expect(t.resolved(global: g).map(\.origin) == [.tabOnly])
}
@Test func resetRestoresGlobalValue() {
    let g = global([v("API_URL", ["s"])])
    var t = TabEnvironment(inheritsFrom: g.id, variables: [])
    t.override(v("API_URL", ["s", "local"], 1))
    t.reset("API_URL")
    #expect(t.effective(global: g) == ["API_URL": "s"])
}
@Test func resetAllKeepsTabOnlyVariables() {
    let g = global([v("A", ["1"])])
    var t = TabEnvironment(inheritsFrom: g.id, variables: [v("A", ["2"]), v("T", ["t"])])
    t.resetAll(global: g)
    #expect(t.variables.map(\.name) == ["T"])
    #expect(t.effective(global: g) == ["A": "1", "T": "t"])
}
@Test func missingInheritedEnvironmentResolvesToTabOnly() {
    let t = TabEnvironment(inheritsFrom: UUID(), variables: [v("A", ["2"])])
    #expect(t.effective(global: nil) == ["A": "2"])
    #expect(t.resolved(global: nil).map(\.origin) == [.tabOnly])
}

@Test func reservedNamesAreRejected() {
    #expect(!EnvName.isValid("ZDOTDIR") && !EnvName.isValid("AEOT_ENV_FILE") && !EnvName.isValid("AEOT_X"))
    #expect(EnvName.isValid("PATH"))
}
@Test func overrideOfInheritedCopiesGlobalValues() {
    let g = global([v("API_URL", ["s", "l"])])
    var t = TabEnvironment(inheritsFrom: g.id, variables: [])
    t.edit("API_URL", global: g) { $0.select(1) }
    #expect(t.variables == [v("API_URL", ["s", "l"], 1)])
    #expect(g.variables[0].selectedIndex == 0)
}

@Test func zshSpecialParametersAreReserved() {
    for name in ["UID", "GID", "EUID", "EGID", "PPID", "LINENO", "HISTCMD", "status", "pipestatus", "USERNAME", "RANDOM", "SECONDS"] {
        #expect(!EnvName.isValid(name), "\(name)")
    }
}
@Test func integrationNamesAndHookArraysAreReserved() {
    for name in ["_aeot_env_cache", "_aeot_saved_FOO", "precmd_functions", "preexec_functions", "path", "fpath", "FPATH", "MODULE_PATH"] {
        #expect(!EnvName.isValid(name), "\(name)")
    }
    #expect(EnvName.isValid("PATH") && EnvName.isValid("NODE_ENV") && EnvName.isValid("_private"))
}
