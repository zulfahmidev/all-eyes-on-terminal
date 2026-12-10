import Testing
@testable import AEOTCore

private func pairs(_ text: String) -> [String] {
    DotEnvParser.parse(text).pairs.map { "\($0.0)=\($0.1)" }
}

@Test func parsesCommonDotEnvForms() {
    let text = """
    # comment
    PLAIN=value
    export EXPORTED=yes
    DQ="line1\\nline2 \\"q\\" \\\\ end"
    SQ='literal $HOME \\n'
    WITH_EQ=a=b=c
    TRAIL=abc # trailing comment
    HASH_IN=abc#def
    EMPTY=
    SPACED = padded value \r
    QUOTED_HASH="a # b"

    """
    #expect(pairs(text) == [
        "PLAIN=value", "EXPORTED=yes", "DQ=line1\nline2 \"q\" \\ end", "SQ=literal $HOME \\n",
        "WITH_EQ=a=b=c", "TRAIL=abc", "HASH_IN=abc#def", "EMPTY=", "SPACED=padded value", "QUOTED_HASH=a # b",
    ])
    #expect(DotEnvParser.parse(text).skipped == 0)
}
@Test func skipsInvalidLines() {
    let r = DotEnvParser.parse("GOOD=1\nnot a pair\n1BAD=2\nAEOT_X=3\nZDOTDIR=/x\nALSO_GOOD=2\n")
    #expect(r.pairs.map(\.0) == ["GOOD", "ALSO_GOOD"])
    #expect(r.skipped == 4)
}
@Test func mergeAddsValueAndSelectsIt() {
    var vars = [EnvVariable(name: "API_URL", values: ["https://staging"])]
    let n = EnvImport.merge([("API_URL", "http://localhost"), ("NEW", "1"), ("API_URL", "http://localhost")], into: &vars)
    #expect(n == 2)
    #expect(vars[0].values == ["https://staging", "http://localhost"] && vars[0].value == "http://localhost")
    #expect(vars[1] == EnvVariable(name: "NEW", values: ["1"]))
}

@Test func ignoresByteOrderMark() {
    let r = DotEnvParser.parse("\u{FEFF}FIRST=1\nSECOND=2\n")
    #expect(r.pairs.map(\.0) == ["FIRST", "SECOND"] && r.skipped == 0)
}

@Test func dotEnvWriterRoundTripsTrickyValues() {
    let pairs: [(String, String)] = [("PLAIN", "abc-123/x:y@z"), ("EMPTY", ""), ("SPACED", "a b # not a comment"),
                                     ("QUOTES", "say \"hi\" it's"), ("BACKSLASH", "C:\\path\\n"), ("MULTI", "line1\nline2"),
                                     ("DOLLAR", "$HOME and ${X}"), ("JWT", "eyJhbGciOiJIUzI1NiJ9.e30.abc_DEF-123=")]
    let text = DotEnvWriter.write(pairs, header: "Exported from AEOT")
    #expect(text.hasPrefix("# Exported from AEOT\n"))
    let back = DotEnvParser.parse(text)
    #expect(back.skipped == 0)
    #expect(back.pairs.map(\.0) == pairs.map(\.0))
    #expect(back.pairs.map(\.1) == pairs.map(\.1))
    #expect(text.contains("PLAIN=abc-123/x:y@z\n") && text.contains("EMPTY=\n"))
}
@Test func dotEnvWriterSkipsInvalidNames() {
    #expect(DotEnvWriter.write([("BAD NAME", "x"), ("1X", "y"), ("OK", "z")]) == "OK=z\n")
}
