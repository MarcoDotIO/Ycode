import Foundation
import SwiftUI
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell
#if os(Linux)
import OVPlatform
#else
import AppKit
#endif

/// Several insertion points (P-061) and placeholders (P-077) in the Linux
/// editor, as the macOS editor has them. The selections themselves are the
/// buffer's (`EditorBuffer+Selections.swift`); this is the pointer, the
/// placeholder keys, the status text and the Edit menu's titles.
extension SourceEditorController {
    // MARK: Insertion points

    /// The press adds an insertion point: ⌃⇧-click, Ctrl+Shift on Linux
    /// (Ctrl stands for both ⌃ and ⌘ there; Super too).
    var addsInsertionPoint: Bool {
        #if os(Linux)
        guard let m = connection?.pointerModifiers else { return false }
        return m.contains(.shift) && (m.contains(.control) || m.contains(.command)) && !m.contains(.option)
        #else
        let m = NSEvent.modifierFlags
        return m.contains(.shift) && m.contains(.control) && !m.contains(.option) && !m.contains(.command)
        #endif
    }

    /// The status bar's position: "Line: 12  Col: 8", or "3 selected
    /// ranges" with several (P-061; `EditorPositionText`).
    var positionText: String {
        let b = buffer
        return EditorPositionText.text(line: b.caretLine + 1, column: b.caretColumn + 1, selections: b.selectionCount)
    }

    // MARK: Placeholders

    /// Tab and ⇧Tab: selects the next (or previous) `<#…#>` placeholder,
    /// wrapping; false when the file has none (Tab indents then).
    @discardableResult
    func selectPlaceholder(backward: Bool) -> Bool {
        let b = buffer
        guard !b.hasMultipleSelections, let r = Placeholders.next(from: b.selection.nsRange, in: b.text, backward: backward) else { return false }
        b.setSelection(EditorSelection(r))
        return true
    }

    /// Return on a selected placeholder replaces it with its text; false
    /// when no placeholder is selected.
    @discardableResult
    func acceptSelectedPlaceholder() -> Bool {
        let b = buffer
        let sel = b.selection.nsRange
        let selected = b.selectedText
        guard !b.hasMultipleSelections, sel.length > 4, !b.isReadOnly,
              Placeholders.ranges(in: selected) == [NSRange(location: 0, length: sel.length)] else { return false }
        let text = Placeholders.text(of: NSRange(location: 0, length: sel.length), in: selected)
        b.replace(sel, with: text, actionName: "Typing")
        return true
    }

    // MARK: Edit menu

    /// Edit ▸ Undo and Redo name the file's last step, as on macOS ("Undo
    /// Typing", "Redo Paste", plain "Undo" for a step without a name).
    var undoMenuTitle: String { buffer.undoMenuTitle }
    var redoMenuTitle: String { buffer.redoMenuTitle }
}

/// Editor ▸ Show Completions from the menu bar (P-077).
extension SourceEditorController: EditorViewActions {
    func showCompletions() { triggerCompletion(automatic: false) }
}

#if os(Linux)
extension SourceEditorController {
    /// The Edit menu item's title for a command on this surface (nil: the
    /// toolkit's own). OpenViews asks a text surface's client for it once
    /// `TextSurfaceClient` has the requirement (the B6-OPENVIEWS request in
    /// `docs/beta6/b6-editing.md`); until then the menu reads "Undo".
    func surfaceMenuTitle(for command: TextSurfaceCommand) -> String? {
        switch command {
        case .undo: undoMenuTitle
        case .redo: redoMenuTitle
        default: nil
        }
    }
}
#endif

/// The other selections and the placeholders, drawn by the editor's
/// painter (`SourceEditorView.swift` calls these two).
extension SourceEditorPainter {
    /// Before the text: the other selections' tint, as the primary one's.
    func drawOtherSelections(_ ctx: inout GraphicsContext, lines: Range<Int>, textX: CGFloat) {
        let b = controller.buffer
        for s in b.otherSelections where !s.isEmpty {
            fillSpan(&ctx, s.range, lines: lines, textX: textX, color: palette.selection.color)
        }
    }

    /// After the text: placeholder tokens (`<#name#>` as a rounded token
    /// with its name, the delimiters under it) and the other insertion
    /// points (thin carets that blink with the primary one).
    func drawTokensAndCarets(_ ctx: inout GraphicsContext, lines: Range<Int>, textX: CGFloat) {
        let c = controller
        let b = c.buffer
        guard !lines.isEmpty else { return }
        let doc = b.document
        let first = doc.lineStart(lines.lowerBound)
        let end = lines.upperBound < doc.lineCount ? doc.lineStart(lines.upperBound) : b.length
        // Placeholders on the visible lines.
        if end > first, b.text.utf16.count == b.length {
            let visible = b.string(first..<end)
            if visible.contains("<#") {
                for p in Placeholders.ranges(in: visible) {
                    drawPlaceholder(&ctx, NSRange(location: p.location + first, length: p.length), textX: textX)
                }
            }
        }
        // The other insertion points.
        guard caretOn, c.isFocused, !b.hasMarkedText else { return }
        for s in b.otherSelections where s.isEmpty {
            let n = doc.line(containing: s.head)
            guard lines.contains(n), !c.isFolded(n) else { continue }   // a folded line takes no row
            let p = c.position(ofOffset: s.head, line: n)
            let y = c.lineTop(n) + CGFloat(p.row) * c.lineHeight - c.top
            ctx.fill(Path(CGRect(x: textX + p.x - 0.5, y: y, width: 1.5, height: c.lineHeight)), with: .color(palette.foreground.color))
        }
    }

    /// One placeholder: an opaque token over its cells (blue at 0.18, 0.45
    /// selected, over the background: the macOS editor's
    /// `Theme.placeholderFill`), its name centred on it. The macOS editor
    /// collapses the delimiters to nothing; the Linux editor's cells keep
    /// their width (`EditorLineLayout`), so the token is four cells wider.
    private func drawPlaceholder(_ ctx: inout GraphicsContext, _ r: NSRange, textX: CGFloat) {
        let c = controller
        let b = c.buffer
        let n = b.document.line(containing: r.location)
        guard !c.isFolded(n) else { return }
        let p0 = c.position(ofOffset: r.location, line: n), p1 = c.position(ofOffset: r.location + r.length, line: n)
        guard p0.row == p1.row, p1.x > p0.x else { return }
        let y = c.lineTop(n) + CGFloat(p0.row) * c.lineHeight - c.top
        let box = CGRect(x: textX + p0.x, y: y + 0.5, width: p1.x - p0.x, height: c.lineHeight - 1)
        let shape = Path(roundedRect: box, cornerRadius: 5, style: .continuous)
        let selected = b.selection.nsRange == r
        ctx.fill(shape, with: .color(palette.background.color))
        ctx.fill(shape, with: .color(colors.accent.opacity(selected ? 0.45 : 0.18)))
        let name = Placeholders.text(of: NSRange(location: 0, length: r.length), in: b.string(r.location..<(r.location + r.length)))
        let t = ctx.resolve(styled(Text(verbatim: name)).foregroundStyle(palette.foreground.color))
        ctx.draw(t, at: CGPoint(x: box.midX, y: y + c.textDrop), anchor: .top)
    }

    /// Fills a range on the visible lines, row by row.
    private func fillSpan(_ ctx: inout GraphicsContext, _ range: Range<Int>, lines: Range<Int>, textX: CGFloat, color: Color) {
        let c = controller
        let doc = c.buffer.document
        let a = max(lines.lowerBound, doc.line(containing: range.lowerBound))
        let z = min(lines.upperBound - 1, doc.line(containing: range.upperBound))
        guard a <= z else { return }
        for n in a...z where !c.isFolded(n) {
            let r = doc.lineRange(n)
            let lo = max(range.lowerBound, r.lowerBound), hi = min(range.upperBound, r.upperBound)
            guard lo <= hi else { continue }
            let p0 = c.position(ofOffset: lo, line: n), p1 = c.position(ofOffset: hi, line: n)
            let rowEnd = c.viewport.width - c.textOrigin
            for k in p0.row...max(p0.row, p1.row) {
                let x0 = k == p0.row ? p0.x : c.rowIndent(n, row: k)
                var x1 = k == p1.row ? p1.x : rowEnd
                if k == p1.row, range.upperBound > r.upperBound { x1 += c.layout.advance }
                guard x1 > x0 else { continue }
                let y = c.lineTop(n) + CGFloat(k) * c.lineHeight - c.top
                ctx.fill(Path(CGRect(x: textX + x0, y: y, width: x1 - x0, height: c.lineHeight)), with: .color(color))
            }
        }
    }
}
