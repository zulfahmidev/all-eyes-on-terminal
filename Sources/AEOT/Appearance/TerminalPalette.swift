import AppKit
import SwiftTerm

/// Terminal colours for one theme, based on Apple's system colours.
struct TerminalPalette {
    let background: NSColor
    let sidebarTint: NSColor
    let foreground: NSColor
    /// The 16 ANSI colours: normal 0–7, bright 8–15.
    let ansiHex: [UInt32]

    var ansi: [SwiftTerm.Color] {
        ansiHex.map { hex in
            SwiftTerm.Color(red8: UInt16((hex >> 16) & 0xff), green8: UInt16((hex >> 8) & 0xff), blue8: UInt16(hex & 0xff))
        }
    }

    static let dark = TerminalPalette(
        background: NSColor(hex: 0x1C1C1E),
        sidebarTint: NSColor(white: 1, alpha: 0.04),
        foreground: NSColor(hex: 0xE5E5EA),
        ansiHex: [0x3A3A3C, 0xFF453A, 0x32D74B, 0xFFD60A, 0x0A84FF, 0xBF5AF2, 0x64D2FF, 0xD1D1D6,
                  0x636366, 0xFF6961, 0x4CE36A, 0xFFE35A, 0x409CFF, 0xDA8FFF, 0x8EE3FF, 0xFFFFFF]
    )

    static let light = TerminalPalette(
        background: NSColor(hex: 0xFFFFFF),
        sidebarTint: NSColor(white: 0, alpha: 0.035),
        foreground: NSColor(hex: 0x1D1D1F),
        ansiHex: [0x1D1D1F, 0xD70015, 0x248A3D, 0xA05A00, 0x0040DD, 0x8944AB, 0x0071A4, 0x8E8E93,
                  0x636366, 0xFF3B30, 0x34C759, 0xB25000, 0x007AFF, 0xAF52DE, 0x0099C7, 0xC7C7CC]
    )

    static func forDarkMode(_ isDark: Bool) -> TerminalPalette { isDark ? .dark : .light }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }
}
