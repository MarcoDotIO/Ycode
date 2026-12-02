import AppKit
import YcodeIDECore

/// The editor tab bar (P-063, P-032; `EditorTabBarStyle`): capsule tabs in
/// a recessed track, the selected one lighter with its × at the left end
/// and its pin at the right end; hovering another tab shows its × and pin
/// in one frame and, after 1.1 s, a rich tooltip (the name in bold, the
/// project glyph and the group path). ⌘W collapses the closed tab
/// (+70 → +320 ms, ease-out); a new selection moves the capsule in 5
/// frames. The bar is an accessibility tab group of tabs (A-S-076).
@MainActor
public final class EditorTabBarView: NSView {
    /// One tab as the bar shows it.
    public struct Item: Equatable {
        public var descriptor: EditorTabDescriptor
        public var toolTip: EditorTabToolTip?
        public init(descriptor: EditorTabDescriptor, toolTip: EditorTabToolTip? = nil) {
            self.descriptor = descriptor
            self.toolTip = toolTip
        }
    }

    public private(set) var items: [Item] = []
    public private(set) var selected = 0
    /// The tab under the pointer (its × and pin show).
    public private(set) var hovered: Int?
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onTogglePin: ((Int) -> Void)?
    /// The clock (tests step it).
    public var now: () -> Double = { CACurrentMediaTime() }
    /// Reduce Motion (the system's, or a test's override).
    public var reduceMotionOverride: Bool?
    var reduceMotion: Bool { reduceMotionOverride ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// A tab being closed: drawn collapsing where it was.
    struct Ghost {
        var index: Int
        var item: Item
        var width: Double
        var start: Double
    }
    private(set) var ghost: Ghost?
    /// The selected capsule's move: where it started and when.
    private var selectionMove: (x: Double, width: Double, start: Double)?
    private var ticker: Timer?
    private(set) var itemViews: [EditorTabItemView] = []
    private let toolTipView = EditorTabToolTipView()
    private var toolTipTimer: Timer?

    public override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel(EditorTabTitles.barAccessibilityLabel)
        identifier = NSUserInterfaceItemIdentifier("editor-tab-bar")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var isDark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    // MARK: Contents

    /// Shows `items` with `selected` selected. A changed selection moves
    /// the capsule (5 frames); a closing tab (`beginClose`) collapses.
    public func reload(_ items: [Item], selected: Int) {
        let oldSelectedFrame = itemViews.indices.contains(self.selected) && !itemViews.isEmpty ? selectionFrame() : nil
        let selectionChanged = selected != self.selected || items.count != self.items.count
        self.items = items
        self.selected = max(0, min(selected, items.count - 1))
        if hovered.map({ $0 >= items.count }) == true { hovered = nil }
        rebuildItemViews()
        if selectionChanged, let old = oldSelectedFrame, ghost == nil, !reduceMotion, window != nil {
            selectionMove = (old.x, old.width, now())
            startTicking()
        }
        needsLayout = true
        needsDisplay = true
    }

    /// Starts the collapse of tab `index` (call before the reload without
    /// it): it keeps its place and narrows to nothing.
    public func beginClose(at index: Int) {
        guard items.indices.contains(index), bounds.width > 0, !reduceMotion else { return }
        let f = EditorTabBarStyle.tabFrame(index, count: items.count, trackWidth: trackRect.width)
        ghost = Ghost(index: index, item: items[index], width: f.width, start: now())
        startTicking()
    }

    private func rebuildItemViews() {
        let n = items.count
        while itemViews.count > n { itemViews.removeLast().removeFromSuperview() }
        while itemViews.count < n {
            let v = EditorTabItemView(bar: self)
            addSubview(v)
            itemViews.append(v)
        }
        for (i, v) in itemViews.enumerated() {
            v.index = i
            v.item = items[i]
            v.isSelectedTab = i == selected
            v.updateControls(hovered: hovered == i)
        }
        setAccessibilityChildren(itemViews)
    }

    // MARK: Geometry

    /// The track: inset 8.5 from the sides, centred in the bar.
    var trackRect: NSRect {
        let s = EditorTabBarStyle.self
        return NSRect(x: s.trackInset, y: s.trackTop, width: max(0, Double(bounds.width) - 2 * s.trackInset), height: s.trackHeight)
    }

    /// Each tab's frame in the bar (the ghost, while it collapses, keeps
    /// its narrowing room at its index), and the ghost's.
    func frames(at t: Double) -> (tabs: [NSRect], ghost: NSRect?) {
        let s = EditorTabBarStyle.self
        let track = trackRect
        let pad = (s.trackHeight - s.tabHeight) / 2
        let y = Double(track.minY) + pad
        var widths = Array(repeating: 0.0, count: items.count)
        var ghostWidth: Double?
        if let g = ghost {
            let gw = EditorTabMotion.closingWidth(g.width, at: t - g.start, reduceMotion: reduceMotion)
            ghostWidth = gw
            let n = Double(max(1, items.count))
            let room = max(0, Double(track.width) - 2 * pad - gw - (n - 1 + (gw > 0 ? 1 : 0)) * s.tabSpacing)
            widths = widths.map { _ in room / n }
        } else {
            for i in widths.indices { widths[i] = s.tabFrame(i, count: items.count, trackWidth: Double(track.width)).width }
        }
        var x = Double(track.minX) + pad
        var out: [NSRect] = []
        var ghostRect: NSRect?
        for i in 0...items.count {
            if let g = ghost, g.index == i, let gw = ghostWidth {
                ghostRect = NSRect(x: x, y: y, width: gw, height: s.tabHeight)
                if gw > 0 { x += gw + s.tabSpacing }
            }
            guard i < items.count else { break }
            out.append(NSRect(x: x, y: y, width: widths[i], height: s.tabHeight))
            x += widths[i] + s.tabSpacing
        }
        return (out, ghostRect)
    }

    /// The selected capsule's frame now (moving after a new selection).
    func selectionFrame() -> (x: Double, width: Double) {
        let f = frames(at: now()).tabs
        guard f.indices.contains(selected) else { return (0, 0) }
        let target = f[selected]
        guard let m = selectionMove else { return (Double(target.minX), Double(target.width)) }
        let t = now() - m.start
        return (EditorTabMotion.selectionX(from: m.x, to: Double(target.minX), at: t, reduceMotion: reduceMotion),
                EditorTabMotion.selectionX(from: m.width, to: Double(target.width), at: t, reduceMotion: reduceMotion))
    }

    public override func layout() {
        super.layout()
        let f = frames(at: now())
        for (v, r) in zip(itemViews, f.tabs) { v.frame = r }
        toolTipView.layoutIfShown(in: self)
    }

    // MARK: Motion

    private func startTicking() {
        guard ticker == nil else { return }
        let t = Timer(timeInterval: Motion.frame, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    /// One display frame of the collapse and the capsule's move.
    public func tick() {
        let t = now()
        if let g = ghost, t - g.start >= EditorTabMotion.close.end { ghost = nil }
        if let m = selectionMove, t - m.start >= EditorTabMotion.selectionMove.end { selectionMove = nil }
        if ghost == nil && selectionMove == nil { ticker?.invalidate(); ticker = nil }
        needsLayout = true
        needsDisplay = true
    }

    /// Whether the bar is still moving (tests).
    public var isAnimating: Bool { ghost != nil || selectionMove != nil }

    // MARK: Drawing

    public override func draw(_ dirtyRect: NSRect) {
        let s = EditorTabBarStyle.self
        Self.color(s.barEdgeColor(dark: isDark)).setFill()   // the bar's band (§3)
        bounds.fill()
        let track = trackRect
        Self.color(s.trackColor(dark: isDark)).setFill()
        NSBezierPath(roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2).fill()
        if items.indices.contains(selected), let fill = s.tabFill(dark: isDark, selected: true) {
            let f = selectionFrame()
            let r = NSRect(x: f.x, y: Double(track.minY) + (s.trackHeight - s.tabHeight) / 2, width: f.width, height: s.tabHeight)
            Self.color(fill).setFill()
            NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        }
        if let g = ghost, let r = frames(at: now()).ghost, r.width > 1 {
            // The closing tab's title, clipped to its narrowing room.
            NSGraphicsContext.saveGraphicsState()
            r.clip()
            EditorTabItemView.drawContent(g.item, in: r, selected: false, dark: isDark, flipped: true, controlsShown: false)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    static func color(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    // MARK: Hover and tooltip

    /// Sets the hovered tab (the tab views' tracking areas; tests too).
    public func hover(_ i: Int?) {
        guard hovered != i else { return }
        hovered = i
        for (k, v) in itemViews.enumerated() { v.updateControls(hovered: k == i) }
        toolTipTimer?.invalidate()
        toolTipTimer = nil
        toolTipView.hide(after: TooltipTiming.hold)
        guard let i, items.indices.contains(i), items[i].toolTip != nil else { return }
        let t = Timer(timeInterval: TooltipTiming.tabDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.showToolTip(for: i) }
        }
        RunLoop.main.add(t, forMode: .common)
        toolTipTimer = t
    }

    /// Shows tab `i`'s rich tooltip under the pointer (the timer, or tests).
    public func showToolTip(for i: Int) {
        guard items.indices.contains(i), let tip = items[i].toolTip, itemViews.indices.contains(i) else { return }
        let pointer = window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) } ?? NSPoint(x: itemViews[i].frame.midX, y: itemViews[i].frame.midY)
        toolTipView.show(tip, below: pointer, in: self)
    }

    /// The tooltip, while shown (tests).
    public var shownToolTip: EditorTabToolTip? { toolTipView.superview == nil ? nil : toolTipView.tip }

    // MARK: Actions from the tab views

    func clicked(_ i: Int) {
        toolTipView.hide(after: 0)
        onSelect?(i)
    }
    func closeClicked(_ i: Int) { onClose?(i) }
    func pinClicked(_ i: Int) { onTogglePin?(i) }
}

/// One tab: its glyph and title (centred), the × at its left end and the
/// pin at its right end when shown. An accessibility tab (a radio button
/// with the tab subrole), selected when it is the bar's selection.
@MainActor
final class EditorTabItemView: NSView {
    weak var bar: EditorTabBarView?
    var index = 0
    var item = EditorTabBarView.Item(descriptor: EditorTabDescriptor(content: .empty)) {
        didSet {
            setAccessibilityLabel(item.descriptor.title)
            needsDisplay = true
        }
    }
    var isSelectedTab = false { didSet { needsDisplay = true } }
    let closeButton: TabCloseButton
    let pinButton = NSButton()
    private var area: NSTrackingArea?

    init(bar: EditorTabBarView) {
        self.bar = bar
        closeButton = TabCloseButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: EditorTabTitles.closeButton) ?? NSImage(),
                                     target: nil, action: nil)
        super.init(frame: .zero)
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.isBordered = false
        closeButton.identifier = NSUserInterfaceItemIdentifier("tab-close")
        closeButton.toolTip = nil
        closeButton.setAccessibilityLabel(EditorTabTitles.closeButton)
        pinButton.isBordered = false
        pinButton.title = ""
        pinButton.identifier = NSUserInterfaceItemIdentifier("tab-pin")
        pinButton.target = self
        pinButton.action = #selector(pinClicked)
        pinButton.imagePosition = .imageOnly
        for b in [closeButton, pinButton] { addSubview(b) }
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilitySubrole(NSAccessibility.Subrole(rawValue: "AXTabButton"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func accessibilityValue() -> Any? { isSelectedTab ? 1 : 0 }
    override func isAccessibilitySelected() -> Bool { isSelectedTab }
    override func accessibilityPerformPress() -> Bool { bar?.clicked(index); return true }

    /// The × and the pin: shown on the selected tab and the hovered one;
    /// a pinned tab always shows its pin (`reference-ui-2.md` §8).
    func updateControls(hovered: Bool) {
        let shown = EditorTabHoverControls.shows(selected: isSelectedTab, hovered: hovered)
        closeButton.isHidden = !shown
        let pinned = item.descriptor.isPinned
        pinButton.isHidden = !(shown || pinned)
        pinButton.image = Self.pinImage(filled: pinned)
        pinButton.setAccessibilityLabel(pinned ? EditorTabTitles.pinned : "Pin Tab")
        pinButton.contentTintColor = .secondaryLabelColor
        controlsShown = shown
        needsDisplay = true
        needsLayout = true
    }

    private(set) var controlsShown = false

    /// The pin (`EditorTabPinGlyph`), a template image in the label's grey.
    static func pinImage(filled: Bool) -> NSImage {
        let side = CGFloat(EditorTabBarStyle.pinSide)
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { r in
            let p = NSBezierPath()
            for (i, pt) in EditorTabPinGlyph.outline.enumerated() {
                let q = NSPoint(x: CGFloat(pt.x) * r.width, y: CGFloat(pt.y) * r.height)
                if i == 0 { p.move(to: q) } else { p.line(to: q) }
            }
            p.close()
            NSColor.black.set()
            if filled {
                p.fill()
            } else {
                p.lineWidth = CGFloat(EditorTabPinGlyph.strokeWidth)
                p.lineJoinStyle = .round
                // Inside the box: the stroke's half width in from each edge.
                let k = (side - p.lineWidth) / side
                p.transform(using: AffineTransform(scaleByX: k, byY: k))
                p.transform(using: AffineTransform(translationByX: p.lineWidth / 2, byY: p.lineWidth / 2))
                p.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    override func layout() {
        super.layout()
        let s = EditorTabBarStyle.self, side = CGFloat(EditorTabStates.closeButtonSize)
        closeButton.frame = NSRect(x: CGFloat(s.closeCentreInset) - side / 2, y: (bounds.height - side) / 2, width: side, height: side)
        pinButton.frame = NSRect(x: bounds.width - CGFloat(s.pinCentreInset) - side / 2, y: (bounds.height - side) / 2, width: side, height: side)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    override func mouseEntered(with event: NSEvent) { bar?.hover(index) }
    override func mouseExited(with event: NSEvent) { if bar?.hovered == index { bar?.hover(nil) } }
    override func mouseDown(with event: NSEvent) { bar?.clicked(index) }

    @objc private func closeClicked() { bar?.closeClicked(index) }
    @objc private func pinClicked() { bar?.pinClicked(index) }

    override func draw(_ dirtyRect: NSRect) {
        Self.drawContent(item, in: bounds, selected: isSelectedTab, dark: effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua,
                         flipped: true, controlsShown: controlsShown || item.descriptor.isPinned)
    }

    /// The glyph and the title, centred in `r`, kept clear of the × and the
    /// pin; the title cut with an ellipsis when it does not fit.
    static func drawContent(_ item: EditorTabBarView.Item, in r: NSRect, selected: Bool, dark: Bool, flipped: Bool, controlsShown: Bool) {
        let s = EditorTabBarStyle.self
        let reserve = controlsShown ? CGFloat(s.closeCentreInset + EditorTabStates.closeButtonSize / 2) : 8
        let room = NSRect(x: r.minX + reserve, y: r.minY, width: max(0, r.width - 2 * reserve), height: r.height)
        guard room.width > 4 else { return }
        let label = EditorTabBarView.color(s.labelColor(dark: dark, selected: selected))
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: CGFloat(s.labelSize)), .foregroundColor: label, .paragraphStyle: para]
        let title = NSAttributedString(string: item.descriptor.title, attributes: attrs)
        let glyphW = CGFloat(s.glyphSide), gap = CGFloat(s.glyphToLabel)
        let textW = min(ceil(title.size().width), max(0, room.width - glyphW - gap))
        let total = glyphW + gap + textW
        let x0 = room.minX + max(0, (room.width - total) / 2)
        let glyphRect = NSRect(x: x0, y: r.midY - glyphW / 2, width: glyphW, height: glyphW)
        if item.descriptor.content == .startPage {
            drawStartPageGlyph(in: glyphRect, tint: label)   // Ycode's Start Page glyph (P-032)
        } else if case .rename = item.descriptor.content,
                  let pencil = NSImage(systemSymbolName: EditorTabTitles.renameGlyph, accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: CGFloat(s.labelSize), weight: .regular)) {
            // Rename mode's pencil (spec §5).
            let sz = pencil.size
            draw(pencil, in: NSRect(x: glyphRect.midX - sz.width / 2, y: glyphRect.midY - sz.height / 2, width: sz.width, height: sz.height), tint: label)
        } else {
            drawGlyph(item.descriptor.glyphFileName, in: glyphRect, tint: label)
        }
        let th = title.size().height
        title.draw(with: NSRect(x: x0 + glyphW + gap, y: r.midY - th / 2, width: textW, height: th), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// Ycode's Start Page glyph (`StartPageGlyph`), stroked in the tint.
    static func drawStartPageGlyph(in r: NSRect, tint: NSColor) {
        let p = NSBezierPath()
        let box = r.insetBy(dx: 1, dy: 1)
        for (i, pt) in StartPageGlyph.outline.enumerated() {
            let q = NSPoint(x: box.minX + CGFloat(pt.x) * box.width, y: box.minY + CGFloat(pt.y) * box.height)
            if i == 0 { p.move(to: q) } else { p.line(to: q) }
        }
        p.close()
        p.lineWidth = CGFloat(StartPageGlyph.strokeWidth)
        p.lineJoinStyle = .round
        tint.setStroke()
        p.stroke()
    }

    /// The file's navigator glyph in its tint, or a document glyph.
    static func drawGlyph(_ fileName: String?, in r: NSRect, tint: NSColor) {
        if let name = fileName, let g = NavigatorRowImages.fileGlyph(name, box: FileGlyphs.Size(width: EditorTabBarStyle.glyphSide, height: EditorTabBarStyle.glyphSide)) {
            draw(g.image, in: r, tint: g.tint)
        } else if let doc = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: CGFloat(EditorTabBarStyle.labelSize), weight: .regular)) {
            let sz = doc.size
            draw(doc, in: NSRect(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2, width: sz.width, height: sz.height), tint: tint)
        }
    }

    static func draw(_ image: NSImage, in r: NSRect, tint: NSColor) {
        let tinted = NSImage(size: image.size, flipped: false) { rect in
            tint.setFill()
            rect.fill()
            image.draw(in: rect, from: .zero, operation: .destinationIn, fraction: 1)
            return true
        }
        tinted.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

/// The rich tooltip of a tab: the file name in bold, then the project
/// glyph and the group path, in a small rounded panel drawn inside the
/// window under the pointer (`TooltipTiming`: 1.1 s on a tab, one frame in,
/// 350 ms hold and a 460 ms fade after the pointer leaves).
@MainActor
final class EditorTabToolTipView: NSView {
    private(set) var tip: EditorTabToolTip?
    private var anchor = NSPoint.zero
    private var fadeTimer: Timer?

    override var isFlipped: Bool { true }

    func show(_ tip: EditorTabToolTip, below p: NSPoint, in bar: NSView) {
        fadeTimer?.invalidate()
        fadeTimer = nil
        self.tip = tip
        alphaValue = 1
        let host = bar.window?.contentView ?? bar
        if superview !== host { removeFromSuperview(); host.addSubview(self, positioned: .above, relativeTo: nil) }
        anchor = host.convert(p, from: bar)
        layoutIfShown(in: bar)
        needsDisplay = true
    }

    func hide(after delay: Double) {
        guard superview != nil else { return }
        fadeTimer?.invalidate()
        guard delay > 0 else { removeFromSuperview(); return }
        let start = CACurrentMediaTime() - (TooltipTiming.hold - delay)
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.fadeStep(since: start) }
        }
        RunLoop.main.add(t, forMode: .common)
        fadeTimer = t
    }

    /// One frame of the fade after the pointer left; gone at the end.
    private func fadeStep(since start: CFTimeInterval) {
        let o = TooltipTiming.opacity(afterLeave: CACurrentMediaTime() - start)
        alphaValue = CGFloat(o)
        if o <= 0 {
            fadeTimer?.invalidate()
            fadeTimer = nil
            removeFromSuperview()
        }
    }

    func layoutIfShown(in bar: NSView) {
        guard superview != nil, let tip else { return }
        let size = Self.size(of: tip)
        let host = superview!
        var x = anchor.x
        let below = CGFloat(TooltipTiming.belowPointer)
        var y = host.isFlipped ? anchor.y + below : anchor.y - below - size.height
        x = min(max(4, x), max(4, host.bounds.width - size.width - 4))
        y = min(max(4, y), max(4, host.bounds.height - size.height - 4))
        frame = NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    static let padding = NSSize(width: 8, height: 5)
    static var nameFont: NSFont { .boldSystemFont(ofSize: 11) }
    static var pathFont: NSFont { .systemFont(ofSize: 11) }
    static let markSide: CGFloat = 12

    static func size(of tip: EditorTabToolTip) -> NSSize {
        let name = (tip.name as NSString).size(withAttributes: [.font: nameFont])
        let path = (tip.pathLine as NSString).size(withAttributes: [.font: pathFont])
        let pathW = tip.groups.isEmpty ? 0 : path.width + markSide + 4
        return NSSize(width: ceil(max(name.width, pathW)) + 2 * padding.width,
                      height: ceil(name.height + (tip.groups.isEmpty ? 0 : max(path.height, markSide) + 2)) + 2 * padding.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let tip else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        NSColor.windowBackgroundColor.setFill()
        let shape = NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5)
        shape.fill()
        NSColor.separatorColor.setStroke()
        shape.stroke()
        let p = Self.padding
        let nameAttrs: [NSAttributedString.Key: Any] = [.font: Self.nameFont, .foregroundColor: NSColor.labelColor]
        (tip.name as NSString).draw(at: NSPoint(x: p.width, y: p.height), withAttributes: nameAttrs)
        guard !tip.groups.isEmpty else { return }
        let nameH = (tip.name as NSString).size(withAttributes: nameAttrs).height
        let y = p.height + nameH + 2
        NavigatorRowImages.ycodeMark(side: Self.markSide).draw(in: NSRect(x: p.width, y: y + 1, width: Self.markSide, height: Self.markSide),
                                                              from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        (tip.pathLine as NSString).draw(at: NSPoint(x: p.width + Self.markSide + 4, y: y),
                                        withAttributes: [.font: Self.pathFont, .foregroundColor: NSColor.secondaryLabelColor])
    }
}
