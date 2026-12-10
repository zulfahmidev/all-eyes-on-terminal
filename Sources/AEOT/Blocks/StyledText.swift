import AppKit
import AEOTCore

/// Converts rendered block lines into an attributed string with the theme's colours.
enum StyledText {
    static let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    static let boldFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .bold)

    static func attributedString(_ lines: [StyledLine], palette: TerminalPalette) -> NSAttributedString {
        attributedString(lines[...], palette: palette)
    }

    /// Lines joined by newlines (no trailing newline). Attributes are shared between runs
    /// of the same style, and the string is built in one pass.
    static func attributedString(_ lines: ArraySlice<StyledLine>, palette: TerminalPalette) -> NSAttributedString {
        var text = ""
        var spans: [(NSRange, [NSAttributedString.Key: Any])] = []
        var cache: [StyledRun: [NSAttributedString.Key: Any]] = [:]
        var offset = 0
        var first = true
        for line in lines {
            if !first { text += "\n"; offset += 1 }
            first = false
            for run in line {
                let length = run.text.utf16.count
                let key = run.style
                let attrs = cache[key] ?? {
                    let a = attributes(for: run, palette: palette)
                    cache[key] = a
                    return a
                }()
                text += safeText(run.text)
                spans.append((NSRange(location: offset, length: length), attrs))
                offset += length
            }
        }
        let result = NSMutableAttributedString(string: text, attributes: [.font: font])
        result.beginEditing()
        for (range, attrs) in spans { result.setAttributes(attrs, range: range) }
        result.endEditing()
        return result
    }

    /// Characters the text system breaks lines at. A block line must stay one text line
    /// (the frame is lines × line height), so they show as spaces.
    private static let lineBreakers: Set<Unicode.Scalar> = ["\n", "\r", "\u{0B}", "\u{0C}", "\u{85}", "\u{2028}", "\u{2029}"]

    /// `text` with line-breaking characters replaced by spaces (same UTF-16 length).
    static func safeText(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: lineBreakers.contains) else { return text }
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars { out.append(lineBreakers.contains(scalar) ? " " : scalar) }
        return String(out)
    }

    /// UTF-16 length of a line as laid out by `attributedString`.
    static func length(of line: StyledLine) -> Int {
        line.reduce(0) { $0 + $1.text.utf16.count }
    }

    private static func attributes(for run: StyledRun, palette: TerminalPalette) -> [NSAttributedString.Key: Any] {
        var fg = color(run.fg, palette: palette) ?? palette.foreground
        var bg = color(run.bg, palette: palette)
        if run.inverse {
            let oldFg = fg
            fg = bg ?? palette.background
            bg = oldFg
        }
        if run.dim { fg = fg.withAlphaComponent(0.6) }
        var attrs: [NSAttributedString.Key: Any] = [
            .font: run.bold ? boldFont : font,
            .foregroundColor: fg,
        ]
        if let bg { attrs[.backgroundColor] = bg }
        if run.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if run.italic { attrs[.obliqueness] = 0.15 }
        return attrs
    }

    /// nil for the default colour.
    private static func color(_ c: TermColor, palette: TerminalPalette) -> NSColor? {
        switch c {
        case .defaultColor:
            return nil
        case .rgb(let r, let g, let b):
            return NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        case .ansi(let code):
            if code < 16 { return NSColor(hex: palette.ansiHex[Int(code)]) }
            if code < 232 {
                let levels: [CGFloat] = [0, 95, 135, 175, 215, 255]
                let i = Int(code) - 16
                return NSColor(srgbRed: levels[i / 36] / 255, green: levels[(i / 6) % 6] / 255,
                               blue: levels[i % 6] / 255, alpha: 1)
            }
            let gray = CGFloat(8 + (Int(code) - 232) * 10) / 255
            return NSColor(srgbRed: gray, green: gray, blue: gray, alpha: 1)
        }
    }
}
