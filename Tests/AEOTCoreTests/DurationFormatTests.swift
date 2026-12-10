import Testing
@testable import AEOTCore

@Test func durationFormats() {
    #expect(DurationFormat.string(0.037) == "0.037s")
    #expect(DurationFormat.string(2.093) == "2.093s")
    #expect(DurationFormat.string(59.999) == "59.999s")
    #expect(DurationFormat.string(63) == "1m 3s")
    #expect(DurationFormat.string(3720) == "1h 2m")
}
