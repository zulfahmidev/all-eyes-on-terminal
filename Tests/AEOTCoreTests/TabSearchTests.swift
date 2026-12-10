import Testing
@testable import AEOTCore

@Test func tabSearchMatchesNamePathOrBranch() {
    let tab = (title: "promo-consumer", path: "~/code/acme/services-promotions", branch: "v2")
    #expect(TabSearch.matches("", title: tab.title, path: tab.path, branch: tab.branch))
    #expect(TabSearch.matches("  PROMO ", title: tab.title, path: tab.path, branch: tab.branch))
    #expect(TabSearch.matches("services-prom", title: tab.title, path: tab.path, branch: tab.branch))
    #expect(TabSearch.matches("v2", title: tab.title, path: tab.path, branch: tab.branch))
    #expect(!TabSearch.matches("staging", title: tab.title, path: tab.path, branch: tab.branch))
    #expect(!TabSearch.matches("v2", title: "a", path: "b", branch: nil))
}
