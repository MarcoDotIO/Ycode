import Foundation
import Testing
import YcodeBuild
import YcodeEditorKit
import YcodeIDECore
@testable import YcodeIDEShell

/// B6-EDITING (1.0.0-beta.6) in the Linux shell: P-061's Editor ▸ Selection
/// commands and Select Next Occurrence make several selections; P-077's
/// Structure commands, Duplicate and Font Size act as on macOS, each edit
/// one undo step named as on macOS; completions keep a snippet's
/// placeholders and select the first.
@MainActor
@Suite(.serialized) struct B6EditingShellTests {
    func model(_ pkg: TempPackage) throws -> WorkspaceShellModel {
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.recovery = EditorRecovery(directory: pkg.url.path + "/.recovery-test")
        return m
    }

    /// Opens a Swift file with `text`.
    func open(_ text: String) throws -> (TempPackage, WorkspaceShellModel, EditorBuffer) {
        let pkg = try TempPackage()
        try text.write(toFile: pkg.path("Sources/Demo/Points.swift"), atomically: true, encoding: .utf8)
        let m = try model(pkg)
        m.open(pkg.path("Sources/Demo/Points.swift"))
        return (pkg, m, try #require(m.editor?.buffer))
    }

    @Test func selectionCommandsMakeSeveralSelections() throws {
        let (pkg, m, b) = try open("let a = 1\nlet b = 2\nlet c = 3\n")
        defer { pkg.remove() }
        b.setCaret(3)
        #expect(m.editorActionState("selectColumnDown:")?.enabled == true)
        #expect(m.performEditorAction("selectColumnDown:"))
        #expect(m.performEditorAction("selectColumnDown:"))
        #expect(b.selectionRanges.map(\.location) == [3, 13, 23])
        b.insertText("X")
        #expect(b.text == "letX a = 1\nletX b = 2\nletX c = 3\n")
        b.undo()
        // Split Selection By Lines: one selection per line.
        b.setSelection(EditorSelection(anchor: 0, head: 19))
        #expect(m.performEditorAction("splitSelectionByLines:"))
        #expect(b.selectionCount == 2)
        // Select Next Occurrence adds the next "let".
        b.setSelection(EditorSelection(anchor: 0, head: 3))
        #expect(m.performEditorAction("selectNextOccurrence:"))
        #expect(b.selectionRanges == [NSRange(location: 0, length: 3), NSRange(location: 10, length: 3)])
        // Edit All in Scope: every occurrence of the identifier at the caret.
        let (pkg2, m2, b2) = try open("var total = 0\ntotal += 1\nprint(total)\n")
        defer { pkg2.remove() }
        b2.setCaret(5)
        #expect(m2.performEditorAction("editAllInScope:"))
        #expect(b2.selectionCount == 3)
    }

    @Test func structureCommandsAreNamedSteps() throws {
        let (pkg, m, b) = try open("func f() {\nlet x = 1\n}\n")
        defer { pkg.remove() }
        b.setCaret(12)
        #expect(m.performEditorAction("reindent:"))
        #expect(b.text == "func f() {\n    let x = 1\n}\n")
        #expect(b.undoMenuTitle == "Undo Re-Indent")
        #expect(m.performEditorAction("duplicateSelection:"))
        #expect(b.text == "func f() {\n    let x = 1\n    let x = 1\n}\n" && b.undoMenuTitle == "Undo Duplicate")
        m.perform(.moveLineUp)
        #expect(b.undoMenuTitle == "Undo Move Line Up")
        m.perform(.shiftRight)
        #expect(b.undoMenuTitle == "Undo Shift Right")
        m.perform(.commentSelection)
        #expect(b.undoMenuTitle == "Undo Comment Selection")
        // Balance Delimiters: the text between the braces around the caret.
        b.setCaret(12)
        #expect(m.performEditorAction("balanceDelimiters:"))
        #expect(b.selectedText.contains("let x") && !b.selectedText.contains("{"))
    }

    /// Editor ▸ Fix All Issues: every fix-it of the open file, one step.
    @Test func fixAllIssuesAppliesTheFilesFixIts() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let main = pkg.path("Sources/Demo/main.swift")
        // main.swift: "import DemoCore\nprint(Greeting(name: \"x\").text)\n"
        let fix = Diagnostic.FixIt(file: main, start: .init(file: main, line: 2, column: 7), end: .init(file: main, line: 2, column: 15),
                                   replacement: "Salute")
        let issue = Diagnostic(severity: .error, message: "renamed", location: .init(file: main, line: 2, column: 7), fixIts: [fix])
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: [issue, issue]))
        m.recovery = EditorRecovery(directory: pkg.url.path + "/.recovery-test")
        _ = await m.build()
        m.open(main)
        let b = try #require(m.editor?.buffer)
        #expect(m.editorActionState("fixAllIssues:")?.enabled == true)
        #expect(m.performEditorAction("fixAllIssues:"))
        #expect(b.text == "import DemoCore\nprint(Salute(name: \"x\").text)\n")
        #expect(b.undoMenuTitle == "Undo Refactor")
        b.undo()
        #expect(b.text.contains("Greeting"))
    }

    @Test func fontSizeCommandsFollowTheMacOSEditor() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let defaults = UserDefaults(suiteName: "b6-editing-\(UUID().uuidString)")!
        let saved = Preferences.shared
        Preferences.shared = Preferences(defaults: defaults)
        defer { Preferences.shared = saved }
        let m = try model(pkg)
        m.open(pkg.path("README.md"))
        let base = Preferences.shared.theme.fontSize
        #expect(m.editorActionState("resetFontSize:")?.enabled == false)
        #expect(m.performEditorAction("increaseFontSize:"))
        #expect(Preferences.shared.sourceFontSize == base.rounded() + 1)
        #expect(m.editorActionState("resetFontSize:")?.enabled == true)
        #expect(m.performEditorAction("resetFontSize:"))
        #expect(Preferences.shared.sourceFontSize == nil)
    }

    /// Editor ▸ Show Completions asks the open file's editor view.
    @Test func showCompletionsAsksTheEditorView() throws {
        final class View: EditorViewActions {
            var asked = 0
            func showCompletions() { asked += 1 }
        }
        let (pkg, m, _) = try open("let a = 1\n")
        defer { pkg.remove() }
        #expect(m.editorActionState("complete:")?.enabled == false)
        let v = View()
        m.editor?.viewState = v
        #expect(m.editorActionState("complete:")?.enabled == true)
        #expect(m.performEditorAction("complete:") && v.asked == 1)
    }

    @Test func completionsKeepPlaceholdersAndSelectTheFirst() {
        let c = EditorCompletion(snippet: "add(${1:x: Int}, ${2:y})", label: "add(x:y:)")
        #expect(c.text == "add(<#x: Int#>, <#y#>)")
        #expect(c.selection(insertedAt: 10) == EditorSelection(anchor: 14, head: 24))
        let plain = EditorCompletion(snippet: "reset()$0", label: "reset()")
        #expect(plain.text == "reset()" && plain.placeholder == nil)
    }
}
