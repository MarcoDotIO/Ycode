import Foundation

// Several selections and insertion points (P-061, `specs/ide/parity-inventory.md`):
// ⌃⇧-click adds an insertion point, the status bar reads "3 selected
// ranges", typing edits at each, and ⌘Z undoes it as one step. The editing
// itself is `EditorBuffer.editEachSelection` (EditorBuffer.swift); this is
// the toolkit-free part both IDEs' editors share with the macOS text view's
// `multipleRanges` (SourceEditorController.swift).

extension EditorBuffer {
    /// Whether more than one selection or insertion point is active.
    public var hasMultipleSelections: Bool { !otherSelections.isEmpty }

    /// How many selections or insertion points are active.
    public var selectionCount: Int { otherSelections.count + 1 }

    /// ⌃⇧-click: an insertion point at `offset`, added to the selections
    /// (it becomes the primary one, the caret that blinks and scrolls into
    /// view). On an insertion point already there it removes that one
    /// (`editor-depth-observed.md` §8), unless it is the only selection.
    public func addInsertionPoint(at offset: Int) {
        let o = normalized(offset)
        let current = allSelections
        if current.contains(where: { $0.isEmpty && $0.head == o }) {
            guard current.count > 1 else { return }
            let rest = current.filter { !($0.isEmpty && $0.head == o) }
            setSelections(rest, primary: rest.contains(selection) ? selection : rest.last)
            return
        }
        // A click inside a selection keeps that selection (no caret inside it).
        if let inside = current.first(where: { !$0.isEmpty && $0.range.contains(o) && o != $0.range.lowerBound }) {
            setSelections(current, primary: inside)
            return
        }
        setSelections(current + [EditorSelection(caret: o)], primary: EditorSelection(caret: o))
    }

    /// The selections as UTF-16 ranges, in text order.
    public var selectionRanges: [NSRange] { allSelections.map(\.nsRange) }

    /// Sets the selections from UTF-16 ranges (Select Column, Split
    /// Selection By Lines, Edit All in Scope); `primary` defaults to the
    /// last one.
    public func setSelections(ranges: [NSRange], primary: NSRange? = nil) {
        guard !ranges.isEmpty else { return }
        setSelections(ranges.map { EditorSelection($0) }, primary: primary.map { EditorSelection($0) })
    }
}
