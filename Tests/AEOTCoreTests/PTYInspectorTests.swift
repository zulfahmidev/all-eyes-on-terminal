import Darwin
import Foundation
import Testing
@testable import AEOTCore

@Test func currentDirectoryOfSelf() {
    let expected = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).resolvingSymlinksInPath().path
    #expect(PTYInspector.currentDirectory(of: getpid()).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == expected)
}
@Test func currentDirectoryOfMissingPidIsNil() { #expect(PTYInspector.currentDirectory(of: 999_999) == nil) }
@Test func snapshotReadsTermiosFlags() {
    var master: Int32 = 0, slave: Int32 = 0
    #expect(openpty(&master, &slave, nil, nil, nil) == 0)
    defer { close(master); close(slave) }
    let cooked = PTYInspector.snapshot(fd: master, shellPid: 1, alternateScreen: false)
    #expect(cooked.canonical && cooked.echo)
    var t = termios(); tcgetattr(slave, &t); cfmakeraw(&t); tcsetattr(slave, TCSANOW, &t)
    let raw = PTYInspector.snapshot(fd: master, shellPid: 1, alternateScreen: true)
    #expect(!raw.canonical && !raw.echo && raw.alternateScreen)
}
