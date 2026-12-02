import Foundation
import SwiftUI
import YcodeBuild
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell
import YcodeSyntax
#if os(Linux)
import OVPlatform
#else
import AppKit
#endif

/// The source editor (`docs/PARITY.md` §5.9 item 2): a viewport-sized `Canvas`
/// that draws only the visible lines, with the gutter over the text.
///
/// On OpenViews the editor scrolls itself (`textSurfaceScroll`) and redraws
/// without a layout (`SourceEditorController.invalidate()`): the canvas reads
/// the controller when it draws, and the body reads nothing that typing or
/// scrolling changes. On Apple's SwiftUI it sits in a `ScrollView` as
/// `ov-editor-bench` measures the pattern.
struct SourceEditorView: View {
    let controller: SourceEditorController
    var model: WorkspaceShellModel
    let palette: SourcePalette
    /// `ShellPreferences.revision`: new settings measure the font again.
    let preferences: Int
    /// Whether this editor is the focused pane's (EditorPanes.swift): only
    /// it draws the find matches, issues and test marks of the window's
    /// document and takes the keyboard on reveals.
    var isFocusedPane = true
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let c = controller
        let bar = model.findBar
        let mine = isFocusedPane
        // Read here so a change of the find matches or of the issues draws
        // again (they change rarely; typing does not change them).
        let matches = mine && bar.isShown ? bar.matches : []
        let currentMatch = bar.current
        let issues = mine ? (B6TextWalkOverrides.issues ?? model.editorIssues) : [:]
        let debugMarks = model.debug.marks(for: c.document.path)
        let scm = model.sourceControl
        let changes = B6TextWalkOverrides.changes ?? (scm.changeRegionsPath != nil && scm.changeRegionsPath == c.document.path ? scm.changeRegions : [])
        let diamonds = mine ? model.testDiamonds : [:]
        // The rename's occurrences (they change rarely, as the matches).
        let highlights = mine ? model.languageFeatures.highlights : []
        // The instances of the symbol at the insertion point (row 227).
        let instances = mine ? model.languageFeatures.symbolInstances : []
        let coverage = Preferences.shared.showCodeCoverage ? WorkspaceSession.coverageMarks(model.session.coverageLineCounts(file: c.document.path)) : [:]
        let rename = model.languageFeatures.rename
        let renameEdited = mine && model.languageFeatures.renamePreview == nil && rename?.path == c.document.path ? rename?.range.location : nil
        let colors = ShellColors(scheme)
        let palette = palette
        let preferences = preferences
        let scale = displayScale
        let canvas = Canvas { ctx, size in
            c.applyPreferences(revision: preferences)
            c.setDisplayScale(scale)
            c.viewportChanged(size)
            c.frameProbe?(c.now, c.top)
            var painter = SourceEditorPainter(controller: c, palette: palette, colors: colors, isFocusedPane: mine,
                                              matches: matches, currentMatch: currentMatch, issues: issues, debug: debugMarks,
                                              changes: changes, diamonds: diamonds, highlights: highlights)
            painter.instances = instances
            painter.coverage = coverage
            painter.renameEdited = renameEdited
            MinimapLandmarkState.of(c).issues = issues   // the minimap's issue marks (P-072)
            painter.draw(&ctx, size: size)
            PaneRestore.frameDrawn(c)   // a restored pane's first line (W7.1)
        }
        content(canvas)
            .contentShape(Rectangle())
            .background { WindowOriginReader(controller: c) }
            .overlay { EditorOverlayLayer(controller: c, model: model, isFocusedPane: mine) }   // CompletionListOverlay.swift (P-206, P-085)
            #if os(Linux)
            .textSurfacePointer { e in
                switch e {
                case .down(let p, let t):
                    focused = true
                    c.onPointerDown?()   // the pane takes focus (EditorPanes.swift)
                    // ⌥-click: Quick Help; ⌘- or Ctrl-click: Jump to Definition
                    // (on a breakpoint: its editor).
                    if let m = c.connection?.pointerModifiers, DebugGutter.commandClick(p, modifiers: m, controller: c, model: model)
                        || SymbolClick.handle(p, modifiers: m, controller: c, model: model) { return }
                    if c.ribbonPress(p) { return }   // the folding ribbon (+Folding.swift)
                    c.pointerChanged(start: p, location: p, time: t, shift: c.connection?.pointerModifiers.contains(.shift) ?? false)
                case .moved(let p, _): c.pointerChanged(start: p, location: p, time: 0, shift: false)
                case .up, .cancelled: c.pointerEnded()
                }
            }
            .textSurfaceScroll(events: { e in
                model.dismissQuickHelp()
                return c.scrollEvent(e)
            })
            // A palette, chooser or Open Quickly over the window has the typing (ShellPopoverModel.swift).
            .textSurface(c, isEnabled: !model.overlayHasKeyboard)
            .focused($focused)
            #else
            .highPriorityGesture(pointerGesture(c))
            .focusable()
            .focused($focused)
            .onKeyPress(phases: [.down, .repeat]) { c.handle($0) }
            #endif
            .onChange(of: model.revealCount) { _, _ in
                if mine, model.markedLine != nil { c.centerCaret() }
            }
            .onChange(of: model.editorFocusCount) { _, _ in if mine { focused = true } }
            .onAppear {
                if mine, !ShellFocus.outlineHasKeyboard { focused = true }
                c.onGutterDiamondClick = { [weak model] line in
                    guard let model, model.testDiamonds[line] != nil else { return false }
                    model.runTests(atLine: line)
                    return true
                }
                c.onActivity = { [weak model] in model?.caretMoved() }
                model.updateCaretSymbol()
                c.onEscape = { [weak bar, weak model] in
                    if let model, model.languageFeatures.popover != nil {
                        model.dismissQuickHelp()
                        return true
                    }
                    guard let bar, bar.isShown else { return false }
                    bar.isShown = false
                    return true
                }
                c.scheduleRefine(after: 0.05)
                c.requestCompletions = { [weak model] in await model?.completions() ?? [] }
                DebugGutter.connect(c, model: model)
            }
            .task(id: c.document.path) {
                // The file on disk, about once a second.
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if Task.isCancelled { break }
                    model.checkOpenFilesOnDisk()
                }
            }
            .onContinuousHover { phase in
                DebugGutter.hover(phase, controller: c, model: model)
                if case .active(let p) = phase { c.ribbonHover(at: p) } else { c.ribbonHover(at: nil) }
            }
            .contextMenu {
                // A breakpoint under the pointer: its own menu (DebugEditors.swift).
                if let b = model.debug.gutterMenuBreakpoint(file: c.document.path) {
                    BreakpointMenuItems(model: model, breakpoint: b, controller: c)
                } else {
                    Button("Cut") { _ = c.perform(.cut, clipboard: Self.clipboard(c)) }.disabled(c.buffer.selection.isEmpty || c.buffer.isReadOnly)
                    Button("Copy") { _ = c.perform(.copy, clipboard: Self.clipboard(c)) }.disabled(c.buffer.selection.isEmpty)
                    Button("Paste") { _ = c.perform(.paste, clipboard: Self.clipboard(c)) }.disabled(c.buffer.isReadOnly)
                    Divider()
                    Button("Select All") { _ = c.perform(.selectAll, clipboard: Self.clipboard(c)) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Source Editor")
            .accessibilityValue(c.document.name)
            .shellTarget("source")
    }

    #if os(Linux)
    // #58: the text is clipped at the jump bar's divider (a line half under
    // it is cut there, `glass-materials.md` §3.1), not drawn over the bar.
    func content<C: View>(_ canvas: C) -> some View { canvas.clipped() }
    #else
    func content<C: View>(_ canvas: C) -> some View {
        let c = controller
        let tick = c.redraw.tick
        return ScrollView([.vertical, .horizontal]) {
            Color.clear
                .frame(width: c.contentWidth, height: c.contentHeight)
                .overlay(alignment: .topLeading) {
                    canvas
                        .id(tick)
                        .frame(width: c.viewport.width, height: c.viewport.height)
                        .offset(x: c.left, y: c.top)
                }
        }
        .scrollPosition(Binding(get: { c.position }, set: { c.position = $0 }))
        .onScrollGeometryChange(for: CGRect.self, of: { $0.visibleRect }) { _, r in c.scrolled(to: r) }
    }
    #endif

    static func clipboard(_ c: SourceEditorController) -> (get: () -> String?, set: (String) -> Void) {
        #if os(Linux)
        return (get: { c.connection?.clipboardText }, set: { c.connection?.clipboardText = $0 })
        #else
        return (get: { NSPasteboard.general.string(forType: .string) },
                set: { NSPasteboard.general.clearContents(); NSPasteboard.general.setString($0, forType: .string) })
        #endif
    }

    #if !os(Linux)
    func pointerGesture(_ c: SourceEditorController) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { v in
                focused = true
                c.onPointerDown?()
                let shift = NSEvent.modifierFlags.contains(.shift)
                c.pointerChanged(start: v.startLocation, location: v.location, time: v.time.timeIntervalSinceReferenceDate, shift: shift)
            }
            .onEnded { _ in c.pointerEnded() }
    }
    #endif
}

/// Keeps the editor's window origin for the input method's caret rectangle.
struct WindowOriginReader: View {
    let controller: SourceEditorController

    var body: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            Color.clear.onChange(of: origin, initial: true) { _, o in controller.windowOrigin = o }
        }
    }
}

/// Draws one frame of the editor.
@MainActor
struct SourceEditorPainter {
    let controller: SourceEditorController
    let palette: SourcePalette
    let colors: ShellColors
    /// The focused pane's band, or the fainter one (F.3).
    var isFocusedPane = true
    var caretOn: Bool { controller.caretOn }
    let matches: [NSRange]
    let currentMatch: Int?
    let issues: [Int: EditorLineIssue]
    var debug = EditorDebugMarks()
    /// The change bars (source control): unstaged in the accent color,
    /// staged in grey, a deletion as a short mark between lines.
    var changes: [SourceChangeRegion] = []
    /// Test diamonds by 1-based line, in place of the line number
    /// (`specs/ide/testing.md` §Gutter): outlined, green, red.
    var diamonds: [Int: TestOutcome.Status?] = [:]
    var highlights: [NSRange] = []
    /// The start of the occurrence under the in-place rename box (the
    /// others are outlined; nil: no rename box).
    var renameEdited: Int?
    /// The instances of the symbol at the insertion point: yellow at 0.3, as
    /// the macOS editor draws them (`SymbolInstances`, row 227).
    var instances: [NSRange] = []
    /// Editor ▸ Code Coverage's counts by 1-based line (+Guides.swift).
    var coverage: [Int: Int] = [:]

    func font(_ c: SourceEditorController) -> Font { ShellFonts.editor(c.fontSize) }

    mutating func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        // A fold's motion draws the open layout in moving pieces (+Folding).
        if let m = controller.foldProgress {
            drawFoldMotion(&ctx, size: size, folding: m.folding, progress: m.progress, moving: m.moving)
        } else {
            drawContent(&ctx, size: size)
        }
    }

    mutating func drawContent(_ ctx: inout GraphicsContext, size: CGSize) {
        let c = controller
        let b = c.buffer
        let f = font(c)
        c.prepareMetrics { s in ctx.resolve(Text(verbatim: s).font(f)).measure(in: CGSize(width: CGFloat.infinity, height: .infinity)) }
        #if os(Linux)
        // Hit testing and carets between frames measure other characters
        // with the context of the last frame.
        let measuring = ctx
        let tracking = c.cellTracking
        c.characterMeasure = { ch in
            measuring.resolve(Text(verbatim: String(ch)).font(f)).measure(in: CGSize(width: CGFloat.infinity, height: .infinity)).width + tracking
        }
        c.measure.proportional = docCommentMeasure(measuring, c)   // +DocComments.swift (P-054)
        #endif
        let lines = c.visibleLines(height: size.height)
        // Lines inside a fold take no row and are not drawn (+Folding).
        let shown = c.folds.hidden.isEmpty ? Array(lines) : lines.filter { !c.isFolded($0) }
        let lh = c.lineHeight
        let textX = c.textOrigin - c.left
        func top(_ n: Int) -> CGFloat { c.lineTop(n) - c.top }
        let doc = b.document
        guard !lines.isEmpty else { return }

        // Whole-line bands.
        let currentLine = b.caretLine
        let band = currentLineBand(top: top(currentLine), size: size)
        if b.selection.isEmpty {
            ctx.fill(band, with: .color(bandColor))
        }
        // P-072: an issue line's tint, from the number column to the text's end.
        for n in shown {
            if let i = issues[n + 1] {
                let x = CGFloat(EditorAnnotationLook.tintStart)
                ctx.fill(Path(CGRect(x: x, y: top(n), width: size.width - x, height: lh)),
                         with: .color(hex(EditorAnnotationLook.tint(error: i.isError, dark: colors.dark))))
            }
        }
        drawMarkRules(&ctx, lines: shown, width: size.width)   // P-055 (+Folding)
        DebugGutter.drawStoppedLine(&ctx, debug, lines: lines, top: top, lineHeight: lh, width: size.width)

        // Find matches.
        if !matches.isEmpty {
            let first = doc.lineStart(lines.lowerBound)
            let end = lines.upperBound < doc.lineCount ? doc.lineStart(lines.upperBound) : b.length
            var lo = 0, hi = matches.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if matches[mid].location + matches[mid].length < first { lo = mid + 1 } else { hi = mid }
            }
            var i = lo
            while i < matches.count, matches[i].location <= end {
                let isCurrent = i == currentMatch
                fillRange(&ctx, matches[i].location..<(matches[i].location + matches[i].length), lines: lines,
                          color: Color.yellow.opacity(isCurrent ? 0.75 : 0.32), textX: textX)
                i += 1
            }
        }

        // The instances of the symbol at the insertion point.
        // Thin rounded boxes, no fill (P-072, row 227).
        for h in instances where h.length > 0 {
            fillRange(&ctx, h.location..<(h.location + h.length), lines: lines,
                      color: palette.foreground.color.opacity(EditorAnnotationLook.instanceOutlineInk), textX: textX, outline: true)
        }

        // The occurrences of a symbol being renamed: boxed, as the macOS
        // editor boxes them while its edit box is up (P-084).
        for h in highlights where h.length > 0 {
            if let edited = renameEdited {
                if h.location != edited {
                    fillRange(&ctx, h.location..<(h.location + h.length), lines: lines, color: InlineRenameField.boxColor(colors), textX: textX, outline: true)
                }
            } else {
                fillRange(&ctx, h.location..<(h.location + h.length), lines: lines, color: colors.accent.opacity(0.22), textX: textX)
            }
        }

        // The selection.
        if !b.selection.isEmpty {
            fillRange(&ctx, b.selection.range, lines: lines, color: palette.selection.color, textX: textX)
        }
        drawOtherSelections(&ctx, lines: lines, textX: textX)   // P-061 (SourceEditorController+Selections.swift)

        drawEditorGuides(&ctx, lines: lines, textX: textX)   // +Guides.swift (P-065)

        // The text.
        let columnWidth = max(c.layout.advance, 1)
        let columns = max(0, Int(c.left / columnWidth) - 8)..<(Int((c.left + size.width) / columnWidth) + 8)
        for n in shown {
            let line = c.layout.displayLine(n, in: b, columns: columns)
            let y = top(n) + c.textDrop
            let x = textX + CGFloat(line.firstColumn) * c.layout.advance
            let starts = c.rowStarts(n)
            if b.hasMarkedText, n == currentLine {
                drawComposing(&ctx, line, y: y, x: x)
            } else if !starts.isEmpty {
                // A wrapped line: each row from its start column (+Wrap.swift).
                var rest = line.runs
                var at = 0
                for (k, end) in (starts + [Int.max]).enumerated() {
                    let (row, after) = EditorDisplayLine(runs: rest).split(atColumn: end == Int.max ? Int.max / 2 : end - at)
                    if !row.isEmpty {
                        drawRuns(&ctx, row, at: textX + c.rowIndent(n, row: k), y: y + CGFloat(k) * lh, font: f)
                    }
                    rest = after
                    at = end
                }
            } else if !line.runs.isEmpty {
                drawRuns(&ctx, foldedRuns(n, line.runs), at: x, y: y, font: f)   // +CellGlyphs.swift
            }
        }
        drawFoldTokens(&ctx, lines: shown, textX: textX)   // P-057 (+Folding)
        drawIssueUnderlines(&ctx, lines: shown, textX: textX)   // P-072 (+Folding)

        // Issue labels at the lines' right ends.
        for n in shown {
            guard let i = issues[n + 1] else { continue }
            drawIssueBand(&ctx, i, line: n, top: top(n), width: size.width, textX: textX)   // P-072 (+Folding)
        }

        DebugGutter.drawAnnotation(&ctx, debug, lines: lines, top: top, lineHeight: lh, width: size.width)
        drawTokensAndCarets(&ctx, lines: lines, textX: textX)   // placeholders, insertion points (P-077, P-061)

        // The caret.
        if b.selection.isEmpty || b.hasMarkedText, caretOn, c.isFocused {
            let p = c.position(ofOffset: b.caret, line: currentLine)
            var x = textX + p.x
            if b.hasMarkedText {
                x += markedPrefixWidth(c)
            }
            ctx.fill(Path(CGRect(x: x - 0.5, y: top(currentLine) + CGFloat(p.row) * lh, width: 1.5, height: lh)),
                     with: .color(palette.foreground.color))
        }

        // The scroll indicator, for a second after scrolling (Linux; the
        // scroll view draws its own elsewhere).
        #if os(Linux)
        if c.now - c.lastScroll < 1, c.contentHeight > size.height {
            let track = size.height - 6
            let len = max(36, track * size.height / c.contentHeight)
            let frac = min(1, max(0, c.top / max(1, c.contentHeight - size.height)))
            ctx.fill(Path(roundedRect: CGRect(x: size.width - 6, y: 3 + (track - len) * frac, width: 3, height: len), cornerRadius: 1.5),
                     with: .color(palette.foreground.color.opacity(0.35)))
        }
        #endif

        // The gutter stays put while the text scrolls under it.
        ctx.fill(Path(CGRect(x: 0, y: 0, width: c.gutterWidth, height: size.height)), with: .color(palette.background.color))
        if b.selection.isEmpty {
            ctx.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: 0, y: 0, width: c.gutterWidth, height: size.height)))
                layer.fill(band, with: .color(bandColor))
            }
        }
        drawGutterTints(&ctx, lines: shown)   // P-072, P-055 in the gutter (+Folding)
        let numberFont = Font.system(size: CGFloat(EditorMetrics.lineNumberFontSize(sourceSize: Double(c.fontSize)))).monospacedDigit()
        drawRibbon(&ctx, lines: shown)   // P-060 (+Folding)
        for n in shown {
            let isCurrent = n == currentLine
            let hasBreakpoint = DebugGutter.drawBreakpoint(&ctx, debug, line: n + 1, top: top(n), lineHeight: lh, numberRight: c.numberRight)
            DebugGutter.drawPCMark(&ctx, debug, line: n + 1, top: top(n), lineHeight: lh)
            if !hasBreakpoint, let d = diamonds[n + 1] {
                drawDiamond(&ctx, status: d, center: CGPoint(x: c.numberRight - 6, y: top(n) + lh / 2))
            } else {
                let numberColor = hasBreakpoint ? Color.white : (isCurrent ? palette.foreground.color : palette.lineNumber.color)
                // On the macOS gutter's baseline (EditorCell.numberBaseline).
                let t = ctx.resolve(Text(verbatim: "\(n + 1)").font(numberFont).foregroundStyle(numberColor))
                let base = t.firstBaseline(in: CGSize(width: 200, height: 100))
                ctx.draw(t, at: CGPoint(x: c.numberRight, y: top(n) + EditorCell.numberBaseline(lineHeight: lh) - base), anchor: .topTrailing)
            }
            // No issue dot in the gutter (L-144): the line's tint shows it.
        }
        drawChangeBars(&ctx, lines: lines)
        drawCoverage(&ctx, lines: lines)   // +Guides.swift (P-065)
        drawStickyLines(&ctx, size: size)   // #58 (+Sticky.swift)

        drawCompletionList(&ctx, size: size)   // CompletionListOverlay.swift (P-081)
    }

    var bandColor: Color { (isFocusedPane ? palette.currentLine : palette.unfocusedCurrentLine).color }

    /// The current line's band (`editor-area.md` §C.2, as the macOS editor
    /// draws it): from 14 after the editor's edge to the text container's
    /// end, one line tall, with corners of 4.
    func currentLineBand(top y: CGFloat, size: CGSize) -> Path {
        let c = controller
        let start = CGFloat(EditorMetrics.currentLineBandStart)
        let end = c.wrapColumns != nil ? size.width - CGFloat(EditorMetrics.textToMinimap) : size.width
        let r = CGFloat(EditorMetrics.currentLineBandRadius)
        return Path(roundedRect: CGRect(x: start, y: y, width: max(0, end - start), height: c.lineHeight), cornerRadius: r)
    }

    /// A test's diamond: outlined before a run, green with a check when it
    /// passed, red with a cross when it failed.
    private func drawDiamond(_ ctx: inout GraphicsContext, status: TestOutcome.Status?, center p: CGPoint) {
        let r: CGFloat = 6.5
        var shape = Path()
        shape.move(to: CGPoint(x: p.x, y: p.y - r))
        shape.addLine(to: CGPoint(x: p.x + r, y: p.y))
        shape.addLine(to: CGPoint(x: p.x, y: p.y + r))
        shape.addLine(to: CGPoint(x: p.x - r, y: p.y))
        shape.closeSubpath()
        switch status {
        case .passed?, .failed?:
            ctx.fill(shape, with: .color(status == .passed ? colors.success : colors.error))
            var mark = Path()
            if status == .passed {
                mark.move(to: CGPoint(x: p.x - 2.6, y: p.y))
                mark.addLine(to: CGPoint(x: p.x - 0.6, y: p.y + 2))
                mark.addLine(to: CGPoint(x: p.x + 2.8, y: p.y - 2))
            } else {
                mark.move(to: CGPoint(x: p.x - 2.2, y: p.y - 2.2)); mark.addLine(to: CGPoint(x: p.x + 2.2, y: p.y + 2.2))
                mark.move(to: CGPoint(x: p.x + 2.2, y: p.y - 2.2)); mark.addLine(to: CGPoint(x: p.x - 2.2, y: p.y + 2.2))
            }
            ctx.stroke(mark, with: .color(.white), lineWidth: 1.5)
        default:
            ctx.stroke(shape, with: .color(palette.lineNumber.color), lineWidth: 1.2)
        }
    }

    /// The change column at the gutter's right edge (`reference-ui-5.md`
    /// §6.3), as the AppKit gutter draws it.
    private func drawChangeBars(_ ctx: inout GraphicsContext, lines: Range<Int>) {
        guard let first = lines.first, let last = lines.last, !changes.isEmpty else { return }
        let c = controller
        let lh = c.lineHeight
        // P-072: at x 3–7 of the editor, an outline over a fill.
        let x = CGFloat(EditorAnnotationLook.changeBarX), w = CGFloat(EditorAnnotationLook.changeBarWidth)
        let radius = CGFloat(EditorAnnotationLook.changeBarCorner)
        func top(_ n: Int) -> CGFloat { c.lineTop(n) - c.top }
        func bar(_ rect: CGRect, staged: Bool) {
            let look = EditorAnnotationLook.changeBar(staged: staged, dark: colors.dark)
            ctx.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(hex(look.fill)))
            ctx.stroke(Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: radius - 0.5), with: .color(hex(look.outline)), lineWidth: 1)
        }
        for r in changes {
            let a = r.firstLine - 1
            if r.kind == .deleted {
                guard a >= first, a <= last + 1 else { continue }
                bar(CGRect(x: x - 1, y: top(a) - 2, width: w + 2, height: 4), staged: r.staged)
                continue
            }
            let z = a + max(r.lineCount, 1) - 1
            guard z >= first, a <= last else { continue }
            let y0 = top(max(a, first)), y1 = top(min(z, last)) + lh
            bar(CGRect(x: x, y: y0, width: w, height: y1 - y0), staged: r.staged)
        }
    }

    /// The completion list under the word being completed.
    private func drawCompletion(_ ctx: inout GraphicsContext, size: CGSize) {
        let c = controller
        guard let list = c.completion, let f = c.completionFrame(in: size) else { return }
        let box = Path(roundedRect: f.rect, cornerRadius: 6)
        ctx.fill(box, with: .color(palette.background.color))
        ctx.fill(box, with: .color(palette.foreground.color.opacity(0.05)))
        ctx.stroke(box, with: .color(palette.foreground.color.opacity(0.25)), lineWidth: 1)
        let rows = min(SourceEditorController.completionRows, list.shown.count)
        let labelFont = font(c), detailFont = Font.system(size: 11)
        for r in 0..<rows {
            let i = f.first + r
            let y = f.rect.minY + 3 + CGFloat(r) * f.rowHeight
            if i == list.selected {
                ctx.fill(Path(roundedRect: CGRect(x: f.rect.minX + 3, y: y, width: f.rect.width - 6, height: f.rowHeight), cornerRadius: 4),
                         with: .color(colors.accent.opacity(0.85)))
            }
            let fg = i == list.selected ? Color.white : palette.foreground.color
            let item = list.shown[i]
            ctx.draw(Text(verbatim: item.label).font(labelFont).foregroundStyle(fg),
                     at: CGPoint(x: f.rect.minX + 10, y: y + f.rowHeight / 2), anchor: .leading)
            if let d = item.detail, !d.isEmpty {
                ctx.draw(Text(verbatim: d).font(detailFont).foregroundStyle(fg.opacity(0.7)),
                         at: CGPoint(x: f.rect.maxX - 10, y: y + f.rowHeight / 2), anchor: .trailing)
            }
        }
    }

    /// Text in the source font, on the cell (`EditorCell`).
    func styled(_ t: Text) -> Text { EditorCell.text(t, font: font(controller), tracking: controller.cellTracking) }

    func text(_ runs: [EditorRun]) -> Text {
        runs.reduce(Text(verbatim: "")) { t, r in
            let piece = Text(verbatim: r.text).foregroundStyle(palette.color(r.role).color)
            return t + (r.role == .keyword || r.bold ? piece.bold() : piece)
        }
    }

    /// Fills `range` on the visible lines (a line it runs past gets a little
    /// more, showing the newline is included).
    private func fillRange(_ ctx: inout GraphicsContext, _ range: Range<Int>, lines: Range<Int>, color: Color, textX: CGFloat, outline: Bool = false) {
        let c = controller
        let b = c.buffer
        let doc = b.document
        let a = max(lines.lowerBound, doc.line(containing: range.lowerBound))
        let z = min(lines.upperBound - 1, doc.line(containing: range.upperBound))
        guard a <= z else { return }
        for n in a...z {
            let r = doc.lineRange(n)
            let lo = max(range.lowerBound, r.lowerBound), hi = min(range.upperBound, r.upperBound)
            guard lo <= hi else { continue }
            // Wrapped lines: a rectangle per row (+Wrap.swift).
            let p0 = c.position(ofOffset: lo, line: n), p1 = c.position(ofOffset: hi, line: n)
            let rowEnd = c.viewport.width - c.textOrigin
            for k in p0.row...max(p0.row, p1.row) {
                let x0 = k == p0.row ? p0.x : c.rowIndent(n, row: k)
                var x1 = k == p1.row ? p1.x : rowEnd
                if k == p1.row, range.upperBound > r.upperBound { x1 += c.layout.advance }
                guard x1 > x0 else { continue }
                let y = c.lineTop(n) + CGFloat(k) * c.lineHeight - c.top
                let rect = CGRect(x: textX + x0, y: y, width: x1 - x0, height: c.lineHeight)
                if outline {
                    let box = rect.insetBy(dx: -2, dy: 0).insetBy(dx: 0.5, dy: 0.5)
                    ctx.stroke(Path(roundedRect: box, cornerRadius: 3, style: .continuous), with: .color(color), lineWidth: 1)
                } else {
                    ctx.fill(Path(rect), with: .color(color))
                }
            }
        }
    }

    /// The caret's line during an input-method composition: the text, the
    /// marked text underlined, the rest of the line after it.
    private func drawComposing(_ ctx: inout GraphicsContext, _ line: EditorDisplayLine, y: CGFloat, x: CGFloat) {
        let c = controller
        let b = c.buffer
        let f = font(c)
        let caretX = c.layout.x(ofOffset: b.caret, line: b.caretLine, in: b)
        let split = c.layout.displayColumn(ofOffset: b.caret, line: b.caretLine, in: b)
        let (before, after) = line.split(atColumn: split - line.firstColumn)
        if !before.isEmpty { ctx.draw(styled(text(before)), at: CGPoint(x: x, y: y), anchor: .topLeading) }
        let marked = styled(Text(verbatim: b.markedText)).foregroundStyle(palette.foreground.color)
        let r = ctx.resolve(marked)
        let w = r.measure(in: CGSize(width: CGFloat.infinity, height: .infinity)).width
        let mx = c.textOrigin - c.left + caretX
        ctx.draw(r, at: CGPoint(x: mx, y: y), anchor: .topLeading)
        ctx.fill(Path(CGRect(x: mx, y: y + c.lineHeight - 2, width: w, height: 1)), with: .color(palette.foreground.color))
        if !after.isEmpty { ctx.draw(styled(text(after)), at: CGPoint(x: mx + w, y: y), anchor: .topLeading) }
    }

    /// The width of the marked text before its cursor.
    private func markedPrefixWidth(_ c: SourceEditorController) -> CGFloat {
        c.layout.width(ofText: String(c.buffer.markedText.prefix(c.buffer.markedCursor)))
    }
}
