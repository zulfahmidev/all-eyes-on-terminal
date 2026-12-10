import Testing
@testable import AEOTCore

@Test func homeIsTilde() { #expect(TabTitle.title(forDirectory: "/Users/z", home: "/Users/z", fallback: "zsh") == "~") }
@Test func basenameForProjectDir() { #expect(TabTitle.title(forDirectory: "/Users/z/code/acme/acme-api", home: "/Users/z", fallback: "zsh") == "acme-api") }
@Test func rootIsSlash() { #expect(TabTitle.title(forDirectory: "/", home: "/Users/z", fallback: "zsh") == "/") }
@Test func nilUsesFallback() { #expect(TabTitle.title(forDirectory: nil, home: "/Users/z", fallback: "zsh") == "zsh") }
@Test func displayPathAbbreviatesHome() { #expect(TabTitle.displayPath("/Users/z/DEV/x", home: "/Users/z") == "~/DEV/x") }
@Test func displayPathDoesNotAbbreviateSiblingPrefix() { #expect(TabTitle.displayPath("/Users/zz/x", home: "/Users/z") == "/Users/zz/x") }
@Test func displayPathHomeExact() { #expect(TabTitle.displayPath("/Users/z", home: "/Users/z") == "~") }
