import Foundation
import Testing
@testable import AEOTCore

@Test func plainSearchIsCaseInsensitiveByDefault() {
    let r = LogSearch.find("redis", in: ["Redis error", "no match", "redis REDIS"], regex: false, caseSensitive: false)
    #expect(r.matches.map(\.line) == [0, 2, 2])
    #expect(r.matches.map(\.range) == [NSRange(location: 0, length: 5), NSRange(location: 0, length: 5), NSRange(location: 6, length: 5)])
    #expect(r.error == nil)
}
@Test func caseSensitiveSearch() {
    let r = LogSearch.find("Redis", in: ["Redis redis"], regex: false, caseSensitive: true)
    #expect(r.matches.map(\.range) == [NSRange(location: 0, length: 5)])
}
@Test func regexSearchAndInvalidRegex() {
    let r = LogSearch.find(#"\d+ ms"#, in: ["after 15 ms and 201 ms"], regex: true, caseSensitive: false)
    #expect(r.matches.count == 2)
    let bad = LogSearch.find("([", in: ["x"], regex: true, caseSensitive: false)
    #expect(bad.matches.isEmpty && bad.error != nil)
}
@Test func emptyQueryAndSpecialCharactersInPlainMode() {
    #expect(LogSearch.find("", in: ["a"], regex: false, caseSensitive: false).matches.isEmpty)
    #expect(LogSearch.find("a.b", in: ["axb a.b"], regex: false, caseSensitive: false).matches.map(\.range) == [NSRange(location: 4, length: 3)])
}
@Test func rangesAreUTF16ForEmojiAndAccents() {
    let r = LogSearch.find("ok", in: ["✅ ok é ok"], regex: false, caseSensitive: false)
    #expect(r.matches.map(\.range.location) == [2, 7])
}

@Test func lineFilterKeepsMatchingLines() {
    let lines = ["[INFO] listening on :3000", "[WARN] slow query", "[INFO] db connected", "error: boom"]
    #expect(LineFilter(query: "info").apply(to: lines).indices == [0, 2])
    #expect(LineFilter(query: "info", caseSensitive: true).apply(to: lines).indices == [])
    #expect(LineFilter(query: "info", invert: true).apply(to: lines).indices == [1, 3])
    #expect(LineFilter(query: "^\\[(WARN|INFO)\\] s", regex: true).apply(to: lines).indices == [1])
    #expect(LineFilter().apply(to: lines).indices == [0, 1, 2, 3])
}
@Test func invalidRegexFilterShowsEverythingWithAnError() {
    let r = LineFilter(query: "([", regex: true).apply(to: ["a", "b"])
    #expect(r.indices == [0, 1] && r.error != nil)
}
@Test func plainFilterTreatsRegexCharactersLiterally() {
    #expect(LineFilter(query: "a.c").apply(to: ["abc", "a.c"]).indices == [1])
}

@Test func catastrophicRegexIsStoppedInTime() {
    // (a+)+$ against "aaaa…b" backtracks exponentially.
    let lines = Array(repeating: String(repeating: "a", count: 40) + "b", count: 200)
    let start = Date()
    let r = LogSearch.find("(a+)+$", in: lines, regex: true, caseSensitive: false, timeLimit: 0.2)
    #expect(Date().timeIntervalSince(start) < 2)
    #expect(r.error == LogSearch.tooSlowError && r.matches.isEmpty)
    // A filter with such a regex shows every line and reports the error.
    let f = LineFilter(query: "(a+)+$", regex: true).apply(to: lines)
    #expect(f.indices.count == lines.count && f.error == LogSearch.tooSlowError)
}
