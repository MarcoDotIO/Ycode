import AppKit
import CYcodeTestOffscreen
import Foundation
import Testing
@testable import YcodeIDECore
import YcodeProject
@testable import YcodeUI

private let ycodeDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// B6-EDITING (1.0.0-beta.6): P-061 of `specs/ide/parity-inventory.md`
/// (⌃⇧-click adds insertion points, "3 selected ranges" in the status bar,
/// typing edits at each, ⌘Z undoes it as one step) and beta 5's leftover
/// "Text undo belongs to the file": split panes on one file share one text
/// and one history, which survives a pane moving to another file; the
/// steps coalesce and are named as AppKit's text view names them. The
/// files are the temporary sample of `ProjectNavigatorOperationsTests`.
/// Offscreen windows only.
@MainActor
@Suite(.serialized) struct B6EditingUITests {
    typealias Ops = ProjectNavigatorOperationsTests
    static let shots = ycodeDir.appendingPathComponent(".build-ide/b6-shots")
    let undo = TextUndoPerFileUITests()

    func window() throws -> (Ops.Sample, WorkspaceWindowController) { try undo.window() }

    func endEvent() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

    /// Types `s` one key at a time at the editor's selections, each key an event.
    func keys(_ s: String, in e: SourceEditorController) {
        for c in s {
            e.textView.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0))
            endEvent()
        }
    }

    /// A ⌃⇧-click at a character offset, as AppKit delivers it (to the
    /// contextual menu first, then to the view).
    func controlShiftClick(_ e: SourceEditorController, at offset: Int) throws {
        let tv = e.textView
        let rect = try #require(tv.caretRect(at: offset))
        let p = tv.convert(NSPoint(x: rect.minX + 0.5, y: rect.midY), to: nil)
        let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [.control, .shift], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: tv.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                                    clickCount: 1, pressure: 1))
        #expect(tv.menu(for: event) == nil)
        tv.mouseDown(with: event)
        endEvent()
    }

    /// A ⌃⇧-click as a user makes it, delivered as AppKit delivers it: the
    /// mouse-down and -up through `NSWindow.sendEvent` (hit-testing, the contextual-menu path
    /// for ⌃ and the responder chain take part). The window must be
    /// ordered in (the offscreen guard keeps it off every display), and the
    /// app is never active in a test, so the text view takes the first
    /// mouse (`SourceTextView.takesFirstMouseForTesting`). Returns the
    /// menus the guard kept from opening meanwhile.
    @discardableResult
    func clickThroughTheWindow(_ e: SourceEditorController, at offset: Int, modifiers: NSEvent.ModifierFlags = [.control, .shift]) throws -> [String] {
        let tv = e.textView
        let window = try #require(tv.window)
        let rect = try #require(tv.caretRect(at: offset))
        let p = tv.convert(NSPoint(x: rect.minX + 0.5, y: rect.midY), to: nil)
        let before = YcodeOffscreenSuppressed().count
        let t = ProcessInfo.processInfo.systemUptime
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: modifiers, timestamp: t,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: p, modifierFlags: modifiers, timestamp: t + 0.05,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0))
        // A ⌃⇧-click runs no tracking loop: the mouse-up goes through the
        // window after the mouse-down. (Posted to the queue for a tracking
        // loop that never ran, it stayed there and the test process exited
        // silently after the test, code 0 and no report.)
        window.sendEvent(down)
        window.sendEvent(up)
        endEvent()
        return Array(YcodeOffscreenSuppressed().dropFirst(before))
    }

    /// An arrow key through the window (the text view is first responder).
    func arrow(_ wc: WorkspaceWindowController, _ key: UInt16, _ character: Int) throws {
        let window = try #require(wc.window)
        let s = String(Character(UnicodeScalar(character)!))
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function],
                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                  characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: key))
        window.sendEvent(event)
        endEvent()
    }

    /// The window ordered in (off every display) with the text focused.
    func orderIn(_ wc: WorkspaceWindowController) throws {
        let w = try #require(wc.window)
        w.makeKeyAndOrderFront(nil)   // the offscreen guard keeps it off every display
        w.contentView?.layoutSubtreeIfNeeded()
        w.makeFirstResponder(wc.editor.textView)
        endEvent()
    }

    func shot(_ wc: WorkspaceWindowController, _ name: String) {
        let dir = Self.shots
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let v = wc.window?.contentView else { return }
        v.layoutSubtreeIfNeeded()
        wc.window?.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: dir.appendingPathComponent(name))
    }

    @Test func controlShiftClickAddsInsertionPointsAndTypingIsOneStep() throws {
        let (s, wc) = try window()
        defer { s.remove() }
        let a = s.path("Nav/ToolMain.swift")
        wc.open(path: a, line: nil)
        let e = wc.editor
        let original = e.text
        let ns = original as NSString
        // After "struct", "static" and "print": three insertion points.
        let points = ["struct", "static", "print"].map { ns.range(of: $0).location + ($0 as NSString).length }
        e.textView.setSelectedRange(NSRange(location: points[0], length: 0))
        endEvent()
        try controlShiftClick(e, at: points[1])
        try controlShiftClick(e, at: points[2])
        #expect(e.selectionCount == 3)
        #expect(e.selectionRanges.map(\.location) == points)
        // The status bar reads "3 selected ranges".
        #expect(e.positionText == "3 selected ranges")
        #expect(wc.debugArea.positionLabel.stringValue == "3 selected ranges")
        keys("Ab", in: e)
        #expect(e.text.contains("structAb ToolMain") && e.text.contains("staticAb func") && e.text.contains("printAb(Model"))
        #expect(e.selectionRanges.count == 3)
        // ⌘Z undoes both keystrokes at all three points as one step and
        // brings the insertion points back.
        #expect(e.textView.undoManager?.undoActionName == "Typing")
        #expect(undo.commandZ(wc, e))
        #expect(e.text == original)
        #expect(e.selectionRanges.map(\.location) == points)
        #expect(e.textView.undoManager?.canUndo == false && e.textView.undoManager?.redoActionName == "Typing")
        // Escape returns to one; the status bar shows the line and column.
        e.textView.cancelOperation(nil)
        endEvent()
        #expect(e.selectionCount == 1)
        #expect(wc.debugArea.positionLabel.stringValue.hasPrefix("Line: "))
    }

    /// Fix round 1, bug 3: a real ⌃⇧-click (through the window, not the
    /// view's event methods) adds an insertion point and opens no menu; one
    /// on an insertion point removes it (`editor-depth-observed.md` §8).
    @Test func controlShiftClickThroughTheWindowAddsInsertionPoints() throws {
        SourceTextView.takesFirstMouseForTesting = true
        defer { SourceTextView.takesFirstMouseForTesting = false }
        let (s, wc) = try window()
        defer { s.remove(); wc.window?.orderOut(nil) }
        wc.open(path: s.path("Nav/ToolMain.swift"), line: nil)
        try orderIn(wc)
        let e = wc.editor
        let ns = e.text as NSString
        let points = ["struct", "static", "print"].map { ns.range(of: $0).location + ($0 as NSString).length }
        e.textView.setSelectedRange(NSRange(location: points[0], length: 0))
        endEvent()
        let menus1 = try clickThroughTheWindow(e, at: points[1])
        let menus2 = try clickThroughTheWindow(e, at: points[2])
        #expect(menus1.isEmpty && menus2.isEmpty, "a menu opened: \(menus1 + menus2)")
        #expect(e.selectionRanges.map(\.location) == points)
        #expect(wc.debugArea.positionLabel.stringValue == "3 selected ranges")
        keys("X", in: e)
        #expect(e.text.contains("structX ToolMain") && e.text.contains("staticX func") && e.text.contains("printX(Model"))
        // ⌃⇧-click on an insertion point removes it.
        let now = e.selectionRanges.map(\.location)
        try #require(now.count == 3)
        try clickThroughTheWindow(e, at: now[1])
        #expect(e.selectionRanges.map(\.location) == [now[0], now[2]])
        #expect(wc.debugArea.positionLabel.stringValue == "2 selected ranges")
    }

    /// A typed character through the window (the text view is first responder).
    func typeKey(_ wc: WorkspaceWindowController, _ c: String, keyCode: UInt16) throws {
        let window = try #require(wc.window)
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c,
                                                  isARepeat: false, keyCode: keyCode))
        window.sendEvent(event)
        endEvent()
    }

    /// Fix round 3: ↓ through an empty line and ↑ back bring each insertion
    /// point to its own column (the wave 1 and round 1 tests moved between
    /// lines of one length, where every column survives).
    @Test func upAndDownThroughTheWindowKeepEachPointsColumn() throws {
        let (s, wc) = try window()
        defer { s.remove(); wc.window?.orderOut(nil) }
        let path = s.path("Nav/Helpers.swift")
        try "let alpha = 1\n\nlet gamma = 3\nlet delta = 4\n".write(toFile: path, atomically: true, encoding: .utf8)
        wc.open(path: path, line: nil)
        try orderIn(wc)
        let e = wc.editor
        e.setSelections([NSRange(location: 5, length: 0), NSRange(location: 20, length: 0)])
        try arrow(wc, 125, NSDownArrowFunctionKey)
        #expect(e.selectionRanges.map(\.location) == [14, 34])
        try arrow(wc, 126, NSUpArrowFunctionKey)
        #expect(e.selectionRanges.map(\.location) == [5, 20], "each point back at its column")
    }

    /// Fix round 3: the status bar follows the focused editor. Two panes on
    /// one file: typing in the first mirrors the change into the second,
    /// which moved its own caret and wrote its line (1) into the status bar.
    @Test func theStatusBarFollowsTheFocusedEditorOnly() throws {
        let (s, wc) = try window()
        defer { s.remove(); wc.window?.orderOut(nil) }
        wc.open(path: s.path("Nav/ToolMain.swift"), line: nil)
        wc.splitEditor(nil)
        let second = wc.editor
        let first = try #require(wc.editorArea.allEditors.first { $0 !== second })
        wc.editorArea.focus(first)
        try orderIn(wc)
        #expect(wc.editor === first)
        // Line 3 of the first pane through the keys, then typing there.
        for _ in 0..<2 { try arrow(wc, 125, NSDownArrowFunctionKey) }
        try typeKey(wc, "x", keyCode: 7)
        #expect(first.caretPosition.line == 2 && second.text == first.text)
        #expect(wc.debugArea.positionLabel.stringValue.hasPrefix("Line: 3 "), "\(wc.debugArea.positionLabel.stringValue)")
        // Focus moves to the second pane: its position shows.
        wc.editorArea.focus(second)
        endEvent()
        #expect(wc.debugArea.positionLabel.stringValue.hasPrefix("Line: \(second.caretPosition.line + 1) "))
    }

    /// `editor-depth-observed.md` §8: ←, →, ↑ and ↓ move every insertion
    /// point; none collapse. Keys through the window.
    @Test func arrowsThroughTheWindowMoveEveryInsertionPoint() throws {
        let (s, wc) = try window()
        defer { s.remove(); wc.window?.orderOut(nil) }
        wc.open(path: s.path("Nav/ToolMain.swift"), line: nil)
        try orderIn(wc)
        let e = wc.editor
        let ns = e.text as NSString
        // "@main\nstruct ToolMain {\n    static func main() …": the starts of lines 2 and 3 plus 2.
        let a = ns.range(of: "struct").location + 2, b = ns.range(of: "    static").location + 2
        e.setSelections([NSRange(location: a, length: 0), NSRange(location: b, length: 0)])
        try arrow(wc, 124, NSRightArrowFunctionKey)
        #expect(e.selectionRanges.map(\.location) == [a + 1, b + 1])
        try arrow(wc, 123, NSLeftArrowFunctionKey)
        try arrow(wc, 123, NSLeftArrowFunctionKey)
        #expect(e.selectionRanges.map(\.location) == [a - 1, b - 1])
        // Up: each to the line above, same column ("@main" is line 1).
        try arrow(wc, 126, NSUpArrowFunctionKey)
        let line1 = 0, line2 = ns.range(of: "struct").location
        #expect(e.selectionRanges.map(\.location) == [line1 + 1, line2 + 1])
        try arrow(wc, 125, NSDownArrowFunctionKey)
        #expect(e.selectionRanges.map(\.location) == [a - 1, b - 1])
        #expect(e.selectionCount == 2)
    }

    @Test func deletingAtEveryInsertionPointIsTypingToo() throws {
        let (s, wc) = try window()
        defer { s.remove() }
        wc.open(path: s.path("Nav/ToolMain.swift"), line: nil)
        let e = wc.editor
        let original = e.text
        let ns = original as NSString
        let points = ["struct", "static"].map { ns.range(of: $0).location + ($0 as NSString).length }
        e.setSelections(points.map { NSRange(location: $0, length: 0) })
        for _ in 0..<2 {
            e.textView.deleteBackward(nil)
            endEvent()
        }
        #expect(e.text.contains("stru ToolMain") && e.text.contains("stat func"))
        #expect(e.textView.undoManager?.undoActionName == "Typing")
        #expect(undo.commandZ(wc, e))
        #expect(e.text == original && e.selectionRanges.count == 2)
    }

    /// The steps coalesce and are named as AppKit's text view names them.
    @Test func stepsFollowTheTextViewsCoalescingAndNames() throws {
        let (s, wc) = try window()
        defer { s.remove() }
        wc.open(path: s.path("Nav/Helpers.swift"), line: nil)
        let e = wc.editor
        let tv = e.textView
        let original = e.text
        let um = try #require(tv.undoManager)
        // Typing, a Return and Delete Backward: one "Typing" step.
        tv.setSelectedRange(NSRange(location: 4, length: 0))
        endEvent()
        keys("ab", in: e)
        tv.deleteBackward(nil)
        endEvent()
        keys("c", in: e)
        #expect(um.undoActionName == "Typing")
        undo.commandZ(wc, e)
        #expect(e.text == original && !um.canUndo)
        // Moving the insertion point starts a new step.
        tv.setSelectedRange(NSRange(location: 4, length: 0))
        keys("x", in: e)
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        endEvent()
        keys("y", in: e)
        undo.commandZ(wc, e)
        #expect(e.text == "funcx" + original.dropFirst(4))
        #expect(um.canUndo)
        undo.commandZ(wc, e)
        #expect(e.text == original)
        // Delete Forward is a step of its own, without a name.
        tv.setSelectedRange(NSRange(location: 4, length: 0))
        tv.deleteForward(nil)
        endEvent()
        #expect(um.canUndo && um.undoActionName == "")
        undo.commandZ(wc, e)
        #expect(e.text == original)
        // A command names its own step; redo follows it.
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        e.commentSelection(nil)
        endEvent()
        #expect(um.undoActionName == "Comment Selection")
        undo.commandZ(wc, e)
        #expect(e.text == original && um.redoActionName == "Comment Selection")
        wc.window?.makeFirstResponder(tv)
        #expect(tv.tryToPerform(Selector(("redo:")), with: nil))
        endEvent()
        #expect(e.text.hasPrefix("//"))
    }

    /// Beta 5 leftover: both panes edit one file, then one pane shows
    /// another file; the other pane undoes every step, and both panes show
    /// one text throughout.
    @Test func splitPanesShareOneTextAndHistoryAfterOneLeaves() throws {
        let (s, wc) = try window()
        defer { s.remove() }
        let a = s.path("Nav/Model.swift"), b = s.path("Nav/Helpers.swift")
        let aText = undo.disk(s, "Nav/Model.swift")
        wc.open(path: a, line: nil)
        let first = wc.editor
        wc.splitEditor(nil)
        let second = wc.editor
        #expect(second !== first && second.fileURL?.path == a)
        undo.type(" // one", in: first)
        undo.type(" // two", in: second, at: (second.text as NSString).length)
        #expect(first.text == second.text && first.text.contains(" // one") && first.text.hasSuffix(" // two"))
        // The second pane, which made a step, shows another file.
        wc.open(path: b, line: nil, in: second)
        #expect(second.fileURL?.path == b)
        // The first pane undoes both steps, in order.
        #expect(undo.undoItemEnabled(first))
        #expect(undo.commandZ(wc, first))
        #expect(!first.text.contains("// two") && first.text.contains("// one"))
        #expect(undo.commandZ(wc, first))
        #expect(first.text == aText)
        // Back in the second pane, the file's history is the same one: redo there.
        wc.open(path: a, line: nil, in: second)
        #expect(second.text == aText)
        #expect(second.textView.undoManager === first.textView.undoManager && second.textView.undoManager?.canRedo == true)
        wc.window?.makeFirstResponder(second.textView)
        #expect(second.textView.tryToPerform(Selector(("redo:")), with: nil))
        endEvent()
        #expect(first.text == second.text && first.text.contains("// one"))
    }

    @Test func screenshots() throws {
        let (s, wc) = try window()
        defer { s.remove() }
        let window = try #require(wc.window)
        window.appearance = NSAppearance(named: .darkAqua)
        window.setFrame(NSRect(x: -6000, y: -6000, width: 1400, height: 880), display: true)
        wc.open(path: s.path("Nav/ToolMain.swift"), line: nil)
        let e = wc.editor
        let ns = e.text as NSString
        let points = ["struct", "static", "print"].map { ns.range(of: $0).location + ($0 as NSString).length }
        e.textView.setSelectedRange(NSRange(location: points[0], length: 0))
        try controlShiftClick(e, at: points[1])
        try controlShiftClick(e, at: points[2])
        shot(wc, "editing-1-three-insertion-points-macos.png")
        keys("Ab", in: e)
        shot(wc, "editing-2-typed-at-three-macos.png")
        undo.commandZ(wc, e)
        shot(wc, "editing-3-after-cmd-z-macos.png")
        #expect(e.selectionCount == 3)
    }
}
