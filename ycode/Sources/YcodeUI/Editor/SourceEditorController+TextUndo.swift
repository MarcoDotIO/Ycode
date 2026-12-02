import AppKit

/// Text undo belongs to the file (`specs/ide/source-editor.md`, "Text undo
/// belongs to the file"; TextUndoHistories.swift). The editor reuses one
/// text view for every file it shows; its undo manager is the shown file's,
/// so Edit ▸ Undo (⌘Z) and Redo (⇧⌘Z) act only on that file, and Undo is
/// disabled in a file with no edits of its own. Two editors on one file
/// show one text and share its history. The text view registers no steps
/// of its own: every change is recorded as a step of the file.
extension SourceEditorController {
    /// The text view's undo manager: the shown file's history (an editor
    /// with no file, or read-only text, has nothing to undo).
    public func undoManager(for view: NSTextView) -> UndoManager? {
        fileURL.map { textUndo.manager(for: $0) } ?? textUndo.noFile
    }

    /// The file's undo history (tests; nil with no file).
    public var fileUndoManager: UndoManager? { fileURL.map { textUndo.manager(for: $0) } }

    /// The editor stops showing `url` (its text view still holds its text).
    func leftFile(_ url: URL) {
        textUndo.editor(self, left: url, text: textView.string)   // typing in the next file starts its own step
    }

    /// The editor shows `url` with `text`; `reloaded` when it showed the
    /// file already and the text on disk changed under it.
    func enteredFile(_ url: URL, text: String, reloaded: Bool) {
        if reloaded { textUndo.clear(url) }
        textUndo.editor(self, entered: url, text: text)
    }

    /// The selections a step starts and ends with: the insertion points
    /// with several, else the selection.
    var selectionRangesForUndo: [NSRange] {
        textView.multipleRanges.isEmpty ? [textView.selectedRange()] : textView.multipleRanges
    }

    /// The text view is about to change `range` (it said yes): a step of
    /// the file's history, unless the change is a mirrored one or an undo.
    func recordUndo(_ range: NSRange, _ replacement: String) {
        textUndo.record(range, replacement, by: self)
    }

    /// Runs `body` as typing: its changes join the open "Typing" step
    /// while the insertion point stays where the last keystroke left it.
    func asTyping(_ body: () -> Void) {
        undoTyping += 1
        defer { undoTyping -= 1 }
        body()
    }

    /// Runs `body`'s changes (one keystroke at several insertion points) as
    /// one step.
    func asOneUndoStep(_ body: () -> Void) { textUndo.batch(by: self, body) }

    /// An undo or redo of the file's history: `edits` in order, then the
    /// step's selections. The change goes through the text view (so every
    /// editor follows it), recording nothing.
    func applyUndoEdits(_ edits: [(NSRange, String)], selections: [NSRange]) {
        _ = view
        clearMultipleSelection()
        for (r, s) in edits where textView.shouldChangeText(in: r, replacementString: s) {
            textView.replaceCharacters(in: r, with: s)
            textView.didChangeText()
        }
        let len = (textView.string as NSString).length
        let clamped = selections.map { r -> NSRange in
            let a = min(max(0, r.location), len)
            return NSRange(location: a, length: min(r.length, len - a))
        }
        if clamped.count > 1 { textView.setMultipleRanges(clamped) } else if let r = clamped.first { textView.setSelectedRange(r) }
        textView.scrollRangeToVisible(textView.selectedRange())
    }

    /// The text view changed the text (typing, a command, Undo or Redo):
    /// the other editors on the file show the change.
    func textChangedForUndo() {
        textUndo.mirror(from: self)
    }

    /// Shows the text another editor on the same file changed to, without
    /// a step of its own (the change is that editor's step, in the shared
    /// history) and without moving this editor's scroll position.
    func mirror(_ new: String, isDirty dirty: Bool) {
        let old = textView.string as NSString
        let n = new as NSString
        guard old as String != new else { isDirty = dirty; return }
        var start = 0
        while start < old.length, start < n.length, old.character(at: start) == n.character(at: start) { start += 1 }
        var oEnd = old.length, nEnd = n.length
        while oEnd > start, nEnd > start, old.character(at: oEnd - 1) == n.character(at: nEnd - 1) { oEnd -= 1; nEnd -= 1 }
        let range = NSRange(location: start, length: oEnd - start)
        let replacement = n.substring(with: NSRange(location: start, length: nEnd - start))
        let delta = nEnd - oEnd
        func map(_ o: Int) -> Int { o >= oEnd ? o + delta : min(o, nEnd) }
        let sel = textView.selectedRange()
        let a = map(sel.location), b = map(NSMaxRange(sel))
        isMirroringEdit = true
        defer { isMirroringEdit = false }
        if textView.shouldChangeText(in: range, replacementString: replacement) {
            textView.replaceCharacters(in: range, with: replacement)
            textView.didChangeText()
        }
        textView.setSelectedRange(NSRange(location: a, length: max(0, b - a)))
        isDirty = dirty
    }
}
