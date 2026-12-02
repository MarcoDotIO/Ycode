import Foundation
import Observation
import SwiftUI
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell
import YcodeSyntax
#if os(Linux)
import OVPlatform
#else
import AppKit
#endif

/// One editor's view state (`docs/PARITY.md` §5.9 items 2–3): scrolling,
/// metrics, the caret's blink, keys and pointer. It lives as long as its
/// document, so a file shown again comes back where it was left.
///
/// Not observable: on OpenViews the editor's `Canvas` reads this state when
/// it draws, and a change asks the window to draw again from its last layout
/// (`invalidate()`), so typing, the caret's blink and scrolling do not lay out
/// the whole window. On Apple's SwiftUI (the shell's demonstration build) a
/// counter the view observes stands in.
@MainActor
final class SourceEditorController {
    /// Bumped by `invalidate()` where the toolkit has no redraw-only path.
    @Observable final class Redraw { var tick = 0 }
    let redraw = Redraw()

    let document: EditorDocument
    var buffer: EditorBuffer { document.buffer }

    // Scrolling.
    #if !os(Linux)
    var position = ScrollPosition(x: 0, y: 0)
    #endif
    /// The last scroll (the indicator shows for a second after it).
    var lastScroll: TimeInterval = -10
    private let indicatorTimer = NSObject()
    /// The viewport's origin in the content.
    var top: CGFloat = 0
    var left: CGFloat = 0
    var viewport = CGSize(width: 800, height: 600)
    private(set) var longestLine: CGFloat = 0
    /// The flick at the edges (+Flick.swift, `editor-area.md` H.1).
    var flick = EditorFlick()
    let flickFrames = NSObject()
    /// Each drawn frame's time and offset (drivers measure the flick).
    var frameProbe: ((TimeInterval, CGFloat) -> Void)?

    // The caret.
    var caretOn = true
    private(set) var isFocused = false
    private var lastActivity: TimeInterval = 0
    #if os(Linux)
    var connection: TextSurfaceConnection?
    #endif

    // Metrics.
    let layout: EditorLineLayout
    /// Measures a non-ASCII character in the editor's font.
    final class Measure {
        var character: ((Character) -> CGFloat)?
        /// A documentation comment character in the proportional face
        /// (P-054; SourceEditorView+DocComments.swift).
        var proportional: ((Character) -> CGFloat)?
    }
    let measure = Measure()
    var characterMeasure: ((Character) -> CGFloat)? {
        get { measure.character }
        set { measure.character = newValue }
    }
    /// The editor's origin in the window (the input method's caret rectangle).
    var windowOrigin = CGPoint.zero
    var fontSize: CGFloat = 12
    /// How far documentation comments' proportional text is drawn below
    /// the source font's top so the baselines meet (P-054; nil: measure).
    var docCommentBaselineShift: CGFloat?
    /// The scope guides' blocks (SourceEditorView+Guides.swift, P-065).
    let guideCache = EditorGuideCache()
    private(set) var measured = false
    /// 18 at 13 points, as the macOS editor (`EditorMetrics.lineHeight`).
    var lineHeight: CGFloat = 18
    /// The display's scale (the cell's rounding, `EditorCell`).
    var displayScale: CGFloat = 1
    /// Added to every glyph's own advance so the face draws on the cell.
    private(set) var cellTracking: CGFloat = 0
    /// Wrapped rows (+Wrap.swift).
    let wrap = EditorWrapState()
    /// How far the text's top sits under the line's top, to center it.
    var textDrop: CGFloat = 0
    /// The first line's top below the content top (`EditorMetrics.firstLineInset`).
    static let topInset = CGFloat(EditorMetrics.firstLineInset)
    static let bottomInset: CGFloat = 8

    // Pointer.
    /// The gutter's breakpoint gestures (set by the view; nil: the gutter
    /// selects lines): a click on a line number, and a breakpoint dragged
    /// to another line or out of the gutter (`to` nil). Lines are 1-based.
    var onGutterClick: ((Int) -> Void)?
    var onGutterDrag: ((_ from: Int, _ to: Int?) -> Void)?
    var hasBreakpoint: (Int) -> Bool = { _ in false }
    private var gutterPress: (line: Int, last: CGPoint)?
    /// A double-click on a breakpoint opens its editor (DebugEditors.swift).
    var onGutterDoubleClick: ((Int) -> Void)?
    private var gutterPressCount = 1
    private var lastClick: (time: TimeInterval, point: CGPoint, count: Int)?
    private var dragStart: (range: Range<Int>, lines: Bool)?
    private var isPressed = false
    /// The last click in the completion list (a second click on the row accepts it).
    private var completionClick: (row: Int, time: TimeInterval)?
    /// The press added an insertion point: moving it does not select (P-061).
    private var pressAddedInsertionPoint = false

    // Completion (sourcekit-lsp).
    struct CompletionList {
        var all: [EditorCompletion]
        var shown: [EditorCompletion]
        var selected = 0
        /// Where the word being completed starts.
        var wordStart: Int
    }
    private(set) var completion: CompletionList?
    private var completionTask: Task<Void, Never>?
    /// Asks the language server (set by the view; nil: no completions).
    var requestCompletions: (() async -> [EditorCompletion])?
    static let completionRows = 8

    // Work after typing.
    private var refineTask: Task<Void, Never>?
    private var seenTextRevision = -1
    /// Escape outside the buffer's own use (closes the find bar).
    var onEscape: () -> Bool = { false }
    /// The caret moved or the text changed (Quick Help follows; set by the view).
    var onActivity: (() -> Void)?
    /// A press in the editor (its pane takes focus; EditorPanes.swift).
    var onPointerDown: (() -> Void)?
    /// Bumped when the highlighting is refined (the minimap's colours).
    var highlightGeneration = 0
    /// The minimap's bars by line and what they were made for (+Minimap.swift).
    var minimapCache: (key: [Int], lines: [Int: [[MinimapRows.Bar<SyntaxTokenKind.Role?>]]])?
    /// A click in the gutter on a 1-based line; true when it was handled
    /// (a test's diamond runs the test) instead of selecting the line.
    var onGutterDiamondClick: (Int) -> Bool = { _ in false }

    init(document: EditorDocument) {
        self.document = document
        let measure = measure
        let size = CGFloat(ShellPreferences.fontSize)
        let cell = EditorCell.advance(fontSize: size, scale: 1)
        layout = EditorLineLayout(tabWidth: Preferences.shared.tabWidth, advance: cell) { measure.character?($0) ?? cell }
        layout.proportionalCharacterWidth = { measure.proportional?($0) ?? cell }   // P-054
        fontSize = size
        lineHeight = EditorCell.lineHeight(fontSize: size)
        appliedRevision = ShellPreferences.shared.revision
        wrap.readPreferences()
    }

    /// The controller of `document`, kept with it.
    static func of(_ document: EditorDocument) -> SourceEditorController {
        if let c = document.viewState as? SourceEditorController { return c }
        let c = SourceEditorController(document: document)
        document.viewState = c
        return c
    }

    // MARK: Geometry

    /// The gutter: the code column at the editor's edge + 51, line numbers
    /// right-aligned at + 38 (`EditorMetrics`, as the macOS editor; wider
    /// only for numbers of more than five digits).
    var gutterWidth: CGFloat {
        let digits = String(buffer.lineCount).count
        return max(CGFloat(EditorMetrics.codeColumn), CGFloat(digits) * 6.6 + 18)
    }
    /// Whether a viewport x is in the folding ribbon's column, the 12
    /// points before the code (shown or not).
    func isInRibbonColumn(_ x: CGFloat) -> Bool {
        x < gutterWidth && x >= gutterWidth - CGFloat(WorkspaceChrome.foldingRibbonWidth)
    }
    var numberRight: CGFloat { gutterWidth - CGFloat(EditorMetrics.codeColumn - EditorMetrics.lineNumberEnd) - EditorCell.numberInset }
    var textOrigin: CGFloat { gutterWidth }

    // Lines are counted in visual rows: a wrapped line takes several
    // (+Wrap.swift).
    var contentHeight: CGFloat { textHeight + overscroll }
    /// The text's own height: its rows and the insets.
    var textHeight: CGFloat { CGFloat(visualRowCount) * lineHeight + Self.topInset + Self.bottomInset }
    /// Settings ▸ Editing ▸ Editor overscroll, as the macOS editor: blank
    /// space after the last row once the text is taller than the view, so
    /// that at Medium the last row's bottom rises to the text area's middle
    /// (`editor-area.md` I.3, row 178; the final empty line is a row like
    /// any other).
    var overscroll: CGFloat {
        let h = textHeight
        guard h > viewport.height else { return 0 }
        return max(0, (viewport.height * Preferences.shared.editorOverscroll.fraction).rounded() - Self.bottomInset)
    }
    var contentWidth: CGFloat { wrapColumns != nil ? viewport.width : max(viewport.width, textOrigin + longestLine + 40) }

    func lineTop(_ n: Int) -> CGFloat { Self.topInset + CGFloat(firstRow(of: n)) * lineHeight }

    /// The visible lines.
    func visibleLines(height: CGFloat) -> Range<Int> {
        let rows = visualRowCount
        guard rows > 0 else { return 0..<0 }
        let firstVisible = max(0, Int((top - Self.topInset) / lineHeight))
        let lastVisible = Int((top + height - Self.topInset) / lineHeight)
        let first = line(atRow: min(firstVisible, rows - 1))
        let last = min(buffer.lineCount, line(atRow: min(lastVisible, rows - 1)) + 1)
        return first..<max(first, last)
    }

    /// A viewport point → the text offset under it.
    func offset(at p: CGPoint) -> Int {
        let y = p.y + top - Self.topInset
        if y < 0 { return 0 }
        let row = Int(y / lineHeight)
        if row >= visualRowCount { return buffer.length }
        let n = line(atRow: row)
        return offset(atX: p.x + left - textOrigin, line: n, row: row - firstRow(of: n))
    }

    /// The caret in viewport points.
    var caretRect: CGRect {
        let b = buffer
        let n = b.caretLine
        let p = position(ofOffset: b.caret, line: n)
        return CGRect(x: textOrigin + p.x - left, y: lineTop(n) + CGFloat(p.row) * lineHeight - top, width: 2, height: lineHeight)
    }

    /// The preferences the metrics were made for.
    private var appliedRevision = -1

    /// New settings (font size, tab width): measure again (called while
    /// drawing, before the metrics are used).
    func applyPreferences(revision: Int) {
        guard revision != appliedRevision else { return }
        appliedRevision = revision
        fontSize = CGFloat(ShellPreferences.fontSize)
        lineHeight = EditorCell.lineHeight(fontSize: fontSize)
        layout.tabWidth = Preferences.shared.tabWidth
        wrap.readPreferences()
        measured = false
    }

    /// The display's scale changed: the cell is measured again (F.2).
    func setDisplayScale(_ scale: CGFloat) {
        guard scale > 0, scale != displayScale else { return }
        displayScale = scale
        measured = false
    }

    /// The width of a piece of text in the editor's font (Linux: through
    /// the drawing context the canvas last had).
    func prepareMetrics(measure: (String) -> CGSize) {
        guard !measured else { return }
        measured = true
        #if !os(Linux)
        characterMeasure = { [fontSize] ch in
            (String(ch) as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)]).width
        }
        self.measure.proportional = { [fontSize] ch in
            (String(ch) as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: fontSize)]).width
        }
        #endif
        docCommentBaselineShift = nil
        // The face's own advance, then the cell it is drawn on: the macOS
        // editor's (`EditorCell`), the difference spread as tracking.
        let ten = measure("0000000000")
        let cell = EditorCell.advance(fontSize: fontSize, scale: displayScale)
        cellTracking = ten.width > 0 ? cell - ten.width / 10 : 0
        layout.reset(advance: cell)
        textDrop = EditorCell.textDrop(lineHeight: lineHeight, textHeight: ten.height)
        recomputeLongestLine()
    }

    private func recomputeLongestLine() {
        let w = layout.maxLineWidth(in: buffer)
        if w != longestLine { longestLine = w }
    }

    // MARK: Scrolling

    /// Draws the editor again.
    func invalidate() {
        #if os(Linux)
        connection?.setNeedsDisplay()
        #else
        redraw.tick &+= 1
        #endif
    }

    var now: TimeInterval {
        #if os(Linux)
        connection?.now ?? ProcessInfo.processInfo.systemUptime
        #else
        ProcessInfo.processInfo.systemUptime
        #endif
    }

    /// The viewport's size, from the drawing.
    func viewportChanged(_ size: CGSize) {
        guard size != viewport, size.width > 0, size.height > 0 else { return }
        viewport = size
        // A narrower or wider pane re-wraps under the same top line (I.4),
        // then the offset is kept inside the content.
        wrapRows()
        scroll(x: left, y: top)
    }

    /// The scroll view moved (Apple's SwiftUI).
    func scrolled(to r: CGRect) {
        let before = (top, left, viewport)
        if r.minY != top { top = max(0, r.minY) }
        if r.minX != left { left = max(0, r.minX) }
        if r.size != viewport, r.width > 0, r.height > 0 { viewport = r.size }
        if before != (top, left, viewport) { invalidate() }
    }

    func scroll(x: CGFloat, y: CGFloat) {
        let mx = max(0, contentWidth - viewport.width), my = max(0, contentHeight - viewport.height)
        let nx = min(max(x, 0), mx), ny = min(max(y, 0), my)
        if nx == left, ny == top { return }
        left = nx
        top = ny
        lastScroll = now
        #if os(Linux)
        // The indicator goes a second after the last step.
        connection?.setTimer(indicatorTimer, after: 1.05) { [weak self] in self?.invalidate() }
        #else
        position.scrollTo(x: nx, y: ny)
        #endif
        invalidate()
    }

    /// Scrolls just enough to show the caret.
    func revealCaret() {
        guard measured else { return }
        let n = buffer.caretLine
        var y = top, x = left
        let p = position(ofOffset: buffer.caret, line: n)
        let lt = lineTop(n) + CGFloat(p.row) * lineHeight
        if lt < top { y = lt - Self.topInset }
        if lt + lineHeight > top + viewport.height { y = lt + lineHeight + Self.bottomInset - viewport.height }
        let cx = textOrigin + p.x
        let margin = layout.advance * 4
        if cx - margin < left + gutterWidth { x = max(0, cx - gutterWidth - margin) }
        if cx + margin > left + viewport.width { x = cx + margin - viewport.width }
        scroll(x: x, y: y)
    }

    /// Scrolls the caret's line to the middle (a jump from elsewhere).
    func centerCaret() {
        guard measured else { return }
        let n = buffer.caretLine
        let p = position(ofOffset: buffer.caret, line: n)
        let cx = textOrigin + p.x
        let x = cx + 40 > viewport.width ? cx + 40 - viewport.width : 0
        scroll(x: x, y: lineTop(n) + CGFloat(p.row) * lineHeight - (viewport.height - lineHeight) / 2)
    }

    // MARK: After a change

    /// Anything the user did: the caret shows, and shows up.
    func noteActivity(reveal: Bool = true) {
        foldsCaretMoved()   // over or into a fold (+Folding.swift)
        onActivity?()
        restartBlink()
        if reveal { revealCaret() }
        invalidate()
        let rev = buffer.textRevision
        if rev != seenTextRevision {
            seenTextRevision = rev
            textDidChange()
        }
    }

    private func textDidChange() {
        // The caret's line may be the longest now; a full pass waits for a pause.
        let w = layout.width(ofLine: buffer.caretLine, in: buffer)
        if w > longestLine { longestLine = w }
        scheduleRefine()
    }

    /// Swift's parser pass follows at once while it is quick, else after
    /// typing pauses (`specs/ide/source-editor.md`, Highlighting).
    func scheduleRefine(after delay: Double = 0.3) {
        refineTask?.cancel()
        let doc = buffer.document
        if doc.hasParsed, doc.lastRefineDuration < 0.008, doc.needsRefinement, buffer.refineHighlighting() {
            highlightGeneration &+= 1
            invalidate()
        }
        refineTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
            guard !Task.isCancelled, let self else { return }
            if self.buffer.refineHighlighting() { self.highlightGeneration &+= 1; self.invalidate() }
            self.recomputeLongestLine()
        }
    }

    // MARK: The caret's blink

    private func restartBlink() {
        caretOn = true
        #if os(Linux)
        guard let connection else { return }
        lastActivity = connection.now
        scheduleBlink()
        #endif
    }

    private func scheduleBlink() {
        #if os(Linux)
        guard let connection, isFocused else {
            connection?.setTimer(self, after: nil) {}
            return
        }
        connection.setTimer(self, after: 0.53) { [weak self] in self?.blink() }
        #endif
    }

    private func blink() {
        #if os(Linux)
        guard isFocused, let connection else { return }
        // It rests after 10 s, so an idle window draws nothing.
        if connection.now - lastActivity >= 10 {
            if !caretOn {
                caretOn = true
                invalidate()
            }
            return
        }
        caretOn.toggle()
        invalidate()
        scheduleBlink()
        #endif
    }

    func setFocused(_ f: Bool) {
        if !f { dismissCompletion() }
        isFocused = f
        caretOn = f
        if f { restartBlink() } else { scheduleBlink() }
        invalidate()
    }

    // MARK: Pointer

    func pointerChanged(start: CGPoint, location: CGPoint, time: TimeInterval, shift: Bool) {
        if isPressed, gutterPress != nil {
            gutterPress?.last = location
            return
        }
        if !isPressed {
            isPressed = true
            press(start, time: time, shift: shift)
            if location != start { drag(location) }
        } else {
            drag(location)
        }
    }

    func pointerEnded() {
        isPressed = false
        pressAddedInsertionPoint = false
        dragStart = nil
        if let g = gutterPress {
            gutterPress = nil
            gutterReleased(line: g.line, at: g.last)
        }
    }

    /// The 1-based line under a viewport point (nil below the last line).
    func lineNumber(at p: CGPoint) -> Int? {
        let y = p.y + top - Self.topInset
        guard y >= 0 else { return nil }
        let row = Int(y / lineHeight)
        return row < visualRowCount ? line(atRow: row) + 1 : nil
    }

    /// A press in the gutter ended at `p`: a click, or a breakpoint's drag
    /// out of the gutter (deleted) or along it (moved).
    private func gutterReleased(line: Int, at p: CGPoint) {
        if hasBreakpoint(line) {
            if p.x > gutterWidth + 24 || p.x < -8 {
                onGutterDrag?(line, nil)
                return
            }
            if let to = lineNumber(at: p), to != line {
                onGutterDrag?(line, to)
                return
            }
        }
        onGutterClick?(line)
        // The double-click's second click restored what its first changed.
        if gutterPressCount == 2, hasBreakpoint(line) { onGutterDoubleClick?(line) }
    }

    private func press(_ p: CGPoint, time: TimeInterval, shift: Bool) {
        if let f = completionFrame(in: viewport) {
            if f.rect.contains(p) {
                // A click selects the row; a second click on it (a double
                // click) or Return accepts it, as on macOS.
                let row = f.first + Int((p.y - f.rect.minY - 3) / f.rowHeight)
                if let last = completionClick, last.row == row, time - last.time < 0.5 {
                    completionClick = nil
                    acceptCompletion(row)
                } else {
                    completionClick = (row, time)
                    selectCompletionRow(row)
                }
                dragStart = nil
                return
            }
            dismissCompletion()
        }
        var count = 1
        // Half a second between clicks (the desktops' usual double-click time).
        if let l = lastClick, time - l.time < 0.5, hypot(p.x - l.point.x, p.y - l.point.y) < 5 {
            count = l.count % 3 + 1
        }
        lastClick = (time, p, count)
        let o = offset(at: p)
        let b = buffer
        // ⌃⇧-click (Ctrl+Shift on Linux) adds an insertion point (P-061).
        if p.x >= gutterWidth, addsInsertionPoint {
            b.addInsertionPoint(at: o)
            pressAddedInsertionPoint = true
            dragStart = nil
            noteActivity(reveal: false)
            return
        }
        if isInRibbonColumn(p.x), !shift {
            // The ribbon's column before the code: the caret, never a
            // breakpoint (P-059, as the macOS gutter).
            b.setCaret(o)
            dragStart = nil
            noteActivity(reveal: false)
            return
        }
        if p.x < gutterWidth, !shift, count == 1, onGutterDiamondClick(b.document.line(containing: o) + 1) {
            // A test diamond runs its test.
            dragStart = nil
            return
        }
        if p.x < gutterWidth, !shift, onGutterClick != nil {
            // The gutter sets breakpoints (released in `pointerEnded`).
            if let line = lineNumber(at: p) { gutterPress = (line, p) }
            gutterPressCount = count
            dragStart = nil
            return
        }
        if p.x < gutterWidth, !shift {
            // The gutter selects the line.
            b.selectLine(at: o)
            dragStart = (b.selection.range, true)
        } else if shift, count == 1 {
            b.extendSelection(to: o)
            dragStart = nil
        } else {
            switch count {
            case 2:
                b.selectWord(at: o)
                dragStart = (b.selection.range, false)
            case 3:
                b.selectLine(at: o)
                dragStart = (b.selection.range, true)
            default:
                b.setCaret(o)
                dragStart = nil
                // A click inside a placeholder selects the whole token (P-077).
                let line = b.document.lineRange(b.document.line(containing: o))
                if let t = Placeholders.token(containing: o - line.lowerBound, in: b.string(line)) {
                    b.setSelection(EditorSelection(NSRange(location: t.location + line.lowerBound, length: t.length)))
                }
            }
        }
        noteActivity(reveal: false)
    }

    private func drag(_ p: CGPoint) {
        guard !pressAddedInsertionPoint else { return }
        // Past an edge the view scrolls along.
        if p.y < 0 || p.y > viewport.height || p.x < gutterWidth || p.x > viewport.width {
            let dy = p.y < 0 ? p.y : max(0, p.y - viewport.height)
            let dx = p.x < gutterWidth ? p.x - gutterWidth : max(0, p.x - viewport.width)
            scroll(x: left + dx, y: top + dy)
        }
        let o = offset(at: p)
        if let d = dragStart {
            buffer.extendGranular(from: d.range, to: o, lines: d.lines)
        } else {
            buffer.extendSelection(to: o)
        }
        noteActivity(reveal: false)
    }

    // MARK: Commands

    /// Performs a key's command; true when it was one.
    func perform(_ command: EditorKeyCommand, clipboard: (get: () -> String?, set: (String) -> Void)) -> Bool {
        let b = buffer
        switch command {
        case .deleteBackward, .complete, .escape: break
        default: dismissCompletion()
        }
        switch command {
        case .move(let unit, let forward, let extending):
            b.move(unit, forward: forward, extending: extending)
        case .moveVertically(let lines, let extending):
            b.moveVertically(lines: lines, extending: extending, layout: layout)
        case .page(let down, let extending):
            let lines = max(1, Int(viewport.height / lineHeight) - 1)
            b.moveVertically(lines: down ? lines : -lines, extending: extending, layout: layout)
            scroll(x: left, y: top + CGFloat(down ? lines : -lines) * lineHeight)
        case .deleteBackward(let unit): b.deleteBackward(unit)
        case .deleteForward(let unit): b.deleteForward(unit)
        case .newline:
            // Return on a selected placeholder puts its text in (P-077).
            if !acceptSelectedPlaceholder() { b.newline() }
        case .tab(let backward):
            // Tab and ⇧Tab go to the next or previous placeholder (P-077).
            if !selectPlaceholder(backward: backward) { b.tab(backward: backward) }
        case .selectAll: b.selectAll()
        case .copy:
            if let s = b.copyText() { clipboard.set(s) }
            return true
        case .cut:
            if let s = b.cutText() { clipboard.set(s) }
        case .paste:
            if let s = clipboard.get(), !s.isEmpty { b.paste(s) }
        case .undo: b.undo()
        case .redo: b.redo()
        case .escape:
            // Escape stays in the editor (the window would otherwise take
            // the keyboard away): it returns several insertion points to one
            // (P-061), closes the completion list or the find bar. It does
            // not ask for completions, as on macOS (L-228; Ctrl+Space does).
            if b.hasMultipleSelections {
                b.collapseSelections()
                invalidate()
            } else if completion != nil {
                dismissCompletion()
            } else {
                _ = onEscape()
            }
            return true
        case .complete:
            triggerCompletion(automatic: false)
            return true
        }
        noteActivity()
        return true
    }

    // MARK: Completion

    /// The identifier before `offset` starts here.
    func wordStart(before offset: Int) -> Int { buffer.identifierStart(before: offset) }

    /// Asks for completions at the caret; the list shows when they come,
    /// filtered by what was typed meanwhile. A newer request or any other
    /// change of the caret's word drops an older one.
    func triggerCompletion(automatic: Bool) {
        completionTask?.cancel()
        guard let request = requestCompletions, !buffer.isReadOnly else { return }
        let start = wordStart(before: buffer.caret)
        let line = buffer.caretLine
        completionTask = Task { [weak self] in
            if automatic {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
            }
            let items = await request()
            guard !Task.isCancelled, let self, self.isFocused, !items.isEmpty, self.buffer.caretLine == line,
                  self.buffer.caret >= start, self.buffer.selection.isEmpty else { return }
            self.completion = CompletionList(all: items, shown: items, wordStart: start)
            self.refilterCompletion()
        }
    }

    func dismissCompletion() {
        completionTask?.cancel()
        completionTask = nil
        guard completion != nil else { return }
        completion = nil
        invalidate()
    }

    /// Filters by the word typed since the list opened; closes it when the
    /// caret left the word or nothing matches.
    func refilterCompletion() {
        guard var c = completion else { return }
        let caret = buffer.caret
        guard buffer.selection.isEmpty, caret >= c.wordStart, buffer.document.line(containing: c.wordStart) == buffer.caretLine,
              wordStart(before: caret) == c.wordStart else { return dismissCompletion() }
        c.shown = EditorCompletion.filter(c.all, prefix: buffer.string(c.wordStart..<caret))
        c.selected = 0
        guard !c.shown.isEmpty else { return dismissCompletion() }
        completion = c
        invalidate()
    }

    /// Selects a row of the completion list (a click on it).
    func selectCompletionRow(_ row: Int) {
        guard var c = completion, c.shown.indices.contains(row) else { return }
        c.selected = row
        completion = c
        invalidate()
    }

    /// Inserts the selected completion over the word typed (one undo step).
    func acceptCompletion(_ index: Int? = nil) {
        guard let c = completion else { return }
        let i = index ?? c.selected
        guard c.shown.indices.contains(i) else { return dismissCompletion() }
        let item = c.shown[i]
        let caret = buffer.caret
        dismissCompletion()
        buffer.breakUndoGroup()
        // A snippet's first placeholder is selected (P-077).
        buffer.replace(NSRange(location: c.wordStart, length: caret - c.wordStart), with: item.text,
                       selection: item.selection(insertedAt: c.wordStart), actionName: "Typing")
        buffer.breakUndoGroup()
        noteActivity()
    }

    /// Keys while the list is up: true when the list used it.
    func completionKey(_ key: EditorKey, _ m: EditorKeyModifiers) -> Bool {
        guard var c = completion, m.isEmpty || m == [.shift] else {
            if completion != nil, key != .escape { dismissCompletion() }
            return false
        }
        switch key {
        case .up, .down:
            c.selected = min(max(0, c.selected + (key == .down ? 1 : -1)), c.shown.count - 1)
            completion = c
            invalidate()
            return true
        case .pageUp, .pageDown:
            c.selected = min(max(0, c.selected + (key == .pageDown ? 1 : -1) * Self.completionRows), c.shown.count - 1)
            completion = c
            invalidate()
            return true
        case .enter, .tab:
            acceptCompletion()
            return true
        case .escape:
            dismissCompletion()
            return true
        case .left, .right, .home, .end:
            dismissCompletion()
            return false
        default:
            return false
        }
    }

    /// Text typed: the list follows the word; the start of a word or a "."
    /// asks for completions, and a growing word asks again while the list
    /// is incomplete (`EditorCompletion.shouldRequest`, P-080).
    func typed(_ text: String) {
        if completion != nil { refilterCompletion() }
        guard ShellPreferences.completionWhileTyping,
              EditorCompletion.shouldRequest(typed: text, in: buffer, showing: completion?.all) else { return }
        triggerCompletion(automatic: true)
    }

    /// The list's frame in the editor (nil when hidden), and its first row.
    func completionFrame(in size: CGSize) -> (rect: CGRect, first: Int, rowHeight: CGFloat)? {
        // P-081: the rows' part of the list (CompletionListOverlay.swift);
        // its rows start 3 points below this rectangle's top.
        guard let f = completionListFrame(in: size) else { return nil }
        let inset = CGFloat(CompletionListLayout.padding) - 3
        return (CGRect(x: f.list.minX, y: f.list.minY + inset, width: f.list.width, height: f.list.height - 2 * inset), f.first, f.rowHeight)
    }
}

#if os(Linux)
extension SourceEditorController: TextSurfaceClient {
    func surfaceConnected(_ c: TextSurfaceConnection?) {
        connection = c
    }

    private var clipboard: (get: () -> String?, set: (String) -> Void) {
        (get: { [connection] in connection?.clipboardText }, set: { [connection] in connection?.clipboardText = $0 })
    }

    func surfaceInsertText(_ text: String) {
        buffer.insertText(text)
        noteActivity()
        typed(text)
    }

    func surfaceSetMarkedText(_ text: String, cursor: Int) {
        let starting = !buffer.hasMarkedText && !text.isEmpty
        buffer.setMarkedText(text, cursor: cursor)
        noteActivity()
        if starting { connection?.caretMoved() }
    }

    func surfaceHandleKey(_ e: KeyEvent) -> Bool {
        guard e.isDown else { return false }
        if !buffer.hasMarkedText, handleFoldKey(e) { return true }   // Code Folding (+Folding.swift)
        // Keys belong to the input method while it composes (no Tab focus
        // change, no Escape); shortcuts still reach the app.
        if buffer.hasMarkedText { return !(e.modifiers.contains(.control) || e.modifiers.contains(.command)) }
        guard let key = EditorKey(e.key) else { return false }
        var m: EditorKeyModifiers = []
        if e.modifiers.contains(.shift) { m.insert(.shift) }
        if e.modifiers.contains(.control) || e.modifiers.contains(.command) { m.insert(.primary) }
        if e.modifiers.contains(.option) { m.insert(.alt) }
        if completion != nil, completionKey(key, m) { return true }
        guard let c = EditorKeyBindings.command(key, m) else { return false }
        let used = perform(c, clipboard: clipboard)
        if case .deleteBackward = c { refilterCompletion() }
        return used
    }

    var surfaceCaretRect: CGRect {
        var r = caretRect
        r.origin.x += windowOrigin.x
        r.origin.y += windowOrigin.y
        return r
    }

    func surfaceFocusChanged(_ focused: Bool) {
        if !focused, buffer.hasMarkedText { buffer.setMarkedText("", cursor: 0) }
        setFocused(focused)
    }

    func surfaceCanPerform(_ command: TextSurfaceCommand) -> Bool {
        let b = buffer
        switch command {
        case .undo: return b.canUndo && !b.isReadOnly
        case .redo: return b.canRedo && !b.isReadOnly
        case .cut, .delete: return b.allSelections.contains { !$0.isEmpty } && !b.isReadOnly
        case .copy: return b.allSelections.contains { !$0.isEmpty }
        case .paste: return !b.isReadOnly && (connection?.hasClipboardText ?? false)
        case .selectAll: return b.length > 0
        }
    }

    func surfacePerform(_ command: TextSurfaceCommand) {
        let c: EditorKeyCommand
        switch command {
        case .undo: c = .undo
        case .redo: c = .redo
        case .cut: c = .cut
        case .copy: c = .copy
        case .paste: c = .paste
        case .selectAll: c = .selectAll
        case .delete:
            buffer.deleteSelection()
            noteActivity()
            return
        }
        _ = perform(c, clipboard: clipboard)
    }
}

extension EditorKey {
    init?(_ k: OVPlatform.Key) {
        switch k {
        case .leftArrow: self = .left
        case .rightArrow: self = .right
        case .upArrow: self = .up
        case .downArrow: self = .down
        case .home: self = .home
        case .end: self = .end
        case .pageUp: self = .pageUp
        case .pageDown: self = .pageDown
        case .backspace: self = .backspace
        case .deleteForward: self = .delete
        case .return: self = .enter
        case .tab: self = .tab
        case .escape: self = .escape
        case .space: self = .character(" ")
        case .character(let c): self = .character(c)
        default: return nil
        }
    }
}
#else
extension SourceEditorController {
    /// On macOS (Apple's SwiftUI, where this shell is a demonstration; the
    /// product is the AppKit IDE): keys through `onKeyPress`, without an input method.
    func handle(_ p: KeyPress) -> KeyPress.Result {
        let key: EditorKey
        switch p.key {
        case .leftArrow: key = .left
        case .rightArrow: key = .right
        case .upArrow: key = .up
        case .downArrow: key = .down
        case .home: key = .home
        case .end: key = .end
        case .pageUp: key = .pageUp
        case .pageDown: key = .pageDown
        case .delete: key = .backspace
        case .deleteForward: key = .delete
        case .return: key = .enter
        case .tab: key = .tab
        case .escape: key = .escape
        default: key = .character(p.key.character)
        }
        var m: EditorKeyModifiers = []
        if p.modifiers.contains(.shift) { m.insert(.shift) }
        if p.modifiers.contains(.command) { m.insert(.primary) }
        if p.modifiers.contains(.option) { m.insert(.alt) }
        if completion != nil, completionKey(key, m) { return .handled }
        if let c = EditorKeyBindings.command(key, m) {
            let done = perform(c, clipboard: (get: { NSPasteboard.general.string(forType: .string) },
                                              set: { NSPasteboard.general.clearContents(); NSPasteboard.general.setString($0, forType: .string) }))
            return done ? .handled : .ignored
        }
        guard m.isSubset(of: [.shift]), !p.characters.isEmpty else { return .ignored }
        buffer.insertText(p.characters)
        noteActivity()
        typed(p.characters)
        return .handled
    }
}
#endif
