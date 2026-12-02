import AppKit
import QuartzCore
import YcodeIDECore

// Code folding's look and motion in the macOS editor (beta 6, B6-TEXT;
// `parity-inventory.md` P-057, P-058; `EditorFolding`, `FoldMotion`):
//
// - **The folded line** (P-057): `{ ••• }`, a grey capsule inside the
//   braces, then the closing brace and the rest of its line; the closing
//   line is hidden with the body, so the numbers skip it. The text a token
//   covers (after the opening brace) is hidden with a clear rendering
//   colour; the token and the tail are drawn behind the text.
// - **The caret** stays on the fold line.
// - **The motion** (P-058): a picture of the editor (gutter and text) in
//   the open layout; each folded body squashes into its fold line while
//   the lines below slide up (an unfold: the reverse), on the measured
//   curves; then the braces flash.

extension NSColor {
    /// An sRGB colour from 0xRRGGBB.
    convenience init(editorHex v: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: alpha)
    }
}

/// One fold or unfold in flight.
@MainActor
final class FoldMotionState {
    let kind: FoldMotion.Kind
    let folding: Bool
    let start: TimeInterval
    /// The editor in the open layout, and in the closed one.
    let open: NSImage
    let closed: NSImage
    /// The bodies, in the overlay's coordinates of the open picture.
    let blocks: [FoldMotion.Block]
    let overlay: FoldMotionView
    var timer: Timer?
    /// The braces to flash afterwards: character ranges, and fold lines
    /// whose closing brace is the drawn tail.
    var flashRanges: [NSRange] = []
    var flashTailLines: [Int] = []
    /// The flash's start (nil: the motion is still running).
    var flashStart: TimeInterval?

    init(kind: FoldMotion.Kind, folding: Bool, start: TimeInterval, open: NSImage, closed: NSImage, blocks: [FoldMotion.Block], overlay: FoldMotionView) {
        self.kind = kind
        self.folding = folding
        self.start = start
        self.open = open
        self.closed = closed
        self.blocks = blocks
        self.overlay = overlay
    }

    var curve: Motion.Curve { FoldMotion.curve(kind) }
    var totalHeight: Double { blocks.reduce(0) { $0 + $1.height } }
}

/// Draws one frame of the fold motion over the editor's scroll view.
@MainActor
final class FoldMotionView: NSView {
    weak var state: FoldMotionState?
    /// The progress drawn (0–1 of the curve).
    var progress: Double = 0 { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let s = state else { return }
        Theme.backgroundColor.setFill()
        bounds.fill()
        let h = bounds.height
        let open = FoldMotion.openFraction(progress, folding: s.folding)
        func put(_ image: NSImage, from top: CGFloat, to bottom: CGFloat, at y: CGFloat, height: CGFloat) {
            guard bottom > top, height > 0.01 else { return }
            let src = NSRect(x: 0, y: image.size.height - bottom, width: image.size.width, height: bottom - top)
            image.draw(in: NSRect(x: 0, y: y, width: bounds.width, height: height), from: src, operation: .sourceOver,
                       fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        }
        var y: CGFloat = 0   // the next segment's top in the open picture
        var shift: CGFloat = 0   // how far it has moved up
        for b in s.blocks.sorted(by: { $0.top < $1.top }) {
            let top = CGFloat(b.top), height = CGFloat(b.height)
            put(s.open, from: y, to: min(top, h), at: y - shift, height: min(top, h) - y)
            // The body, squashed into the line above it.
            put(s.open, from: top, to: min(top + height, h), at: top - shift, height: (min(top + height, h) - top) * CGFloat(open))
            shift += height * CGFloat(1 - open)
            y = top + height
        }
        put(s.open, from: y, to: h, at: y - shift, height: h - y)
        // Below the open picture's end: the closed one's lines, moving with it.
        if shift > 0 {
            let total = CGFloat(s.totalHeight)
            let offset = total - shift   // the closed picture sits this far lower
            let from = max(0, h - total), to = h - offset
            put(s.closed, from: from, to: to, at: from + offset, height: to - from)
        }
    }
}

extension SourceTextView {
    /// The fold tokens and their tails (behind the text), and the braces'
    /// flash after a fold or unfold.
    func drawFoldTokens(in rect: NSRect) {
        let d = displayState
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let ns = string as NSString
        let font = Theme.font
        let baseline = (Theme.lineHeight + font.descender).rounded()
        var flash = 0.0
        if let m = d.foldMotion, let f = m.flashStart { flash = max(0, 1 - (ProcessInfo.processInfo.systemUptime - f) / FoldMotion.flashDuration(m.kind)) }
        let flashFill = NSColor(editorHex: FoldMotion.braceFlashFill, alpha: CGFloat(FoldMotion.braceFlashOpacity * flash))
        for (line, f) in d.foldedLines {
            guard let lr = lineIndex.range(ofLine: line), let r = lineRect(line), r.insetBy(dx: 0, dy: -1).intersects(rect) else { continue }
            var headX = textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 0)
            if f.headEnd > 0, let seg = segmentRects(NSRange(location: lr.location + f.headEnd - 1, length: 1)).first { headX = seg.maxX }
            let b = EditorFolding.tokenBox(x: Double(headX), lineHeight: Double(Theme.lineHeight))
            let box = NSRect(x: b.x, y: r.minY + b.y, width: b.width, height: b.height)
            NSColor(editorHex: EditorFolding.tokenFill(dark: dark)).setFill()
            NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2).fill()
            NSColor(editorHex: EditorFolding.tokenDots(dark: dark)).setFill()
            let dot = CGFloat(EditorFolding.tokenDotDiameter)
            for c in EditorFolding.dotCentres(box: (Double(box.minX), Double(box.minY), Double(box.width), Double(box.height))) {
                NSBezierPath(ovalIn: NSRect(x: c.x - dot / 2, y: c.y - dot / 2, width: dot, height: dot)).fill()
            }
            // The closing brace and the rest of its line, in its colours.
            guard !f.tail.isEmpty, let er = lineIndex.range(ofLine: f.endLine), let storage = textStorage else { continue }
            let tailRange = NSRange(location: er.location + f.tailStart, length: (f.tail as NSString).length)
            let tailX = CGFloat(EditorFolding.tailX(tokenStart: Double(headX)))
            if flash > 0, d.foldMotion?.flashTailLines.contains(line) == true {
                flashFill.setFill()
                let w = ("}" as NSString).size(withAttributes: [.font: font]).width
                NSBezierPath(roundedRect: NSRect(x: tailX - 1, y: r.minY + 1, width: w + 2, height: Theme.lineHeight - 2), xRadius: 2, yRadius: 2).fill()
            }
            guard NSMaxRange(tailRange) <= storage.length, NSMaxRange(tailRange) <= ns.length else { continue }
            let tail = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: tailRange))
            tail.removeAttribute(.paragraphStyle, range: NSRange(location: 0, length: tail.length))
            tail.draw(at: NSPoint(x: tailX, y: r.minY + baseline - font.ascender))
        }
        if flash > 0, let m = d.foldMotion {
            flashFill.setFill()
            for range in m.flashRanges {
                for seg in segmentRects(range) where seg.intersects(rect) {
                    NSBezierPath(roundedRect: seg.insetBy(dx: -1, dy: 1), xRadius: 2, yRadius: 2).fill()
                }
            }
        }
    }

    /// Find matches, or the instances of the symbol at the insertion point:
    /// thin rounded boxes with no fill (P-072, row 227).
    func drawMatches(in rect: NSRect) {
        guard owner?.isShowingRenameBoxes != true else { return }
        let instances = owner?.showsSymbolInstances == true
        let radius = CGFloat(EditorAnnotationLook.instanceCorner)
        for m in findMatches {
            if instances {
                Theme.textColor.withAlphaComponent(CGFloat(EditorAnnotationLook.instanceOutlineInk)).setStroke()
                for r in segmentRects(m) where r.intersects(rect) {
                    let p = NSBezierPath(roundedRect: r.insetBy(dx: -1.5, dy: 0.5), xRadius: radius, yRadius: radius)
                    p.lineWidth = CGFloat(EditorAnnotationLook.instanceOutlineWidth)
                    p.stroke()
                }
                continue
            }
            let isCurrent = m == currentFindMatch
            (isCurrent ? NSColor.systemYellow : NSColor.systemYellow.withAlphaComponent(0.3)).setFill()
            for r in segmentRects(m) where r.intersects(rect) {
                NSBezierPath(roundedRect: r.insetBy(dx: -1, dy: 0), xRadius: 2, yRadius: 2).fill()
            }
        }
    }
}

extension SourceEditorController {
    /// Tests: force the fold motion on (true) or off (false); nil follows
    /// Reduce Motion and runs only in a window on screen.
    public static var foldMotionOverride: Bool?

    /// The symbol's instances are what the find matches show now.
    var showsSymbolInstances: Bool { symbolCache.highlighted != nil }

    /// The folded lines as drawn (tests): first line → (head end, tail).
    public var foldedLineLayout: [Int: EditorFolding.FoldedLine] { displayState.foldedLines }
    /// The fold motion in flight (tests): its progress, nil when none.
    public var foldMotionProgress: Double? { displayState.foldMotion.map { $0.flashStart == nil ? $0.overlay.progress : 1 } }

    /// Before the folds change: what the motion needs from the old layout.
    func foldsWillChange() -> (folded: Set<Int>, open: NSImage?, blocks: [FoldMotion.Block]) {
        finishFoldMotion()
        let old = displayState.foldMotionFolded
        guard old != foldedStarts, foldMotionEnabled, let picture = editorPicture() else { return (old, nil, []) }
        // A fold: the bodies as the open layout (still the current one) has them.
        let added = foldedStarts.subtracting(old)
        guard !added.isEmpty else { return (old, picture, []) }
        let probe = FoldMotionView(frame: scrollView.bounds)
        scrollView.addSubview(probe)
        let blocks = motionBlocks(added, overlay: probe)
        probe.removeFromSuperview()
        return (old, picture, blocks)
    }

    /// After the folds changed (`applyFolds`): the drawn layout, the caret,
    /// the ribbon's hover and the motion.
    func foldsDidChange(_ before: (folded: Set<Int>, open: NSImage?, blocks: [FoldMotion.Block])) {
        let d = displayState
        let regions = allFoldRegions
        let lines = EditorFolding.foldedLines(regions: regions, folded: foldedStarts, text: textView.string, language: language)
        let changedLines = lines != d.foldedLines
        d.foldedLines = lines
        d.foldMotionFolded = foldedStarts
        gutter.ribbonRegions = regions.filter { $0.kind == .braces }
        if gutter.onRibbonHover == nil {
            gutter.onRibbonHover = { [weak self] line in self?.ribbonHovered(line) }
        }
        // The text a token covers is hidden again only when the folds moved.
        if changedLines { applyRenderingColors(code: fileURL != nil && displayLanguage.isCode) }
        textView.needsDisplay = true
        guard before.folded != foldedStarts else { return }
        // P-057: the caret stays on the fold line.
        let caret = textView.selectedRange()
        let line = textView.lineIndex.line(at: caret.location)
        if hiddenLines.contains(line), let r = regions.filter({ foldedStarts.contains($0.startLine) && $0.hiddenLines.contains(line) })
            .min(by: { $0.startLine < $1.startLine }), let f = d.foldedLines[r.startLine], let start = textView.lineIndex.range(ofLine: r.startLine) {
            textView.setSelectedRange(NSRange(location: start.location + f.headEnd, length: 0))
        }
        startFoldMotion(from: before.folded, openBefore: before.open, openBlocks: before.blocks)
    }

    /// Hides the text a fold token covers: after the opening brace on each
    /// folded line (a clear rendering colour).
    func hideFoldedText() {
        guard let tlm = textView.textLayoutManager, let tcm = tlm.textContentManager else { return }
        for (line, f) in displayState.foldedLines {
            guard let r = textView.lineIndex.range(ofLine: line) else { continue }
            var end = NSMaxRange(r)
            let ns = textView.string as NSString
            while end > r.location, end <= ns.length, [10, 13].contains(ns.character(at: end - 1)) { end -= 1 }
            let from = r.location + f.headEnd
            guard end > from, let a = tcm.location(tcm.documentRange.location, offsetBy: from), let b = tcm.location(a, offsetBy: end - from),
                  let tr = NSTextRange(location: a, end: b) else { continue }
            tlm.addRenderingAttribute(.foregroundColor, value: NSColor.clear, for: tr)
        }
    }

    // MARK: The ribbon's hover

    func ribbonHovered(_ line: Int?) {
        let region = line.flatMap { EditorFolding.hoverRegion(allFoldRegions, line: $0) }
        displayState.ribbonHover = region
        gutter.ribbonHover = region.map { $0.startLine...$0.endLine }
    }

    // MARK: The motion (P-058)

    var foldMotionEnabled: Bool {
        if let o = Self.foldMotionOverride { return o }
        guard let w = view.window, w.isVisible, w.occlusionState.contains(.visible) else { return false }
        return !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// The editor's scroll view (gutter and text) as drawn now.
    func editorPicture() -> NSImage? {
        let v = scrollView
        guard v.bounds.width > 1, v.bounds.height > 1, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
        v.cacheDisplay(in: v.bounds, to: rep)
        let image = NSImage(size: v.bounds.size)
        image.addRepresentation(rep)
        return image
    }

    /// The bodies of the regions in `starts` as the open layout shows them,
    /// in the scroll view's (flipped) coordinates.
    func motionBlocks(_ starts: Set<Int>, overlay: NSView) -> [FoldMotion.Block] {
        var out: [FoldMotion.Block] = []
        for r in allFoldRegions where starts.contains(r.startLine) {
            let lines = r.hiddenLines
            guard let a = textView.lineRect(lines.lowerBound), let b = textView.lineRect(lines.upperBound) else { continue }
            let top = overlay.convert(a, from: textView).minY
            let bottom = overlay.convert(b, from: textView).minY + b.height
            // An outer region already moves an inner one.
            if out.contains(where: { Double(top) >= $0.top && Double(bottom) <= $0.top + $0.height }) { continue }
            out.removeAll { $0.top >= Double(top) && $0.top + $0.height <= Double(bottom) }
            out.append(FoldMotion.Block(top: Double(top), height: Double(bottom - top)))
        }
        return out.sorted { $0.top < $1.top }
    }

    func startFoldMotion(from old: Set<Int>, openBefore: NSImage?, openBlocks: [FoldMotion.Block]) {
        let added = foldedStarts.subtracting(old), removed = old.subtracting(foldedStarts)
        let folding = !added.isEmpty
        let changed = folding ? added : removed
        guard !changed.isEmpty, let before = openBefore, foldMotionEnabled, let after = editorPicture() else { return }
        let overlay = FoldMotionView(frame: scrollView.bounds)
        overlay.autoresizingMask = [.width, .height]
        let kind: FoldMotion.Kind = changed.count > 1 ? (folding ? .foldMethods : .unfoldMethods) : (folding ? .fold : .unfold)
        // The blocks in the open layout: before a fold (the regions were
        // open then), now for an unfold.
        let blocks: [FoldMotion.Block]
        if folding {
            blocks = openBlocks
        } else {
            scrollView.addSubview(overlay)
            blocks = motionBlocks(changed, overlay: overlay)
            overlay.removeFromSuperview()
        }
        guard !blocks.isEmpty else { return }
        let state = FoldMotionState(kind: kind, folding: folding, start: ProcessInfo.processInfo.systemUptime,
                                    open: folding ? before : after, closed: folding ? after : before, blocks: blocks, overlay: overlay)
        overlay.state = state
        overlay.progress = 0
        scrollView.addSubview(overlay)
        displayState.foldMotion = state
        // The braces to flash: `{` of each region, its `}` when it shows.
        let ns = textView.string as NSString
        for s in changed {
            guard let f = displayState.foldedLines[s] ?? foldedLineOpen(s), let lr = textView.lineIndex.range(ofLine: s) else { continue }
            if f.headEnd > 0 { state.flashRanges.append(NSRange(location: lr.location + f.headEnd - 1, length: 1)) }
            if folding { state.flashTailLines.append(s) } else if let er = textView.lineIndex.range(ofLine: f.endLine), er.location + f.tailStart < ns.length, !f.tail.isEmpty {
                state.flashRanges.append(NSRange(location: er.location + f.tailStart, length: 1))
            }
        }
        let timer = Timer(timeInterval: Motion.frame, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stepFoldMotion() }
        }
        RunLoop.main.add(timer, forMode: .common)
        state.timer = timer
    }

    /// The folded-line layout a region would have (an unfolded one).
    func foldedLineOpen(_ start: Int) -> EditorFolding.FoldedLine? {
        guard let r = allFoldRegions.first(where: { $0.startLine == start }) else { return nil }
        return EditorFolding.foldedLines(regions: [r], folded: [start], text: textView.string, language: language)[start]
    }

    /// Draws the motion `elapsed` seconds after its start (nil: now).
    public func stepFoldMotion(elapsed: TimeInterval? = nil) {
        guard let m = displayState.foldMotion else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let t = elapsed ?? (now - m.start)
        if m.flashStart == nil {
            if t < m.curve.total {
                m.overlay.progress = m.curve.progress(elapsed: t)
                return
            }
            m.overlay.removeFromSuperview()
            m.flashStart = elapsed.map { now - max(0, $0 - m.curve.total) } ?? now
            textView.needsDisplay = true
            return
        }
        textView.needsDisplay = true
        if t >= m.curve.total + FoldMotion.flashDuration(m.kind) { finishFoldMotion() }
    }

    /// Ends a motion at once (a new fold, an edit).
    func finishFoldMotion() {
        guard let m = displayState.foldMotion else { return }
        m.timer?.invalidate()
        m.overlay.removeFromSuperview()
        displayState.foldMotion = nil
        textView.needsDisplay = true
    }
}
