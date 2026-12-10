import Testing
@testable import AEOTCore

@Test func headingsParagraphsAndRules() {
    let md = "## Ya, masalahnya di Redis\n\nError utamanya:\nbaris kedua\n\n---\n### Cara cek"
    #expect(MarkdownBlocks.parse(md) == [
        .heading(level: 2, text: "Ya, masalahnya di Redis"),
        .paragraph("Error utamanya: baris kedua"),
        .rule,
        .heading(level: 3, text: "Cara cek"),
    ])
}
@Test func listsWithContinuationAndNesting() {
    let md = "- **missing handler** artinya ada client\n  yang tidak memasang .on()\n  - nested item\n* star item\n1. first\n2) second"
    #expect(MarkdownBlocks.parse(md) == [
        .listItem(marker: "\u{2022}", text: "**missing handler** artinya ada client yang tidak memasang .on()", level: 0),
        .listItem(marker: "\u{2022}", text: "nested item", level: 1),
        .listItem(marker: "\u{2022}", text: "star item", level: 0),
        .listItem(marker: "1.", text: "first", level: 0),
        .listItem(marker: "2.", text: "second", level: 0),
    ])
}
@Test func codeFencesKeepTheirContentVerbatim() {
    let md = "Run:\n\n```bash\n# Homebrew\nbrew services list\n- not a list\n```\nAfter"
    #expect(MarkdownBlocks.parse(md) == [
        .paragraph("Run:"),
        .code("# Homebrew\nbrew services list\n- not a list"),
        .paragraph("After"),
    ])
}
@Test func unclosedFenceWhileStreaming() {
    #expect(MarkdownBlocks.parse("x\n```\nredis-cli ping") == [.paragraph("x"), .code("redis-cli ping")])
}
@Test func quotesAndHashWithoutSpaceIsText() {
    #expect(MarkdownBlocks.parse("> note one\n> note two\n#hashtag") == [.quote("note one note two"), .paragraph("#hashtag")])
}
