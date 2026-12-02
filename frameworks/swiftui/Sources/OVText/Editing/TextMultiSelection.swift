// Several selections in one editable text (B6-OPENVIEWS, for multi-cursor
// editing: inventory P-061, `docs/beta6/b6-openviews.md` §1). The reference
// adds an insertion point with ⌃⇧-click; typing then edits at every one,
// and ⌘Z undoes that as one step. This file gives `TextEditingModel` the
// same model; `TextEditor` draws and drives it, and EditorKit's buffer
// follows the same rules.
//
// Rules (Ycode's, from the inventory row and public platform conventions):
// - `selection` stays the primary selection (the one the input method's
//   caret rectangle and scrolling follow); the others are kept beside it.
//   `selections` lists all of them in text order.
// - Selections never overlap: after any change, selections that overlap, or
//   carets at the same offset, become one (the primary wins).
// - Adding a caret where a caret already is removes it (unless it is the
//   only one), so a second ⌃⇧-click undoes the first.
// - Typing, deleting, pasting and cutting act at every selection, as one
//   undo step that restores every selection; consecutive typing at several
//   carets coalesces like typing at one.
// - Paste puts line k of the clipboard at selection k when the clipboard
//   has exactly as many lines as there are selections, else the whole text
//   at each. Copy and cut join the selected texts with newlines.
// - Arrows move every selection; an arrow without Shift collapses each.
// - Setting a single selection (a click, Select All, `setSelection`) ends
//   multi-cursor editing; so does `collapseToPrimarySelection()` (Escape).

extension TextEditingModel {
    /// Every selection in text order, the primary one included.
    public var selections: [TextSelectionRange] {
        guard !extras.isEmpty else { return [selection] }
        return (extras + [selection]).sorted(by: Self.order)
    }

    /// The primary selection's index in `selections`.
    public var primarySelectionIndex: Int {
        selections.firstIndex(of: selection) ?? 0
    }

    /// More than one selection or caret.
    public var hasMultipleSelections: Bool { !extras.isEmpty }

    /// Where offset `k` of `characters` is in `displayCharacters` (marked
    /// text shows at the primary selection's start).
    public func displayOffset(_ k: Int) -> Int {
        guard hasMarkedText else { return k }
        return k >= min(selection.range.lowerBound, characters.count) ? k + markedText.count : k
    }

    /// Replaces every selection; `primary` indexes `selections` (default:
    /// the last one). Overlapping selections merge.
    public func setSelections(_ list: [TextSelectionRange], primary: Int? = nil) {
        guard !list.isEmpty else { return }
        let clamped = list.map { TextSelectionRange(anchor: clamp($0.anchor), head: clamp($0.head)) }
        let p = clamped[min(max(primary ?? clamped.count - 1, 0), clamped.count - 1)]
        var rest = clamped
        if let i = rest.firstIndex(of: p) { rest.remove(at: i) }
        if p != selection || rest.sorted(by: Self.order) != extras.sorted(by: Self.order) { breakUndoGroup() }
        selection = p
        extras = rest
        goalX = nil
        normalizeSelections()
    }

    /// Adds a selection (it becomes the primary one). A caret added where a
    /// caret already is removes that caret instead, unless it is the only one.
    public func addSelection(_ s: TextSelectionRange) {
        let c = TextSelectionRange(anchor: clamp(s.anchor), head: clamp(s.head))
        breakUndoGroup()
        goalX = nil
        if c.isEmpty, !extras.isEmpty || selection != c, let existing = selections.first(where: { $0.isEmpty && $0.head == c.head }) {
            guard !extras.isEmpty else { return }
            if existing == selection {
                // The primary goes: the selection nearest before it (or the
                // first) takes its place.
                let all = selections
                let k = all.firstIndex(of: existing) ?? 0
                let next = all[k > 0 ? k - 1 : 1]
                selection = next
                extras = all.filter { $0 != existing && $0 != next }
            } else if let i = extras.firstIndex(of: existing) {
                extras.remove(at: i)
            }
            return
        }
        extras.append(selection)
        selection = c
        normalizeSelections()
    }

    /// Adds an insertion point at `offset` (⌃⇧-click).
    public func addCaret(at offset: Int) { addSelection(TextSelectionRange(caret: offset)) }

    /// Keeps only the primary selection. Returns false when there was only one.
    @discardableResult
    public func collapseToPrimarySelection() -> Bool {
        guard !extras.isEmpty else { return false }
        extras = []
        breakUndoGroup()
        return true
    }

    // MARK: Editing at every selection

    func insertEach(_ piece: [Character], typed: Bool) {
        if selections.contains(where: { !$0.isEmpty }) { breakUndoGroup() }
        replaceEach({ ($0.range, piece) }, kind: typed ? .typing : .other)
    }

    func pasteEach(_ s: String) {
        breakUndoGroup()
        markedText = ""
        markedCursor = 0
        let sels = selections
        let lines = s.split(separator: "\n", omittingEmptySubsequences: false)
        let distribute = lines.count == sels.count && sels.count > 1
        var k = -1
        replaceEach({ sel in
            k += 1
            return (sel.range, self.filtered(distribute ? String(lines[k]) : s))
        }, kind: .other)
        breakUndoGroup()
    }

    func deleteEach(_ movement: TextMovement, forward: Bool) {
        let anySelected = selections.contains { !$0.isEmpty }
        let kind: Edit.Kind = anySelected || movement != .character ? .other : (forward ? .deleteForward : .deleteBackward)
        replaceEach({ sel in
            if !sel.isEmpty { return (sel.range, []) }
            if anySelected { return nil }   // only the selected ranges go
            let t = self.target(of: movement, from: sel.head, forward: forward)
            let r = forward ? sel.head..<max(sel.head, t) : min(sel.head, t)..<sel.head
            return r.isEmpty ? nil : (r, [])
        }, kind: kind)
        if anySelected { breakUndoGroup() }
    }

    func copyEach() -> String? {
        let parts = selections.filter { !$0.isEmpty }.map { String(characters[$0.range]) }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    func cutEach() -> String? {
        guard let s = copyEach() else { return nil }
        breakUndoGroup()
        replaceEach({ $0.isEmpty ? nil : ($0.range, []) }, kind: .other)
        breakUndoGroup()
        return s
    }

    /// Replaces, for each selection in text order, the range `change` gives
    /// (nil: nothing for that selection) as one undo batch. Each changed
    /// selection becomes a caret after its new text; the others move with
    /// the text.
    func replaceEach(_ change: (TextSelectionRange) -> (Range<Int>, [Character])?, kind: Edit.Kind) {
        let sels = selections
        let primary = primarySelectionIndex
        let changes = sels.map { s -> (Range<Int>, [Character])? in
            guard let (r, new) = change(s) else { return nil }
            let cr = clamp(r.lowerBound)..<clamp(r.upperBound)
            return cr.isEmpty && new.isEmpty ? nil : (cr, new)
        }
        guard changes.contains(where: { $0 != nil }) else { return }
        let before = selection, extrasBefore = extras
        // Apply from the end so that earlier offsets stay valid.
        var applied: [(range: Range<Int>, removed: [Character], inserted: [Character])] = []
        for (r, new) in changes.compactMap({ $0 }).sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) {
            let removed = Array(characters[r])
            characters.replaceSubrange(r, with: new)
            applied.append((r.lowerBound..<(r.lowerBound + new.count), removed, new))
        }
        // The selections after: carets after each change, the others shifted.
        var delta = 0
        var after: [TextSelectionRange] = []
        for (i, s) in sels.enumerated() {
            if let (r, new) = changes[i] {
                after.append(TextSelectionRange(caret: r.lowerBound + delta + new.count))
                delta += new.count - r.count
            } else {
                after.append(TextSelectionRange(anchor: s.anchor + delta, head: s.head + delta))
            }
        }
        selection = after[primary]
        extras = after.enumerated().filter { $0.offset != primary }.map(\.element)
        normalizeSelections()
        goalX = nil
        revision += 1
        let edits = applied.map {
            Edit(range: $0.range, removed: $0.removed, inserted: $0.inserted, selectionBefore: before, selectionAfter: selection,
                 kind: kind, extrasBefore: extrasBefore, extrasAfter: extras, batch: applied.count)
        }
        redoStack.removeAll()
        if let open = openGroup, open == kind, kind != .other, var group = undoStack.popLast(),
           let last = group.last, last.batch == edits.count {
            // Typing (or deleting) on at every caret again: the same step.
            for i in group.indices.suffix(last.batch) {
                group[i].selectionAfter = selection
                group[i].extrasAfter = extras
            }
            group += edits
            undoStack.append(group)
        } else {
            undoStack.append(edits)
            if undoStack.count > undoLimit { undoStack.removeFirst(undoStack.count - undoLimit) }
        }
        openGroup = kind == .other ? nil : kind
    }

    // MARK: Moving every selection

    func moveEach(_ movement: TextMovement, forward: Bool, extending: Bool) {
        let sels = selections
        let primary = primarySelectionIndex
        let moved = sels.map { s -> TextSelectionRange in
            var to: Int
            if !extending && !s.isEmpty && movement == .character {
                to = forward ? s.range.upperBound : s.range.lowerBound
            } else {
                to = target(of: movement, from: s.head, forward: forward)
            }
            to = clamp(to)
            return extending ? TextSelectionRange(anchor: s.anchor, head: to) : TextSelectionRange(caret: to)
        }
        setMovedSelections(moved, primary: primary)
    }

    func moveEachVertically(lines: Int, extending: Bool) {
        let sels = selections
        let primary = primarySelectionIndex
        var primaryX = goalX
        let moved = sels.enumerated().map { i, s -> TextSelectionRange in
            var to: Int
            if let layout {
                if let r = layout.verticalMove(from: s.head, lines: lines, x: i == primary ? goalX : nil) {
                    to = r.offset
                    if i == primary { primaryX = r.x }
                } else {
                    to = lines < 0 ? 0 : characters.count
                }
            } else {
                to = lines < 0 ? 0 : characters.count
            }
            to = clamp(to)
            return extending ? TextSelectionRange(anchor: s.anchor, head: to) : TextSelectionRange(caret: to)
        }
        setMovedSelections(moved, primary: primary)
        goalX = primaryX
    }

    private func setMovedSelections(_ moved: [TextSelectionRange], primary: Int) {
        breakUndoGroup()
        selection = moved[primary]
        extras = moved.enumerated().filter { $0.offset != primary }.map(\.element)
        goalX = nil
        normalizeSelections()
    }

    // MARK: Internals

    static func order(_ a: TextSelectionRange, _ b: TextSelectionRange) -> Bool {
        a.range.lowerBound != b.range.lowerBound ? a.range.lowerBound < b.range.lowerBound : a.range.upperBound < b.range.upperBound
    }

    /// Merges overlapping selections and carets at one offset; the merged
    /// selection containing the primary stays primary (and keeps its
    /// direction).
    func normalizeSelections() {
        guard !extras.isEmpty else { return }
        let all = (extras + [selection]).sorted(by: Self.order)
        var merged: [(sel: TextSelectionRange, hasPrimary: Bool)] = []
        for s in all {
            let isPrimary = s == selection
            if var last = merged.last {
                // Sorted, so `a` starts at or before `b`. A caret at a
                // selection's edge stays apart from it.
                let a = last.sel.range, b = s.range
                let overlaps = (!a.isEmpty && b.lowerBound < a.upperBound) || (a.isEmpty && b.isEmpty && a.lowerBound == b.lowerBound)
                if overlaps {
                    let lo = a.lowerBound, hi = max(a.upperBound, b.upperBound)
                    let keep = isPrimary ? s : last.sel
                    if lo == hi {
                        last.sel = TextSelectionRange(caret: lo)
                    } else {
                        last.sel = keep.head < keep.anchor ? TextSelectionRange(anchor: hi, head: lo) : TextSelectionRange(anchor: lo, head: hi)
                    }
                    last.hasPrimary = last.hasPrimary || isPrimary
                    merged[merged.count - 1] = last
                    continue
                }
            }
            merged.append((s, isPrimary))
        }
        let p = merged.firstIndex(where: \.hasPrimary) ?? merged.count - 1
        selection = merged[p].sel
        extras = merged.enumerated().filter { $0.offset != p }.map(\.element.sel)
    }
}
