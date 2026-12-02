import AppKit
import YcodeIDECore

/// The minimap's landmarks in the macOS editor (beta 6, B6-TEXT;
/// `parity-inventory.md` P-056; `MinimapLandmarks`): a layer over the
/// minimap that draws each MARK's title in bold under a rule, exposes every
/// mark comment and declaration as a "Minimap Landmark" accessibility element, shows
/// a chip (kind tile and name) left of the minimap 171 ms after the pointer
/// rests on a landmark's bar and highlights the bar, scrolls to a click in
/// about 210 ms, and moves the text with the visible region's box when it
/// is dragged (the pointer's travel at 1/6 scale).
///
/// The layer reaches left of the minimap for the chip; only its minimap
/// part takes the pointer.
@MainActor
final class MinimapLandmarkView: NSView {
    weak var minimap: MinimapView?
    weak var editor: SourceEditorController?
    var landmarks: [MinimapLandmarks.Landmark] = [] { didSet { if oldValue != landmarks { rebuildAccessibility(); needsDisplay = true } } }
    /// Each line's first minimap row (index: 1-based line − 1).
    var lineRows: [Int] = []
    /// The landmark under the pointer, and whether its chip shows.
    private(set) var hovered: MinimapLandmarks.Landmark?
    private(set) var chipShown = false
    private var hoverTimer: Timer?
    /// A drag of the visible region's box: the text's top and the pointer
    /// at the press.
    private var drag: (top: CGFloat, y: CGFloat)?
    /// The click's scroll in flight.
    private var scrollAnimation: (from: CGFloat, to: CGFloat, start: TimeInterval, timer: Timer)?
    /// Room left of the minimap for the chip.
    static let chipRoom: CGFloat = 360

    override var isFlipped: Bool { true }

    /// The minimap's part of this view (it sits at the right).
    var minimapRect: NSRect {
        let w = minimap?.bounds.width ?? 0
        return NSRect(x: bounds.width - w, y: 0, width: w, height: bounds.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let sv = superview else { return nil }
        let p = convert(point, from: sv)
        return minimapRect.contains(p) ? self : nil
    }

    // MARK: Geometry

    func row(ofLine line: Int) -> Int { lineRows.indices.contains(line - 1) ? lineRows[line - 1] : max(0, line - 1) }

    /// A minimap row's top in this view.
    func y(ofRow row: Int) -> CGFloat {
        guard let m = minimap else { return 0 }
        return m.contentTop - m.offset + m.textTopInset * m.scale + CGFloat(row) * m.pitch
    }

    func row(atY y: CGFloat) -> Int {
        guard let m = minimap else { return 0 }
        return Int(floor((y - (m.contentTop - m.offset + m.textTopInset * m.scale)) / m.pitch))
    }

    func barRect(_ l: MinimapLandmarks.Landmark) -> NSRect {
        let r = minimapRect
        let sep = CGFloat(EditorMetrics.minimapSeparator)
        return NSRect(x: r.minX + sep, y: y(ofRow: row(ofLine: l.line)) - 0.5, width: r.width - sep, height: (minimap?.pitch ?? 3))
    }

    /// The visible region's box in this view.
    var boxRect: NSRect {
        guard let m = minimap else { return .zero }
        let r = minimapRect
        return NSRect(x: r.minX, y: m.contentTop - m.offset + m.visibleTop * m.scale, width: r.width, height: m.visibleHeight * m.scale)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let m = minimap, !m.isHidden else { return }
        let r = minimapRect
        let sep = CGFloat(EditorMetrics.minimapSeparator)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: r).addClip()
        let font = NSFont.boldSystemFont(ofSize: CGFloat(MinimapLandmarks.titleFontSize))
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor.withAlphaComponent(CGFloat(MinimapLandmarks.titleInk))]
        for l in landmarks where l.isMark {
            let y = self.y(ofRow: row(ofLine: l.line))
            guard y > -20, y < bounds.height + 4 else { continue }
            // The section's rule, then the title over the MARK line's bars.
            NSColor.separatorColor.setFill()
            NSRect(x: r.minX + sep, y: y - 1, width: r.width - sep, height: CGFloat(MinimapLandmarks.ruleHeight)).fill()
            guard !l.title.isEmpty else { continue }
            let s = l.title as NSString
            let size = s.size(withAttributes: attrs)
            let x = r.minX + sep + CGFloat(EditorMetrics.minimapTextInset)
            Theme.backgroundColor.setFill()
            NSRect(x: r.minX + sep, y: y, width: r.width - sep, height: ceil(size.height) + CGFloat(MinimapLandmarks.titleTopPad)).fill()
            s.draw(with: NSRect(x: x, y: y + CGFloat(MinimapLandmarks.titleTopPad), width: max(0, r.maxX - x - 2), height: size.height),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
        }
        // The issues' marks (`editor-depth-observed.md` §10), one row each.
        if let tv = editor?.textView, tv.showsIssues {
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            for (line, list) in tv.issues {
                let error = list.contains { $0.severity == .error }
                NSColor(editorHex: EditorAnnotationLook.minimapMark(error: error, dark: dark), alpha: CGFloat(EditorAnnotationLook.minimapMarkOpacity)).setFill()
                NSRect(x: r.minX + sep, y: y(ofRow: row(ofLine: line)) - 0.5, width: r.width - sep, height: (minimap?.pitch ?? 3)).fill()
            }
        }
        if let h = hovered, chipShown {
            NSColor.labelColor.withAlphaComponent(CGFloat(MinimapLandmarks.hoverBarShade)).setFill()
            barRect(h).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        if let h = hovered, chipShown { drawChip(h) }
    }

    /// The chip: the kind's tile and the name, left of the minimap at the bar.
    func chipRect(_ l: MinimapLandmarks.Landmark) -> NSRect {
        let font = NSFont.systemFont(ofSize: CGFloat(MinimapLandmarks.chipFontSize))
        let w = (l.title as NSString).size(withAttributes: [.font: font]).width
        let pad = CGFloat(MinimapLandmarks.chipPadding), tile = CGFloat(MinimapLandmarks.chipTile)
        let tileW = tile + pad   // a kind tile, or a MARK's flag
        let width = min(Self.chipRoom - 8, pad + tileW + ceil(w) + pad)
        let h = CGFloat(MinimapLandmarks.chipHeight)
        let bar = barRect(l)
        let y = min(max(0, bar.midY - h / 2), bounds.height - h)
        return NSRect(x: minimapRect.minX - CGFloat(MinimapLandmarks.chipGapToMinimap) - width, y: y, width: width, height: h)
    }

    private func drawChip(_ l: MinimapLandmarks.Landmark) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let r = chipRect(l)
        let corner = CGFloat(MinimapLandmarks.chipCorner)
        let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: corner, yRadius: corner)
        NSColor(editorHex: MinimapLandmarks.chipFill(dark: dark)).setFill()
        path.fill()
        NSColor(editorHex: MinimapLandmarks.chipOutline(dark: dark)).setStroke()
        path.stroke()
        let pad = CGFloat(MinimapLandmarks.chipPadding), tile = CGFloat(MinimapLandmarks.chipTile)
        var x = r.minX + pad
        if let t = MinimapLandmarks.tile(l.kind) {
            let tr = NSRect(x: x, y: r.midY - tile / 2, width: tile, height: tile)
            NSColor(editorHex: t.fill).setFill()
            NSBezierPath(roundedRect: tr, xRadius: 3, yRadius: 3).fill()
            let la: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 9), .foregroundColor: NSColor.white]
            let ls = (t.letter as NSString).size(withAttributes: la)
            (t.letter as NSString).draw(at: NSPoint(x: tr.midX - ls.width / 2, y: tr.midY - ls.height / 2), withAttributes: la)
            x += tile + pad
        } else {
            // A MARK: a flag (Ycode's own drawing).
            let f = MinimapLandmarks.flagPath(x: Double(x), y: Double(r.midY - tile / 2), size: Double(tile))
            let flag = NSBezierPath()
            flag.move(to: NSPoint(x: f.pole.x0, y: f.pole.y0))
            flag.line(to: NSPoint(x: f.pole.x0, y: f.pole.y1))
            flag.lineWidth = 1.2
            NSColor.labelColor.setStroke()
            flag.stroke()
            let cloth = NSBezierPath()
            cloth.move(to: NSPoint(x: f.cloth[0].x, y: f.cloth[0].y))
            for p in f.cloth.dropFirst() { cloth.line(to: NSPoint(x: p.x, y: p.y)) }
            cloth.close()
            NSColor.labelColor.setFill()
            cloth.fill()
            x += tile + pad
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: CGFloat(MinimapLandmarks.chipFontSize)), .foregroundColor: NSColor.labelColor]
        let size = (l.title as NSString).size(withAttributes: attrs)
        (l.title as NSString).draw(with: NSRect(x: x, y: r.midY - size.height / 2, width: r.maxX - pad - x, height: size.height),
                                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
    }

    // MARK: Hover

    /// One tracking area over the whole layer that follows its visible
    /// rectangle (`.inVisibleRect`), added when the layer joins a window.
    /// The layer used to add its area only in `updateTrackingAreas`, which
    /// AppKit calls only for views that already have one, so the layer
    /// never had any and a real pointer resting on a landmark showed no
    /// chip (fix round 1). The area is active whether or not the window is
    /// key. `hover(at:)` keeps only points over the minimap.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installTrackingArea()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        installTrackingArea()
    }

    func installTrackingArea() {
        for t in trackingAreas where t.owner === self { removeTrackingArea(t) }
        guard window != nil else { return }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseMoved(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hover(at: nil) }

    /// The pointer at `p` (nil: it left): a landmark's chip after the delay.
    func hover(at p: NSPoint?) {
        let hit = p.flatMap { minimapRect.contains($0) ? MinimapLandmarks.landmark(atRow: row(atY: $0.y), in: landmarks, rowOfLine: row(ofLine:)) : nil }
        guard hit != hovered else { return }
        hovered = hit
        hoverTimer?.invalidate()
        hoverTimer = nil
        if chipShown { chipShown = false; needsDisplay = true }
        guard hit != nil else { return }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: MinimapLandmarks.hoverDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.showChip() }
        }
    }

    /// Shows the hovered landmark's chip (the timer, or a test).
    func showChip() {
        hoverTimer = nil
        guard hovered != nil else { return }
        chipShown = true
        needsDisplay = true
    }

    // MARK: Click and drag

    override func scrollWheel(with event: NSEvent) {
        if let t = minimap?.scrollTarget { t.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }

    override func mouseDown(with event: NSEvent) { press(at: convert(event.locationInWindow, from: nil)) }
    override func mouseDragged(with event: NSEvent) { dragged(to: convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) { endDrag() }
    func endDrag() { drag = nil }

    /// A press: in the visible region's box it starts a drag; elsewhere the
    /// text scrolls so the point is in the middle, in about 210 ms.
    func press(at p: NSPoint) {
        guard let e = editor, let m = minimap else { return }
        if boxRect.contains(p) {
            drag = (e.textTop, p.y)
            return
        }
        let docY = (p.y - m.contentTop + m.offset) / m.scale - m.textTopInset
        let target = e.clampedTextTop(CGFloat(MinimapLandmarks.clickTop(documentY: Double(docY), viewHeight: Double(e.textVisibleHeight))))
        animateScroll(to: target)
        drag = (target, p.y)
    }

    func dragged(to p: NSPoint) {
        guard let d = drag, let e = editor, let m = minimap else { return }
        stopScrollAnimation()
        let top = MinimapLandmarks.dragTop(startTop: Double(d.top), startPointer: Double(d.y), pointer: Double(p.y), scale: Double(m.scale))
        e.setTextTop(e.clampedTextTop(CGFloat(top)))
    }

    func animateScroll(to target: CGFloat) {
        guard let e = editor else { return }
        stopScrollAnimation()
        let from = e.textTop
        guard abs(target - from) > 0.5 else { return }
        let timer = Timer(timeInterval: Motion.frame, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stepScroll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        scrollAnimation = (from, target, ProcessInfo.processInfo.systemUptime, timer)
    }

    /// The click's scroll `elapsed` seconds in (nil: now); tests step it.
    func stepScroll(elapsed: TimeInterval? = nil) {
        guard let a = scrollAnimation, let e = editor else { return }
        let t = elapsed ?? (ProcessInfo.processInfo.systemUptime - a.start)
        let c = MinimapLandmarks.clickScroll
        let p = c.progress(elapsed: t + c.delay)
        e.setTextTop(a.from + (a.to - a.from) * CGFloat(p))
        if t >= c.duration { stopScrollAnimation() }
    }

    var isScrolling: Bool { scrollAnimation != nil }

    func stopScrollAnimation() {
        scrollAnimation?.timer.invalidate()
        scrollAnimation = nil
    }

    // MARK: Accessibility

    private var elements: [NSAccessibilityElement] = []

    private func rebuildAccessibility() {
        elements = landmarks.map { l in
            let el = NSAccessibilityElement()
            el.setAccessibilityRole(.button)
            el.setAccessibilityRoleDescription(MinimapLandmarks.accessibilityRoleDescription)
            el.setAccessibilityLabel(l.title.isEmpty ? "MARK" : l.title)
            el.setAccessibilityParent(self)
            return el
        }
    }

    override func isAccessibilityElement() -> Bool { false }

    override func accessibilityChildren() -> [Any]? {
        for (el, l) in zip(elements, landmarks) { el.setAccessibilityFrameInParentSpace(barRect(l)) }
        return elements
    }

    /// The landmarks' accessibility descriptions (tests).
    var accessibilityLandmarks: [(role: String, label: String)] {
        elements.map { ($0.accessibilityRoleDescription() ?? "", $0.accessibilityLabel() ?? "") }
    }
}

extension SourceEditorController {
    /// The text's scroll position (the top of the visible text, under the
    /// content insets) and the visible height.
    var textTop: CGFloat {
        let clip = scrollView.contentView
        return clip.bounds.minY + scrollView.contentInsets.top
    }

    var textVisibleHeight: CGFloat {
        let clip = scrollView.contentView
        let insets = scrollView.contentInsets
        return max(0, clip.bounds.height - insets.top - insets.bottom)
    }

    func clampedTextTop(_ top: CGFloat) -> CGFloat {
        let clip = scrollView.contentView
        let insets = scrollView.contentInsets
        let maxTop = max(0, textView.frame.height - clip.bounds.height + insets.bottom + insets.top)
        return min(maxTop, max(0, top))
    }

    func setTextTop(_ top: CGFloat) {
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: top - scrollView.contentInsets.top))
        scrollView.reflectScrolledClipView(clip)
    }

    /// The landmark layer over the minimap, made on first use.
    var minimapLandmarkView: MinimapLandmarkView {
        if let v = displayState.minimapLandmarks { return v }
        let v = MinimapLandmarkView()
        v.minimap = minimap
        v.editor = self
        v.translatesAutoresizingMaskIntoConstraints = false
        if let parent = minimap.superview {
            parent.addSubview(v, positioned: .above, relativeTo: minimap)
            NSLayoutConstraint.activate([
                v.topAnchor.constraint(equalTo: minimap.topAnchor),
                v.bottomAnchor.constraint(equalTo: minimap.bottomAnchor),
                v.trailingAnchor.constraint(equalTo: minimap.trailingAnchor),
                v.leadingAnchor.constraint(equalTo: minimap.leadingAnchor, constant: -MinimapLandmarkView.chipRoom),
            ])
        }
        displayState.minimapLandmarks = v
        return v
    }

    /// The landmarks and each line's first minimap row, from the text.
    func updateMinimapLandmarks(columns: Int) {
        let v = minimapLandmarkView
        let text = textView.string
        v.landmarks = MinimapLandmarks.landmarks(in: text, language: language)
        v.lineRows = MinimapLandmarks.lineRows(text, columns: columns, tabWidth: Preferences.shared.tabWidth, wraps: Preferences.shared.wrapLines)
        v.isHidden = minimap.isHidden || minimapWidthValue == 0
        v.needsDisplay = true
    }

    /// The minimap's landmarks (tests).
    public var minimapLandmarkTitles: [String] { displayState.minimapLandmarks?.landmarks.map(\.title) ?? [] }
}
