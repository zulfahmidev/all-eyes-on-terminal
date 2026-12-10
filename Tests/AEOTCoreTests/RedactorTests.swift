import Testing
@testable import AEOTCore

private let M = Redactor.mask

@Test func redactsEnvValuesIncludingInactiveAlternatives() {
    let secrets = Redactor.secretValues([EnvVariable(name: "DB_PASS", values: ["hunter22pass", "other-secret"], selectedIndex: 0)])
    #expect(Redactor.redact("a hunter22pass b other-secret", secrets: secrets) == "a \(M) b \(M)")
}
@Test func skipsCommonValues() {
    let vars = ["3000", "true", "OFF", "/usr/local/bin", "localhost", "127.0.0.1", "abc", "12345678"].enumerated().map {
        EnvVariable(name: "V\($0.offset)", values: [$0.element])
    }
    #expect(Redactor.secretValues(vars).isEmpty)
}
@Test func longestSecretFirst() {
    let secrets = Redactor.secretValues([EnvVariable(name: "A", values: ["secret-abc"]), EnvVariable(name: "B", values: ["secret-abc-long"])])
    #expect(secrets == ["secret-abc-long", "secret-abc"])
    #expect(Redactor.redact("x secret-abc-long y", secrets: secrets) == "x \(M) y")
}
@Test func redactsPatterns() {
    #expect(Redactor.redact("Authorization: Bearer abc.def.ghi", secrets: []) == "Authorization: Bearer \(M)")
    #expect(Redactor.redact("password=s3cr3t!", secrets: []) == "password=\(M)")
    #expect(Redactor.redact("API_KEY: sk-12345abcdef", secrets: []) == "API_KEY: \(M)")
    #expect(Redactor.redact("id AKIAABCDEFGHIJKLMNOP end", secrets: []) == "id \(M) end")
    let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"
    #expect(Redactor.redact("t=\(jwt)", secrets: []) == "t=\(M)")
    let key = "-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXk\n-----END OPENSSH PRIVATE KEY-----"
    #expect(Redactor.redact("k:\n\(key)\nafter", secrets: []) == "k:\n\(M)\nafter")
    #expect(Redactor.redact("postgres://app:pw123456@db:5432/x", secrets: []) == "postgres://app:\(M)@db:5432/x")
}
@Test func leavesNormalTextAlone() {
    let text = "npm test\n3 passing (12ms)\nhttps://example.com/path?q=1\nThe token was refreshed"
    #expect(Redactor.redact(text, secrets: []) == text)
}
