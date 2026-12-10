import Testing
@testable import AEOTCore

@Test func outputSizeLabels() {
    #expect(OutputSize.label(bytes: 0) == nil)
    #expect(OutputSize.label(bytes: 512) == "512 bytes of output")
    #expect(OutputSize.label(bytes: 12_400) == "12 KB of output")
    #expect(OutputSize.label(bytes: 4_200_000) == "4.2 MB of output")
    #expect(OutputSize.label(bytes: 25_600_000) == "26 MB of output")
    #expect(OutputSize.label(bytes: 1_500_000_000) == "1.5 GB of output")
}
