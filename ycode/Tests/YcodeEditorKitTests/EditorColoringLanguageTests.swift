import Foundation
import Testing
import YcodeSyntax
@testable import YcodeEditorKit

/// Editor ▸ Syntax Coloring on Linux (B6-LINUX's request, fix round 1): the
/// buffer colors its text as another language, None (`.plain`), or the
/// file's own again, keeping the text, selection and undo history.
@Suite struct EditorColoringLanguageTests {
    @Test func recolorsAsAnotherLanguageAndBack() {
        let b = EditorBuffer(text: "let x = 1 // note\n", language: .swift, deferParse: false)
        #expect(b.fileLanguage == .swift && b.coloringOverride == nil)
        #expect(b.document.token(at: 0)?.kind == .keyword)
        b.setCaret(4)
        b.insertText("y")
        let revision = b.textRevision
        // As plain text: no keyword, no comment.
        b.setColoringLanguage(.plain)
        #expect(b.language == .plain && b.coloringOverride == .plain)
        #expect(b.document.token(at: 0)?.kind != .keyword)
        #expect(b.textRevision != revision)   // views draw the new colors
        #expect(b.text == "let yx = 1 // note\n" && b.caret == 5 && b.canUndo)
        // As shell: `#` would be a comment, `//` is not.
        b.setColoringLanguage(.shell)
        #expect(b.language == .shell)
        // Default for File Type: Swift again.
        b.setColoringLanguage(nil)
        #expect(b.language == .swift && b.coloringOverride == nil)
        #expect(b.document.token(at: 0)?.kind == .keyword)
        b.undo()
        #expect(b.text == "let x = 1 // note\n")
    }
}
