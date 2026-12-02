import Foundation
import YcodeSyntax

// YcodeEditorKit: the source editor's model without a toolkit (docs/PARITY.md
// §5.9). The text lives in `SyntaxDocument` (its UTF-16 array and line index),
// so edits re-highlight incrementally and the typing rules shared with the
// AppKit editor (`TypingRules`) apply as they are. Offsets are UTF-16 code
// units; lines are 0-based.

/// A selection: the anchor stays put while the head (the caret) moves.
public struct EditorSelection: Equatable, Hashable, Sendable {
    public var anchor: Int
    public var head: Int

    public init(anchor: Int, head: Int) {
        self.anchor = anchor
        self.head = head
    }

    public init(caret: Int) { self.init(anchor: caret, head: caret) }

    public init(_ r: NSRange) { self.init(anchor: r.location, head: r.location + r.length) }

    public var range: Range<Int> { min(anchor, head)..<max(anchor, head) }
    public var nsRange: NSRange { NSRange(location: range.lowerBound, length: range.count) }
    public var isEmpty: Bool { anchor == head }
}

/// The text, selection, marked text and undo history of one editor.
///
/// Undo follows OVText's `TextEditingModel`: typing coalesces into one step
/// while the caret stays with it (typing over a selection starts the step);
/// so do consecutive deletions in one direction. Moving the caret, pasting,
/// cutting or deleting a selection starts a new step.
///
/// Not observable on purpose: an editor draws it when it changes
/// (`revision`), and views that should follow coarse changes (unsaved or not)
/// follow the shell's model, so typing does not update the window's views.
public final class EditorBuffer {
    /// The text and its colors (made again when the coloring language
    /// changes, `setColoringLanguage`).
    public private(set) var document: SyntaxDocument
    /// The language the file's name gives (Editor ▸ Syntax Coloring ▸
    /// Default for File Type).
    public let fileLanguage: SyntaxLanguage
    /// Editor ▸ Syntax Coloring's choice; nil: the file's own language.
    public private(set) var coloringOverride: SyntaxLanguage?
    /// Changes with every change of the text or selection (views read it).
    public private(set) var revision = 0
    /// Changes with every change of the text (and of its coloring language).
    public private(set) var textRevision = 0
    public private(set) var selection = EditorSelection(caret: 0)
    /// The other selections or insertion points besides `selection`, in
    /// text order (P-061: ⌃⇧-click adds insertion points; Select Column
    /// Up / Down, Split Selection By Lines and Edit All in Scope make
    /// several). Empty: the ordinary single selection. Typing and deleting
    /// edit at each as one undo step; Escape, a click or moving the caret
    /// returns to one (EditorBuffer+Selections.swift).
    public internal(set) var otherSelections: [EditorSelection] = []
    /// Uncommitted input-method text shown at the selection; not in the text.
    public private(set) var markedText = ""
    /// The cursor within `markedText` (Characters).
    public private(set) var markedCursor = 0
    /// Refuses every change of the text (a file that could not be decoded
    /// or written).
    public var isReadOnly = false
    /// Settings ▸ Editing ▸ Indentation.
    public var typingOptions: TypingOptions
    /// Runs after each change of the text: the range replaced and the new text.
    public var onTextChange: ((NSRange, String) -> Void)?

    /// Offsets of closers inserted automatically, not yet typed over.
    public private(set) var pendingClosers: Set<Int> = []
    /// The x the caret keeps while it moves vertically.
    var goalX: CGFloat?
    /// The x each of several insertion points keeps while they move
    /// vertically, with the selections they were left at.
    var multipleGoals: (selections: [EditorSelection], xs: [CGFloat])?

    private struct Edit {
        var location: Int
        var removed: [UInt16]
        var inserted: [UInt16]
    }

    private struct Group {
        var edits: [Edit]
        var selectionBefore: EditorSelection
        var selectionAfter: EditorSelection
        var stateBefore: Int
        var stateAfter: Int
        /// The other selections before and after (several insertion points).
        var othersBefore: [EditorSelection] = []
        var othersAfter: [EditorSelection] = []
        /// What Edit ▸ Undo names it ("Typing", "Paste", …; empty: plain "Undo").
        var name = ""
    }

    enum EditKind: Equatable { case typing, deleteBackward, deleteForward, other }

    private var undoStack: [Group] = []
    private var redoStack: [Group] = []
    /// The kind of the group edits may still join.
    private var openKind: EditKind?
    /// Identifies the text's state: equal states mean equal text.
    private var state = 0
    private var nextState = 1
    private var savedState: Int? = 0
    /// Maximum number of undo steps kept.
    public var undoLimit = 10_000

    /// Swift files longer than this are colored by the lexer alone: the
    /// parser's pass over them takes a noticeable fraction of a second after
    /// every pause in typing.
    public static let parserLineLimit = 20_000

    public init(text: String, language: SyntaxLanguage, typingOptions: TypingOptions = TypingOptions(), deferParse: Bool = true) {
        var lines = 1
        if language == .swift { for u in text.utf8 where u == 10 { lines += 1 } }
        document = SyntaxDocument(text: text, language: language, usesParser: lines <= Self.parserLineLimit, deferParse: deferParse)
        fileLanguage = language
        self.typingOptions = typingOptions
    }

    // MARK: Syntax coloring

    /// Editor ▸ Syntax Coloring: colors (and edits, with its typing rules)
    /// the text as `language`; nil goes back to the file's own language
    /// (Default for File Type), `.plain` is None. The text, selections,
    /// saved state and undo history stay; the parser pass, when the new
    /// language has one, follows `refineHighlighting()`.
    public func setColoringLanguage(_ language: SyntaxLanguage?) {
        let target = language ?? fileLanguage
        coloringOverride = language
        guard target != document.language else { return }
        let text = document.text
        var lines = 1
        if target == .swift { for u in text.utf8 where u == 10 { lines += 1 } }
        document = SyntaxDocument(text: text, language: target, usesParser: lines <= Self.parserLineLimit, deferParse: true)
        pendingClosers = []
        textRevision &+= 1   // views that cache colors by the text's revision draw again
        touch()
    }

    // MARK: Reading

    public var text: String { document.text }
    public var length: Int { document.units.count }
    public var lineCount: Int { document.lineCount }
    public var language: SyntaxLanguage { document.language }
    public var caret: Int { selection.head }
    public var caretLine: Int { document.line(containing: selection.head) }
    /// The caret's column, 0-based, in UTF-16 units from the line's start.
    public var caretColumn: Int { selection.head - document.lineStart(caretLine) }
    public var hasMarkedText: Bool { !markedText.isEmpty }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    /// The last step's name as Edit ▸ Undo shows it, as the macOS editor's
    /// text view names its steps: "Typing" for typed text, Return, Tab and
    /// Delete Backward; "Paste"; "Cut"; a command's own name ("Comment
    /// Selection", "Move Line Up", …); empty for the rest (Delete Forward,
    /// Edit ▸ Delete). Nil with nothing to undo.
    public var undoActionName: String? { undoStack.last?.name }
    public var redoActionName: String? { redoStack.last?.name }
    /// "Undo Typing", "Undo" (no name), as the macOS menu item reads.
    public var undoMenuTitle: String { Self.menuTitle("Undo", undoActionName) }
    public var redoMenuTitle: String { Self.menuTitle("Redo", redoActionName) }

    static func menuTitle(_ verb: String, _ name: String?) -> String {
        guard let name, !name.isEmpty else { return verb }
        return verb + " " + name
    }
    /// Whether the text differs from the last saved (or loaded) state.
    public var isDirty: Bool { savedState != state }
    public var selectedText: String { string(selection.range) }

    public func string(_ r: Range<Int>) -> String {
        String(decoding: document.units[max(0, r.lowerBound)..<min(length, r.upperBound)], as: UTF16.self)
    }

    // MARK: Saved state

    /// The current text is what is on disk now.
    public func markSaved() {
        savedState = state
        touch()
    }

    // MARK: Selection

    /// An offset moved off the middle of a line ending.
    func normalized(_ offset: Int) -> Int {
        let o = min(max(offset, 0), length)
        let u = document.units
        if o > 0, o < u.count, u[o - 1] == 13, u[o] == 10 { return o - 1 }
        return o
    }

    public func setSelection(_ s: EditorSelection) {
        let c = EditorSelection(anchor: normalized(s.anchor), head: normalized(s.head))
        if c != selection || !otherSelections.isEmpty { openKind = nil }
        selection = c
        otherSelections = []
        goalX = nil
        dropClosersOffCaretLine()
        touch()
    }

    public func setCaret(_ offset: Int) { setSelection(EditorSelection(caret: offset)) }

    /// Moves the head, keeping the anchor (shift-click, drags).
    public func extendSelection(to offset: Int) {
        setSelection(EditorSelection(anchor: selection.anchor, head: offset))
    }

    public func selectAll() { setSelection(EditorSelection(anchor: 0, head: length)) }

    // MARK: Generic edits

    private func touch() { revision &+= 1 }

    /// Replaces `range` as one edit of kind `kind` and selects `after`.
    func apply(_ range: NSRange, _ replacement: String, selection after: EditorSelection, kind: EditKind, name: String? = nil) {
        guard !isReadOnly else { return }
        let loc = min(max(range.location, 0), length)
        let len = min(max(range.length, 0), length - loc)
        let removed = Array(document.units[loc..<(loc + len)])
        let inserted = Array(replacement.utf16)
        if removed == inserted, after == selection { return }
        let before = selection, othersBefore = otherSelections
        pendingClosers = TypingRules.adjust(pendingClosers, editing: NSRange(location: loc, length: len), replacementLength: inserted.count)
        document.replace(NSRange(location: loc, length: len), with: replacement)
        let edit = Edit(location: loc, removed: removed, inserted: inserted)
        redoStack.removeAll()
        let newState = nextState
        nextState += 1
        if kind != .other, openKind == kind, var last = undoStack.popLast() {
            last.edits.append(edit)
            last.selectionAfter = EditorSelection(anchor: normalized(after.anchor), head: normalized(after.head))
            last.stateAfter = newState
            last.othersAfter = []
            undoStack.append(last)
        } else {
            undoStack.append(Group(edits: [edit], selectionBefore: before,
                                   selectionAfter: EditorSelection(anchor: normalized(after.anchor), head: normalized(after.head)),
                                   stateBefore: state, stateAfter: newState, othersBefore: othersBefore,
                                   name: name ?? Self.defaultName(kind)))
            if undoStack.count > undoLimit { undoStack.removeFirst() }
        }
        state = newState
        openKind = kind == .other ? nil : kind
        otherSelections = []
        selection = EditorSelection(anchor: normalized(after.anchor), head: normalized(after.head))
        goalX = nil
        textChanged(NSRange(location: loc, length: len), replacement)
    }

    /// A step's name by its kind (the macOS text view's: typing and
    /// Delete Backward are "Typing"; Delete Forward has none).
    static func defaultName(_ kind: EditKind) -> String {
        switch kind {
        case .typing, .deleteBackward: "Typing"
        case .deleteForward, .other: ""
        }
    }

    private func textChanged(_ range: NSRange, _ replacement: String) {
        textRevision &+= 1
        touch()
        onTextChange?(range, replacement)
    }

    /// Replaces `range` as its own undo step; `selection` defaults to a caret
    /// after the new text.
    /// `actionName` names the step in Edit ▸ Undo ("Shift Right").
    public func replace(_ range: NSRange, with replacement: String, selection after: EditorSelection? = nil, actionName: String = "") {
        apply(range, replacement, selection: after ?? EditorSelection(caret: range.location + replacement.utf16.count), kind: .other, name: actionName)
    }

    /// Replaces several ranges of the current text as one undo step
    /// (non-overlapping; any order). The selection follows `after`, else a
    /// caret where it was, clamped.
    public func replaceAll(_ edits: [(range: NSRange, replacement: String)], selection after: EditorSelection? = nil, actionName: String = "") {
        guard !isReadOnly, !edits.isEmpty else { return }
        let before = selection, othersBefore = otherSelections
        var made: [Edit] = []
        made.reserveCapacity(edits.count)
        pendingClosers = []
        let stateBefore = state
        let newState = nextState
        nextState += 1
        state = newState
        // From the end, so earlier ranges stay valid.
        for e in edits.sorted(by: { $0.range.location > $1.range.location }) {
            let loc = min(max(e.range.location, 0), length)
            let len = min(max(e.range.length, 0), length - loc)
            let r = NSRange(location: loc, length: len)
            made.append(Edit(location: loc, removed: Array(document.units[loc..<(loc + len)]), inserted: Array(e.replacement.utf16)))
            document.replace(r, with: e.replacement)
            textChanged(r, e.replacement)
        }
        let c = after ?? EditorSelection(caret: selection.head)
        let end = EditorSelection(anchor: normalized(c.anchor), head: normalized(c.head))
        redoStack.removeAll()
        undoStack.append(Group(edits: made, selectionBefore: before, selectionAfter: end, stateBefore: stateBefore, stateAfter: newState,
                               othersBefore: othersBefore, name: actionName))
        openKind = nil
        otherSelections = []
        selection = end
        goalX = nil
        touch()
    }

    // MARK: Typing

    /// Whether the typing rules apply now.
    private var typingRulesApply: Bool { !hasMarkedText }

    private func type(_ e: TypingEdit) {
        apply(e.range, e.replacement, selection: EditorSelection(e.selection), kind: .typing)
    }

    /// Text typed at the keyboard (or committed by an input method): steps
    /// over an automatic closer, encloses a selection, pairs brackets and
    /// quotes, re-indents; else inserts it.
    public func insertText(_ s: String) {
        guard !isReadOnly, !s.isEmpty else { return }
        clearMarkedText()
        // At several insertion points: the text as it is at each (P-061).
        if !otherSelections.isEmpty {
            let text = s == "\r" || s == "\r\n" ? "\n" : s
            editEachSelection(kind: .typing) { (range: $0.range, text: text) }
            return
        }
        let startsOver = !selection.isEmpty
        if startsOver { openKind = nil }
        if s == "\n" || s == "\r" || s == "\r\n" { newline(); return }
        if s.utf16.count == 1 {
            if let r = TypingRules.insert(s, in: document, selection: selection.nsRange, options: typingOptions, pendingClosers: pendingClosers) {
                if let o = r.steppedOver {
                    pendingClosers.remove(o)
                    selection = EditorSelection(r.edit.selection)
                    goalX = nil
                    touch()
                } else {
                    type(r.edit)
                    pendingClosers.formUnion(r.insertedClosers)
                }
            } else {
                insertPlain(s)
            }
            if selection.isEmpty, let e = TypingRules.reindentAfterTyping(s, in: document, caret: selection.head, options: typingOptions) {
                type(e)
            }
            return
        }
        insertPlain(s)
    }

    private func insertPlain(_ s: String) {
        let r = selection.nsRange
        apply(r, s, selection: EditorSelection(caret: r.location + s.utf16.count), kind: .typing)
    }

    /// Return: the newline indented by the structure.
    public func newline() {
        guard !isReadOnly else { return }
        clearMarkedText()
        if !otherSelections.isEmpty { return insertText("\n") }
        if !selection.isEmpty { openKind = nil }
        type(TypingRules.newline(in: document, selection: selection.nsRange, options: typingOptions))
        // A line typed is one undo step; the next line starts another.
        openKind = nil
    }

    /// Tab and Shift-Tab per the Tab key setting.
    public func tab(backward: Bool) {
        guard !isReadOnly else { return }
        clearMarkedText()
        if !otherSelections.isEmpty {
            guard !backward else { return }
            let unit = typingOptions.indent.usesTabs ? "\t" : String(repeating: " ", count: typingOptions.indent.indentWidth)
            return insertText(unit)
        }
        if let e = TypingRules.tab(in: document, selection: selection.nsRange, backward: backward, options: typingOptions) {
            if selection.isEmpty { type(e) } else { apply(e.range, e.replacement, selection: EditorSelection(e.selection), kind: .other, name: "Typing") }
        }
    }

    /// Comment Selection (⌘/).
    public func toggleComment() {
        guard !isReadOnly, let e = TypingRules.toggleComment(in: document, selection: selection.nsRange) else { return }
        apply(e.range, e.replacement, selection: EditorSelection(e.selection), kind: .other, name: "Comment Selection")
    }

    /// Paste: the text as it is, its own undo step.
    public func paste(_ s: String) {
        guard !isReadOnly, !s.isEmpty else { return }
        clearMarkedText()
        openKind = nil
        let text = s.utf8.contains(13) ? s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") : s
        if !otherSelections.isEmpty {
            editEachSelection(kind: .other, name: "Paste") { (range: $0.range, text: text) }
            return
        }
        let r = selection.nsRange
        apply(r, text, selection: EditorSelection(caret: r.location + text.utf16.count), kind: .other, name: "Paste")
    }

    /// The selection's text, or nil with none; with several selections,
    /// their texts one per line.
    public func copyText() -> String? {
        guard !otherSelections.isEmpty else { return selection.isEmpty ? nil : selectedText }
        let parts = allSelections.filter { !$0.isEmpty }.map { string($0.range) }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    /// Removes the selection and returns its text.
    public func cutText() -> String? {
        guard !isReadOnly, let t = copyText() else { return nil }
        deleteSelection(name: "Cut")
        return t
    }

    /// Deletes the selection (each selection) as its own undo step.
    public func deleteSelection(name: String = "") {
        if !otherSelections.isEmpty {
            editEachSelection(kind: .other, name: name) { $0.isEmpty ? nil : (range: $0.range, text: "") }
            return
        }
        guard !selection.isEmpty else { return }
        let r = selection.nsRange
        apply(r, "", selection: EditorSelection(caret: r.location), kind: .other, name: name)
    }

    /// Delete Backward: the selection, an automatic pair, or back to the
    /// target of `unit`.
    public func deleteBackward(_ unit: EditorMovement = .character) {
        guard !isReadOnly else { return }
        clearMarkedText()
        if !otherSelections.isEmpty {
            editEachSelection(kind: unit == .character ? .deleteBackward : .other) { s in
                if !s.isEmpty { return (range: s.range, text: "") }
                let to = self.target(of: unit, from: s.head, forward: false)
                return to < s.head ? (range: to..<s.head, text: "") : nil
            }
            return
        }
        if !selection.isEmpty { apply(selection.nsRange, "", selection: EditorSelection(caret: selection.range.lowerBound), kind: .other, name: "Typing"); return }
        if unit == .character, let e = TypingRules.deleteBackward(in: document, selection: selection.nsRange, pendingClosers: pendingClosers) {
            apply(e.range, e.replacement, selection: EditorSelection(e.selection), kind: .deleteBackward)
            return
        }
        let to = target(of: unit, from: selection.head, forward: false)
        guard to < selection.head else { return }
        apply(NSRange(location: to, length: selection.head - to), "", selection: EditorSelection(caret: to), kind: .deleteBackward)
    }

    /// Delete Forward.
    public func deleteForward(_ unit: EditorMovement = .character) {
        guard !isReadOnly else { return }
        clearMarkedText()
        if !otherSelections.isEmpty {
            editEachSelection(kind: .deleteForward) { s in
                if !s.isEmpty { return (range: s.range, text: "") }
                let to = self.target(of: unit, from: s.head, forward: true)
                return to > s.head ? (range: s.head..<to, text: "") : nil
            }
            return
        }
        if !selection.isEmpty { deleteSelection(); return }
        let to = target(of: unit, from: selection.head, forward: true)
        guard to > selection.head else { return }
        apply(NSRange(location: selection.head, length: to - selection.head), "", selection: EditorSelection(caret: selection.head), kind: .deleteForward)
    }

    // MARK: Marked text

    /// The input method's uncommitted text (empty ends the composition).
    public func setMarkedText(_ s: String, cursor: Int) {
        guard !isReadOnly else { return }
        if !s.isEmpty, !otherSelections.isEmpty { collapseSelections() }   // an input method composes at one caret
        if !s.isEmpty, markedText.isEmpty, !selection.isEmpty { deleteSelection() }
        markedText = s
        markedCursor = min(max(cursor, 0), s.count)
        touch()
    }

    private func clearMarkedText() {
        guard hasMarkedText else { return }
        markedText = ""
        markedCursor = 0
        touch()
    }

    // MARK: Undo

    /// Ends the open undo step (a pause, a save).
    public func breakUndoGroup() { openKind = nil }

    /// Forgets every undo and redo step: the file's history ends (it was
    /// reloaded after a change on disk; `source-editor.md`, "Text undo
    /// belongs to the file"). The text and its saved state stay.
    public func clearUndoHistory() {
        undoStack.removeAll()
        redoStack.removeAll()
        openKind = nil
        touch()
    }

    public func undo() {
        guard !isReadOnly else { return }
        clearMarkedText()
        guard let g = undoStack.popLast() else { return }
        state = g.stateBefore
        for e in g.edits.reversed() {
            let replacement = String(decoding: e.removed, as: UTF16.self)
            let r = NSRange(location: e.location, length: e.inserted.count)
            document.replace(r, with: replacement)
            pendingClosers = []
            textChanged(r, replacement)
        }
        redoStack.append(g)
        openKind = nil
        selection = g.selectionBefore
        otherSelections = g.othersBefore
        goalX = nil
        touch()
    }

    public func redo() {
        guard !isReadOnly else { return }
        clearMarkedText()
        guard let g = redoStack.popLast() else { return }
        state = g.stateAfter
        for e in g.edits {
            let replacement = String(decoding: e.inserted, as: UTF16.self)
            let r = NSRange(location: e.location, length: e.removed.count)
            document.replace(r, with: replacement)
            pendingClosers = []
            textChanged(r, replacement)
        }
        undoStack.append(g)
        openKind = nil
        selection = g.selectionAfter
        otherSelections = g.othersAfter
        goalX = nil
        touch()
    }

    // MARK: Several selections

    /// Every selection in text order (the primary one included).
    public var allSelections: [EditorSelection] {
        otherSelections.isEmpty ? [selection] : (otherSelections + [selection]).sorted { ($0.range.lowerBound, $0.range.upperBound) < ($1.range.lowerBound, $1.range.upperBound) }
    }

    /// Sets the selections and the primary one (the caret that scrolls
    /// into view): sorted, overlapping ones merged; one returns to the
    /// ordinary selection.
    public func setSelections(_ list: [EditorSelection], primary: EditorSelection? = nil) {
        var merged: [EditorSelection] = []
        let clamped = list.map { EditorSelection(anchor: normalized($0.anchor), head: normalized($0.head)) }
        for s in clamped.sorted(by: { ($0.range.lowerBound, $0.range.upperBound) < ($1.range.lowerBound, $1.range.upperBound) }) {
            if let last = merged.last, s.range.lowerBound < last.range.upperBound || s == last
                || (s.isEmpty && last.isEmpty && s.head == last.head) {
                let lo = min(last.range.lowerBound, s.range.lowerBound), hi = max(last.range.upperBound, s.range.upperBound)
                merged[merged.count - 1] = last.isEmpty && s.isEmpty ? last : EditorSelection(anchor: lo, head: hi)
                continue
            }
            merged.append(s)
        }
        guard !merged.isEmpty else { return }
        let p = primary.map { EditorSelection(anchor: normalized($0.anchor), head: normalized($0.head)) }
        let main = merged.first { $0 == p }
            ?? merged.first { s in p.map { s.range.contains($0.head) || s.head == $0.head } ?? false }
            ?? merged[merged.count - 1]
        setSelection(main)
        otherSelections = merged.filter { $0 != main }
        touch()
    }

    /// Returns to the primary selection alone (Escape).
    public func collapseSelections() {
        guard !otherSelections.isEmpty else { return }
        otherSelections = []
        openKind = nil
        touch()
    }

    /// Edits at each selection as one undo step: `edit` gives the range to
    /// replace and its text for a selection, or nil to leave it. Each
    /// selection becomes an insertion point after its new text. Typing at
    /// several insertion points coalesces into one step, as at one caret.
    func editEachSelection(kind: EditKind, name: String? = nil, _ edit: (EditorSelection) -> (range: Range<Int>, text: String)?) {
        guard !isReadOnly else { return }
        let all = allSelections
        let primaryIndex = all.firstIndex(of: selection) ?? all.count - 1
        // One edit per selection, in order and not overlapping.
        var plan: [(range: Range<Int>, text: [UInt16])?] = []
        var end = 0
        for s in all {
            guard let e = edit(s) else { plan.append(nil); continue }
            let lo = min(max(e.range.lowerBound, 0), length), hi = min(max(e.range.upperBound, lo), length)
            guard lo >= end else { plan.append(nil); continue }
            plan.append((lo..<hi, Array(e.text.utf16)))
            end = hi
        }
        guard plan.contains(where: { $0 != nil }) else { return }
        let before = selection, othersBefore = otherSelections
        pendingClosers = []
        var made: [Edit] = []
        // From the end, so earlier ranges stay valid.
        for p in plan.reversed() {
            guard let p else { continue }
            let r = NSRange(location: p.range.lowerBound, length: p.range.count)
            let removed = Array(document.units[p.range])
            guard removed != p.text else { continue }
            made.append(Edit(location: r.location, removed: removed, inserted: p.text))
            let replacement = String(decoding: p.text, as: UTF16.self)
            document.replace(r, with: replacement)
            textChanged(r, replacement)
        }
        // The selections after: each edited one an insertion point after
        // its text; the others carried by the edits before them.
        var after: [EditorSelection] = []
        var delta = 0
        for (s, p) in zip(all, plan) {
            if let p {
                after.append(EditorSelection(caret: p.range.lowerBound + delta + p.text.count))
                delta += p.text.count - p.range.count
            } else {
                after.append(EditorSelection(anchor: s.anchor + delta, head: s.head + delta))
            }
        }
        let main = after[primaryIndex]
        var others: [EditorSelection] = []
        for (i, s) in after.enumerated() where i != primaryIndex && s != main && !others.contains(s) { others.append(s) }
        guard !made.isEmpty else {
            selection = main
            otherSelections = others
            touch()
            return
        }
        let newState = nextState
        nextState += 1
        redoStack.removeAll()
        if kind != .other, openKind == kind, var last = undoStack.popLast() {
            last.edits += made
            last.selectionAfter = main
            last.othersAfter = others
            last.stateAfter = newState
            undoStack.append(last)
        } else {
            undoStack.append(Group(edits: made, selectionBefore: before, selectionAfter: main, stateBefore: state, stateAfter: newState,
                                   othersBefore: othersBefore, othersAfter: others, name: name ?? Self.defaultName(kind)))
            if undoStack.count > undoLimit { undoStack.removeFirst() }
        }
        state = newState
        openKind = kind == .other ? nil : kind
        selection = main
        otherSelections = others
        goalX = nil
        touch()
    }

    // MARK: Closers

    /// Automatic closers stay pending only while the caret stays on their line.
    private func dropClosersOffCaretLine() {
        guard !pendingClosers.isEmpty else { return }
        let line = document.line(containing: selection.head)
        pendingClosers = pendingClosers.filter { $0 <= length && document.line(containing: $0) == line }
    }

    // MARK: Highlighting

    /// Runs the parser pass when it has work (Swift): call after typing
    /// pauses. Returns whether colors may have changed.
    @discardableResult
    public func refineHighlighting() -> Bool {
        guard document.needsRefinement, document.refine() != nil else { return false }
        touch()
        return true
    }
}
