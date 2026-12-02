import AppKit
import CYcodeTestOffscreen
import Foundation
import QuartzCore
import Testing
@testable import YcodeIDECore
import YcodeLanguage
@testable import YcodeUI

private let worktree = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()

/// Beta 6's editor overlays on macOS (B6-OVERLAYS): the find bar's controls,
/// Tab order and slide (P-079), the completion list's look and its
/// accessibility (P-081, P-206), Quick Help's title, Relationships and
/// scroller (P-082) and module help in the inspector (beta 5 leftover),
/// Open Quickly's SDK results and alternates (P-087), the rename mode
/// (P-085). Every window stays off the displays (the offscreen guard);
/// pictures go to `.build-ide/b6-shots/`.
@MainActor
@Suite(.serialized) struct B6OverlaysUITests {
    func window() throws -> WorkspaceWindowController {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        _ = NSApplication.shared
        let dir = try WindowSnapshotTests().samplePackage()
        let wc = WorkspaceWindowController(session: WorkspaceSession(model: try WorkspaceModel(url: dir)), loadDestinations: false,
                                           startLanguageService: false)
        wc.window?.appearance = NSAppearance(named: .darkAqua)
        wc.applyDefaultLayout()
        wc.window?.contentView?.layoutSubtreeIfNeeded()
        return wc
    }

    func shot(_ v: NSView, _ name: String) {
        let dir = worktree.appendingPathComponent(".build-ide/b6-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        v.layoutSubtreeIfNeeded()
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("macos-b6-overlays-\(name).png"))
    }

    // MARK: P-079

    @Test func findBarControlsTabAndSlide() throws {
        let wc = try window()
        let ed = wc.editor
        let bar = ed.findBar
        #expect((0..<bar.modePopUp.numberOfItems).map { bar.modePopUp.itemTitle(at: $0) } == ["Find", "Replace"])
        #expect(bar.matchStyle.titleOfSelectedItem == "Contains" && bar.matchCase.title == "Aa" && bar.stepper.segmentCount == 2)
        // §9: "+" holds the patterns; the style pop-up ends with Regular Expression.
        #expect(bar.patternButton.itemTitles.first == "+" && bar.patternButton.itemTitles.contains("Any Characters"))
        #expect(bar.matchStyle.itemTitles == ["Contains", "Matches Word", "Starts With", "Ends With", "", "Regular Expression"])
        #expect(bar.replaceField.placeholderString == "Text")
        ed.showFindBar(replace: false)
        ed.setFind("lines")
        #expect(bar.countLabel.stringValue == "3 matches")
        // Tab's loop across the find row, then the mode pop-up.
        #expect(bar.queryField.nextKeyView === bar.matchCase && bar.matchCase.nextKeyView === bar.matchStyle
            && bar.done.nextKeyView === bar.modePopUp && bar.modePopUp.nextKeyView === bar.queryField)
        // The mode pop-up shows the replace row: "With", the field, Replace and All.
        bar.modePopUp.selectItem(at: 1)
        bar.modeChanged()
        #expect(bar.showsReplace && bar.withLabel.stringValue == "With" && bar.done.nextKeyView === bar.replaceField)
        // Match Case and a match style.
        bar.matchCase.state = .on
        bar.matchStyle.selectItem(at: FindBarMatchStyle.matchingWord.rawValue)
        bar.changed()
        #expect(!bar.options.ignoreCase && bar.options.wholeWord)
        // Insert Pattern turns on Regular Expression.
        bar.queryField.stringValue = "line"
        bar.queryField.currentEditor()?.selectedRange = NSRange(location: 4, length: 0)
        bar.insert(.anyCharacters)
        #expect(bar.options.regularExpression && bar.queryField.stringValue == "line.*")
        ed.hideFindBar()
        shot(wc.window!.contentView!, "findbar-closed")

        // The slide, stepped frame by frame.
        SourceEditorController.findBarSlideManual = true
        SourceEditorController.findBarReducesMotion = false
        defer { SourceEditorController.findBarSlideManual = false; SourceEditorController.findBarReducesMotion = nil }
        bar.options = WorkspaceSearch.Options()
        ed.showFindBar(replace: false)
        let slide = ed.findBarSlide
        #expect(slide.isRunning && ed.isShowingFindBar)
        let press = CACurrentMediaTime()
        let curve = FindBarMetrics.slideIn
        var t = press
        while slide.isRunning, t < press + 1 { slide.advance(to: t); t += 1.0 / 120 }
        #expect(ed.findBarHeight.constant == 32 && !bar.isHidden)
        let moving = slide.frames.filter { $0.height > 0 && $0.height < 32 }
        #expect(!moving.isEmpty && moving.count <= curve.frames() + 2)
        // Ease-out: half the height before half the time.
        let half = slide.frames.first { $0.height >= 16 }
        #expect(half.map { $0.time - curve.delay < curve.duration / 2 } == true)
        wc.window?.contentView?.layoutSubtreeIfNeeded()
        shot(wc.window!.contentView!, "findbar-open")
        ed.hideFindBar()
        #expect(!ed.isShowingFindBar && !bar.isHidden)   // still sliding away
        t = CACurrentMediaTime()
        let end = t + 1
        while slide.isRunning, t < end { slide.advance(to: t); t += 1.0 / 120 }
        #expect(ed.findBarHeight.constant == 0 && bar.isHidden)
    }

    // MARK: P-081, P-206

    @Test func completionListLookAndAccessibility() throws {
        let wc = try window()
        let ed = wc.editor
        var items = ["self", "radius", "area", "scaled(by: Double)"].map { CompletionItem(label: $0, insertText: $0) }
        items[0].kind = 14
        items[1].kind = 10
        items[1].detail = "Double"
        items[1].documentation = "The circle's radius, in points."
        items[2].kind = 10
        items[3].kind = 2
        var m = CompletionModel()
        m.reset(items: items, wordStart: 0, prefix: "")
        ed.showCompletions(m)
        let p = ed.completionPopup
        #expect(p.frame.width == 247 && p.superview != nil)
        #expect(ed.completions.visible.map(\.label) == ["area", "radius", "scaled(by: Double)", "self"])
        #expect(p.accessibilityRole() == .group && p.accessibilitySubrole() == .dialog && p.accessibilityLabel() == "Completions")
        let rows = p.accessibilityRows
        #expect(rows.count == 4 && rows.allSatisfy { $0.accessibilityRole() == .button })
        #expect(rows[1].accessibilityLabel() == "radius, Property" && rows[0].isAccessibilitySelected())
        var moved = ed.completions
        moved.move(1)
        ed.showCompletions(moved)
        #expect(p.detailDeclaration == "var radius: Double")
        #expect(abs(p.frame.height - CGFloat(CompletionListLayout.listHeight(rows: 4) + CompletionListLayout.detailHeight(summaryLines: 1))) < 1)
        shot(p, "completion")
        // An accessibility press accepts the item.
        _ = p.accessibilityRows[0].accessibilityPerformPress()
        #expect(p.superview == nil)
    }

    @Test func historyRowsAreTableRows() {
        let table = HistoryRowsTable()
        let b = NSButton(title: "", target: nil, action: nil)
        let row = NSStackView(views: [NSTextField(labelWithString: "Ada")])
        row.addSubview(b)
        table.addRow(row, label: "Ada, First commit", button: b)
        #expect(table.accessibilityRole() == .table && (table.accessibilityRows() as? [NSView])?.first === row)
        #expect(row.accessibilityRole() == .row && row.accessibilityLabel() == "Ada, First commit" && !b.isAccessibilityElement())
    }

    // MARK: P-082 and the module leftover

    @Test func quickHelpTitleRelationshipsAndModuleInspector() throws {
        let wc = try window()
        var doc = QuickHelpDocument(hover: "```swift\nfunc scaled(by factor: Double) -> Circle\n```\nReturns a scaled copy.")
        #expect(doc.displayTitle == "scaled(by:)")
        doc.conformances = ["Shape", "Equatable"]
        let vc = QuickHelpPopover.content(doc)
        func ids(_ v: NSView) -> [String] { [v.accessibilityIdentifier()] + v.subviews.flatMap(ids) }
        #expect(ids(vc.view).contains("quickhelp.relationships") && ids(vc.view).contains("quickhelp.conformances"))
        #expect(vc.view.frame.width == 446)
        shot(vc.view, "quickhelp-relationships")
        // A body taller than the most shown scrolls.
        let long = QuickHelpDocument(hover: "```swift\nfunc f()\n```\n" + (1...80).map { "Paragraph \($0) of a long discussion." }.joined(separator: "\n\n"))
        let tall = QuickHelpPopover.content(long)
        #expect(tall.view is NSScrollView && tall.preferredContentSize.height == CGFloat(QuickHelpPopoverMetrics.maxBodyHeight))
        // A module's help in the inspector too.
        var module = ModuleQuickHelp.document(article: "# ``Geometry``\n\nShapes and sizes.\n\n## Overview\n\nCircles and squares.\n")
        module.isModule = true
        wc.inspector.select(2)
        wc.inspector.showQuickHelp(document: module)
        #expect(wc.inspector.quickHelpDocument?.isModule == true)
        #expect(ids(wc.inspector.view).contains("quickhelp.heading"))
    }

    // MARK: P-087

    @Test func openQuicklySDKAndAlternates() throws {
        OpenQuicklySDK.isEnabled = true
        OpenQuicklySDK.Index.shared.set(OpenQuicklySDK.declarations(inInterface: "extension Combine.Publishers {\n  public struct Count<U> {\n  }\n}\n",
                                                                     module: "Combine", path: "/sdk/Combine.swiftinterface"))
        defer {
            OpenQuicklySDK.isEnabled = false
            OpenQuicklySDK.Index.shared.set(nil)
        }
        let file = FuzzyMatch.Candidate(title: "Counter.swift", detail: "", path: "/p/Counter.swift", kind: .file, groupPath: ["App"])
        let sym = FuzzyMatch.Candidate(title: "Counter", detail: "Counter.swift", path: "/p/Counter.swift", line: 2, kind: .symbol, symbolKind: .struct)
        let oq = OpenQuicklyController(candidates: [file, sym])
        oq.search("Count")
        #expect(oq.rows.count == 2 && oq.rows.contains { $0.alternatesText == "1 Alternate" })
        #expect(oq.results.contains { $0.isSDK && $0.groupPath == ["Combine", "Publishers"] })
        oq.view.layoutSubtreeIfNeeded()
        let cells = oq.rowCells
        #expect(cells.contains { !$0.alternates.isHidden && $0.alternates.stringValue == "1 Alternate" })
        shot(oq.view, "openquickly-sdk")
    }

    // MARK: P-085

    @Test func renameModeOverTheEditor() async throws {
        let wc = try window()
        let ed = wc.editor
        let path = try #require(ed.fileURL?.standardizedFileURL.path)
        let text = ed.text
        let name = "Greeter"
        let first = (text as NSString).range(of: name)
        #expect(first.location != NSNotFound)
        let mode = RenameMode(oldName: name, code: [path: [first]], files: [path: text])
        let v = wc.showRenameMode(mode)
        #expect(wc.renameModeView === v && v.frame == wc.editorArea.view.bounds)
        #expect(v.allToggle.title == mode.allTitle && v.scopeToggles[.code]?.title == "Code (1)")
        v.setName("Welcomer")
        // §5 (fix round 2): the name is typed in place in its line.
        #expect(v.nameField.stringValue == "Welcomer" && v.excerptsStack.activeAfter != nil)
        #expect(v.renameButton.isEnabled)
        shot(v, "rename-mode")
        v.cancel()
        #expect(wc.renameModeView == nil && ed.text == text)
        // Rename with the comments and strings only (no language server here).
        var textual = RenameMode(oldName: name, code: [:], files: [path: text])
        textual.included = [.comments, .strings, .other]
        textual.newName = "Welcomer"
        let expected = RenameMode.apply(textual.textEdits[path] ?? [], to: text)
        _ = wc.showRenameMode(textual)
        await wc.applyRenameMode(textual)
        #expect(wc.renameModeView == nil && ed.text == expected)
    }
}
