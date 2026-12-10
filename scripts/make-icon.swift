// Draws AEOT's app icon (1024×1024 PNG) with CoreGraphics.
// Usage: swift scripts/make-icon.swift <output.png> [small]
// "small" draws the simplified glyph used at 16–32 px (just the prompt and caret).
// scripts/make-icon.sh turns them into Resources/AppIcon.icns.
import AppKit

let size: CGFloat = 1024
let args = Array(CommandLine.arguments.dropFirst())
let out = args.first ?? "AppIcon.png"
let small = args.contains("small")

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
func rounded(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high

let green = color(0x34D17A)
let greenDeep = color(0x1FA85C)

// Body: macOS icon grid (824 pt squircle-ish tile centred on the 1024 canvas).
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = rounded(body, 186)

// Drop shadow under the tile.
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.38)
shadow.shadowBlurRadius = 28
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
color(0x161618).setFill()
bodyPath.fill()
NSGraphicsContext.restoreGraphicsState()

// Tile background: graphite gradient.
NSGraphicsContext.saveGraphicsState()
bodyPath.addClip()
NSGradient(starting: color(0x34343A), ending: color(0x0F0F12))!.draw(in: body, angle: -90)
// Soft green glow from the bottom-left (where the prompt is).
NSGradient(colors: [green.withAlphaComponent(0.20), green.withAlphaComponent(0)])!
    .draw(fromCenter: CGPoint(x: 300, y: 230), radius: 0, toCenter: CGPoint(x: 300, y: 230), radius: 520, options: [])
NSGraphicsContext.restoreGraphicsState()

// Hairline rim, brighter at the top.
NSGraphicsContext.saveGraphicsState()
let rim = rounded(body.insetBy(dx: 1.5, dy: 1.5), 185)
rim.lineWidth = 3
color(0xFFFFFF, 0.10).setStroke()
rim.stroke()
NSGraphicsContext.restoreGraphicsState()

if small {
    // Big prompt + caret, centred.
    let chevron = NSBezierPath()
    chevron.move(to: CGPoint(x: 320, y: 680))
    chevron.line(to: CGPoint(x: 520, y: 512))
    chevron.line(to: CGPoint(x: 320, y: 344))
    chevron.lineWidth = 96
    chevron.lineCapStyle = .round
    chevron.lineJoinStyle = .round
    green.setStroke()
    chevron.stroke()
    let caret = rounded(CGRect(x: 630, y: 340, width: 120, height: 344), 24)
    NSGradient(starting: green, ending: greenDeep)!.draw(in: caret, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
    print("wrote \(out)")
    exit(0)
}

// Window dots.
for (i, alpha) in [0.30, 0.22, 0.16].enumerated() {
    color(0xFFFFFF, alpha).setFill()
    NSBezierPath(ovalIn: CGRect(x: 196 + CGFloat(i) * 46, y: 826, width: 26, height: 26)).fill()
}

// Command blocks, stacked bottom-up like AEOT's block list (older = fainter).
func block(y: CGFloat, height: CGFloat, fill: CGFloat, command: CGFloat, commandWidth: CGFloat, output: [CGFloat]) {
    let r = CGRect(x: 188, y: y, width: 648, height: height)
    color(0xFFFFFF, fill).setFill()
    rounded(r, 34).fill()
    // Command line (bold) and output lines.
    color(0xFFFFFF, command).setFill()
    rounded(CGRect(x: 230, y: y + height - 62, width: commandWidth, height: 26), 13).fill()
    for (i, w) in output.enumerated() {
        color(0xFFFFFF, command * 0.45).setFill()
        rounded(CGRect(x: 230, y: y + height - 112 - CGFloat(i) * 42, width: w, height: 20), 10).fill()
    }
}
block(y: 640, height: 150, fill: 0.045, command: 0.30, commandWidth: 230, output: [380])
block(y: 438, height: 182, fill: 0.075, command: 0.55, commandWidth: 300, output: [470, 340])

// Divider above the input row.
color(0xFFFFFF, 0.10).setFill()
NSBezierPath(rect: CGRect(x: 188, y: 382, width: 648, height: 3)).fill()

// Input row: green prompt chevron + block caret.
let chevron = NSBezierPath()
chevron.move(to: CGPoint(x: 214, y: 316))
chevron.line(to: CGPoint(x: 284, y: 258))
chevron.line(to: CGPoint(x: 214, y: 200))
chevron.lineWidth = 40
chevron.lineCapStyle = .round
chevron.lineJoinStyle = .round
NSGraphicsContext.saveGraphicsState()
let glow = NSShadow()
glow.shadowColor = green.withAlphaComponent(0.55)
glow.shadowBlurRadius = 26
glow.set()
green.setStroke()
chevron.stroke()
let caret = rounded(CGRect(x: 330, y: 206, width: 46, height: 106), 10)
NSGradient(starting: green, ending: greenDeep)!.draw(in: caret, angle: -90)
NSGraphicsContext.restoreGraphicsState()

// Typed text after the caret is the suggestion (ghost) — a faint bar.
color(0xFFFFFF, 0.14).setFill()
rounded(CGRect(x: 400, y: 246, width: 210, height: 26), 13).fill()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
