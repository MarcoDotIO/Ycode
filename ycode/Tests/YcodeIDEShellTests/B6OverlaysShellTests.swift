import Foundation
import Testing
import YcodeBuild
import YcodeDebug
import YcodeEditorKit
@testable import YcodeIDECore
@testable import YcodeIDEShell
import YcodeLanguage

/// Beta 6's editor overlays on the Linux IDE's model (B6-OVERLAYS): the
/// find bar's count (P-079), completions carrying their kind and
/// documentation (P-081), module help in the Quick Help inspector (beta 5
/// leftover), Open Quickly's SDK results and alternates (P-087) and the
/// rename mode (P-085).
@MainActor
@Suite(.serialized) struct B6OverlaysShellTests {
    @Test func findBarCountsMatches() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let source = pkg.url.appendingPathComponent("Sources/DemoCore/Find.swift")
        try "one two one\nthree one\n".write(to: source, atomically: true, encoding: .utf8)
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.open(source.path)
        m.perform(.find)
        m.findBar.query = "one"
        m.findBar.refresh()
        #expect(m.findBar.countText == "3 matches")
        m.findBar.options = FindBarMatchStyle.startingWith.applied(to: m.findBar.options)
        m.findBar.query = "thr"
        m.findBar.refresh()
        #expect(m.findBar.countText == "1 match")
    }

    @Test func completionsCarryKindAndDocumentation() {
        var item = CompletionItem(label: "radius", insertText: "radius", detail: "Double", kind: 10)
        item.documentation = "The radius."
        let c = EditorCompletion(item)
        #expect(c.kind == 10 && c.documentation == "The radius.")
        #expect(CompletionListLayout.declaration(label: c.label, detail: c.detail, kind: c.kind) == "var radius: Double")
    }

    @Test func moduleHelpInTheInspector() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let source = pkg.url.appendingPathComponent("Sources/DemoCore/Uses.swift")
        try "import Foundation\n\nlet x = 1\n".write(to: source, atomically: true, encoding: .utf8)
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.open(source.path)
        let doc = try #require(m.showModuleQuickHelp(at: 9))
        #expect(m.languageFeatures.inspectorHelp == doc && doc.isModule)
    }

    @Test func inspectorFollowsTheCaretOntoAModule() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let source = pkg.url.appendingPathComponent("Sources/DemoCore/Uses.swift")
        try "import Foundation\n\nlet x = 1\n".write(to: source, atomically: true, encoding: .utf8)
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.open(source.path)
        m.editor?.buffer.setSelection(EditorSelection(caret: 9))
        m.refreshQuickHelpInspector()
        await m.quickHelpInspectorSettled()
        #expect(m.languageFeatures.inspectorHelp?.title == "Foundation" && m.languageFeatures.inspectorHelp?.isModule == true)
    }

    @Test func openQuicklySearchesTheSDKAndGroupsAlternates() {
        OpenQuicklySDK.isEnabled = true
        OpenQuicklySDK.Index.shared.set(OpenQuicklySDK.declarations(inInterface: "extension Combine.Publishers {\n  public struct Count<U> {\n  }\n}\n",
                                                                     module: "Combine", path: "/sdk/Combine.swiftinterface"))
        defer {
            OpenQuicklySDK.isEnabled = false
            OpenQuicklySDK.Index.shared.set(nil)
        }
        let oq = ShellOpenQuicklyModel()
        oq.isShown = true
        oq.candidates = [FuzzyMatch.Candidate(title: "Counter.swift", detail: "", path: "/p/Counter.swift", kind: .file),
                         FuzzyMatch.Candidate(title: "Counter", detail: "Counter.swift", path: "/p/Counter.swift", line: 2, kind: .symbol, symbolKind: .struct)]
        oq.query = "Count"
        #expect(oq.rows.count == 2 && oq.rows.contains { $0.alternatesText == "1 Alternate" })
        #expect(oq.results.contains { $0.isSDK && $0.title == "Count" && $0.groupPath == ["Combine", "Publishers"] })
    }

    @Test func renameModeAppliesTheIncludedText() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let source = pkg.url.appendingPathComponent("Sources/DemoCore/Greeter.swift")
        let text = "// Greeter says hi\nstruct Greeter {\n  let s = \"Greeter\"\n}\n"
        try text.write(to: source, atomically: true, encoding: .utf8)
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.open(source.path)
        let path = source.standardizedFileURL.path
        var mode = RenameMode(oldName: "Greeter", code: [:], files: [path: text])
        mode.included = [.comments, .strings]
        mode.newName = "Welcomer"
        m.languageFeatures.renameMode = mode
        #expect(m.overlayHasKeyboard)
        let changed = await m.applyRenameMode()
        #expect(changed == [path] && m.editor?.buffer.text == "// Welcomer says hi\nstruct Greeter {\n  let s = \"Welcomer\"\n}\n")
        #expect(m.languageFeatures.renameMode == nil && !m.overlayHasKeyboard)
        m.languageFeatures.renameMode = mode
        m.cancelRenameMode()
        #expect(m.languageFeatures.renameMode == nil)
    }

    // MARK: Fix round 2

    /// P-070's regression: the language server's "Cannot find 'Counter' in
    /// scope" in ContentView.swift (diagnosed before it had the target's
    /// settings) stays shown after a build that compiled ContentView.swift
    /// and reported only another file's error. The build disproves it until
    /// the file is edited.
    @Test func aBuildDisprovesLiveIssuesOfTheFilesItCompiled() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let content = pkg.url.appendingPathComponent("Sources/DemoCore/ContentView.swift").path
        let other = pkg.url.appendingPathComponent("Sources/DemoCore/Other.swift").path
        let expected = Diagnostic(severity: .error, message: "expected error", location: .init(file: other, line: 1, column: 1))
        let log = ["Building for debugging...", "[3/7] Compiling DemoCore ContentView.swift Counter.swift Other.swift", "error: build failed"]
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: log, issues: [expected]))
        let live = Diagnostic(severity: .error, message: "Cannot find 'Counter' in scope", location: .init(file: content, line: 4, column: 9))
        let s = m.session
        #expect(!s.isSupersededByBuild(live))
        _ = await s.build(.build)
        #expect(s.isSupersededByBuild(live), "the build compiled ContentView.swift: its live error is stale")
        #expect(!s.isSupersededByBuild(Diagnostic(severity: .error, message: "x", location: .init(file: pkg.url.appendingPathComponent("Sources/DemoCore/NotBuilt.swift").path, line: 1, column: 1))))
        s.noteFileEdited(content)
        #expect(!s.isSupersededByBuild(live), "edited since the build: the live issue counts again")
        // A build that succeeded disproves live errors (not warnings) of unedited files.
        let ok = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: ["Build complete!"], issues: []))
        _ = await ok.session.build(.build)
        #expect(ok.session.isSupersededByBuild(live))
        #expect(!ok.session.isSupersededByBuild(Diagnostic(severity: .warning, message: "w", location: .init(file: content, line: 1, column: 1))))
    }

    /// Fix round 3: "(" after a type's name asks for the parameter lists,
    /// whether the key's "(" arrives alone or paired as "()".
    @Test func anOpeningParenthesisAfterATypeAsks() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let source = pkg.url.appendingPathComponent("Sources/DemoCore/Call.swift")
        try "let c = Circle()\n".write(to: source, atomically: true, encoding: .utf8)
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.open(source.path)
        let b = try #require(m.editor?.buffer)
        b.setCaret(15)   // between the parentheses
        #expect(EditorCompletion.shouldRequest(typed: "(", in: b, showing: nil))
        #expect(EditorCompletion.shouldRequest(typed: "()", in: b, showing: nil))
    }

    // MARK: Review S4

    /// Review S4: the user opens another file while the server answers
    /// Rename…; the mode's tab is still the document it was built for.
    @Test func renameModeOpensForTheDocumentItWasBuiltFor() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.recovery = EditorRecovery(directory: pkg.url.path + "/.recovery-test")
        let server = SlowFakeServer(delay: 0.4) { method, _ in
            switch method {
            case "textDocument/prepareRename": ShellLanguageTests.range(1, 6, 1, 14)
            default: nil
            }
        }
        await m.session.startLanguageService(transport: server)
        let main = pkg.path("Sources/Demo/main.swift"), other = pkg.path("Sources/DemoCore/Greeting.swift")
        m.open(main)
        let b = try #require(m.editor?.buffer)
        b.setCaret(b.document.lineStart(1) + 8)
        let task = Task { await m.beginRenameMode() }
        try await Task.sleep(nanoseconds: 100_000_000)
        m.open(other)   // while the server answers
        _ = await task.value
        #expect(m.languageFeatures.renameMode?.symbolPath == main)
        #expect(m.editorTabs.tabs[m.editorTabs.selected].renameFile == "main.swift", "the rename tab is for main.swift")
        m.cancelRenameMode()
    }
}

/// A language server in memory that answers each request after `delay`
/// seconds, off the main thread (as a real server does).
final class SlowFakeServer: DAPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var receiving: (@Sendable (Data?) -> Void)?
    private var decoder = DAPFraming.Decoder()
    let delay: Double
    let handler: @Sendable (String, JSON) -> JSON?

    init(delay: Double, handler: @escaping @Sendable (String, JSON) -> JSON?) {
        self.delay = delay
        self.handler = handler
    }

    func start(receiving: @escaping @Sendable (Data?) -> Void) throws { lock.withLock { self.receiving = receiving } }

    func send(_ data: Data) {
        let bodies = lock.withLock { decoder.append(data) }
        for body in bodies {
            guard let msg = try? JSON.decode(body), let id = msg["id"], let method = msg["method"]?.string else { continue }
            let result: JSON = method == "initialize" ? ["capabilities": [:]] : (handler(method, msg["params"] ?? .null) ?? .null)
            let frame = DAPFraming.frame(JSON.object(["jsonrpc": "2.0", "id": id, "result": result]).encoded())
            let r = lock.withLock { receiving }
            DispatchQueue.global().asyncAfter(deadline: .now() + (method == "initialize" ? 0 : delay)) { r?(frame) }
        }
    }

    func close() {
        let r = lock.withLock { () -> (@Sendable (Data?) -> Void)? in
            defer { receiving = nil }
            return receiving
        }
        r?(nil)
    }
}
