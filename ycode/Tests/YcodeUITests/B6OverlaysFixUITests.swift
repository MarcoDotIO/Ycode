import AppKit
import CYcodeTestOffscreen
import Foundation
import Testing
@testable import YcodeIDECore
import YcodeDebug
import YcodeLanguage
@testable import YcodeUI

/// Beta 6 fix round 1, B6-OVERLAYS: bugs seen with real input on the merged
/// build, each driven here through the real event path (`NSApp.sendEvent`,
/// `NSWindow.sendEvent`) with the offscreen guard on.
@MainActor
@Suite(.serialized) struct B6OverlaysFixUITests {
    func window() throws -> WorkspaceWindowController {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        _ = NSApplication.shared
        let dir = try WindowSnapshotTests().samplePackage()
        let wc = WorkspaceWindowController(session: WorkspaceSession(model: try WorkspaceModel(url: dir)), loadDestinations: false,
                                           startLanguageService: false)
        wc.applyDefaultLayout()
        wc.showWindow(nil)
        wc.window?.makeKeyAndOrderFront(nil)
        wc.window?.contentView?.layoutSubtreeIfNeeded()
        pump()
        return wc
    }

    func pump(_ s: Double = 0.05) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    func findItem(_ title: String) throws -> NSMenuItem {
        let find = try #require(NSApp.mainMenu?.items.first { $0.title == "Find" }?.submenu)
        return try #require(find.items.first { $0.title == title })
    }

    // MARK: Bug 2: ⌥⌘F

    /// The target AppKit picks for a nil-targeted action, as
    /// `NSApp.target(forAction:)` does from the key window's first responder
    /// (a test window cannot be key: the offscreen guard keeps the app
    /// inactive, so `NSApp.sendEvent` delivers no key equivalent to it).
    func chainTarget(_ action: Selector, in w: NSWindow) -> NSResponder? {
        var r = w.firstResponder
        while let x = r, !x.responds(to: action) { r = x.nextResponder }
        return r
    }

    /// ⌘F, then Find ▸ Find and Replace… (⌥⌘F) with the query field
    /// focused: the item is enabled and adds the replace row (it was
    /// disabled: the window's field editor answered it).
    @Test func optionCommandFOpensTheReplaceBar() throws {
        _ = NSApplication.shared
        NSApp.mainMenu = MainMenu.make()
        let wc = try window()
        let w = try #require(wc.window)
        let ed = wc.editor
        w.makeFirstResponder(ed.textView)
        let find = try findItem("Find…"), replace = try findItem("Find and Replace…")
        #expect(replace.keyEquivalent == "f" && replace.keyEquivalentModifierMask == [.command, .option])
        // ⌘F from the editor: the bar opens, its field has the keyboard.
        let t0 = try #require(chainTarget(find.action!, in: w))
        #expect((t0 as? NSMenuItemValidation)?.validateMenuItem(find) == true)
        NSApp.sendAction(find.action!, to: t0, from: find)
        pump()
        #expect(ed.isShowingFindBar && !ed.findBar.showsReplace && w.firstResponder is NSTextView && w.firstResponder !== ed.textView)
        // ⌥⌘F now: answered by the bar's field editor, enabled, the replace row.
        let t1 = try #require(chainTarget(replace.action!, in: w))
        #expect((t1 as? NSMenuItemValidation)?.validateMenuItem(replace) == true, "disabled by \(t1)")
        NSApp.sendAction(replace.action!, to: t1, from: replace)
        pump()
        #expect(ed.isShowingFindBar && ed.findBar.showsReplace)
    }

    // MARK: Bug 8: the completion list near the window's bottom

    @Test func completionListStaysInsideTheEditorNearTheBottom() async throws {
        _ = NSApplication.shared
        NSApp.mainMenu = MainMenu.make()
        let wc = try window()
        let w = try #require(wc.window)
        w.setContentSize(NSSize(width: 1100, height: 380))
        w.contentView?.layoutSubtreeIfNeeded()
        pump(0.5)   // the first file opens and its editor is wired
        let ed = wc.editor
        var doc = CompletionItem(label: "greet(times: Int)", insertText: "greet(times: 1)", detail: "String", kind: 2)
        doc.documentation = "Greets the given number of times."
        // The caret on the last line, scrolled to the bottom of the editor.
        // The caret at the start of the last line, that line at the editor's bottom.
        let last = (ed.text as NSString).range(of: "print(missing)").location
        w.makeFirstResponder(ed.textView)
        ed.textView.setSelectedRange(NSRange(location: last, length: 0))
        ed.textView.scrollRangeToVisible(NSRange(location: last, length: 0))
        w.contentView?.layoutSubtreeIfNeeded()
        pump(0.1)
        // Editor ▸ Show Completions (⌃Space), to the target AppKit picks.
        let editorMenu = try #require(NSApp.mainMenu?.items.first { $0.title == "Editor" }?.submenu)
        let show = try #require(editorMenu.items.first { $0.title == "Show Completions" })
        let target = try #require(chainTarget(show.action!, in: w))
        ed.completionProvider = { _, _ in [CompletionItem(label: "name", insertText: "name", detail: "String", kind: 10), doc] }
        NSApp.sendAction(show.action!, to: target, from: show)
        // The list comes from a task on the main actor: let it run.
        let end = Date().addingTimeInterval(5)
        while ed.completionPopup.superview == nil, Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }
        let popup = ed.completionPopup
        #expect(popup.superview != nil)
        let visible = ed.view.bounds.insetBy(dx: 0, dy: 0)
        let safe = ed.view.safeAreaInsets
        let inside = NSRect(x: 0, y: safe.bottom, width: visible.width, height: visible.height - safe.top - safe.bottom)
        #expect(inside.contains(popup.frame), "list \(popup.frame) outside the editor \(inside)")
        // No room under the line (the root view's y grows upward): the list is above it.
        let caret = ed.view.convert(ed.textView.caretRect(at: ed.completions.wordStart) ?? .zero, from: ed.textView)
        let lineBox = NSRect(x: inside.minX, y: caret.minY, width: inside.width, height: max(caret.height, 18))
        let roomBelow = ed.view.isFlipped ? inside.maxY - lineBox.maxY : lineBox.minY - inside.minY
        #expect(roomBelow < popup.frame.height, "the line \(caret) is not near the bottom \(inside) (flipped \(ed.view.isFlipped))")
        // It does not cover its line: it went above it.
        #expect(!popup.frame.insetBy(dx: 0, dy: 0.5).intersects(lineBox), "list \(popup.frame) covers the line \(lineBox) (flipped \(ed.view.isFlipped))")
    }
}

/// After B6-TABS' bug 1 fix: ⌥-click on a symbol in the text reaches the
/// editor and opens Quick Help (a module name in an import: no language
/// server needed). The click is on line 1, just under the jump bar, where
/// the jump bar used to claim it.
@MainActor
@Suite(.serialized) struct B6OverlaysOptionClickUITests {
    func pump(_ s: Double = 0.05) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    func setUp() throws -> (WorkspaceWindowController, NSPoint) {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        _ = NSApplication.shared
        let dir = try WindowSnapshotTests().samplePackage(directory: "OptionClick")
        let main = dir.appendingPathComponent("Sources/Sample/main.swift")
        try "import Foundation\n\nstruct Greeter {}\nprint(Greeter())\n".write(to: main, atomically: true, encoding: .utf8)
        let wc = WorkspaceWindowController(session: WorkspaceSession(model: try WorkspaceModel(url: dir)), loadDestinations: false,
                                           startLanguageService: false)
        wc.applyDefaultLayout()
        wc.showWindow(nil)
        wc.open(path: main.path, line: nil)
        wc.window?.contentView?.layoutSubtreeIfNeeded()
        pump(0.3)
        let ed = wc.editor
        wc.inspector.select(2)
        // The middle of "Foundation" on line 1, in window coordinates.
        let word = (ed.text as NSString).range(of: "Foundation")
        let rect = try #require(ed.textView.segmentRects(NSRange(location: word.location + 4, length: 1)).first)
        let p = ed.textView.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        return (wc, p)
    }

    func optionClick(at p: NSPoint, in w: NSWindow, _ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: p, modifierFlags: [.option], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
    }

    /// The window's hit test at the click gives the text view (not the jump
    /// bar), and the ⌥-click delivered there opens the module's Quick Help.
    @Test func optionClickOnASymbolOpensQuickHelp() async throws {
        let (wc, p) = try setUp()
        let w = try #require(wc.window)
        // The window's frame view takes window coordinates, as NSWindow's own hit test does.
        let hit = (w.contentView?.superview ?? w.contentView)?.hitTest(p)
        #expect(hit === wc.editor.textView, "the click at \(p) hits \(String(describing: hit))")
        let target = try #require(hit)
        target.mouseDown(with: optionClick(at: p, in: w, .leftMouseDown))
        let end = Date().addingTimeInterval(5)
        while wc.inspector.quickHelpDocument == nil, Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(wc.inspector.quickHelpDocument?.title == "Foundation" && wc.inspector.quickHelpDocument?.isModule == true)
    }

    /// The same click through `NSWindow.sendEvent` (run with
    /// B6_SENDEVENT=1: B6-TABS saw the offscreen process exit silently on it).
    @Test func optionClickThroughTheWindow() async throws {
        guard ProcessInfo.processInfo.environment["B6_SENDEVENT"] != nil else { return }
        let (wc, p) = try setUp()
        let w = try #require(wc.window)
        w.sendEvent(optionClick(at: p, in: w, .leftMouseDown))
        w.sendEvent(optionClick(at: p, in: w, .leftMouseUp))
        let end = Date().addingTimeInterval(5)
        while wc.inspector.quickHelpDocument == nil, Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(wc.inspector.quickHelpDocument?.title == "Foundation")
    }
}

/// Bug 4 against the real sourcekit-lsp (headless).
@MainActor
@Suite(.serialized, .heavyIntegration, .timeLimit(.minutes(4))) struct B6OverlaysRenameFixUITests {
    // MARK: Bug 4: Rename… on a method called twice

    @Test func renameModeCountsAMethodsCalls() async throws {
        guard SourceKitLSP.locate() != nil else { return }
        _ = NSApplication.shared
        NSApp.mainMenu = MainMenu.make()
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try WindowSnapshotTests().samplePackage(directory: "RenameTwice")
        let main = dir.appendingPathComponent("Sources/Sample/main.swift")
        try """
        struct Greeter {
            func greet(times: Int) -> String { String(repeating: "hi", count: times) }
        }

        let g = Greeter()
        print(g.greet(times: 1))
        print(g.greet(times: 2))

        """.write(to: main, atomically: true, encoding: .utf8)
        let session = WorkspaceSession(model: try WorkspaceModel(url: dir))
        let wc = WorkspaceWindowController(session: session, loadDestinations: false, startLanguageService: false)
        wc.applyDefaultLayout()
        wc.showWindow(nil)
        wc.open(path: main.path, line: nil)
        await wc.connectLanguageService(transport: nil)
        let w = try #require(wc.window)
        let ed = wc.editor
        let call = (ed.text as NSString).range(of: "greet(times: 1)")
        ed.textView.setSelectedRange(NSRange(location: call.location + 2, length: 0))
        w.makeFirstResponder(ed.textView)
        // Editor ▸ Refactor ▸ Rename… through the menu's own dispatch.
        let editor = try #require(NSApp.mainMenu?.items.first { $0.title == "Editor" }?.submenu)
        let refactor = try #require(editor.items.first { $0.title == "Refactor" }?.submenu)
        let index = try #require(refactor.items.firstIndex { $0.title == "Rename…" })
        let item = refactor.items[index]
        var r = w.firstResponder
        while let x = r, !x.responds(to: item.action!) { r = x.nextResponder }
        let target = try #require(r)
        #expect((target as? NSMenuItemValidation)?.validateMenuItem(item) != false)
        NSApp.sendAction(item.action!, to: target, from: item)
        _ = await waitUntil(120) { wc.renameModeView != nil }
        let v = try #require(wc.renameModeView)
        #expect(v.mode.count(.code) == 3, "code \(v.mode.count(.code)) for \(v.mode.oldName)")
        #expect(v.mode.oldName == "greet" && !v.mode.excerpts.isEmpty)
        v.cancel()
    }
}

/// Fix round 2 on macOS: the rename mode's name typed in place (§5), Quick
/// Help kept inside the editor area at the observed size (§11).
@MainActor
@Suite(.serialized) struct B6OverlaysFix2UITests {
    @Test func renameModeTypesTheNameInPlace() throws {
        _ = NSApplication.shared
        let a = "/w/main.swift"
        let text = "struct G {}\nlet x = G()\nlet y = G()\n"
        let ns = text as NSString
        let first = ns.range(of: "G()")
        let second = ns.range(of: "G()", range: NSRange(location: NSMaxRange(first), length: ns.length - NSMaxRange(first)))
        var m = RenameMode(oldName: "G", code: [a: [NSRange(location: 7, length: 1), NSRange(location: first.location, length: 1),
                                                     NSRange(location: second.location, length: 1)]], files: [a: text])
        m.symbolPath = a
        m.symbolOffset = first.location
        let v = RenameModeView(mode: m)
        v.frame = NSRect(x: 0, y: 0, width: 800, height: 500)
        v.layoutSubtreeIfNeeded()
        // No separate name row: the field is in line 2, between "let x = " and "()".
        let row = try #require(v.nameField.superview as? NSStackView)
        #expect(row.accessibilityIdentifier() == "rename.activeLine" && v.excerptsStack.activeAfter?.label.stringValue == "()")
        #expect(v.nameField.layer?.borderWidth ?? 0 > 0 && !v.nameField.isBordered)
        // Fix round 3: the field is as wide as the name, and grows with it.
        let narrow = v.nameField.frame.width
        #expect(narrow < 40, "the field is \(narrow) pt wide for \"G\"")
        // Typing follows in the other occurrences without rebuilding the line.
        v.setName("Greeter")
        v.layoutSubtreeIfNeeded()
        #expect(v.nameField.frame.width > narrow && v.nameField.frame.width < 90)
        #expect(v.nameField.superview === row)
        #expect(v.excerptsStack.lineLabels.contains { $0.stringValue.hasSuffix("let y = Greeter()") })
        #expect(v.excerptsStack.lineLabels.contains { $0.stringValue.hasSuffix("struct Greeter {}") })
    }

    @Test func quickHelpStaysInsideTheEditorArea() {
        let visible = NSRect(x: 0, y: 100, width: 700, height: 400)   // flipped: 100 is the text area's top
        // A symbol near the top: no room above, so below.
        let top = QuickHelpPopover.placement(symbol: NSRect(x: 50, y: 110, width: 40, height: 18), visible: visible, height: 200)
        #expect(top.edge == .below && top.maxHeight >= 200)
        // Near the bottom: above.
        let low = QuickHelpPopover.placement(symbol: NSRect(x: 50, y: 470, width: 40, height: 18), visible: visible, height: 200)
        #expect(low.edge == .above)
        // Too tall for either side: the larger, its height cut to the room.
        let mid = QuickHelpPopover.placement(symbol: NSRect(x: 50, y: 300, width: 40, height: 18), visible: visible, height: 501)
        #expect(mid.edge == .above && mid.maxHeight < 501)
        let long = QuickHelpDocument(hover: "```swift\nfunc f()\n```\n" + (1...80).map { "Paragraph \($0)." }.joined(separator: "\n\n"))
        let c = QuickHelpPopover.content(long, maxHeight: mid.maxHeight)
        #expect(c.preferredContentSize.width == 446 && c.preferredContentSize.height <= mid.maxHeight)
    }

    /// Fix round 3: typing "(" after a type name through the text view (as
    /// the keyboard does) pairs it ("()") and shows the parameter lists.
    @Test func typingAnOpeningParenthesisAfterATypeShowsItsParameterLists() async throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        _ = NSApplication.shared
        let dir = try WindowSnapshotTests().samplePackage(directory: "TypeCall")
        let wc = WorkspaceWindowController(session: WorkspaceSession(model: try WorkspaceModel(url: dir)), loadDestinations: false,
                                           startLanguageService: false)
        wc.applyDefaultLayout()
        wc.showWindow(nil)
        wc.window?.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 300_000_000)
        let ed = wc.editor
        let w = try #require(wc.window)
        w.makeFirstResponder(ed.textView)
        let end = (ed.text as NSString).length
        ed.textView.setSelectedRange(NSRange(location: end, length: 0))
        ed.textView.insertText("let h = Greeter", replacementRange: NSRange(location: NSNotFound, length: 0))
        var initItem = CompletionItem(label: "(name: String)", insertText: "name: ${1:String}")
        initItem.kind = 4
        ed.completionProvider = { _, _ in [initItem, CompletionItem(label: "self", insertText: "self", kind: 14)] }
        // The "(" key through the window to the text view (typing pairs it).
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: w.windowNumber, context: nil, characters: "(", charactersIgnoringModifiers: "9",
                                   isARepeat: false, keyCode: 25)!
        w.sendEvent(key)
        #expect((ed.text as NSString).substring(from: end).hasPrefix("let h = Greeter()"))
        let until = Date().addingTimeInterval(5)
        while ed.completionPopup.superview == nil, Date() < until { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(ed.completions.visible.map(\.label) == ["(name: String)"])
    }
}

/// Pre-PR review S3 (macOS): another file shown while the server answers
/// Rename… never lends its text to the mode.
@MainActor
@Suite(.serialized) struct B6OverlaysReviewUITests {
    @Test func renameReadsTheEditorItStartedIn() async throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        _ = NSApplication.shared
        let dir = try WindowSnapshotTests().samplePackage(directory: "RenameSwitch")
        let main = dir.appendingPathComponent("Sources/Sample/main.swift")
        let other = dir.appendingPathComponent("Sources/Sample/Other.swift")
        // Its line 1, characters 7–14, read "efghijk": what the old code took for the name.
        try "// x\nlet abcdefghijklmnop = 1\n".write(to: other, atomically: true, encoding: .utf8)
        let wc = WorkspaceWindowController(session: WorkspaceSession(model: try WorkspaceModel(url: dir)), loadDestinations: false,
                                           startLanguageService: false)
        wc.applyDefaultLayout()
        wc.showWindow(nil)
        wc.open(path: main.path, line: nil)
        let server = SlowLanguageServer(delay: 0.4) { method in
            method == "textDocument/prepareRename"
                ? ["range": ["start": ["line": 1, "character": 7], "end": ["line": 1, "character": 14]], "placeholder": "Greeter"] : nil
        }
        await wc.connectLanguageService(transport: server)
        let greeter = (wc.editor.text as NSString).range(of: "Greeter")
        wc.editor.textView.setSelectedRange(NSRange(location: greeter.location + 2, length: 0))
        let task = Task { await wc.beginRenameMode() }
        try await Task.sleep(nanoseconds: 100_000_000)
        wc.open(path: other.path, line: nil)   // another file while the server answers
        let mode = await task.value
        // Cancelled (the editor now shows another file), never built from Other.swift's text.
        #expect(wc.editor.fileURL?.lastPathComponent == "Other.swift", "the switch happened")
        #expect(mode == nil || (mode?.oldName == "Greeter" && mode?.symbolPath == main.standardizedFileURL.path), "mode \(String(describing: mode?.oldName))")
        #expect(wc.renameModeView == nil || wc.renameModeView?.mode.oldName == "Greeter")
    }
}

/// A language server in memory that answers each request after `delay`
/// seconds, off the main thread.
final class SlowLanguageServer: DAPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var receiving: (@Sendable (Data?) -> Void)?
    private var decoder = DAPFraming.Decoder()
    let delay: Double
    let handler: @Sendable (String) -> JSON?

    init(delay: Double, handler: @escaping @Sendable (String) -> JSON?) {
        self.delay = delay
        self.handler = handler
    }

    func start(receiving: @escaping @Sendable (Data?) -> Void) throws { lock.withLock { self.receiving = receiving } }

    func send(_ data: Data) {
        let bodies = lock.withLock { decoder.append(data) }
        for body in bodies {
            guard let msg = try? JSON.decode(body), let id = msg["id"], let method = msg["method"]?.string else { continue }
            let result: JSON = method == "initialize" ? ["capabilities": [:]] : (handler(method) ?? .null)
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
