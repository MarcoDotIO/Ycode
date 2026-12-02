import Foundation
import SwiftUI
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell
#if os(Linux)
import OVPlatform
#endif

// YCODE_IDE_B6EDITING=<prefix>: B6-EDITING (1.0.0-beta.6) on the Linux IDE.
// Open a workspace whose folder has YCODE_IDE_B6EDITING_FILE (default
// "Points.swift") with at least three lines starting "let " and a
// `<#placeholder#>` on a later line.
//
//   three-points     ⌃⇧-click (Ctrl+Shift) after "let" on lines 2 and 3:
//                    three insertion points, "3 selected ranges" (P-061)
//   typed            "Var" typed at the three
//   undone           Ctrl+Z: one step, the insertion points back
//   placeholder      Escape, then Tab: the placeholder selected as a token (P-077)
//   column           Editor ▸ Selection ▸ Select Column Down twice (P-061)
//   removed          → and ↓ move every point, ↑ back, Ctrl+Shift-click on
//                    the middle one removes it (`editor-depth-observed.md` §8)
//
// Each state writes <prefix>-<state>.png and prints a "b6editing …" line;
// the keys (⌥ by word, Ctrl to the line's end, P-077) and the Undo titles
// print lines of their own.
extension ShellDriver {
    #if os(Linux)
    static func b6EditingWalk(_ app: ShellAppModel, prefix: String) async {
        guard let w = app.workspace else { say("b6editing: no workspace"); return }
        let name = ProcessInfo.processInfo.environment["YCODE_IDE_B6EDITING_FILE"] ?? "Points.swift"
        let folder = w.session.model.kind == .package ? w.session.model.url : w.session.model.url.deletingLastPathComponent()
        w.open(folder.appendingPathComponent(name).path)
        await pause(0.6)
        guard let doc = w.editor, let source = frame("source") else { say("b6editing: no editor"); return }
        let c = SourceEditorController.of(doc)
        let b = doc.buffer
        let original = b.text
        func shot(_ state: String) async {
            c.noteActivity(reveal: false)   // the carets show (their blink restarts)
            await pause(0.3)
            say("b6editing \(state): " + OpenViewsAutomation.screenshot(to: "\(prefix)-\(state).png"))
        }
        // The window point of an offset (the middle of its line).
        func point(_ offset: Int) -> CGPoint {
            let n = b.document.line(containing: offset)
            let p = c.position(ofOffset: offset, line: n)
            return CGPoint(x: source.minX + c.textOrigin + p.x - c.left + 1,
                           y: source.minY + c.lineTop(n) + CGFloat(p.row) * c.lineHeight - c.top + c.lineHeight / 2)
        }
        let lets = (0..<min(3, b.lineCount)).map { b.document.lineStart($0) + 3 }
        w.focusEditor()
        await pause(0.3)
        b.setCaret(lets[0])
        c.noteActivity(reveal: false)
        for o in lets.dropFirst() {
            await OpenViewsAutomation.click(at: point(o), modifiers: [.control, .shift])
            await pause(0.2)
        }
        await shot("three-points")
        say("b6editing points: count=\(b.selectionCount) at=\(b.selectionRanges.map(\.location)) status=\"\(c.positionText)\"")
        OpenViewsAutomation.type("Var")
        await pause(0.3)
        await shot("typed")
        say("b6editing typed: lines=\(b.text.split(separator: "\n").prefix(3).map(String.init)) undo=\"\(c.undoMenuTitle)\"")
        OpenViewsAutomation.press(.character("z"), modifiers: [.control])
        await pause(0.3)
        await shot("undone")
        say("b6editing undone: original=\(b.text == original) count=\(b.selectionCount) at=\(b.selectionRanges.map(\.location)) "
            + "redo=\"\(c.redoMenuTitle)\" canUndo=\(b.canUndo)")
        OpenViewsAutomation.press(.escape)
        await pause(0.2)
        say("b6editing escape: count=\(b.selectionCount) status=\"\(c.positionText)\"")
        // Keys (P-077): Alt+→ by word, Ctrl+→ to the line's end, Ctrl+← to its start.
        b.setCaret(0)
        OpenViewsAutomation.press(.rightArrow, modifiers: [.option])
        await pause(0.1)
        let word = b.caret
        OpenViewsAutomation.press(.rightArrow, modifiers: [.control])
        await pause(0.1)
        let end = b.caret
        OpenViewsAutomation.press(.leftArrow, modifiers: [.control])
        await pause(0.1)
        say("b6editing keys: altRight=\(word) ctrlRight=\(end) lineEnd=\(b.document.lineRange(0).upperBound) ctrlLeft=\(b.caret)")
        // Placeholders (P-077): Tab selects the token, Return puts its text in.
        OpenViewsAutomation.press(.tab)
        await pause(0.2)
        let token = b.selectedText
        await shot("placeholder")
        OpenViewsAutomation.press(.return)
        await pause(0.2)
        say("b6editing placeholder: selected=\"\(token)\" accepted=\(!b.text.contains(token) && b.text.contains("add(lhs")) undo=\"\(c.undoMenuTitle)\"")
        OpenViewsAutomation.press(.character("z"), modifiers: [.control])
        await pause(0.2)
        // Editor ▸ Selection ▸ Select Column Down (P-061).
        b.setCaret(lets[0])
        for _ in 0..<2 { _ = w.performEditorAction("selectColumnDown:") }
        c.noteActivity(reveal: false)
        await shot("column")
        say("b6editing column: count=\(b.selectionCount) at=\(b.selectionRanges.map(\.location)) status=\"\(c.positionText)\"")
        // §8: the arrows move every insertion point; Ctrl+Shift-click on one removes it.
        OpenViewsAutomation.press(.rightArrow)
        await pause(0.2)
        let moved = b.selectionRanges.map(\.location)
        OpenViewsAutomation.press(.downArrow)
        await pause(0.2)
        let down = b.selectionRanges.map(\.location)
        OpenViewsAutomation.press(.upArrow)
        await pause(0.2)
        await OpenViewsAutomation.click(at: point(b.selectionRanges[1].location), modifiers: [.control, .shift])
        await pause(0.3)
        await shot("removed")
        say("b6editing arrows: right=\(moved) down=\(down) afterRemove=\(b.selectionRanges.map(\.location)) status=\"\(c.positionText)\"")
        b.collapseSelections()
    }
    #endif
}
