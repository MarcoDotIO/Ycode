import Foundation
import Testing
import YcodeSyntax
@testable import YcodeEditorKit

/// P-061 (`specs/ide/parity-inventory.md`): several insertion points.
/// ⌃⇧-click adds one (on one, removes it); typing and deleting edit at
/// each; ⌘Z undoes a typed run as one step and brings the insertion points
/// back; the arrows move every one; a click or Escape returns to one
/// (`editor-depth-observed.md` §8). Edit ▸ Undo names the step as the
/// macOS editor does (beta 5 leftover: "Text undo belongs to the file").
@Suite struct EditorMultipleSelectionTests {
    func buffer(_ text: String, caret: Int = 0) -> EditorBuffer {
        let b = EditorBuffer(text: text, language: .swift, typingOptions: TypingOptions(autoIndent: false, autoClose: false, encloseSelection: false))
        b.setCaret(caret)
        return b
    }

    /// "let a = 1\nlet b = 2\nlet c = 3\n" with insertion points after
    /// each `let`.
    func threeCarets() -> EditorBuffer {
        let b = buffer("let a = 1\nlet b = 2\nlet c = 3\n", caret: 3)
        b.addInsertionPoint(at: 13)
        b.addInsertionPoint(at: 23)
        return b
    }

    @Test func controlShiftClickAddsInsertionPoints() {
        let b = threeCarets()
        #expect(b.selectionCount == 3 && b.hasMultipleSelections)
        #expect(b.selectionRanges == [NSRange(location: 3, length: 0), NSRange(location: 13, length: 0), NSRange(location: 23, length: 0)])
        // The last one added is the primary one.
        #expect(b.caret == 23)
        // ⌃⇧-click on one already there removes it (§8), down to one.
        b.addInsertionPoint(at: 13)
        #expect(b.selectionRanges.map(\.location) == [3, 23] && b.caret == 23)
        b.addInsertionPoint(at: 3)
        b.addInsertionPoint(at: 23)
        #expect(b.selectionCount == 1 && b.caret == 23)
    }

    @Test func typingEditsEveryInsertionPointAndUndoesAsOneStep() {
        let b = threeCarets()
        for c in "Var" { b.insertText(String(c)) }
        #expect(b.text == "letVar a = 1\nletVar b = 2\nletVar c = 3\n")
        #expect(b.selectionRanges == [NSRange(location: 6, length: 0), NSRange(location: 19, length: 0), NSRange(location: 32, length: 0)])
        #expect(b.undoActionName == "Typing" && b.undoMenuTitle == "Undo Typing")
        b.undo()
        #expect(b.text == "let a = 1\nlet b = 2\nlet c = 3\n")
        // The insertion points come back with the text.
        #expect(b.selectionCount == 3 && b.selectionRanges.map(\.location) == [3, 13, 23])
        #expect(!b.canUndo && b.redoMenuTitle == "Redo Typing")
        b.redo()
        #expect(b.text == "letVar a = 1\nletVar b = 2\nletVar c = 3\n" && b.selectionCount == 3)
    }

    @Test func deletingAtEveryInsertionPoint() {
        let b = threeCarets()
        b.deleteBackward()
        b.deleteBackward()
        #expect(b.text == "l a = 1\nl b = 2\nl c = 3\n")
        b.deleteForward()
        #expect(b.text == "la = 1\nlb = 2\nlc = 3\n")
        b.undo()
        #expect(b.text == "l a = 1\nl b = 2\nl c = 3\n")
        b.undo()
        #expect(b.text == "let a = 1\nlet b = 2\nlet c = 3\n" && b.selectionCount == 3)
    }

    @Test func selectionsAreReplacedAndCopiedOnePerLine() {
        let b = buffer("one two one two")
        b.setSelections(ranges: [NSRange(location: 0, length: 3), NSRange(location: 8, length: 3)])
        #expect(b.copyText() == "one\none")
        b.insertText("1")
        #expect(b.text == "1 two 1 two" && b.selectionRanges.map(\.location) == [1, 7])
        b.undo()
        #expect(b.selectionRanges == [NSRange(location: 0, length: 3), NSRange(location: 8, length: 3)])
        #expect(b.cutText() == "one\none")
        #expect(b.text == " two  two" && b.undoActionName == "Cut")
        b.paste("X")
        #expect(b.text == "X two X two" && b.undoActionName == "Paste")
    }

    @Test func arrowsMoveEveryInsertionPoint() {
        let b = threeCarets()
        b.move(.character, forward: true)
        #expect(b.selectionRanges.map(\.location) == [4, 14, 24] && b.caret == 24)
        b.move(.character, forward: false)
        b.move(.character, forward: false)
        #expect(b.selectionRanges.map(\.location) == [2, 12, 22])
        // Up: each goes up a line, the top one to the document's start.
        let layout = EditorLineLayout(tabWidth: 4, advance: 7) { _ in 7 }
        b.moveVertically(lines: -1, layout: layout)
        #expect(b.selectionRanges.map(\.location) == [0, 2, 12])
        b.moveVertically(lines: 1, layout: layout)
        #expect(b.selectionRanges.map(\.location) == [10, 12, 22])
        // Shift extends each.
        b.move(.character, forward: true, extending: true)
        #expect(b.selectionRanges == [NSRange(location: 10, length: 1), NSRange(location: 12, length: 1), NSRange(location: 22, length: 1)])
    }

    /// Fix round 3: down through an empty line and back up, each point
    /// comes back to its own column, as one caret does (its goal column).
    @Test func upAndDownKeepEachPointsColumn() {
        let b = buffer("let alpha = 1\n\nlet gamma = 3\nlet delta = 4\n", caret: 5)
        b.addInsertionPoint(at: 20)
        let layout = EditorLineLayout(tabWidth: 4, advance: 7) { _ in 7 }
        b.moveVertically(lines: 1, layout: layout)
        #expect(b.selectionRanges.map(\.location) == [14, 34])   // the empty line, and line 4 column 6
        b.moveVertically(lines: -1, layout: layout)
        #expect(b.selectionRanges.map(\.location) == [5, 20])
        // A move across starts again from where the points are.
        b.move(.character, forward: true)
        b.moveVertically(lines: 1, layout: layout)
        #expect(b.selectionRanges.map(\.location) == [14, 35])
    }

    @Test func aClickOrEscapeReturnsToOneSelection() {
        let c = threeCarets()
        c.setCaret(0)
        #expect(c.selectionCount == 1 && c.caret == 0)
        let d = threeCarets()
        d.collapseSelections()
        #expect(d.selectionCount == 1 && d.caret == 23)
        // Typing after the selections went back to one starts its own step.
        d.insertText("x")
        d.undo()
        #expect(d.text == "let a = 1\nlet b = 2\nlet c = 3\n")
    }

    @Test func newlinesAndTabsAtEveryInsertionPoint() {
        let b = buffer("ab\ncd", caret: 1)
        b.addInsertionPoint(at: 4)
        b.newline()
        #expect(b.text == "a\nb\nc\nd")
        b.tab(backward: false)
        #expect(b.text == "a\n    b\nc\n    d")
    }

    @Test func undoNamesFollowTheMacOSEditor() {
        let b = buffer("abc def")
        b.setCaret(3)
        b.insertText("x")
        #expect(b.undoMenuTitle == "Undo Typing")
        b.deleteForward()
        #expect(b.undoMenuTitle == "Undo")
        b.setSelection(EditorSelection(anchor: 0, head: 2))
        _ = b.cutText()
        #expect(b.undoMenuTitle == "Undo Cut")
        b.paste("zz")
        #expect(b.undoMenuTitle == "Undo Paste")
        b.toggleComment()
        #expect(b.undoMenuTitle == "Undo Comment Selection")
        b.replace(NSRange(location: 0, length: 0), with: "q", actionName: "Shift Right")
        #expect(b.undoMenuTitle == "Undo Shift Right")
        b.undo()
        #expect(b.redoMenuTitle == "Redo Shift Right" && b.undoMenuTitle == "Undo Comment Selection")
        while b.canUndo { b.undo() }
        #expect(b.undoMenuTitle == "Undo" && b.undoActionName == nil)
    }
}
