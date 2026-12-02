import Foundation

/// The minimap's landmarks (beta 6, B6-TEXT; `parity-inventory.md` P-056):
/// every `// MARK:` line and every declaration. Both editors share this:
///
/// - a MARK's title is drawn in the minimap in bold, with a rule across the
///   minimap above it (a section);
/// - each landmark is an accessibility element, "Minimap Landmark", named
///   by its title;
/// - the pointer over a landmark's bar shows a chip (the kind's tile and
///   the name) 171 ms later and highlights the bar;
/// - a click scrolls to the point in about 210 ms; dragging the visible
///   region's box moves the text by the pointer's travel at the minimap's
///   scale (1/6), so the box stays under the pointer.
public enum MinimapLandmarks {
    public enum Kind: Equatable, Sendable {
        case mark
        case symbol(SymbolScanner.Symbol.Kind)
    }

    public struct Landmark: Equatable, Sendable {
        /// 1-based.
        public var line: Int
        public var title: String
        public var kind: Kind
        public init(line: Int, title: String, kind: Kind) {
            self.line = line
            self.title = title
            self.kind = kind
        }
        public var isMark: Bool { kind == .mark }
    }

    /// The accessibility description of each landmark element.
    public static let accessibilityRoleDescription = "Minimap Landmark"

    /// Mark lines and declarations, by line (a MARK before a declaration on
    /// the same line never happens: a MARK is a comment line).
    public static func landmarks(in text: String, language: SourceTokenizer.Language) -> [Landmark] {
        guard language.isCode else { return [] }
        var out = marks(in: text)
        for (_, s) in DocumentSymbols.flattened(SymbolScanner.symbols(in: text, language: language)) {
            out.append(Landmark(line: s.line, title: s.name, kind: .symbol(s.kind)))
        }
        return out.sorted { ($0.line, $0.isMark ? 0 : 1) < ($1.line, $1.isMark ? 0 : 1) }
    }

    /// `// MARK:` lines with their titles (an empty title for `// MARK: -`
    /// alone: the section's rule only).
    public static func marks(in text: String) -> [Landmark] {
        var out: [Landmark] = []
        var n = 0
        text.enumerateLines { line, _ in
            n += 1
            if let t = markTitle(Substring(line)) { out.append(Landmark(line: n, title: t, kind: .mark)) }
        }
        return out
    }

    /// The title of a `// MARK:` line (after `MARK:` and an optional `-`),
    /// nil for any other line.
    public static func markTitle(_ line: Substring) -> String? {
        var t = line.drop { $0 == " " || $0 == "\t" }
        guard t.hasPrefix("//") else { return nil }
        t = t.dropFirst(2).drop { $0 == " " }
        guard t.hasPrefix("MARK:") else { return nil }
        t = t.dropFirst(5).drop { $0 == " " }
        if t.hasPrefix("-") { t = t.dropFirst().drop { $0 == " " } }
        return String(t).trimmingCharacters(in: .whitespaces)
    }

    /// Whether a line is a `// MARK:` line (its text is drawn bold in the
    /// editor, P-055).
    public static func isMarkLine(_ line: Substring) -> Bool { markTitle(line) != nil }

    // MARK: Look and timing

    /// A MARK title in the minimap: bold, this size (best evidence: the
    /// title's ink was about two minimap rows tall in the recordings).
    public static let titleFontSize = 9.0
    /// The title's place below its rule.
    public static let titleTopPad = 1.0
    /// The section rule: one point, the separator's ink.
    public static let ruleHeight = 1.0
    /// The title's ink (the label colour at this opacity).
    public static let titleInk = 0.85

    /// The pointer rests this long on a landmark before its chip shows.
    public static let hoverDelay = 0.171
    /// The hovered landmark's bar: the label colour over it at this opacity.
    public static let hoverBarShade = 0.18
    /// The chip: a tile 13 points square, the name in the system face at 11
    /// points, 6 points of padding, corners 5, left of the minimap.
    public static let chipTile = 13.0
    public static let chipFontSize = 11.0
    public static let chipPadding = 6.0
    public static let chipHeight = 22.0
    public static let chipCorner = 5.0
    /// The chip sits at the minimap's left edge (`editor-depth-observed.md` §10).
    public static let chipGapToMinimap = 0.0
    public static func chipFill(dark: Bool) -> UInt32 { dark ? 0x3A3A3C : 0xFFFFFF }
    public static func chipOutline(dark: Bool) -> UInt32 { dark ? 0x535355 : 0xD4D4D6 }

    /// A click scrolls there in about 210 ms (18 frames at the recorder's
    /// rate), ease-in-out.
    public static let clickScroll = Motion.Curve(start: 0, end: 0.210, bezier: .easeInOut)

    /// The kind tile's letter and fill (Ycode's own tiles, the same on both
    /// IDEs): a MARK has none.
    public static func tile(_ k: Kind) -> (letter: String, fill: UInt32)? {
        guard case .symbol(let s) = k else { return nil }
        let fill: UInt32 = switch s {
        case .class, .struct, .enum, .protocol, .actor, .typealias, .interface, .implementation: 0x9E5CD9
        case .extension: 0xF28C33
        case .function, .initializer, .macro: 0x3399BF
        case .property, .enumCase: 0x4DA666
        }
        return (DocumentSymbols.badge(s), fill)
    }

    /// A MARK's chip glyph: a flag (Ycode's own drawing) in a square
    /// `size` points wide at (x, y), top-left origin: its pole and cloth.
    public static func flagPath(x: Double, y: Double, size: Double) -> (pole: (x0: Double, y0: Double, y1: Double), cloth: [(x: Double, y: Double)]) {
        let px = x + size * 0.25
        return ((px, y + size * 0.1, y + size * 0.95),
                [(px, y + size * 0.12), (x + size * 0.9, y + size * 0.3), (px, y + size * 0.55)])
    }

    // MARK: Geometry

    /// Each line's first minimap row (the minimap has a row per visual row:
    /// a wrapped line takes several, `MinimapRows.wrap`).
    public static func lineRows(_ text: String, columns: Int, tabWidth: Int, wraps: Bool) -> [Int] {
        var out: [Int] = []
        var row = 0
        let tab = max(1, tabWidth)
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            out.append(row)
            row += 1
            guard wraps, line.utf16.count > max(8, columns) / tab else { continue }
            var chars: [Character] = []
            for ch in line {
                if ch == "\t" { chars += Array(repeating: " ", count: tab - chars.count % tab) } else { chars.append(ch) }
            }
            guard chars.count > max(8, columns) else { continue }
            let indent = EditorMetrics.wrappedIndent(of: line, tabWidth: tabWidth)
            row += MinimapRows.wrap(chars, columns: columns, indent: indent).starts.count
        }
        return out
    }

    /// The landmark whose bar is at minimap row `row` (one row each side
    /// of the bar counts, so a 2-point bar is easy to hit).
    public static func landmark(atRow row: Int, in landmarks: [Landmark], rowOfLine: (Int) -> Int) -> Landmark? {
        var best: (Landmark, Int)?
        for l in landmarks {
            let d = abs(rowOfLine(l.line) - row)
            if d <= 1, best.map({ d < $0.1 }) ?? true { best = (l, d) }
        }
        return best?.0
    }

    /// The text's top while the visible region's box is dragged: the
    /// pointer's travel since the press, at the minimap's scale, so the box
    /// stays under the pointer (the minimap's own offset is the press's).
    public static func dragTop(startTop: Double, startPointer: Double, pointer: Double, scale: Double) -> Double {
        startTop + (pointer - startPointer) / max(scale, 0.01)
    }

    /// The text's top that puts the document point under a click in the
    /// middle of the view.
    public static func clickTop(documentY: Double, viewHeight: Double) -> Double { documentY - viewHeight / 2 }
}

/// The issue annotation, change bar and symbol-instance look both editors
/// share (P-072; the 2026-11-15 run, dark, 2x).
public enum EditorAnnotationLook {
    /// The line tint starts after the change column (the number column's
    /// start, 12 points after the editor's edge) and runs to the text's end.
    public static let tintStart = 12.0
    /// P-055: a MARK line's rule starts at the line-number column too (the
    /// reference's rule is about 50 points longer than one starting at the
    /// code column), and runs to the text's end.
    public static let markRuleStart = tintStart
    /// Tints: warning #3A3523, error #4E2825 (dark, measured). Light: not
    /// measured; the severity colour at the dark tints' strength over white.
    public static func tint(error: Bool, dark: Bool) -> UInt32 {
        // Light warning #FCF4DE: `editor-depth-observed.md` §10; light
        // error: not measured.
        dark ? (error ? 0x4E2825 : 0x3A3523) : (error ? 0xFCE3E1 : 0xFCF4DE)
    }
    /// The message's band at the line's right end: brighter than the tint
    /// (best evidence: halfway between the tint and the icon tile).
    public static func band(error: Bool, dark: Bool) -> UInt32 {
        // Light: #EFDA9F and #F8D2CC (§10).
        dark ? (error ? 0x60312D : 0x4A442F) : (error ? 0xF8D2CC : 0xEFDA9F)
    }
    /// The icon tile: ⚠ on #5B543A, ⊗ on #723A35 (dark, measured).
    public static func tile(error: Bool, dark: Bool) -> UInt32 {
        dark ? (error ? 0x723A35 : 0x5B543A) : (error ? 0xF2B8B2 : 0xF2DF9C)
    }
    public static let tileSize = 14.0
    public static let tileCorner = 3.0
    /// The band's padding: before the tile, between the tile and the
    /// message, after the message; it ends this far before the text's end.
    public static let bandPadding = 4.0
    public static let bandGap = 5.0
    public static let bandTrailing = 6.0
    public static let bandCorner = 0.0
    public static let messageFontSize = 11.0

    /// The underline: a warning's straight, an error's dotted.
    public enum Underline: Sendable { case straight, dotted }
    public static func underline(error: Bool) -> Underline { error ? .dotted : .straight }
    public static let underlineThickness = 1.0
    public static let dotLength = 1.5
    public static let dotGap = 1.5

    /// The change bar: an outline in #0091FF, filled #1B558A, at x 3–7 of
    /// the editor (4 wide, inside the 11-point change column). A staged
    /// change: the same shape in grey.
    public static let changeBarX = 3.0
    public static let changeBarWidth = 4.0
    public static let changeBarCorner = 1.5
    public static func changeBar(staged: Bool, dark: Bool) -> (outline: UInt32, fill: UInt32) {
        if staged { return dark ? (0x8E8E93, 0x48484A) : (0x8E8E93, 0xD1D1D6) }
        return dark ? (0x0091FF, 0x1B558A) : (0xABCFFD, 0xABCFFD)   // light: §10
    }

    /// The instances of the symbol at the insertion point: thin rounded
    /// boxes, no fill (the text colour at this opacity, 1 point, corners 3).
    public static let instanceOutlineInk = 0.45

    /// An issue's mark in the minimap: light warning #DECB94, error #E6C3BE
    /// (§10); dark: not measured (the icon tiles' colours).
    public static let minimapMarkOpacity = 0.9
    public static func minimapMark(error: Bool, dark: Bool) -> UInt32 {
        dark ? (error ? 0x723A35 : 0x5B543A) : (error ? 0xE6C3BE : 0xDECB94)
    }
    public static let instanceOutlineWidth = 1.0
    public static let instanceCorner = 3.0
}
