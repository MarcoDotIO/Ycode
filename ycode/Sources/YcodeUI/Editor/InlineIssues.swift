import AppKit
import YcodeBuild
import YcodeIDECore

/// Inline issue annotations in the source editor
/// (`specs/ide/reference-ui-4.md` §4): each line with an issue is tinted for
/// its severity; at the line's right end sit the severity icon and the
/// message (truncated with "…"); the offending symbol is underlined. After
/// an edit the annotations turn grey (stale) until the next build replaces
/// them.
public enum InlineIssueLayout {
    /// The issue shown on a line: the most severe one.
    public static func primary(_ list: [Diagnostic]) -> Diagnostic? {
        let rank: [Diagnostic.Severity: Int] = [.error: 0, .warning: 1, .note: 2, .remark: 3]
        return list.min { (rank[$0.severity] ?? 9) < (rank[$1.severity] ?? 9) }
    }

    /// SF Symbol name for a severity (own choice of public symbols).
    public static func symbolName(_ s: Diagnostic.Severity) -> String {
        switch s {
        case .error: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .note, .remark: "info.circle.fill"
        }
    }

    @MainActor public static func color(_ s: Diagnostic.Severity, stale: Bool) -> NSColor {
        if stale { return .systemGray }
        switch s {
        case .error: return Theme.errorColor
        case .warning: return Theme.warningColor
        case .note, .remark: return .systemBlue
        }
    }

    /// The message, shortened with a trailing "…" so that its width (by
    /// `measure`) fits `width`. Returns "" when not even "…" fits.
    public static func truncate(_ message: String, toWidth width: CGFloat, measure: (String) -> CGFloat) -> String {
        let oneLine = message.components(separatedBy: .newlines).first ?? message
        if measure(oneLine) <= width { return oneLine }
        if measure("…") > width { return "" }
        var chars = Array(oneLine)
        // Binary search on the kept prefix length.
        var lo = 0, hi = chars.count
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if measure(String(chars[..<mid]) + "…") <= width { lo = mid } else { hi = mid - 1 }
        }
        chars = Array(chars[..<lo])
        while chars.last == " " { chars.removeLast() }
        return String(chars) + "…"
    }

    /// The UTF-16 range to underline on the line `lineRange` of `text`: the
    /// identifier (or operator run) starting at the 1-based `column`; the
    /// first non-blank run of the line when there is no column.
    public static func underlineRange(column: Int, lineRange: NSRange, in text: NSString) -> NSRange? {
        var end = NSMaxRange(lineRange)
        while end > lineRange.location, [10, 13].contains(text.character(at: end - 1)) { end -= 1 }
        guard end > lineRange.location else { return nil }
        func isIdent(_ c: unichar) -> Bool {
            guard let s = Unicode.Scalar(c) else { return false }
            return CharacterSet.alphanumerics.contains(s) || c == 95
        }
        func isBlank(_ c: unichar) -> Bool { c == 32 || c == 9 }
        var start: Int
        if column > 0 {
            start = min(lineRange.location + column - 1, end - 1)
        } else {
            start = lineRange.location
            while start < end, isBlank(text.character(at: start)) { start += 1 }
            if start == end { return nil }
        }
        let c0 = text.character(at: start)
        if isBlank(c0) { return NSRange(location: start, length: 1) }
        var stop = start + 1
        if isIdent(c0) {
            while stop < end, isIdent(text.character(at: stop)) { stop += 1 }
        } else if column > 0 {
            // A single punctuation character (for example a missing brace).
        } else {
            while stop < end, !isBlank(text.character(at: stop)) { stop += 1 }
        }
        return NSRange(location: start, length: stop - start)
    }
}

extension SourceTextView {
    /// Draws the annotations of the lines that intersect `rect` (P-072): the
    /// line tinted from the number column (the gutter draws that part) to
    /// the text's end; a warning's straight underline, an error's dotted
    /// one; the message right-aligned at the text's end in a brighter band
    /// that starts with the severity's filled icon tile.
    func drawIssueAnnotations(in rect: NSRect) {
        guard showsIssues else { return }
        let ns = string as NSString
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let end = owner?.textContainerEnd ?? bounds.width
        for (line, list) in issues {
            guard let first = InlineIssueLayout.primary(list), let r = lineRect(line), r.intersects(rect) else { continue }
            let error = first.severity == .error
            let color = InlineIssueLayout.color(first.severity, stale: issuesStale)
            // Issue presentation ▸ Show Minimized: the icon alone, at the line's right end.
            if displayState.minimizedIssues {
                let size: CGFloat = 12
                if let img = NSImage(systemSymbolName: InlineIssueLayout.symbolName(first.severity), accessibilityDescription: first.severity.rawValue) {
                    let tinted = img.withSymbolConfiguration(.init(paletteColors: [color])) ?? img
                    tinted.draw(in: NSRect(x: end - size - 8, y: r.midY - size / 2, width: size, height: size))
                }
                continue
            }
            let row = NSRect(x: 0, y: r.minY, width: end, height: Theme.lineHeight)
            InlineIssueLayout.tint(first.severity, stale: issuesStale, dark: dark).setFill()
            row.fill()

            // The underline under the offending range.
            if let lr = lineIndex.range(ofLine: line),
               let u = InlineIssueLayout.underlineRange(column: first.location?.column ?? 0, lineRange: lr, in: ns) {
                color.setFill()
                let t = CGFloat(EditorAnnotationLook.underlineThickness)
                for seg in segmentRects(u) {
                    let y = seg.maxY - 2
                    switch EditorAnnotationLook.underline(error: error) {
                    case .straight:
                        NSRect(x: seg.minX, y: y, width: seg.width, height: t).fill()
                    case .dotted:
                        var x = seg.minX
                        let dot = CGFloat(EditorAnnotationLook.dotLength), gap = CGFloat(EditorAnnotationLook.dotGap)
                        while x < seg.maxX {
                            NSRect(x: x, y: y, width: min(dot, seg.maxX - x), height: t).fill()
                            x += dot + gap
                        }
                    }
                }
            }

            // The band: tile, message, right-aligned at the text's end.
            let font = NSFont.systemFont(ofSize: CGFloat(EditorAnnotationLook.messageFontSize))
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: issuesStale ? NSColor.secondaryLabelColor : Theme.textColor]
            let textEnd = lineIndex.range(ofLine: line).flatMap { lr -> CGFloat? in
                var e = NSMaxRange(lr)
                while e > lr.location, [10, 13].contains(ns.character(at: e - 1)) { e -= 1 }
                return segmentRects(NSRange(location: max(lr.location, e - 1), length: e > lr.location ? 1 : 0)).first?.maxX
            } ?? r.minX
            let tile = CGFloat(EditorAnnotationLook.tileSize), pad = CGFloat(EditorAnnotationLook.bandPadding)
            let gap = CGFloat(EditorAnnotationLook.bandGap)
            let bandEnd = end - CGFloat(EditorAnnotationLook.bandTrailing)
            let available = bandEnd - (textEnd + 16) - tile - gap - pad * 2
            let msg = InlineIssueLayout.truncate(first.message, toWidth: max(0, available)) {
                ($0 as NSString).size(withAttributes: attrs).width
            }
            let size = (msg as NSString).size(withAttributes: attrs)
            let boxW = pad + tile + (msg.isEmpty ? 0 : gap + size.width) + pad
            let box = NSRect(x: max(textEnd + 16, bandEnd - boxW), y: r.minY, width: boxW, height: Theme.lineHeight)
            guard box.maxX <= bandEnd + 0.5 else { continue }
            InlineIssueLayout.band(first.severity, stale: issuesStale, dark: dark).setFill()
            box.fill()
            let tileRect = NSRect(x: box.minX + pad, y: box.midY - tile / 2, width: tile, height: tile)
            let corner = CGFloat(EditorAnnotationLook.tileCorner)
            InlineIssueLayout.tile(first.severity, stale: issuesStale, dark: dark).setFill()
            NSBezierPath(roundedRect: tileRect, xRadius: corner, yRadius: corner).fill()
            if let img = NSImage(systemSymbolName: InlineIssueLayout.symbolName(first.severity), accessibilityDescription: first.severity.rawValue) {
                let tinted = img.withSymbolConfiguration(.init(paletteColors: [color])) ?? img
                tinted.draw(in: tileRect.insetBy(dx: 2, dy: 2))
            }
            if !msg.isEmpty {
                (msg as NSString).draw(at: NSPoint(x: tileRect.maxX + gap, y: box.midY - size.height / 2), withAttributes: attrs)
            }
        }
    }
}

extension InlineIssueLayout {
    @MainActor static func tint(_ s: Diagnostic.Severity, stale: Bool, dark: Bool) -> NSColor {
        if stale { return NSColor.systemGray.withAlphaComponent(0.10) }
        if s == .note || s == .remark { return NSColor.systemBlue.withAlphaComponent(0.12) }
        return NSColor(editorHex: EditorAnnotationLook.tint(error: s == .error, dark: dark))
    }

    @MainActor static func band(_ s: Diagnostic.Severity, stale: Bool, dark: Bool) -> NSColor {
        if stale { return NSColor.systemGray.withAlphaComponent(0.18) }
        if s == .note || s == .remark { return NSColor.systemBlue.withAlphaComponent(0.2) }
        return NSColor(editorHex: EditorAnnotationLook.band(error: s == .error, dark: dark))
    }

    @MainActor static func tile(_ s: Diagnostic.Severity, stale: Bool, dark: Bool) -> NSColor {
        if stale { return NSColor.systemGray.withAlphaComponent(0.3) }
        if s == .note || s == .remark { return NSColor.systemBlue.withAlphaComponent(0.32) }
        return NSColor(editorHex: EditorAnnotationLook.tile(error: s == .error, dark: dark))
    }
}
