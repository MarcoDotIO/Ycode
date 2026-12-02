import AppKit
import YcodeIDECore
import YcodeLanguage

/// The completion list (P-081, `CompletionListLayout`): 247 points wide on
/// the list's fill, 22-point rows with a filled kind tile, the name with its
/// argument labels dimmed, a subtle grey selection; under the rows the
/// detail pane: the selected item's syntax-coloured declaration and its
/// summary. In the accessibility tree a dialog with one button per item
/// (P-206).
@MainActor
final class CompletionPopupView: NSView {
    var model = CompletionModel() {
        didSet {
            keepSelectionVisible()
            needsDisplay = true
            rebuildAccessibilityRows()
        }
    }
    var onAccept: (() -> Void)?
    /// The text the last edit inserted at an empty selection (one keystroke
    /// when it is one character); nil for other edits. Read by the trigger.
    var lastTyped: String?
    static var rowHeight: CGFloat { CGFloat(CompletionListLayout.rowHeight) }
    static var maxRows: Int { CompletionListLayout.maxRows }
    static var padding: CGFloat { CGFloat(CompletionListLayout.padding) }
    static var width: CGFloat { CGFloat(CompletionListLayout.width) }
    /// Index of the first row shown.
    private(set) var firstVisible = 0
    private var rowElements: [CompletionRowElement] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = CGFloat(CompletionListLayout.cornerRadius)
        layer?.masksToBounds = false
        shadow = {
            let s = NSShadow()
            s.shadowColor = NSColor.black.withAlphaComponent(0.3)
            s.shadowBlurRadius = 10
            s.shadowOffset = NSSize(width: 0, height: -3)
            return s
        }()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilitySubrole(.dialog)
        setAccessibilityLabel(CompletionListLayout.accessibilityTitle)
        setAccessibilityIdentifier("completion.list")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The list's height plus the detail pane's for the current item.
    func preferredHeight() -> CGFloat {
        CGFloat(CompletionListLayout.listHeight(rows: model.visible.count)) + detailHeight()
    }

    /// Height for the visible rows plus a documentation pane, if any.
    static func height(rows: Int, hasDoc: Bool) -> CGFloat {
        CGFloat(CompletionListLayout.listHeight(rows: rows) + (hasDoc ? CompletionListLayout.detailHeight(summaryLines: 1) : 0))
    }

    /// The detail pane shows only for an item with a doc comment (§6).
    var hasDoc: Bool { CompletionListLayout.showsDetail(documentation: model.current?.documentation) }

    override var isFlipped: Bool { true }

    private func keepSelectionVisible() {
        if model.selected < firstVisible { firstVisible = model.selected }
        if model.selected >= firstVisible + Self.maxRows { firstVisible = model.selected - Self.maxRows + 1 }
        firstVisible = max(0, min(firstVisible, max(0, model.visible.count - Self.maxRows)))
    }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    static func color(_ v: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: alpha)
    }

    /// The row rectangles (view coordinates) of the shown rows.
    func rowRect(_ i: Int) -> NSRect {
        NSRect(x: 0, y: Self.padding + CGFloat(i - firstVisible) * Self.rowHeight, width: bounds.width, height: Self.rowHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let L = CompletionListLayout.self
        let dark = isDark
        let path = NSBezierPath(roundedRect: bounds, xRadius: CGFloat(L.cornerRadius), yRadius: CGFloat(L.cornerRadius))
        Self.color(L.fill(dark: dark)).setFill()
        path.fill()
        let end = min(model.visible.count, firstVisible + Self.maxRows)
        let font = NSFont.systemFont(ofSize: CGFloat(L.labelFontSize))
        for i in firstVisible..<max(firstVisible, end) {
            let row = rowRect(i)
            if i == model.selected {
                Self.color(L.selection(dark: dark)).setFill()
                NSBezierPath(roundedRect: row.insetBy(dx: CGFloat(L.selectionInset), dy: 0),
                             xRadius: CGFloat(L.selectionRadius), yRadius: CGFloat(L.selectionRadius)).fill()
            }
            let item = model.visible[i]
            drawTile(L.tile(kind: item.kind), at: NSPoint(x: CGFloat(L.tileInset), y: row.midY - CGFloat(L.tileSize) / 2))
            let parts = L.labelParts(item.label)
            let s = NSMutableAttributedString(string: parts.base, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
            s.append(NSAttributedString(string: parts.dimmed, attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
            let h = s.size().height
            s.draw(with: NSRect(x: CGFloat(L.labelInset), y: row.midY - h / 2, width: bounds.width - CGFloat(L.labelInset) - 8, height: h),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        drawDetail()
    }

    private func drawTile(_ t: CompletionListLayout.Tile, at p: NSPoint) {
        let L = CompletionListLayout.self
        let r = NSRect(x: p.x, y: p.y, width: CGFloat(L.tileSize), height: CGFloat(L.tileSize))
        guard let letter = t.letter else {
            Self.color(t.fill).setFill()
            NSBezierPath(ovalIn: NSRect(x: r.midX - 3.5, y: r.midY - 3.5, width: 7, height: 7)).fill()
            return
        }
        Self.color(t.fill).setFill()
        NSBezierPath(roundedRect: r, xRadius: CGFloat(L.tileRadius), yRadius: CGFloat(L.tileRadius)).fill()
        let a = NSAttributedString(string: letter, attributes: [.font: NSFont.systemFont(ofSize: CGFloat(L.tileFontSize), weight: .bold),
                                                                 .foregroundColor: NSColor.white])
        let sz = a.size()
        a.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2))
    }

    // MARK: Detail pane

    private var summaryWidth: CGFloat { bounds.width - 2 * CGFloat(CompletionListLayout.detailPadding) }

    private func summaryText(_ s: String) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: CGFloat(CompletionListLayout.detailSummaryFontSize)),
                                                   .foregroundColor: NSColor.secondaryLabelColor])
    }

    /// Wrapped lines of the current item's summary.
    func summaryLines() -> Int {
        guard let s = CompletionListLayout.summary(model.current?.documentation) else { return 0 }
        let w = max(40, (frame.width > 0 ? frame.width : Self.width) - 2 * CGFloat(CompletionListLayout.detailPadding))
        let r = summaryText(s).boundingRect(with: NSSize(width: w, height: 1000), options: [.usesLineFragmentOrigin])
        return max(1, Int((r.height / CGFloat(CompletionListLayout.detailLineHeight)).rounded(.up)))
    }

    func detailHeight() -> CGFloat {
        guard hasDoc else { return 0 }
        return CGFloat(CompletionListLayout.detailHeight(summaryLines: summaryLines()))
    }

    /// The selected item's declaration (tests).
    var detailDeclaration: String? {
        model.current.map { CompletionListLayout.declaration(label: $0.label, detail: $0.detail, kind: $0.kind) }
    }

    private func drawDetail() {
        guard hasDoc, let item = model.current else { return }
        let L = CompletionListLayout.self
        let top = CGFloat(L.listHeight(rows: model.visible.count))
        // §6: the pane's own fill (#2C2C2C in dark) under the list's.
        Self.color(L.detailFill(dark: isDark)).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: top, width: bounds.width, height: bounds.height - top),
                     xRadius: CGFloat(L.cornerRadius), yRadius: CGFloat(L.cornerRadius)).fill()
        NSRect(x: 0, y: top, width: bounds.width, height: CGFloat(L.cornerRadius)).fill()
        Self.color(L.divider(dark: isDark)).setFill()
        NSRect(x: 0, y: top, width: bounds.width, height: 1).fill()
        let decl = L.declaration(label: item.label, detail: item.detail, kind: item.kind)
        let font = NSFont.monospacedSystemFont(ofSize: CGFloat(L.detailDeclarationFontSize), weight: .regular)
        let a = NSMutableAttributedString()
        for r in MergeSheetLayout.highlight([decl], fileName: "Declaration.swift").first ?? [] {
            a.append(NSAttributedString(string: r.text, attributes: [.font: font, .foregroundColor: r.role.map { DefaultTheme.color(for: $0, fallback: .labelColor) } ?? NSColor.labelColor]))
        }
        let pad = CGFloat(L.detailPadding)
        a.draw(with: NSRect(x: pad, y: top + pad, width: summaryWidth, height: CGFloat(L.detailDeclarationLineHeight)),
               options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        guard let s = L.summary(item.documentation) else { return }
        let y = top + pad + CGFloat(L.detailDeclarationLineHeight + L.detailSpacing)
        summaryText(s).draw(with: NSRect(x: pad, y: y, width: summaryWidth, height: CGFloat(L.detailLineHeight) * CGFloat(min(summaryLines(), L.detailSummaryMaxLines))),
                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    // MARK: Pointer

    /// The row index under a point, if any.
    func row(at p: NSPoint) -> Int? {
        let i = firstVisible + Int(floor((p.y - Self.padding) / Self.rowHeight))
        return p.y >= Self.padding && i < min(model.visible.count, firstVisible + Self.maxRows) ? i : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let i = row(at: convert(event.locationInWindow, from: nil)) else { return }
        model.selected = i
        if event.clickCount >= 2 { onAccept?() }
    }

    override func scrollWheel(with event: NSEvent) {
        let step = event.scrollingDeltaY > 0 ? -1 : (event.scrollingDeltaY < 0 ? 1 : 0)
        firstVisible = max(0, min(firstVisible + step, max(0, model.visible.count - Self.maxRows)))
        needsDisplay = true
        rebuildAccessibilityRows()
    }

    // MARK: Accessibility (P-206)

    /// One button per shown item; pressing one accepts it.
    private func rebuildAccessibilityRows() {
        let end = min(model.visible.count, firstVisible + Self.maxRows)
        rowElements = (firstVisible..<max(firstVisible, end)).map { i in
            let item = model.visible[i]
            let e = CompletionRowElement(index: i, popup: self)
            e.setAccessibilityRole(.button)
            e.setAccessibilityLabel(CompletionListLayout.accessibilityLabel(label: item.label, kind: item.kind))
            e.setAccessibilityParent(self)
            e.setAccessibilitySelected(i == model.selected)
            e.setAccessibilityFrameInParentSpace(rowRect(i))
            return e
        }
    }

    override func accessibilityChildren() -> [Any]? { rowElements }

    /// The row buttons (tests).
    var accessibilityRows: [NSAccessibilityElement] { rowElements }

    /// An accessibility press on row `i`: it is chosen.
    func pressRow(_ i: Int) {
        guard model.visible.indices.contains(i) else { return }
        model.selected = i
        onAccept?()
    }

    /// LSP CompletionItemKind → the tile's letter (tests and older callers).
    static func kindLetter(_ kind: Int?) -> String { CompletionListLayout.tile(kind: kind).letter ?? "●" }
}

/// One completion as an accessibility button.
@MainActor
final class CompletionRowElement: NSAccessibilityElement {
    let index: Int
    weak var popup: CompletionPopupView?

    init(index: Int, popup: CompletionPopupView) {
        self.index = index
        self.popup = popup
        super.init()
    }

    override func accessibilityPerformPress() -> Bool {
        popup?.pressRow(index)
        return true
    }
}

// MARK: Placement (fix round bug 8)

extension SourceEditorController {
    /// The list's frame in the editor's root view for the word's caret
    /// rectangle `caret` (text-view coordinates): under the line, or above
    /// it when the editor has no room below (the bottom bar and the window's
    /// edge), inside the editor's visible area.
    func completionFrame(caret: NSRect, labelInset: CGFloat, height: CGFloat) -> NSRect {
        let line = view.convert(caret, from: textView)
        let b = view.bounds, safe = view.safeAreaInsets
        let flipped = view.isFlipped
        // In y-down terms: the area under the jump bar to above the bottom bar.
        func down(_ y: CGFloat) -> Double { Double(flipped ? y : b.height - y) }
        let top = down(flipped ? line.minY : line.maxY), bottom = down(flipped ? line.maxY : line.minY)
        let area = CGRect(x: 0, y: Double(safe.top + JumpBar.height), width: Double(b.width),
                          height: max(0, Double(b.height - safe.top - safe.bottom - JumpBar.height)))
        let p = CompletionListLayout.place(lineTop: top, lineBottom: bottom, x: Double(line.minX - labelInset),
                                           size: CGSize(width: CompletionPopupView.width, height: height), area: area)
        let y = flipped ? p.frame.minY : b.height - p.frame.maxY
        return NSRect(x: p.frame.minX, y: y, width: p.frame.width, height: p.frame.height)
    }
}

// MARK: Opening the list while typing (P-080)

extension SourceEditorController {
    /// Notes an edit for the trigger: what was typed at an empty selection.
    func noteEditForCompletion(range: NSRange, replacement: String) {
        completionPopup.lastTyped = range.length == 0 ? replacement : nil
    }

    /// After a keystroke: asks for completions when it starts a word or is
    /// a "." in Swift (`CompletionTrigger`, shared with the Linux editor),
    /// in Swift and the C family; while the word grows, asks again when the
    /// list was incomplete. Undo, paste and deletions never ask.
    func requestCompletionWhileTyping() {
        guard let typed = completionPopup.lastTyped, [.swift, .objc, .c, .cpp].contains(language) else { return }
        completionPopup.lastTyped = nil
        let caret = textView.selectedRange().location
        let ns = textView.string as NSString
        guard textView.selectedRange().length == 0, caret > 0, caret <= ns.length else { return }
        // The list shown (or emptied by filtering) is for this word: ask
        // again only when the server said it was incomplete.
        let start = CompletionModel.wordStart(in: ns, before: caret)
        let m = completionPopup.model
        let sameWord = !m.all.isEmpty && m.wordStart == start && caret - start > 1
        if isShowingCompletions || sameWord {
            if sameWord, m.all.first?.fromIncompleteList == true { requestCompletion() }
            return
        }
        let lineStart = ns.lineRange(for: NSRange(location: caret - 1, length: 0)).location
        let line = ns.substring(with: NSRange(location: lineStart, length: caret - lineStart))
        // §6: `Type(` shows the initializer's parameter lists (requestCompletion
        // filters them). Fix round 3: typing "(" pairs it, so the edit is
        // "()" and this runs before the caret is put back between them;
        // look again once it is.
        if typed.hasPrefix("("), language == .swift {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let c = self.textView.selectedRange().location
                let t = self.textView.string as NSString
                guard c > 0, self.textView.selectedRange().length == 0 else { return }
                let start = t.lineRange(for: NSRange(location: c - 1, length: 0)).location
                if CompletionListLayout.isTypeCall(lineBeforeCaret: t.substring(with: NSRange(location: start, length: c - start))) { self.requestCompletion() }
            }
            return
        }
        guard CompletionTrigger.kind(typed: typed, lineBeforeCaret: line, memberAccess: language == .swift) != nil else { return }
        requestCompletion()
    }

    /// Whether completions that arrive for `caret`'s word may still show:
    /// the insertion point is in the same word (typing went on while the
    /// server answered; the list is filtered by what was typed).
    func completionStillApplies(wordStart start: Int) -> Bool {
        let sel = textView.selectedRange()
        guard sel.length == 0, sel.location >= start else { return false }
        return CompletionModel.wordStart(in: textView.string as NSString, before: sel.location) == start
    }
}
