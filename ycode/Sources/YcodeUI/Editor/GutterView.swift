import AppKit
import YcodeBuild
import YcodeIDECore

/// The editor's left gutter: the source-control change column at its far
/// left (`reference-ui-5.md` §6.3), line numbers, breakpoints, issue marks,
/// the current-instruction marker, and a code-folding ribbon on its right
/// edge. See `specs/ide/source-editor.md` §Gutter.
@MainActor
public final class GutterView: NSRulerView, NSViewToolTipOwner {
    public struct Marks {
        public var breakpoints: [Int: Bool] = [:]   // line → enabled
        public var breakpointsActive = true
        /// Breakpoints with a condition, ignore count or actions.
        public var customized: Set<Int> = []
        public var issues: [Int: Diagnostic.Severity] = [:]
        public var currentLine: Int?
        /// Test lines: nil = not run yet.
        public var tests: [Int: TestStatusMark] = [:]
        /// Issue lines with a fix-it (offered from the line's annotation;
        /// the gutter draws no issue glyph, reference-ui-6.md §4.3.2).
        public var fixable: Set<Int> = []
        /// Issues from before the last edit: drawn grey (reference-ui-4.md §4).
        public var issuesStale = false
        /// Code Review change bars by line (reference-ui-4.md §15).
        public var changes: [Int: LineDiff.Row.Kind] = [:]
        /// Editor ▸ Code Coverage: execution count per executable line.
        public var coverage: [Int: Int] = [:]
    }

    public enum TestStatusMark: Equatable { case notRun, passed, failed }

    public var marks = Marks() { didSet { needsDisplay = true } }
    public var showsLineNumbers = true { didSet { needsDisplay = true } }
    /// The insertion point's line: its number is drawn brighter.
    public var caretLine: Int? { didSet { if oldValue != caretLine { needsDisplay = true } } }
    /// Whether the pane has focus: a split's other pane draws a fainter
    /// current-line band (`editor-area.md` F.3).
    public var bandFocused = true { didSet { if oldValue != bandFocused { needsDisplay = true } } }
    public var lineIndex = LineIndex("") { didSet { needsDisplay = true } }
    public var onClick: ((Int) -> Void)?
    public var onMove: ((Int, Int) -> Void)?
    public var onRemove: ((Int) -> Void)?
    /// Double-click or ⌘-click on a breakpoint: edit it.
    public var onEdit: ((Int) -> Void)?
    /// A click on a test diamond (runs that test or class).
    public var onRunTest: ((Int) -> Void)?
    /// A click in the folding ribbon on a line.
    public var onRibbonClick: ((Int) -> Void)?
    /// A click on a fix-it lightbulb (applies the line's fix-it).
    public var onFixIt: ((Int) -> Void)?
    /// Fold starts: line → folded?
    public var foldStarts: [Int: Bool] = [:] { didSet { needsDisplay = true } }
    /// The ribbon's hovered region: its capsule (`editor-depth-observed.md` §2).
    public var ribbonHover: ClosedRange<Int>? { didSet { if oldValue != ribbonHover { needsDisplay = true } } }
    /// The regions the ribbon's strip shows, by nesting level.
    public var ribbonRegions: [FoldRegion] = [] { didSet { if oldValue != ribbonRegions { needsDisplay = true } } }
    /// The pointer moved over the ribbon (the line under it, nil: left it).
    public var onRibbonHover: ((Int?) -> Void)?
    /// Lines with a MARK separator: the rule starts in the gutter at the
    /// line-number column (P-055).
    public var markLines: Set<Int> = [] { didSet { if oldValue != markLines { needsDisplay = true } } }

    static let ribbonWidth: CGFloat = 12
    /// The change column (§6.3.1): 11 pt at the gutter's left edge, inside
    /// the room left of the numbers.
    public static let changeColumnWidth: CGFloat = 11
    /// The code column at the editor's edge + 51, the numbers ending at
    /// + 38 (`editor-area.md` §C.1, §C.2).
    static let baseThickness = CGFloat(EditorMetrics.codeColumn)

    /// Shown while the file is in a git working copy (§6.3.1).
    public var showsChangeColumn = false {
        didSet {
            guard oldValue != showsChangeColumn else { return }
            ruleThickness = Self.baseThickness + authorsInset
            updateChangeToolTips()
            needsDisplay = true
        }
    }
    /// Editor ▸ Authors: the blame column at the far left
    /// (`source-control.md`, "Ycode implementation").
    public var showsAuthors = false {
        didSet {
            guard oldValue != showsAuthors else { return }
            ruleThickness = Self.baseThickness + authorsInset
            updateChangeToolTips()
            needsDisplay = true
        }
    }
    public static let authorsColumnWidth: CGFloat = 170
    /// Blame blocks of the shown text, sorted by line.
    public var authorBlocks: [GitBlame.Block] = [] { didSet { if oldValue != authorBlocks { needsDisplay = true } } }
    /// A click in the Authors column (the line clicked).
    public var onAuthorsClick: ((Int) -> Void)?
    var authorsInset: CGFloat { showsAuthors ? Self.authorsColumnWidth : 0 }
    /// The change regions against the index and HEAD (§6.3.2).
    public var changeRegions: [SourceChangeRegion] = [] {
        didSet {
            guard oldValue != changeRegions else { return }
            updateChangeToolTips()
            needsDisplay = true
        }
    }
    /// A click on a change bar (the line clicked).
    public var onChangeClick: ((Int) -> Void)?
    /// Everything right of the change column starts here.
    var leftInset: CGFloat { authorsInset + (showsChangeColumn ? Self.changeColumnWidth : 0) }
    /// Settings ▸ Text Editing ▸ Code folding ribbon.
    public var showsRibbon = true { didSet { needsDisplay = true } }
    /// Editor ▸ Code Coverage: draw the coverage ribbon.
    public var showsCoverage = false { didSet { needsDisplay = true } }
    static let coverageWidth: CGFloat = 4
    private var textView: NSTextView? { clientView as? NSTextView }

    public init(textView: NSTextView, scrollView: NSScrollView) {
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = Self.baseThickness
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    public override var isFlipped: Bool { true }

    /// (line, y-range in gutter coordinates) for each laid-out line in view.
    func visibleLines() -> [(line: Int, rect: NSRect)] {
        guard let tv = textView, let tlm = tv.textLayoutManager, let tcm = tlm.textContentManager else { return [] }
        var out: [(Int, NSRect)] = []
        let visible = tv.visibleRect
        let origin = tv.textContainerOrigin
        tlm.enumerateTextLayoutFragments(from: tlm.documentRange.location, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            if frame.minY > visible.maxY { return false }
            if frame.maxY >= visible.minY {
                let offset = tcm.offset(from: tcm.documentRange.location, to: fragment.rangeInElement.location)
                let first = fragment.textLineFragments.first?.typographicBounds.height ?? frame.height
                let r = NSRect(x: 0, y: frame.minY + origin.y, width: 0, height: first)
                let inGutter = self.convert(r, from: tv)
                out.append((self.lineIndex.line(at: offset), inGutter))
                // The empty line after a final line break: TextKit lays it
                // out at the end of the last paragraph's fragment (row 178).
                if let extra = SourceTextView.extraLine(of: fragment) {
                    let e = NSRect(x: 0, y: frame.minY + extra.typographicBounds.minY + origin.y, width: 0, height: extra.typographicBounds.height)
                    out.append((self.lineIndex.lineCount, self.convert(e, from: tv)))
                }
            }
            return true
        }
        return out
    }

    /// The text's scroll position when the numbers were last drawn (P-003:
    /// the numbers must follow the text when the find bar opens).
    private(set) var drawnScrollTop: CGFloat?

    public override func drawHashMarksAndLabels(in rect: NSRect) {
        drawnScrollTop = scrollView?.contentView.bounds.minY
        Theme.backgroundColor.setFill()
        bounds.fill()
        let numberWidth = ruleThickness - Self.ribbonWidth
        // The gutter has no background or column of its own (§C.2); the
        // folding ribbon draws only its marks.

        let font = Theme.gutterFont
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.lineNumberColor]
        let inset = leftInset
        let rows = visibleLines()
        // The current-line band starts 14 after the editor's edge, under the
        // numbers, and continues in the text view (§C.2).
        if let l = caretLine, let r = rows.first(where: { $0.line == l })?.rect {
            Theme.currentLineBandColor(focused: bandFocused).setFill()
            let x = authorsInset + CGFloat(EditorMetrics.currentLineBandStart)
            let band = NSRect(x: x, y: r.minY, width: bounds.width - x, height: Theme.lineHeight)
            let radius = CGFloat(EditorMetrics.currentLineBandRadius)
            let p = NSBezierPath(roundedRect: band.insetBy(dx: 0, dy: 0), xRadius: radius, yRadius: radius)
            p.append(NSBezierPath(rect: NSRect(x: band.midX, y: band.minY, width: band.width / 2, height: band.height)))
            p.windingRule = .nonZero
            p.fill()
        }
        drawIssueTints(rows)
        if showsAuthors { drawAuthors(rows) }
        if showsChangeColumn { drawChangeBars(rows) }
        drawMarkRules(rows)
        if showsRibbon { drawRibbon(rows) }
        for (line, r) in rows {
            let row = NSRect(x: 2 + inset, y: r.minY, width: numberWidth - 3 - inset, height: max(r.height, 14))
            if let enabled = marks.breakpoints[line] {
                drawBreakpoint(in: row, enabled: enabled && marks.breakpointsActive, customized: marks.customized.contains(line))
            }
            if line == marks.currentLine {
                Theme.currentLineColor.withAlphaComponent(0.9).setFill()
                NSBezierPath(rect: NSRect(x: inset, y: row.minY, width: 3, height: row.height)).fill()
            }
            // A test line shows its diamond in place of the number
            // (reference-ui-6.md §4.3.1, E6).
            if let t = marks.tests[line] {
                drawTestDiamond(t, at: NSPoint(x: testDiamondCenterX(numberWidth: numberWidth), y: row.midY))
            } else if showsLineNumbers {
                let isBP = marks.breakpoints[line] != nil
                var a = attrs
                if isBP { a[.foregroundColor] = NSColor.white } else if line == caretLine { a[.foregroundColor] = Theme.textColor }
                let s = NSAttributedString(string: "\(line)", attributes: a)
                // Right-aligned at + 38, on the code line's baseline.
                s.draw(at: NSPoint(x: lineNumberEnd - s.size().width, y: r.minY + baselineOffset - font.ascender))
            }
            if let k = marks.changes[line] {
                (k == .added ? NSColor.systemGreen : (k == .removed ? NSColor.systemRed : NSColor.systemBlue)).setFill()
                NSRect(x: bounds.width - 3, y: k == .removed ? row.minY - 1 : row.minY, width: 3, height: k == .removed ? 3 : row.height).fill()
            }
            if showsCoverage, let count = marks.coverage[line] { drawCoverage(count, in: row) }
            // Issues have no gutter glyph: the line tint, underline and
            // annotation in the text show them (§4.3.2).
        }
    }

    /// The coverage ribbon (Ycode's look; the reference's was not
    /// observed): a strip left of the change bars, red where the line never
    /// ran, a faint grey where it did.
    private func drawCoverage(_ count: Int, in row: NSRect) {
        (count == 0 ? NSColor.systemRed.withAlphaComponent(0.6) : NSColor.secondaryLabelColor.withAlphaComponent(0.25)).setFill()
        NSRect(x: bounds.width - 4 - Self.coverageWidth, y: row.minY, width: Self.coverageWidth, height: row.height).fill()
    }

    /// The text the ribbon stands for on a line: its execution count
    /// ("0" for a line that never ran), nil for a line without coverage.
    public func coverageText(line: Int) -> String? {
        guard showsCoverage, let c = marks.coverage[line] else { return nil }
        return "\(c)"
    }

    /// The breakpoint shape: a tag pointing right, filled when enabled and
    /// pale when disabled or when breakpoints are deactivated.
    private func drawBreakpoint(in row: NSRect, enabled: Bool, customized: Bool = false) {
        let r = row.insetBy(dx: 0, dy: 1)
        let p = NSBezierPath()
        p.move(to: NSPoint(x: r.minX, y: r.minY))
        p.line(to: NSPoint(x: r.maxX - 6, y: r.minY))
        p.line(to: NSPoint(x: r.maxX, y: r.midY))
        p.line(to: NSPoint(x: r.maxX - 6, y: r.maxY))
        p.line(to: NSPoint(x: r.minX, y: r.maxY))
        p.close()
        let base = customized ? (Theme.breakpointColor.blended(withFraction: 0.35, of: .black) ?? Theme.breakpointColor) : Theme.breakpointColor
        base.withAlphaComponent(enabled ? 1 : 0.35).setFill()
        p.fill()
    }

    /// P-072: an issue line's tint starts at the number column, after the
    /// change column (the text view draws the rest).
    private func drawIssueTints(_ rows: [(line: Int, rect: NSRect)]) {
        guard !marks.issues.isEmpty, let tv = clientView as? SourceTextView, tv.showsIssues, !tv.displayState.minimizedIssues else { return }
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let x = authorsInset + CGFloat(EditorAnnotationLook.tintStart)
        for (line, r) in rows {
            guard let s = marks.issues[line] else { continue }
            InlineIssueLayout.tint(s, stale: marks.issuesStale, dark: dark).setFill()
            NSRect(x: x, y: r.minY, width: bounds.width - x, height: Theme.lineHeight).fill()
        }
    }

    /// P-055: a MARK line's rule, from the line-number column to the
    /// gutter's edge (the text view draws the rest).
    private func drawMarkRules(_ rows: [(line: Int, rect: NSRect)]) {
        guard !markLines.isEmpty else { return }
        NSColor.separatorColor.setFill()
        let x = authorsInset + CGFloat(EditorAnnotationLook.markRuleStart)
        for (line, r) in rows where markLines.contains(line) {
            NSRect(x: x, y: r.minY, width: bounds.width - x, height: 1).fill()
        }
    }

    /// The ribbon (`editor-depth-observed.md` §2): a 6-point strip, each
    /// line in its innermost region's level grey; the hovered region's
    /// lines a capsule about 11 wide, #222222 with lighter sides and ends.
    private func drawRibbon(_ rows: [(line: Int, rect: NSRect)]) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let centre = CGFloat(EditorFolding.ribbonCentre(codeColumn: Double(ruleThickness)))
        let strip = CGFloat(EditorFolding.ribbonStripWidth)
        for (line, r) in rows {
            guard let region = FoldRegions.innermost(ribbonRegions, containing: line) else { continue }
            NSColor(editorHex: EditorFolding.ribbonLevel(depth: region.depth, dark: dark)).setFill()
            NSRect(x: centre - strip / 2, y: r.minY, width: strip, height: max(r.height, Theme.lineHeight)).fill()
        }
        guard let h = ribbonHover else { return }
        let inside = rows.filter { h.contains($0.line) }
        guard let a = inside.first, let b = inside.last else { return }
        let w = CGFloat(EditorFolding.ribbonHoverWidth)
        let box = NSRect(x: centre - w / 2, y: a.rect.minY, width: w, height: b.rect.minY + max(b.rect.height, Theme.lineHeight) - a.rect.minY)
        let look = EditorFolding.ribbonHover(dark: dark)
        let radius = w / 2
        let capsule = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
        NSColor(editorHex: look.fill).setFill()
        capsule.fill()
        NSColor(editorHex: look.sides).setStroke()
        capsule.lineWidth = 1
        capsule.stroke()
        // The ends, lighter: the top and bottom caps.
        NSGraphicsContext.saveGraphicsState()
        let caps = NSBezierPath(rect: NSRect(x: box.minX - 1, y: box.minY - 1, width: box.width + 2, height: radius + 1))
        caps.append(NSBezierPath(rect: NSRect(x: box.minX - 1, y: box.maxY - radius, width: box.width + 2, height: radius + 1)))
        caps.addClip()
        NSColor(editorHex: look.ends).setStroke()
        capsule.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The ribbon's hover area, added when the gutter joins a window
    /// (AppKit calls `updateTrackingAreas` only for views that have one).
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installRibbonTracking()
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        installRibbonTracking()
    }

    func installRibbonTracking() {
        for t in trackingAreas where t.owner === self && t.userInfo?["ribbon"] != nil { removeTrackingArea(t) }
        guard window != nil else { return }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: ["ribbon": true]))
    }

    public override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        let p = convert(event.locationInWindow, from: nil)
        onRibbonHover?(showsRibbon && isInRibbonColumn(x: p.x) ? line(atGutterY: p.y) : nil)
    }

    public override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let p = convert(event.locationInWindow, from: nil)
        onRibbonHover?(showsRibbon && isInRibbonColumn(x: p.x) ? line(atGutterY: p.y) : nil)
    }

    public override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onRibbonHover?(nil)
    }

    /// The diamond's centre: where the line number's digits sit.
    func testDiamondCenterX(numberWidth: CGFloat) -> CGFloat { lineNumberEnd - 7 }

    /// Where the line numbers end (right-aligned): 12 before the code
    /// column, after the Authors column when it shows.
    public var lineNumberEnd: CGFloat { authorsInset + CGFloat(EditorMetrics.lineNumberEnd) }

    /// The code baseline below a line's top: the line pitch less the
    /// font's descent (TextKit puts the extra pitch above the glyphs).
    public var baselineOffset: CGFloat { (Theme.lineHeight + Theme.font.descender).rounded() }

    /// A click at `x` (gutter coordinates) hits a test line's diamond: the
    /// number's area, right of the change column.
    public func isOnTestDiamond(x: CGFloat) -> Bool {
        let c = testDiamondCenterX(numberWidth: ruleThickness - Self.ribbonWidth)
        return x >= leftInset && abs(x - c) <= 12
    }

    /// What a line shows in the number column: its test diamond, its
    /// number, or nothing (tests).
    public func numberColumnContent(line: Int) -> String {
        if let t = marks.tests[line] { return "diamond:\(t)" }
        return showsLineNumbers ? "\(line)" : ""
    }

    /// A test diamond in place of the line number: outlined when not run,
    /// green when passed, red when failed.
    private func drawTestDiamond(_ t: TestStatusMark, at c: NSPoint) {
        let r: CGFloat = 4.5
        let p = NSBezierPath()
        p.move(to: NSPoint(x: c.x, y: c.y - r))
        p.line(to: NSPoint(x: c.x + r, y: c.y))
        p.line(to: NSPoint(x: c.x, y: c.y + r))
        p.line(to: NSPoint(x: c.x - r, y: c.y))
        p.close()
        switch t {
        case .notRun:
            NSColor.secondaryLabelColor.setStroke()
            p.stroke()
        case .passed:
            NSColor.systemGreen.setFill()
            p.fill()
        case .failed:
            NSColor.systemRed.setFill()
            p.fill()
        }
    }

    func line(atGutterY y: CGFloat) -> Int? {
        let lines = visibleLines()
        if let hit = lines.first(where: { y >= $0.rect.minY && y < $0.rect.minY + max($0.rect.height, 14) }) { return hit.line }
        // Below the last line: none.
        return nil
    }

    /// A gutter x (its own coordinates) in the ribbon's column: the 12
    /// points before the code (`EditorMetrics.codeColumn`).
    public func isInRibbonColumn(x: CGFloat) -> Bool { x >= ruleThickness - Self.ribbonWidth && x <= ruleThickness }

    /// The insertion point at the start of a 1-based line, in the editor's
    /// text view, which takes the keyboard.
    public func placeCaret(atLine line: Int) {
        guard let tv = clientView as? NSTextView else { return }
        let starts = lineIndex.starts
        let length = (tv.string as NSString).length
        let o = min(length, starts.indices.contains(line - 1) ? starts[line - 1] : length)
        tv.window?.makeFirstResponder(tv)
        tv.setSelectedRange(NSRange(location: o, length: 0))
    }

    public override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        guard let line = line(atGutterY: start.y) else { return }
        if showsAuthors, start.x < authorsInset {
            onAuthorsClick?(line)
            return
        }
        if showsChangeColumn, start.x < leftInset {
            if changeRegion(atLine: line) != nil { onChangeClick?(line) }
            return
        }
        // The ribbon's column between the numbers and the code is there
        // whether or not the ribbon draws: shown, a click folds; hidden, it
        // places the insertion point at the line's start and never sets a
        // breakpoint (P-059, as the reference).
        if isInRibbonColumn(x: start.x) {
            if showsRibbon { onRibbonClick?(line) } else { placeCaret(atLine: line) }
            return
        }
        if marks.tests[line] != nil, isOnTestDiamond(x: start.x) {
            onRunTest?(line)
            return
        }
        let hadBreakpoint = marks.breakpoints[line] != nil
        if hadBreakpoint && (event.clickCount >= 2 || event.modifierFlags.contains(.command)) {
            onEdit?(line)
            return
        }
        var dragged = false
        var outside = false
        var target = line
        // Track until mouse up: drag along the gutter moves, drag out deletes.
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let p = convert(e.locationInWindow, from: nil)
            if e.type == .leftMouseUp { break }
            dragged = dragged || hypot(p.x - start.x, p.y - start.y) > 3
            outside = !bounds.insetBy(dx: -20, dy: -20).contains(p) || p.x > bounds.maxX + 10
            if let l = self.line(atGutterY: p.y) { target = l }
        }
        if hadBreakpoint && dragged && outside { onRemove?(line) }
        else if hadBreakpoint && dragged && target != line { onMove?(line, target) }
        else if !dragged { onClick?(line) }
    }
}

// MARK: Change column (reference-ui-5.md §6.3)

extension GutterView {
    /// The region whose bar is on `line` (a deletion's bar sits at the top
    /// of the line it precedes).
    public func changeRegion(atLine line: Int) -> SourceChangeRegion? {
        changeRegions.first { $0.contains(line: line) }
    }

    /// The bar rectangles, in gutter coordinates, for the given rows.
    func changeBarRects(_ rows: [(line: Int, rect: NSRect)]) -> [(SourceChangeRegion, NSRect)] {
        var out: [(SourceChangeRegion, NSRect)] = []
        let x: CGFloat = authorsInset + CGFloat(EditorAnnotationLook.changeBarX), w = CGFloat(EditorAnnotationLook.changeBarWidth)
        for region in changeRegions {
            let covered = rows.filter { region.contains(line: $0.line) }
            if region.kind == .deleted {
                // A short mark between the lines: at the top of the line it
                // precedes, or under the last line for a deletion at the end.
                if let r = rows.first(where: { $0.line == region.firstLine }) {
                    out.append((region, NSRect(x: x - 1, y: r.rect.minY - 2, width: w + 2, height: 4)))
                } else if let last = rows.last, region.firstLine == last.line + 1 {
                    out.append((region, NSRect(x: x - 1, y: last.rect.minY + max(last.rect.height, 14) - 2, width: w + 2, height: 4)))
                }
                continue
            }
            guard let top = covered.first, let bottom = covered.last else { continue }
            let maxY = bottom.rect.minY + max(bottom.rect.height, 14)
            out.append((region, NSRect(x: x, y: top.rect.minY, width: w, height: maxY - top.rect.minY)))
        }
        return out
    }

    /// P-072: an outline in #0091FF over a #1B558A fill (dark), 4 wide at
    /// x 3–7; a staged change in grey.
    func drawChangeBars(_ rows: [(line: Int, rect: NSRect)]) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let radius = CGFloat(EditorAnnotationLook.changeBarCorner)
        for (region, rect) in changeBarRects(rows) {
            let look = EditorAnnotationLook.changeBar(staged: region.staged, dark: dark)
            NSColor(editorHex: look.fill).setFill()
            let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            path.fill()
            NSColor(editorHex: look.outline).setStroke()
            let outline = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
            outline.lineWidth = 1
            outline.stroke()
        }
    }

    /// The change column's tooltip at a point: the kind of the bar there.
    public func changeToolTip(atGutterY y: CGFloat) -> String? {
        guard showsChangeColumn else { return nil }
        if let hit = changeBarRects(visibleLines()).first(where: { y >= $0.1.minY - 1 && y <= $0.1.maxY + 1 }) { return hit.0.toolTip }
        return line(atGutterY: y).flatMap(changeRegion(atLine:))?.toolTip
    }

    func updateChangeToolTips() {
        removeAllToolTips()
        if showsAuthors { addToolTip(NSRect(x: 0, y: -100_000, width: Self.authorsColumnWidth, height: 200_000), owner: self, userData: nil) }
        guard showsChangeColumn else { return }
        addToolTip(NSRect(x: authorsInset, y: -100_000, width: Self.changeColumnWidth, height: 200_000), owner: self, userData: nil)
    }

    public func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        if showsAuthors, point.x < authorsInset { return line(atGutterY: point.y).flatMap(authorsToolTip(line:)) ?? "" }
        return changeToolTip(atGutterY: point.y) ?? ""
    }

    /// One accessibility element per bar, described as in §6.3.3.
    public var changeBarDescriptions: [String] { changeRegions.map(\.accessibilityDescription) }

    public override func accessibilityChildren() -> [Any]? {
        var children = super.accessibilityChildren() ?? []
        guard showsChangeColumn else { return children }
        let rows = visibleLines()
        for (region, rect) in changeBarRects(rows) {
            let e = NSAccessibilityElement()
            e.setAccessibilityRole(.image)
            e.setAccessibilityLabel(region.accessibilityDescription)
            e.setAccessibilityHelp(region.toolTip)
            e.setAccessibilityParent(self)
            e.setAccessibilityFrameInParentSpace(rect)
            children.append(e)
        }
        return children
    }
}

// MARK: Authors column (Editor ▸ Authors)

extension GutterView {
    /// The blame block holding `line` (binary search; blocks are sorted).
    public func authorBlock(atLine line: Int) -> GitBlame.Block? { authorBlockIndex(atLine: line).map { authorBlocks[$0] } }

    func authorBlockIndex(atLine line: Int) -> Int? {
        var lo = 0, hi = authorBlocks.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2, b = authorBlocks[mid]
            if line < b.firstLine { hi = mid - 1 } else if line >= b.firstLine + b.lineCount { lo = mid + 1 } else { return mid }
        }
        return nil
    }

    /// The annotation the column shows on `line`: at the first line of a
    /// block only (nil elsewhere, or when the column is off).
    public func authorsText(line: Int) -> String? {
        guard showsAuthors, let b = authorBlock(atLine: line), b.firstLine == line else { return nil }
        return GitBlame.annotation(b.commit)
    }

    /// The hover text for a line's commit.
    public func authorsToolTip(line: Int) -> String? {
        guard showsAuthors, let b = authorBlock(atLine: line) else { return nil }
        return GitBlame.details(b.commit)
    }

    func drawAuthors(_ rows: [(line: Int, rect: NSRect)]) {
        let w = Self.authorsColumnWidth
        NSColor.quaternaryLabelColor.withAlphaComponent(0.05).setFill()
        NSRect(x: 0, y: bounds.minY, width: w, height: bounds.height).fill()
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        var shownBlock: Int?
        for (line, r) in rows {
            guard let bi = authorBlockIndex(atLine: line) else { continue }
            let b = authorBlocks[bi]
            let row = NSRect(x: 0, y: r.minY, width: w, height: max(r.height, 14))
            // Every other commit's block is shaded, so neighbours stand apart.
            if bi % 2 == 1 {
                NSColor.quaternaryLabelColor.withAlphaComponent(0.10).setFill()
                row.fill()
            }
            // The annotation at the block's first visible row.
            guard shownBlock != b.firstLine else { continue }
            shownBlock = b.firstLine
            if line == b.firstLine {
                NSColor.separatorColor.setFill()
                NSRect(x: 0, y: row.minY, width: w, height: 0.5).fill()
            }
            let color: NSColor = b.commit.isUncommitted ? .tertiaryLabelColor : .secondaryLabelColor
            let text = NSAttributedString(string: GitBlame.annotation(b.commit),
                                          attributes: [.font: Theme.gutterFont, .foregroundColor: color, .paragraphStyle: para])
            let h = text.size().height
            text.draw(with: NSRect(x: 6, y: row.minY + (row.height - h) / 2, width: w - 12, height: h),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        NSColor.separatorColor.setFill()
        NSRect(x: w - 1, y: bounds.minY, width: 1, height: bounds.height).fill()
    }
}
