import Darwin
import Foundation

/// Reads process and terminal state from the PTY's primary file descriptor.
public enum PTYInspector {
    public static func snapshot(fd: Int32, shellPid: pid_t, alternateScreen: Bool) -> TerminalSnapshot {
        let foreground = tcgetpgrp(fd)
        var canonical = true
        var echo = true
        var t = termios()
        if tcgetattr(fd, &t) == 0 {
            canonical = (t.c_lflag & tcflag_t(ICANON)) != 0
            echo = (t.c_lflag & tcflag_t(ECHO)) != 0
        }
        return TerminalSnapshot(foregroundProcessGroup: foreground, shellPid: shellPid,
                                canonical: canonical, echo: echo, alternateScreen: alternateScreen)
    }

    /// Working directory of `pid`, or nil if it can't be read.
    public static func currentDirectory(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw -> String in
            let bytes = raw.bindMemory(to: CChar.self)
            return String(cString: bytes.baseAddress!)
        }
        return path.isEmpty ? nil : path
    }
}
