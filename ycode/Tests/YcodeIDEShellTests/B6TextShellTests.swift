import Foundation
import Testing
import YcodeBuild
import YcodeEditorKit
import YcodeIDECore
@testable import YcodeIDEShell

/// Beta 6 fix round 1, bug 5, on Linux: the open file's inline issues move
/// with edits and are dropped when the file reloads from disk, until a build
/// hands in different issues.
@MainActor
@Suite(.serialized) struct B6TextShellTests {
    @Test func issuesFollowEditsAndDropOnReload() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let main = pkg.path("Sources/Demo/main.swift")
        let error = Diagnostic(severity: .error, message: "bad thing", location: .init(file: main, line: 2, column: 1))
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: [error]))
        m.recovery = EditorRecovery(directory: pkg.url.path + "/.recovery-test")
        m.open(main)
        _ = await m.build()
        #expect(m.editorIssues.keys.sorted() == [2])
        // Two lines typed above it: the issue moves down two lines.
        let b = try #require(m.editor?.buffer)
        b.setCaret(0)
        b.insertText("// a\n// b\n")
        #expect(m.editorIssues.keys.sorted() == [4])
        // The same issues again keep the moved line.
        m.syncEditorIssues()
        #expect(m.editorIssues.keys.sorted() == [4])
        // Saved, then rewritten on disk by another program: reloaded, and
        // the issue no longer sits over text it does not describe.
        #expect(m.saveCurrent())
        try await Task.sleep(nanoseconds: 50_000_000)
        try "print(\"reverted\")\n".write(toFile: main, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: main)
        m.checkOpenFilesOnDisk()
        #expect(m.editor?.buffer.text == "print(\"reverted\")\n")
        #expect(m.editorIssues.isEmpty)
        m.syncEditorIssues()
        #expect(m.editorIssues.isEmpty)
    }
}
