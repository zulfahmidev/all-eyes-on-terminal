import Testing
@testable import AEOTCore

private let api = EnvVariable(name: "API_URL", values: ["https://staging.example.com", "http://localhost:3000"])

@Test func emptyQueryMatchesEverything() { #expect(EnvSearch.matches(api, query: "") && EnvSearch.matches(api, query: "   ")) }
@Test func matchesNameCaseInsensitively() { #expect(EnvSearch.matches(api, query: "api_u") && EnvSearch.matches(api, query: " url ")) }
@Test func matchesAnyValueNotOnlyTheActiveOne() { #expect(EnvSearch.matches(api, query: "LOCALHOST")) }
@Test func noMatch() { #expect(!EnvSearch.matches(api, query: "postgres")) }
@Test func filterKeepsOrder() {
    let vars = [api, EnvVariable(name: "DB_HOST", values: ["10.0.0.5"]), EnvVariable(name: "DEBUG", values: ["true"])]
    #expect(EnvSearch.filter(vars, query: "d", name: \.name, values: \.values).map(\.name) == ["DB_HOST", "DEBUG"])
}
