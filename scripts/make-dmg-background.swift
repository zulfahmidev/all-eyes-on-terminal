// Draws the DMG window's background: an arrow from AEOT to Applications and a hint.
// Usage: swift scripts/make-dmg-background.swift <output.png> <scale: 1|2>
// scripts/make-dmg-background.sh combines both scales into Resources/dmg-background.tiff.
//
// Layout (points, origin top-left, must match scripts/dmg-settings.py):
//   window 600×380, app icon centred at (150, 170), Applications at (450, 170), icons 112 pt.
// Finder draws the icon labels itself (black in Light Mode, white in Dark Mode), so the
// background is a mid graphite on which both stay readable.
import AppKit

let args = Array(CommandLine.arguments.dropFirst())
let out = args.first ?? "dmg-background.png"
let scale = CGFloat(Double(args.dropFirst().first ?? "1") ?? 1)
let width: CGFloat = 600, height: CGFloat = 380

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: width, height: height)  // points: Finder shows the 2x image at 600×380
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high

// Top-left layout coordinates → AppKit's bottom-left.
func y(_ top: CGFloat) -> CGFloat { height - top }

// Background: a soft graphite gradient.
NSGradient(starting: color(0x74747C), ending: color(0x5C5C64))!.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)

// Arrow between the two icons (icons are 112 pt: edges at 206 and 394).
let arrowY = y(170)
let shaft = NSBezierPath()
shaft.move(to: NSPoint(x: 236, y: arrowY))
shaft.line(to: NSPoint(x: 352, y: arrowY))
shaft.lineWidth = 5
shaft.lineCapStyle = .round
color(0xFFFFFF, 0.85).setStroke()
shaft.stroke()
let head = NSBezierPath()
head.move(to: NSPoint(x: 342, y: arrowY + 15))
head.line(to: NSPoint(x: 364, y: arrowY))
head.line(to: NSPoint(x: 342, y: arrowY - 15))
head.lineWidth = 5
head.lineCapStyle = .round
head.lineJoinStyle = .round
head.stroke()

// Hint under the icons and their labels.
let hint = "Drag AEOT to Applications to install" as NSString
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 14, weight: .medium),
    .foregroundColor: color(0xFFFFFF, 0.9),
]
let hintSize = hint.size(withAttributes: attrs)
hint.draw(at: NSPoint(x: (width - hintSize.width) / 2, y: y(318) - hintSize.height / 2), withAttributes: attrs)

// The name and what it stands for, at the top.
let title = "AEOT \u{00B7} All Eyes On Terminal" as NSString
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
    .foregroundColor: color(0xFFFFFF, 0.75),
]
let titleSize = title.size(withAttributes: titleAttrs)
title.draw(at: NSPoint(x: (width - titleSize.width) / 2, y: y(44) - titleSize.height / 2), withAttributes: titleAttrs)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
