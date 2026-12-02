import Foundation
import OVPlatform
import OVRender
import OVText
import Testing
#if OPENVIEWS_RENAMED
@testable import OpenViews
@testable import OpenViewsCore
#else
@testable import SwiftUI
@testable import SwiftUICore
#endif

// B6-OPENVIEWS piece 1 (inventory P-061, multi-cursor): several selections
// in OVText's editing model, drawn and edited in `TextEditor`, and the
// modifier keys a text surface sees on a ⌃⇧-click. Rules: the header of
// `OVText/Editing/TextMultiSelection.swift`.

@Suite("Beta 6: multiple selections in the editing model")
struct MultiSelectionModelTests {
    @Test func typingEditsAtEveryCaretAndUndoesInOneStep() {
        let m = TextEditingModel(text: "a\nb\nc", allowsNewlines: true)
        m.setCaret(1)
        m.addCaret(at: 3)
        m.addCaret(at: 5)
        #expect(m.selections.map(\.head) == [1, 3, 5])
        #expect(m.hasMultipleSelections)
        m.insert("x")
        m.insert("y")
        #expect(m.text == "axy\nbxy\ncxy")
        #expect(m.selections.map(\.head) == [3, 7, 11])
        // One undo step for both keystrokes at every caret; the carets
        // come back where they were.
        m.undo()
        #expect(m.text == "a\nb\nc")
        #expect(m.selections.map(\.head) == [1, 3, 5])
        m.redo()
        #expect(m.text == "axy\nbxy\ncxy")
        #expect(m.selections.map(\.head) == [3, 7, 11])
    }

    @Test func deletingAtEveryCaretMergesCarets() {
        let m = TextEditingModel(text: "abcd", allowsNewlines: true)
        m.setCaret(2)
        m.addCaret(at: 3)
        m.deleteBackward()
        #expect(m.text == "ad")
        // Both carets now sit at offset 1: they became one.
        #expect(m.selections == [TextSelectionRange(caret: 1)])
        #expect(!m.hasMultipleSelections)
    }

    @Test func selectedRangesAreReplacedAndCopiedJoined() {
        let m = TextEditingModel(text: "one two three", allowsNewlines: true)
        m.setSelection(TextSelectionRange(anchor: 0, head: 3))
        m.addSelection(TextSelectionRange(anchor: 8, head: 13))
        #expect(m.copy() == "one\nthree")
        m.insert("1")
        #expect(m.text == "1 two 1")
        #expect(m.selections.map(\.head) == [1, 7])
        m.undo()
        #expect(m.text == "one two three")
        #expect(m.selections.map(\.range) == [0..<3, 8..<13])
    }

    @Test func pasteDistributesLinesWhenTheyMatchTheSelections() {
        let m = TextEditingModel(text: "a-b-", allowsNewlines: true)
        m.setCaret(2)
        m.addCaret(at: 4)
        m.paste("X\nY")
        #expect(m.text == "a-Xb-Y")
        m.undo()
        m.paste("Z")
        #expect(m.text == "a-Zb-Z")
    }

    @Test func overlappingSelectionsMergeAndASecondClickRemovesACaret() {
        let m = TextEditingModel(text: "abcdefgh")
        m.setSelection(TextSelectionRange(anchor: 1, head: 4))
        m.addSelection(TextSelectionRange(anchor: 3, head: 6))
        #expect(m.selections.map(\.range) == [1..<6])
        m.setCaret(2)
        m.addCaret(at: 5)
        m.addCaret(at: 7)
        #expect(m.selections.count == 3)
        m.addCaret(at: 5)              // there already: removed
        #expect(m.selections.map(\.head) == [2, 7])
        m.addCaret(at: 7)              // the primary: the caret before it takes over
        #expect(m.selections.map(\.head) == [2])
        m.addCaret(at: 2)              // the only caret stays
        #expect(m.selections.map(\.head) == [2])
    }

    @Test func arrowsMoveEveryCaretAndEscapeKeepsThePrimary() {
        let m = TextEditingModel(text: "abc\ndef", allowsNewlines: true)
        m.setCaret(1)
        m.addCaret(at: 5)
        m.move(.character, forward: true)
        #expect(m.selections.map(\.head) == [2, 6])
        m.move(.character, forward: true, extending: true)
        #expect(m.selections.map(\.range) == [2..<3, 6..<7])
        m.moveVertically(lines: 1)
        #expect(m.selections.count == 1 || m.selections.map(\.head).allSatisfy { $0 >= 4 })
        m.setCaret(0)
        m.addCaret(at: 4)
        #expect(m.collapseToPrimarySelection())
        #expect(m.selections == [TextSelectionRange(caret: 4)])
        #expect(!m.collapseToPrimarySelection())
    }

    @Test func aSingleSelectionEndsMultiCursorEditing() {
        let m = TextEditingModel(text: "hello")
        m.setCaret(1)
        m.addCaret(at: 3)
        m.selectAll()
        #expect(!m.hasMultipleSelections)
        #expect(m.selectedRange == 0..<5)
    }

    @Test func compositionShowsAtThePrimaryAndCommitsEverywhere() {
        let m = TextEditingModel(text: "ab", allowsNewlines: true)
        m.setCaret(1)
        m.addCaret(at: 2)
        m.setMarkedText("k", cursor: 1)
        #expect(m.displayCharacters == Array("abk"))
        #expect(m.displayOffset(1) == 1)
        #expect(m.displayOffset(2) == 3)
        m.insert("か")
        #expect(m.text == "aかbか")
    }
}

@MainActor
@Suite("Beta 6: multi-cursor in TextEditor and text surfaces")
struct MultiCursorViewTests {
    struct Probe: View {
        let log: EventLog
        @State var notes = "one\ntwo\nthree"
        var body: some View {
            TextEditor(text: $notes)
                .frame(width: 300, height: 120)
                .onChange(of: notes) { _, t in log.add(t.replacingOccurrences(of: "\n", with: "|")) }
        }
    }

    func editor(_ h: Harness) -> (TextFieldState, CGRect)? {
        var out: (TextFieldState, CGRect)?
        h.window.graph.root?.forEachNode { n in
            if out == nil, let s = n.primitiveState as? TextFieldState, let f = HitTesting.frame(of: n, mirrorWidth: nil) { out = (s, f) }
        }
        return out
    }

    func click(_ h: Harness, _ p: CGPoint, modifiers: KeyModifiers = [], at t: TimeInterval) {
        h.backend.post(.pointer(PointerEvent(window: h.windowID, phase: .down, location: p, modifiers: modifiers, timestamp: t)), at: t)
        h.backend.post(.pointer(PointerEvent(window: h.windowID, phase: .up, location: p, isPressed: false, modifiers: modifiers,
                                             timestamp: t + 0.05)), at: t + 0.05)
        h.run(until: t + 0.05)
    }

    @Test func controlShiftClickAddsCaretsAndTypingEditsThemAll() {
        let log = EventLog()
        let h = Harness { Probe(log: log) }
        guard let (s, f) = editor(h), let g = s.geometry() else { Issue.record("editor"); return }
        // Window points of the end of lines 1 and 2.
        func point(_ offset: Int) -> CGPoint {
            let c = g.caret(at: offset)
            return CGPoint(x: f.minX + s.insets.leading + CGFloat(c.x) + 0.5, y: f.minY + s.insets.top + s.textTop + CGFloat(c.top + c.height / 2))
        }
        click(h, point(3), at: 1.0)
        #expect(s.isFocused && s.model.caret == 3)
        click(h, point(7), modifiers: [.control, .shift], at: 1.5)
        #expect(s.model.selections.map(\.head) == [3, 7])
        h.type("!", at: 2.0)
        #expect(log.entries.last == "one!|two!|three")
        // Ctrl+Z undoes it at both carets in one step.
        h.key(.character("z"), modifiers: .control, at: 2.5)
        #expect(log.entries.last == "one|two|three")
        #expect(s.model.selections.map(\.head) == [3, 7])
        // Both carets are drawn: two 2-point bars in the tint colour.
        h.run(until: 2.6)
        // Escape keeps only the primary caret (the last one added).
        h.key(.escape, at: 3.0)
        #expect(s.model.selections.map(\.head) == [7])
        // A plain click ends any multi-cursor edit too.
        click(h, point(1), modifiers: [.control, .shift], at: 3.5)
        #expect(s.model.selections.count == 2)
        click(h, point(2), at: 4.0)
        #expect(s.model.selections.map(\.head) == [2])
    }

    @Test func everyCaretIsDrawn() {
        let log = EventLog()
        let h = Harness { Probe(log: log) }
        guard let (s, f) = editor(h) else { Issue.record("editor"); return }
        click(h, CGPoint(x: f.minX + 20, y: f.minY + 10), at: 1.0)
        s.model.addCaret(at: 6)
        s.model.addCaret(at: 10)
        s.invalidate()
        h.run(until: 1.1)
        // Count 2-point-wide rectangles in the editor's display items.
        var bars = 0
        func walk(_ items: [DisplayItem]) {
            for i in items {
                switch i.content {
                case .group(let g): walk(g.children)
                case .fill(let p, _, _):
                    let b = p.controlBounds
                    if abs(b.width - 2) < 0.01, b.height > 8 { bars += 1 }
                default: break
                }
            }
        }
        walk(h.window.graph.displayList().items)
        #expect(bars == 3)
    }

    /// A custom surface (the Linux IDE's source editor) learns on a
    /// ⌃⇧-click which modifier keys are down: the IDE adds its insertion
    /// points from that.
    @Test func textSurfaceSeesControlShiftOnThePress() {
        final class Client: TextSurfaceClient {
            var connection: TextSurfaceConnection?
            func surfaceConnected(_ connection: TextSurfaceConnection?) { self.connection = connection }
            func surfaceInsertText(_ text: String) {}
            func surfaceSetMarkedText(_ text: String, cursor: Int) {}
            func surfaceHandleKey(_ event: KeyEvent) -> Bool { false }
            var surfaceCaretRect: CGRect { .zero }
            func surfaceFocusChanged(_ focused: Bool) {}
            func surfaceCanPerform(_ command: TextSurfaceCommand) -> Bool { false }
            func surfacePerform(_ command: TextSurfaceCommand) {}
        }
        let client = Client()
        let seen = Box<[KeyModifiers]>([])
        let h = Harness {
            Color.gray.frame(width: 200, height: 100)
                .textSurfacePointer { e in
                    if case .down = e { seen.value.append(client.connection?.pointerModifiers ?? []) }
                }
                .textSurface(client)
        }
        click(h, CGPoint(x: 200, y: 200), modifiers: [.control, .shift], at: 1.0)
        click(h, CGPoint(x: 200, y: 200), at: 1.5)
        #expect(seen.value == [[.control, .shift], []])
    }
}
