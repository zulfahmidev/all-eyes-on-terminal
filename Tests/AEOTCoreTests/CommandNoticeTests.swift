import Foundation
import Testing
@testable import AEOTCore

@Test func notifiesOnlyForLongCommandsInTabsNotWatched() {
    #expect(CommandNotice.shouldNotify(duration: 12, userIsWatchingTab: false))
    #expect(!CommandNotice.shouldNotify(duration: 12, userIsWatchingTab: true))
    #expect(!CommandNotice.shouldNotify(duration: 3, userIsWatchingTab: false))
}
@Test func noticeTextIsOneShortLine() {
    let t = CommandNotice.text(command: "npm test", exitCode: 1, duration: 123, tab: "api-core")
    #expect(t.title == "npm test failed")
    #expect(t.body.hasPrefix("api-core \u{00B7} exit 1 \u{00B7} "))
    let long = CommandNotice.text(command: "echo a\necho " + String(repeating: "x", count: 200), exitCode: 0, duration: 10, tab: "t")
    #expect(long.title.hasSuffix("\u{2026} finished") && !long.title.contains("\n"))
}
