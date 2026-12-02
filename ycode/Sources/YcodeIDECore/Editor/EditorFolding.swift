import Foundation

/// What both editors share for code folding (beta 6, B6-TEXT;
/// `specs/ide/parity-inventory.md` P-057, P-058, P-060;
/// `specs/ide/source-editor.md` §Code folding): the folded line's layout,
/// the token's look, the caret's place, the ribbon and the fold motion.
///
/// **The folded line** (P-057). A brace region folds to `{ ••• }` on its
/// first line: a grey capsule inside the braces, then the closing brace and
/// whatever follows it on its line (`} else {`), so the closing brace's line
/// is hidden with the body and the line numbers skip it. A comment block
/// keeps its first line and shows the capsule after it.
public enum EditorFolding {
    // MARK: The token (P-057)

    /// The capsule's width: 27 points.
    public static let tokenWidth = 27.0
    /// Its fill: #434242 in dark (measured). Light: not measured; Ycode
    /// takes the same lightness step from the white background.
    public static func tokenFill(dark: Bool) -> UInt32 { dark ? 0x434242 : 0xE3E3E3 }
    /// The three dots inside it (the text colour, dimmed).
    public static func tokenDots(dark: Bool) -> UInt32 { dark ? 0xB5B3B4 : 0x6E6E70 }
    /// The capsule sits this far inside each brace.
    public static let tokenGap = 3.0
    /// And this far inside the line's top and bottom.
    public static let tokenVerticalInset = 2.0
    /// The dots: three of this diameter, centred, this far apart.
    public static let tokenDotDiameter = 3.0
    public static let tokenDotPitch = 5.5

    /// The capsule's box on a line whose top is at 0: `x` is where it starts
    /// (after the opening brace and the gap).
    public static func tokenBox(x: Double, lineHeight: Double) -> (x: Double, y: Double, width: Double, height: Double) {
        let h = max(6, lineHeight - 2 * tokenVerticalInset)
        return (x + tokenGap, tokenVerticalInset, tokenWidth, h)
    }

    /// Where the text after the token starts: the closing brace.
    public static func tailX(tokenStart x: Double) -> Double { x + tokenGap + tokenWidth + tokenGap }

    /// The dots' centres in a box.
    public static func dotCentres(box: (x: Double, y: Double, width: Double, height: Double)) -> [(x: Double, y: Double)] {
        let mid = box.x + box.width / 2, y = box.y + box.height / 2
        return [-1.0, 0, 1].map { (mid + $0 * tokenDotPitch, y) }
    }

    // MARK: The folded line's text

    /// A folded region as one line shows it: the first line up to and with
    /// its opening brace (`headEnd`, a UTF-16 offset into that line; the
    /// whole line for a comment block), then the token, then `tail` (the
    /// closing line from its closing brace on; empty for a comment block).
    public struct FoldedLine: Equatable, Sendable {
        public var line: Int
        public var headEnd: Int
        public var tail: String
        /// The tail's line (the region's last) and its UTF-16 offset there
        /// (the closing brace).
        public var endLine: Int
        public var tailStart: Int
        public init(line: Int, headEnd: Int, tail: String, endLine: Int, tailStart: Int) {
            self.line = line
            self.headEnd = headEnd
            self.tail = tail
            self.endLine = endLine
            self.tailStart = tailStart
        }
    }

    /// The folded line of `region`. `code` gives a line's text with comments
    /// and strings blanked (the braces that count); `text` its real text.
    public static func foldedLine(_ region: FoldRegion, text: (Int) -> String, code: (Int) -> String) -> FoldedLine {
        let first = text(region.startLine)
        guard region.kind == .braces else {
            return FoldedLine(line: region.startLine, headEnd: trimmedLength(first), tail: "", endLine: region.endLine, tailStart: 0)
        }
        // The last unmatched `{` on the first line opens the region.
        let head = Array(code(region.startLine).utf16)
        var depth = 0, open = -1
        for i in head.indices.reversed() {
            if head[i] == 125 { depth += 1 } else if head[i] == 123 {
                if depth == 0 { open = i; break }
                depth -= 1
            }
        }
        let headEnd = open >= 0 ? open + 1 : trimmedLength(first)
        // The first unmatched `}` on the last line closes it.
        let last = Array(code(region.endLine).utf16)
        var close = -1
        depth = 0
        for (i, u) in last.enumerated() {
            if u == 123 { depth += 1 } else if u == 125 {
                if depth == 0 { close = i; break }
                depth -= 1
            }
        }
        guard close >= 0 else { return FoldedLine(line: region.startLine, headEnd: headEnd, tail: "}", endLine: region.endLine, tailStart: 0) }
        let units = Array(text(region.endLine).utf16)
        var end = units.count
        while end > close, [10, 13].contains(units[end - 1]) { end -= 1 }
        let tail = String(decoding: units[close..<end], as: UTF16.self)
        return FoldedLine(line: region.startLine, headEnd: headEnd, tail: tail, endLine: region.endLine, tailStart: close)
    }

    /// The folded lines a text shows, by first line: one per visible fold.
    public static func foldedLines(regions: [FoldRegion], folded: Set<Int>, text: String,
                                   language: SourceTokenizer.Language) -> [Int: FoldedLine] {
        guard !folded.isEmpty else { return [:] }
        let hidden = hiddenLines(regions: regions, folded: folded)
        let shown = visibleFolds(regions: regions, folded: folded, hidden: hidden)
        guard !shown.isEmpty else { return [:] }
        let lines = text.components(separatedBy: "\n")
        let code = String(decoding: FoldRegions.code(text, language: language), as: UTF16.self).components(separatedBy: "\n")
        func at(_ a: [String], _ l: Int) -> String { l >= 1 && l <= a.count ? a[l - 1] : "" }
        var out: [Int: FoldedLine] = [:]
        for (l, r) in shown { out[l] = foldedLine(r, text: { at(lines, $0) }, code: { at(code, $0) }) }
        return out
    }

    static func trimmedLength(_ s: String) -> Int {
        var units = Array(s.utf16)
        while let u = units.last, u == 10 || u == 13 { units.removeLast() }
        return units.count
    }

    /// The lines a fold hides: a brace region's body **and its closing
    /// line** (the closing brace is drawn on the fold line), a comment
    /// block's lines after its first.
    public static func hiddenLines(_ r: FoldRegion) -> ClosedRange<Int> { r.hiddenLines }

    /// Hidden lines of the folded regions (an outer fold hides inner ones).
    public static func hiddenLines(regions: [FoldRegion], folded: Set<Int>) -> Set<Int> {
        var out = Set<Int>()
        for r in regions where folded.contains(r.startLine) && r.endLine > r.startLine { out.formUnion(hiddenLines(r)) }
        return out
    }

    /// The folds a line shows a token for: folded regions whose first line
    /// is not itself hidden (by start line; the outermost region when two
    /// start on one line).
    public static func visibleFolds(regions: [FoldRegion], folded: Set<Int>, hidden: Set<Int>) -> [Int: FoldRegion] {
        var out: [Int: FoldRegion] = [:]
        for r in regions where folded.contains(r.startLine) && !hidden.contains(r.startLine) {
            if let o = out[r.startLine], o.endLine >= r.endLine { continue }
            out[r.startLine] = r
        }
        return out
    }

    // MARK: The caret (P-057)

    /// After a fold the caret stays on the fold line: a caret inside the
    /// hidden lines moves to the end of the first line's head (just after
    /// the opening brace). `lineStart` gives a 1-based line's start offset.
    public static func caretAfterFold(caretLine: Int, region: FoldRegion, folded: FoldedLine, lineStart: (Int) -> Int) -> Int? {
        guard hiddenLines(region).contains(caretLine) else { return nil }
        return lineStart(region.startLine) + folded.headEnd
    }

    /// Where a vertical move that would land on hidden line `target` goes:
    /// down, the first shown line after the fold; up, the fold line.
    public static func skipHidden(target: Int, movingDown: Bool, hidden: Set<Int>, lineCount: Int) -> Int {
        var l = target
        if movingDown {
            while hidden.contains(l), l < lineCount { l += 1 }
            if hidden.contains(l) { l = target; while hidden.contains(l), l > 1 { l -= 1 } }
        } else {
            while hidden.contains(l), l > 1 { l -= 1 }
        }
        return l
    }

    // MARK: The ribbon (P-060)

    /// The ribbon's column: the 12 points before the code.
    public static let ribbonWidth = 12.0
    // `editor-depth-observed.md` §2 (the 2026-12-01 capture, dark):
    /// At rest the ribbon is a 6-point strip, each nesting level a flat
    /// grey: #3A3A3A at type level, #4C4C4C at method level and deeper.
    /// Light: not measured (Ycode's equivalent steps from white).
    public static let ribbonStripWidth = 6.0
    public static func ribbonLevel(depth: Int, dark: Bool) -> UInt32 {
        dark ? (depth == 0 ? 0x3A3A3A : 0x4C4C4C) : (depth == 0 ? 0xDCDCDC : 0xCBCBCB)
    }
    /// On hover, the block's segment becomes a capsule about 11 points wide
    /// spanning exactly its lines: #222222 fill, #6F6F6F at its sides,
    /// #9F9F9F at its ends. The text and the braces do not change.
    public static let ribbonHoverWidth = 11.0
    public static func ribbonHover(dark: Bool) -> (fill: UInt32, sides: UInt32, ends: UInt32) {
        dark ? (0x222222, 0x6F6F6F, 0x9F9F9F) : (0xF4F4F4, 0xB4B4B4, 0x8C8C8C)
    }
    /// The hover's fade (complete within 1.5 s in the capture; not timed):
    /// Ycode shows it in one frame until a measurement says otherwise.
    public static let ribbonHoverFade = 0.0
    /// The strip and capsule are centred in the ribbon's column. The
    /// reference's strip sits 12–18 points left of the text; Ycode's gutter
    /// keeps its 12-point column (the code at +51), so it is 3–9 left.
    public static func ribbonCentre(codeColumn: Double) -> Double { codeColumn - ribbonWidth / 2 }

    /// The region a ribbon hover at line `line` stands for: the innermost
    /// region containing it.
    public static func hoverRegion(_ regions: [FoldRegion], line: Int) -> FoldRegion? {
        regions.filter { $0.contains(line: line) }.max { ($0.depth, -$0.endLine) < ($1.depth, -$1.endLine) }
    }
}

/// The fold and unfold motion (P-058; the 2026-11-15 run, 2x at 120 Hz):
/// the folded lines squash into the fold line while the lines below slide up
/// (unfold: the reverse), then both braces flash. Times are from the key
/// press (`Motion.Curve`).
///
/// The curves live in the shared catalogue (`Motion.fold` …).
public enum FoldMotion {
    /// The curves are the shared catalogue's (`MotionCatalog+Editor.swift`).
    public static let fold = Motion.fold
    public static let unfold = Motion.unfold
    public static let foldMethods = Motion.foldMethods
    public static let unfoldMethods = Motion.unfoldMethods

    /// The whole change, from its first moving frame to its last (the
    /// motion, then the braces' flash), as measured (council round 13, fix
    /// round 2): fold ≈ 420 ms, unfold ≈ 313 ms, Fold Methods ≈ 528 ms.
    /// Unfold Methods was not measured: its motion plus unfold's flash.
    public static func measuredTotal(_ k: Kind) -> Double {
        switch k {
        case .fold: Motion.foldMeasuredTotal
        case .unfold: Motion.unfoldMeasuredTotal
        case .foldMethods: Motion.foldMethodsMeasuredTotal
        case .unfoldMethods: unfoldMethods.duration + (Motion.unfoldMeasuredTotal - unfold.duration)
        }
    }

    /// The braces' flash after the motion: what the measured total leaves
    /// after the motion (fold ≈ 54 ms, unfold ≈ 13 ms, Fold Methods
    /// ≈ 44 ms), never shorter than one frame. Ycode's first cut held it
    /// 300 ms, so its totals were 688, 608 and 783 ms.
    public static func flashDuration(_ k: Kind) -> Double { Motion.foldFlash(curve: curve(k), measuredTotal: measuredTotal(k)) }

    /// From the first moving frame to the last, as Ycode draws it.
    public static func total(_ k: Kind) -> Double { curve(k).duration + flashDuration(k) }
    /// The flash's fill (the find highlight's yellow) at full strength.
    public static let braceFlashFill: UInt32 = 0xFFD60A
    public static let braceFlashOpacity = 0.55

    public enum Kind: Sendable { case fold, unfold, foldMethods, unfoldMethods }

    public static func curve(_ k: Kind) -> Motion.Curve {
        switch k {
        case .fold: fold
        case .unfold: unfold
        case .foldMethods: foldMethods
        case .unfoldMethods: unfoldMethods
        }
    }

    /// One moving block: the lines a fold hides (or an unfold shows),
    /// `height` points tall, starting `top` points down the text.
    public struct Block: Equatable, Sendable {
        public var top: Double
        public var height: Double
        public init(top: Double, height: Double) {
            self.top = top
            self.height = height
        }
    }

    /// How far the folded body is open at progress `p` (1: fully shown):
    /// a fold closes it, an unfold opens it.
    public static func openFraction(_ p: Double, folding: Bool) -> Double {
        let q = min(1, max(0, p))
        return folding ? 1 - q : q
    }

    /// How far a point `y` of the text before the change moves at progress
    /// `p` (negative: up). Every block above `y` closes (or opens) by its
    /// share; `blocks` hold their full heights and tops in the **open**
    /// layout.
    public static func offset(of y: Double, blocks: [Block], progress p: Double, folding: Bool) -> Double {
        let open = openFraction(p, folding: folding)
        var d = 0.0
        for b in blocks where b.top < y {
            let covered = min(b.height, y - b.top)
            d -= covered * (1 - open)
        }
        return d
    }

    /// Whether the braces are flashing `elapsed` seconds after the press,
    /// and how strongly (0–1).
    public static func flash(_ k: Kind, elapsed: Double) -> Double {
        let c = curve(k)
        let t = elapsed - c.total
        let length = flashDuration(k)
        guard t >= 0, t < length else { return 0 }
        return 1 - t / length
    }
}
