import AppKit
import CYcodeTestOffscreen
import Foundation
import Testing
import YcodeBuild
@testable import YcodeIDECore
@testable import YcodeUI

private let worktree = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()

/// Beta 6's editor text on macOS (B6-TEXT, `parity-inventory.md` P-055,
/// P-056, P-057, P-058, P-072): MARK lines bold with a rule from the number
/// column, JSON keys in the keyword style; the minimap's landmarks, chip,
/// click scroll and drag; the folded line `{ ••• }` and the caret on it;
/// the fold motion; issue annotations, change bars and instance boxes.
/// Every window stays off the displays (the offscreen guard); pictures go
/// to `.build-ide/b6-shots/`.
@MainActor
@Suite(.serialized) struct B6TextUITests {
    static let source = """
    import Foundation

    // MARK: - Models

    struct Greeting {
        var name: String

        func describe() -> String {
            let text = "Hello, \\(name)"
            return text
        }

        func shout() -> String {
            describe().uppercased()
        }
    }

    // MARK: - Helpers

    func helper() -> Int {
        let value = 40
        return value + 2
    }

    """

    func workspace(_ files: [String: String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ycode-b6-text-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Sources/App"), withIntermediateDirectories: true)
        try "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"App\", targets: [.executableTarget(name: \"App\")])\n"
            .write(to: dir.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        for (path, text) in files {
            let u = dir.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        return dir
    }

    func window(_ dir: URL, open file: String, dark: Bool = true) throws -> WorkspaceWindowController {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        _ = NSApplication.shared
        let wc = WorkspaceWindowController(session: WorkspaceSession(model: try WorkspaceModel(url: dir)), loadDestinations: false,
                                           startLanguageService: false, openFirstFile: false, userStateURL: nil)
        wc.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        wc.window?.setContentSize(NSSize(width: 1400, height: 880))
        wc.showWindow(nil)
        wc.applyDefaultLayout()
        wc.open(path: dir.appendingPathComponent(file).path, line: nil)
        wc.window?.contentView?.layoutSubtreeIfNeeded()
        pump()
        return wc
    }

    func pump(_ s: Double = 0.05) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    func shot(_ v: NSView, _ name: String) {
        let dir = worktree.appendingPathComponent(".build-ide/b6-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        v.layoutSubtreeIfNeeded()
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("mac-\(name).png"))
    }

    // MARK: P-055

    @Test func markLinesBoldWithRuleAndJSONKeys() throws {
        let dir = try workspace(["Sources/App/main.swift": Self.source, "Sources/App/data.json": "{\n  \"name\": \"Ycode\",\n  \"count\": 2\n}\n"])
        let wc = try window(dir, open: "Sources/App/main.swift")
        let e = wc.editor
        let storage = try #require(e.textView.textStorage)
        let mark = (e.text as NSString).range(of: "// MARK: - Models")
        let font = try #require(storage.attribute(.font, at: mark.location + 3, effectiveRange: nil) as? NSFont)
        #expect(font.fontDescriptor.symbolicTraits.contains(.bold))
        let plain = (e.text as NSString).range(of: "let text")
        let plainFont = try #require(storage.attribute(.font, at: plain.location + 5, effectiveRange: nil) as? NSFont)
        #expect(!plainFont.fontDescriptor.symbolicTraits.contains(.bold))
        // The rule starts in the gutter at the number column.
        #expect(e.gutter.markLines == [3, 18])
        #expect(EditorAnnotationLook.markRuleStart == 12)
        shot(wc.window!.contentView!.superview!, "p055-mark")

        wc.open(path: dir.appendingPathComponent("Sources/App/data.json").path, line: nil)
        pump()
        let j = wc.editor
        let js = try #require(j.textView.textStorage)
        let key = (j.text as NSString).range(of: "\"name\"")
        let keyFont = try #require(js.attribute(.font, at: key.location + 1, effectiveRange: nil) as? NSFont)
        let keyColor = js.attribute(.foregroundColor, at: key.location + 1, effectiveRange: nil) as? NSColor
        #expect(keyFont.fontDescriptor.symbolicTraits.contains(.bold))
        #expect(keyColor == Theme.color(forToken: .keyword))
        shot(wc.window!.contentView!.superview!, "p055-json")
    }

    // MARK: P-056

    @Test func minimapLandmarksChipClickAndDrag() throws {
        var long = Self.source
        for i in 0..<40 { long += "// MARK: - Section \(i)\n\nfunc f\(i)() {\n" + String(repeating: "    print(\(i))\n", count: 6) + "}\n\n" }
        let dir = try workspace(["Sources/App/main.swift": long])
        let wc = try window(dir, open: "Sources/App/main.swift")
        let e = wc.editor
        let v = try #require(e.displayState.minimapLandmarks)
        #expect(e.minimapLandmarkTitles.contains("Models") && e.minimapLandmarkTitles.contains("Greeting") && e.minimapLandmarkTitles.contains("describe"))
        let roles = v.accessibilityLandmarks
        #expect(roles.count == v.landmarks.count && roles.allSatisfy { $0.role == "Minimap Landmark" })
        #expect(roles.contains { $0.label == "Section 3" })

        // Hover: a landmark's bar, its chip after the delay.
        let models = try #require(v.landmarks.first { $0.title == "Greeting" })
        let bar = v.barRect(models)
        v.hover(at: NSPoint(x: bar.midX, y: bar.midY))
        #expect(v.hovered == models && !v.chipShown)
        v.showChip()
        #expect(v.chipShown)
        #expect(v.chipRect(models).maxX <= v.minimapRect.minX + 0.5)   // at the minimap's left edge (§10)
        shot(wc.window!.contentView!.superview!, "p056-chip")
        v.hover(at: nil)
        #expect(v.hovered == nil && !v.chipShown)

        // A click 60 % down scrolls there over about 210 ms.
        let start = e.textTop
        v.press(at: NSPoint(x: v.minimapRect.midX, y: v.bounds.height * 0.6))
        #expect(v.isScrolling)
        v.stepScroll(elapsed: 0.105)
        let mid = e.textTop
        v.stepScroll(elapsed: 0.25)
        #expect(!v.isScrolling && e.textTop > mid && mid > start)
        shot(wc.window!.contentView!.superview!, "p056-clicked")

        // Dragging the box moves the text by the travel at 1/6 scale.
        v.endDrag()
        let box = v.boxRect
        let before = e.textTop
        v.press(at: NSPoint(x: box.midX, y: box.midY))
        v.dragged(to: NSPoint(x: box.midX, y: box.midY + 20))
        #expect(abs(e.textTop - e.clampedTextTop(before + 120)) < 1)
    }

    /// The chip through the real event path: a mouse-moved event sent to the
    /// window reaches the layer's tracking area (fix round 1).
    @Test func minimapChipShowsForARealMouseMove() throws {
        let dir = try workspace(["Sources/App/main.swift": Self.source])
        let wc = try window(dir, open: "Sources/App/main.swift")
        let w = try #require(wc.window)
        w.makeKey()
        let e = wc.editor
        let v = try #require(e.displayState.minimapLandmarks)
        let greeting = try #require(v.landmarks.first { $0.title == "Greeting" })
        let bar = v.barRect(greeting)
        func send(_ type: NSEvent.EventType, _ p: NSPoint) {
            let at = v.convert(p, to: nil)
            if let ev = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
                w.sendEvent(ev)
            }
        }
        // The pointer enters the layer's tracking area on the landmark's bar
        // (an enter event carrying the area, as AppKit sends it), moves on
        // it, then rests past 171 ms.
        let area = try #require(v.trackingAreas.first { $0.owner === v })
        #expect(area.options.contains(.inVisibleRect) && area.options.contains(.activeAlways))
        let at = v.convert(NSPoint(x: bar.midX, y: bar.midY), to: nil)
        let enter = try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: at, modifierFlags: [],
                                                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                                        eventNumber: 0, trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()),
                                                        userData: nil))
        #expect(enter.trackingArea === area)
        // The window first (the real path); a window kept off every display
        // has no window-server number, so AppKit does not dispatch a
        // synthesized crossing event to it: the area's owner gets the
        // event as AppKit hands it on, through the area itself.
        w.sendEvent(enter)
        if v.hovered == nil { (area.owner as? NSResponder)?.mouseEntered(with: enter) }
        send(.mouseMoved, NSPoint(x: bar.midX, y: bar.midY))
        pump(0.35)
        #expect(v.hovered == greeting)
        #expect(v.chipShown)
        shot(w.contentView!.superview!, "p056-chip-real-event")
        // Out of the area: the chip goes.
        let exit = try #require(NSEvent.enterExitEvent(with: .mouseExited, location: v.convert(NSPoint(x: v.minimapRect.minX - 120, y: bar.midY), to: nil),
                                                       modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                       context: nil, eventNumber: 0, trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()),
                                                       userData: nil))
        w.sendEvent(exit)
        if v.hovered != nil { (area.owner as? NSResponder)?.mouseExited(with: exit) }
        pump(0.05)
        #expect(!v.chipShown)
    }

    /// The ribbon's hover capsule through the real event path
    /// (`editor-depth-observed.md` §2): the pointer enters the gutter's
    /// tracking area beside `func describe()`'s block.
    @Test func ribbonHoverShowsTheBlocksCapsuleForARealPointer() throws {
        let dir = try workspace(["Sources/App/main.swift": Self.source])
        let wc = try window(dir, open: "Sources/App/main.swift")
        let w = try #require(wc.window)
        let g = wc.editor.gutter
        g.showsRibbon = true
        let area = try #require(g.trackingAreas.first { $0.owner === g && $0.userInfo?["ribbon"] != nil })
        let row = try #require(g.visibleLines().first { $0.line == 9 }?.rect)
        let at = g.convert(NSPoint(x: g.ruleThickness - 6, y: row.midY), to: nil)
        let enter = try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: at, modifierFlags: [],
                                                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                                        eventNumber: 0, trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()),
                                                        userData: nil))
        w.sendEvent(enter)
        if g.ribbonHover == nil { (area.owner as? NSResponder)?.mouseEntered(with: enter) }   // see the chip's test
        // `func describe()` (8–11) is the innermost block at line 9.
        #expect(g.ribbonHover == 8...11)
        wc.editor.textView.display()
        g.display()
        shot(w.contentView!.superview!, "p060-ribbon-hover")
    }

    /// A build engine that reports `issues` once per build, in turn.
    struct ScriptedIssuesEngine: BuildEngine {
        final class Box: @unchecked Sendable { var builds: [[Diagnostic]] = [] }
        let box: Box
        var name: String { "b6-text-scripted" }
        func start(_ request: BuildRequest) -> BuildOperation {
            let (s, c) = AsyncStream<BuildEvent>.makeStream()
            let issues = box.builds.isEmpty ? [] : box.builds.removeFirst()
            c.yield(.output("Compiling App main.swift"))
            for d in issues { c.yield(.issue(d)) }
            let failed = issues.contains { $0.severity == .error }
            c.yield(.finished(BuildResult(status: failed ? .failed : .succeeded, exitCode: failed ? 1 : 0, issues: issues)))
            c.finish()
            return BuildOperation(events: s, cancel: {})
        }
    }

    /// Fix round 3: the running app's path. A build's issues reach the
    /// editor through the session; the file is reverted on disk and the
    /// editor's once-a-second look reloads it; then another pass of issues
    /// arrives that differs (as the language service's live issues do after
    /// the change): the reverted text shows no annotation. A clean rebuild
    /// then empties the toolbar's counts.
    @Test func issuesStayDroppedAfterARevertOnDiskAndCountsFollowTheBuild() async throws {
        let dir = try workspace(["Sources/App/main.swift": Self.source])
        let wc = try window(dir, open: "Sources/App/main.swift")
        let e = wc.editor
        let file = dir.appendingPathComponent("Sources/App/main.swift")
        let box = ScriptedIssuesEngine.Box()
        box.builds = [[
            Diagnostic(severity: .warning, message: "never used", location: .init(file: file.path, line: 6, column: 5)),
            Diagnostic(severity: .warning, message: "unused result", location: .init(file: file.path, line: 7, column: 5)),
            Diagnostic(severity: .error, message: "cannot find 'x'", location: .init(file: file.path, line: 7, column: 9)),
        ], []]
        wc.session.engine = ScriptedIssuesEngine(box: box)
        _ = await wc.session.build(.build)
        pump(0.1)
        #expect(e.issueAnnotationLines == [6, 7])
        #expect(wc.activityView.errors == 1 && wc.activityView.warnings == 2)
        // Another program reverts the file; the editor follows the disk.
        try "// reverted\nlet a = 1\nlet b = 2\nlet c = 3\nlet d = 4\nlet e = 5\nlet f = 6\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: file.path)
        wc.editorArea.followDisk()
        #expect(e.text.hasPrefix("// reverted"))
        #expect(e.issueAnnotationLines.isEmpty)
        // A different pass (another source's issues change): the build's
        // old issues stay off the reverted text.
        wc.session.packageIssues = [Diagnostic(severity: .warning, message: "elsewhere", location: .init(file: dir.appendingPathComponent("Package.swift").path, line: 1))]
        pump(0.1)
        #expect(e.issueAnnotationLines.isEmpty)
        wc.session.packageIssues = []
        // A clean rebuild: no bands, and the toolbar counts none.
        _ = await wc.session.build(.build)
        pump(0.1)
        #expect(e.issueAnnotationLines.isEmpty)
        #expect(wc.activityView.errors == 0 && wc.activityView.warnings == 0)
        #expect(wc.issueCapsule.errors == 0 && wc.issueCapsule.warnings == 0)
    }

    /// Fix round 3: the current-line band follows the caret when Return is
    /// typed through the window (the real path: the text view's typing
    /// changes the selection before the editor re-indexes its lines).
    @Test func currentLineFollowsTheCaretWhenReturnIsTyped() throws {
        let dir = try workspace(["Sources/App/main.swift": Self.source])
        let wc = try window(dir, open: "Sources/App/main.swift")
        let w = try #require(wc.window)
        let e = wc.editor
        w.makeFirstResponder(e.textView)
        let ns = e.text as NSString
        let at = ns.range(of: "let text").location   // line 9
        e.textView.setSelectedRange(NSRange(location: at, length: 0))
        #expect(e.textView.caretLine == 9)
        func key(_ chars: String, _ code: UInt16) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let ev = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                             isARepeat: false, keyCode: code) {
                    w.sendEvent(ev)
                }
            }
        }
        key("\r", 36)   // Return in the middle of line 9: the caret goes to line 10
        pump(0.05)
        #expect(e.currentLine == 10)
        #expect(e.textView.caretLine == 10 && e.gutter.caretLine == 10)
        // Delete until the line break goes (the indentation first): back to line 9.
        var presses = 0
        while e.currentLine == 10, presses < 24 {
            key("\u{7F}", 51)
            pump(0.02)
            presses += 1
        }
        #expect(e.currentLine == 9 && e.textView.caretLine == 9 && e.gutter.caretLine == 9,
                "current \(e.currentLine) band \(String(describing: e.textView.caretLine)) gutter \(String(describing: e.gutter.caretLine))")
        // A line typed above the caret's (a second insertion point's edit,
        // as Undo of a line elsewhere does) moves the band with the caret.
        let lineAbove = (e.text as NSString).range(of: "struct Greeting").location
        let added = NSRange(location: lineAbove, length: 0)
        if e.textView.shouldChangeText(in: added, replacementString: "// added\n") {
            e.textView.textStorage?.replaceCharacters(in: added, with: "// added\n")
            e.textView.didChangeText()
        }
        pump(0.02)
        #expect(e.currentLine == 10)
        #expect(e.textView.caretLine == e.currentLine && e.gutter.caretLine == e.currentLine)
        // And removed again (Undo of a line above): the band does not stay
        // one line below the caret.
        let again = (e.text as NSString).range(of: "// added\n")
        if e.textView.shouldChangeText(in: again, replacementString: "") {
            e.textView.textStorage?.replaceCharacters(in: again, with: "")
            e.textView.didChangeText()
        }
        pump(0.02)
        #expect(e.currentLine == 9 && e.textView.caretLine == 9 && e.gutter.caretLine == 9)
    }

    /// Fix round 3: the sticky scope header in a long file, scrolled through
    /// the scroll view's own path: a scope leaves the header once its
    /// closing brace reaches it, so the brace is never the half line under
    /// its own scope's first line.
    @Test func stickyHeaderShots() throws {
        var src = "import Foundation\n\nstruct Ledger {\n"
        for i in 0..<20 { src += "    func entry\(i)() -> Int {\n" + String(repeating: "        let v = \(i)\n", count: 8) + "        return v\n    }\n\n" }
        src += "}\n"
        let dir = try workspace(["Sources/App/main.swift": src])
        let wc = try window(dir, open: "Sources/App/main.swift")
        let e = wc.editor
        for (i, y) in [200.0, 209.0, 1000.0, 1007.0].enumerated() {
            let clip = e.scrollView.contentView
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: CGFloat(y) - e.scrollView.contentInsets.top))
            e.scrollView.reflectScrolledClipView(clip)
            e.updateStructureHeader()
            pump(0.05)
            shot(wc.window!.contentView!.superview!, "r3-sticky-\(i)")
            // The header keeps a scope only while its closing line is
            // below it: never a scope whose brace is the line under it.
            let lines = e.structureHeaderLineNumbers
            let bottom = e.textTop + e.structureHeaderHeight
            for l in lines {
                guard let r = e.foldRegions.filter({ $0.startLine == l }).max(by: { $0.endLine < $1.endLine }),
                      let end = e.textView.lineRect(r.endLine) else { continue }
                #expect(end.minY >= bottom - 0.5, "at \(y): \(lines), line \(r.endLine) at \(end.minY), header to \(bottom)")
            }
            if y == 209 { #expect(lines == [3], "\(lines)") }
        }
    }

    // MARK: Bug 5: issues follow the text

    @Test func issueAnnotationsFollowEditsAndDropOnReload() throws {
        let dir = try workspace(["Sources/App/main.swift": Self.source])
        let wc = try window(dir, open: "Sources/App/main.swift")
        let e = wc.editor
        let file = dir.appendingPathComponent("Sources/App/main.swift")
        let issues = [
            Diagnostic(severity: .warning, message: "never used", location: .init(file: file.path, line: 9, column: 13)),
            Diagnostic(severity: .error, message: "cannot find", location: .init(file: file.path, line: 21, column: 9)),
        ]
        e.setIssues(issues)
        #expect(e.issueAnnotationLines == [9, 21])
        // Typing two lines above them moves both down by two.
        e.textView.setSelectedRange(NSRange(location: 0, length: 0))
        e.textView.insertText("// one\n// two\n", replacementRange: NSRange(location: 0, length: 0))
        #expect(e.issueAnnotationLines == [11, 23])
        // The same issues again (a refresh) do not put them back.
        e.setIssues(issues)
        #expect(e.issueAnnotationLines == [11, 23])
        // Deleting the warning's line drops its annotation.
        let ns = e.text as NSString
        let warn = ns.lineRange(for: ns.range(of: "let text"))
        e.textView.insertText("", replacementRange: warn)
        #expect(e.issueAnnotationLines == [22])
        // Saved, then changed on disk by another program: reloaded, no
        // annotation over text it no longer describes.
        try e.text.write(to: file, atomically: true, encoding: .utf8)
        e.isDirty = false
        e.followDiskIfUnedited()
        try "// reverted\n".write(to: file, atomically: true, encoding: .utf8)
        let later = Date().addingTimeInterval(5)
        try FileManager.default.setAttributes([.modificationDate: later], ofItemAtPath: file.path)
        #expect(e.followDiskIfUnedited())
        #expect(e.text == "// reverted\n")
        #expect(e.issueAnnotationLines.isEmpty && e.gutter.marks.issues.isEmpty)
        e.setIssues(issues)
        #expect(e.issueAnnotationLines.isEmpty)
        // New issues from a build show.
        let fresh = [Diagnostic(severity: .error, message: "new", location: .init(file: file.path, line: 1, column: 1))]
        e.setIssues(fresh)
        #expect(e.issueAnnotationLines == [1])
    }

    // MARK: P-057, P-058

    @Test func foldedLineTokenAndCaret() throws {
        let dir = try workspace(["Sources/App/main.swift": Self.source])
        SourceEditorController.foldMotionOverride = false
        defer { SourceEditorController.foldMotionOverride = nil }
        let wc = try window(dir, open: "Sources/App/main.swift")
        let e = wc.editor
        e.reveal(line: 9)
        e.fold(nil)
        // `func describe() -> String {` (8) folds lines 9–11, its closing brace too.
        #expect(e.hiddenLines == Set(9...11))
        let f = try #require(e.foldedLineLayout[8])
        #expect(f.tail == "}" && f.endLine == 11)
        #expect(e.currentLine == 8)
        let line = try #require(e.textView.lineIndex.range(ofLine: 8))
        #expect(e.textView.selectedRange().location == line.location + f.headEnd)
        e.textView.display()
        shot(wc.window!.contentView!.superview!, "p057-folded")
        // Light.
        wc.window?.appearance = NSAppearance(named: .aqua)
        e.textView.display()
        shot(wc.window!.contentView!.superview!, "p057-folded-light")
        e.unfoldAll(nil)
        #expect(e.hiddenLines.isEmpty && e.foldedLineLayout.isEmpty)
    }

    @Test func foldMotionSquashesThenFlashes() throws {
        let dir = try workspace(["Sources/App/main.swift": Self.source])
        SourceEditorController.foldMotionOverride = true
        defer { SourceEditorController.foldMotionOverride = nil }
        let wc = try window(dir, open: "Sources/App/main.swift")
        let e = wc.editor
        e.reveal(line: 9)
        e.fold(nil)
        #expect(e.hiddenLines == Set(9...11))
        #expect(e.foldMotionProgress == 0)
        let c = FoldMotion.fold
        e.stepFoldMotion(elapsed: c.delay + c.duration * 0.5)
        let half = try #require(e.foldMotionProgress)
        #expect(half > 0 && half < 0.5)   // ease-in: under half at half time
        shot(wc.window!.contentView!.superview!, "p058-fold-mid")
        e.stepFoldMotion(elapsed: c.total + 0.01)
        #expect(e.foldMotionProgress == 1)   // the flash
        e.textView.display()
        shot(wc.window!.contentView!.superview!, "p058-fold-flash")
        e.stepFoldMotion(elapsed: c.total + FoldMotion.flashDuration(.fold) + 0.02)
        #expect(e.foldMotionProgress == nil)

        // Unfold: the reverse, on its own (ease-out) curve.
        e.unfold(nil)
        #expect(e.hiddenLines.isEmpty && e.foldMotionProgress == 0)
        let u = FoldMotion.unfold
        e.stepFoldMotion(elapsed: u.delay + u.duration * 0.5)
        #expect((e.foldMotionProgress ?? 0) > 0.5)
        shot(wc.window!.contentView!.superview!, "p058-unfold-mid")
        e.stepFoldMotion(elapsed: u.total + FoldMotion.flashDuration(.unfold) + 0.5)
        e.stepFoldMotion(elapsed: u.total + FoldMotion.flashDuration(.unfold) + 0.6)
        #expect(e.foldMotionProgress == nil)
    }

    /// Fix round 2 (P-058): the editor's own timeline, frame by frame, from
    /// the first moving frame to the end of the flash, matches the measured
    /// totals (fold ≈ 420 ms, unfold ≈ 313 ms, Fold Methods ≈ 528 ms).
    @Test func foldTimelineMatchesTheMeasuredTotals() throws {
        let src = "struct S {\n    func a() {\n        print(1)\n    }\n    func b() {\n        print(2)\n    }\n}\n"
        let dir = try workspace(["Sources/App/main.swift": src])
        SourceEditorController.foldMotionOverride = true
        defer { SourceEditorController.foldMotionOverride = nil }
        let wc = try window(dir, open: "Sources/App/main.swift")
        let e = wc.editor
        // Steps the motion a frame at a time; the first frame that moves
        // and the frame it ends on.
        func run(_ kind: FoldMotion.Kind) -> (first: Double, end: Double)? {
            var first: Double?
            var t = 0.0
            while t < 2 {
                e.stepFoldMotion(elapsed: t)
                guard let p = e.foldMotionProgress else { return first.map { ($0, t) } }
                if first == nil, p > 0 { first = t }
                t += Motion.frame
            }
            return nil
        }
        e.reveal(line: 3)
        e.fold(nil)
        let fold = try #require(run(.fold))
        #expect(abs((fold.end - fold.first) - 0.420) <= 2 * Motion.frame, "fold \(fold)")
        e.unfold(nil)
        let unfold = try #require(run(.unfold))
        #expect(abs((unfold.end - unfold.first) - 0.313) <= 2 * Motion.frame, "unfold \(unfold)")
        wc.foldMethodsAndFunctions(nil)
        let methods = try #require(run(.foldMethods))
        #expect(abs((methods.end - methods.first) - 0.528) <= 2 * Motion.frame, "methods \(methods)")
    }

    // MARK: P-072

    @Test func issueAnnotationsChangeBarsAndInstances() throws {
        let dir = try workspace(["Sources/App/main.swift": Self.source])
        let wc = try window(dir, open: "Sources/App/main.swift")
        let e = wc.editor
        let file = dir.appendingPathComponent("Sources/App/main.swift").path
        e.setIssues([
            Diagnostic(severity: .warning, message: "Initialization of immutable value 'text' was never used", location: .init(file: file, line: 9, column: 13)),
            Diagnostic(severity: .error, message: "Cannot find 'helperx' in scope", location: .init(file: file, line: 21, column: 9)),
        ])
        #expect(e.gutter.marks.issues[9] == .warning && e.gutter.marks.issues[21] == .error)
        #expect(InlineIssueLayout.tint(.warning, stale: false, dark: true) == NSColor(editorHex: 0x3A3523))
        #expect(InlineIssueLayout.tint(.error, stale: false, dark: true) == NSColor(editorHex: 0x4E2825))
        #expect(EditorAnnotationLook.underline(error: false) == .straight && EditorAnnotationLook.underline(error: true) == .dotted)
        // A change bar: an outline over a fill, at x 3–7.
        e.gutter.showsChangeColumn = true
        e.gutter.changeRegions = [SourceChangeRegion(kind: .modified, firstLine: 5, lineCount: 3, staged: false)]
        let rows = e.gutter.visibleLines()
        let rect = try #require(e.gutter.changeBarRects(rows).first?.1)
        #expect(rect.minX == 3 && rect.width == 4)
        // The symbol's instances: boxes, no fill.
        let name = (e.text as NSString).range(of: "text\n")
        e.textView.setSelectedRange(NSRange(location: name.location + 1, length: 0))
        e.applySymbolHighlight("text")
        #expect(e.showsSymbolInstances && e.highlightedOccurrences.count == 2)
        e.textView.display()
        shot(wc.window!.contentView!.superview!, "p072-annotations")
        wc.window?.appearance = NSAppearance(named: .aqua)
        e.textView.display()
        shot(wc.window!.contentView!.superview!, "p072-annotations-light")
    }
}
