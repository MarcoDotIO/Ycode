import AppKit
import Foundation
import Testing
@testable import YcodeIDECore
@testable import YcodeUI

@MainActor
@Suite(.serialized) struct FoldingTests {
    @Test func foldingHidesLines() throws {
        _ = NSApplication.shared
        let dir = try WindowSnapshotTests().samplePackage()
        let session = WorkspaceSession(model: try WorkspaceModel(url: dir))
        let wc = WorkspaceWindowController(session: session, loadDestinations: false, startLanguageService: false)
        wc.window?.appearance = NSAppearance(named: .aqua)
        wc.applyDefaultLayout()
        let ed = wc.editor
        #expect(ed.foldRegions.map(\.startLine) == [2, 5, 7])
        func shown() -> [Int] { ed.gutter.visibleLines().map(\.line) }
        #expect(shown() == Array(1...16))

        // ⌥⌘← on line 6 folds the function: its body and its closing
        // brace's line are hidden (`{ ••• }` on line 5, P-057).
        ed.reveal(line: 6)
        ed.fold(nil)
        #expect(ed.hiddenLines == Set(6...11))
        #expect(shown() == [1, 2, 3, 4, 5, 12, 13, 14, 15, 16])
        #expect(ed.gutter.foldStarts[5] == true && ed.gutter.foldStarts[2] == false)
        // The insertion point stays on the fold line.
        #expect(ed.currentLine == 5)
        _ = try WindowSnapshotTests().render(wc.window!.contentView!.superview!, to: "editor-folded.png")

        // The ribbon toggles the struct (the caret goes to its fold line);
        // Unfold there opens the struct, the function stays folded.
        ed.toggleFold(at: 2)
        #expect(shown() == [1, 2, 13, 14, 15, 16])
        #expect(ed.currentLine == 2)
        ed.unfold(nil)
        #expect(ed.hiddenLines == Set(6...11))
        ed.unfoldAll(nil)
        #expect(ed.hiddenLines.isEmpty && shown() == Array(1...16))
        ed.foldAll(nil)
        #expect(shown() == [1, 2, 13, 14, 15, 16])
        ed.unfoldAll(nil)
        #expect(shown() == Array(1...16))
        // Folding never changes the text.
        #expect(ed.text.components(separatedBy: "\n").count == 16)
    }
}
