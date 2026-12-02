import AppKit
import CYcodeTestOffscreen
import Foundation
import Testing
@testable import YcodeIDECore
@testable import YcodeUI

private let ycodeDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// B6-TABS on the macOS IDE (`docs/beta6/b6-tabs.md`): the capsule tab bar
/// (P-063), ⌘T's Start Page (P-032), the edited title (P-069), the jump
/// bar's segment menus (P-074) with argument labels and tiles (P-075), and
/// Related Items (P-076). Windows stay off every display (the offscreen
/// guard); menus are built, never shown. With `YCODE_B6_SHOTS=<dir>` the
/// tests save pictures.
@MainActor
@Suite(.serialized) struct B6TabsUITests {
    nonisolated static let shots = ProcessInfo.processInfo.environment["YCODE_B6_SHOTS"]

    func withWindow(_ body: @MainActor (WorkspaceWindowController, URL) throws -> Void) throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let t = TestDefaults("b6-tabs")
        let dir = ycodeDir.appendingPathComponent(".build-ide/b6-tabs/\(UUID().uuidString)")
        let p = Preferences(defaults: t.defaults, themesDirectory: dir.appendingPathComponent("Themes"))
        let old = Preferences.shared
        Preferences.shared = p
        defer {
            Preferences.shared = old
            t.remove()
            try? FileManager.default.removeItem(at: dir)
        }
        let src = dir.appendingPathComponent("Pkg/Sources/Demo")
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"Demo\", targets: [.executableTarget(name: \"Demo\")])\n"
            .write(to: dir.appendingPathComponent("Pkg/Package.swift"), atomically: true, encoding: .utf8)
        try "// MARK: - Model\nstruct Shapes {\n    var area = 0\n    func insert(_ s: Int) {\n        print(s)\n    }\n    func totalArea(of all: [Int]) -> Int { 0 }\n}\n"
            .write(to: src.appendingPathComponent("Shapes.swift"), atomically: true, encoding: .utf8)
        try "let other = 2\n".write(to: src.appendingPathComponent("ShapesTests.swift"), atomically: true, encoding: .utf8)
        try "let more = 3\n".write(to: src.appendingPathComponent("More.swift"), atomically: true, encoding: .utf8)
        _ = NSApplication.shared
        let wc = WorkspaceWindowController(session: WorkspaceSession(model: try WorkspaceModel(url: dir.appendingPathComponent("Pkg"))),
                                           loadDestinations: false, startLanguageService: false, openFirstFile: false)
        wc.window?.appearance = NSAppearance(named: .darkAqua)
        wc.window?.setFrame(NSRect(x: -9000, y: -9000, width: 1400, height: 880), display: false)
        wc.applyDefaultLayout()
        try body(wc, src)
    }

    func save(_ v: NSView, _ name: String) {
        guard let dir = Self.shots, let rep = CouncilRound10ChromeUITests.bitmap(v, scale: 2, dark: true) else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
    }

    // MARK: P-063

    @Test func capsuleTabBar() throws {
        try withWindow { wc, src in
            wc.open(path: src.appendingPathComponent("Shapes.swift").path, line: nil)
            wc.openInNewTab(nil)
            wc.open(path: src.appendingPathComponent("More.swift").path, line: nil)
            let area = wc.editorArea
            #expect(area.isTabBarVisible && area.tabTitles == ["Shapes.swift", "More.swift"])
            wc.window?.contentView?.layoutSubtreeIfNeeded()
            let bar = area.tabBarView
            bar.layoutSubtreeIfNeeded()
            #expect(abs(bar.frame.height - CGFloat(EditorTabBarStyle.barHeight)) < 0.5)
            // The track 8.5 in from the sides; two equal capsules.
            #expect(abs(bar.trackRect.minX - 8.5) < 0.01 && abs(bar.bounds.width - bar.trackRect.maxX - 8.5) < 0.01)
            let f = bar.itemViews.map(\.frame)
            #expect(f.count == 2 && abs(f[0].width - f[1].width) < 0.5 && abs(f[0].height - 24) < 0.01)
            // The selected tab shows its × and pin; the other only while hovered.
            #expect(area.closeButtons.map(\.isHidden) == [true, false])
            area.hover(0)
            #expect(area.closeButtons.map(\.isHidden) == [false, false] && !bar.itemViews[0].pinButton.isHidden)
            area.hover(nil)
            // Accessibility: a tab group of tabs, the selected one selected.
            #expect(bar.accessibilityRole() == .tabGroup)
            #expect(bar.itemViews.map { $0.accessibilityRole() } == [.radioButton, .radioButton])
            #expect(bar.itemViews.map { $0.isAccessibilitySelected() } == [false, true])
            // The selected capsule's fill (#5D5D5D) and the track's (#3F3F3F).
            if let rep = CouncilRound10ChromeUITests.bitmap(bar, scale: 1, dark: true) {
                let sel = f[1], tr = bar.trackRect
                let s = CouncilRound10ChromeUITests.hex(rep.colorAt(x: Int(sel.midX), y: Int(sel.minY + 3)))
                let k = CouncilRound10ChromeUITests.hex(rep.colorAt(x: Int(tr.minX + 2 + f[0].width / 2), y: Int(tr.minY + 1)))
                #expect(s == 0x5D5D5D, "selected #\(String(s, radix: 16))")
                #expect(k == 0x404040, "track #\(String(k, radix: 16))")
            }
            save(bar, "p063-tab-bar.png")
            // Pinning shows the pin on the tab; the rich tooltip names the groups.
            wc.togglePinEditorTab(nil)
            #expect(area.tab.isPinned && bar.items[1].descriptor.isPinned)
            #expect(bar.items[1].toolTip?.name == "More.swift" && bar.items[1].toolTip?.groups.isEmpty == false)
            bar.showToolTip(for: 1)
            #expect(bar.shownToolTip?.name == "More.swift")
            // ⌘W: the closed tab collapses from +70 to +320 ms, ease-out.
            var clock = 100.0
            bar.now = { clock }
            bar.reduceMotionOverride = false
            #expect(area.closeTab(at: 0))
            #expect(bar.isAnimating && bar.ghost?.index == 0)
            clock += 0.05
            #expect(abs((bar.frames(at: clock).ghost?.width ?? 0) - CGFloat(bar.ghost?.width ?? -1)) < 0.01)
            clock += 0.145
            let mid = bar.frames(at: clock).ghost?.width ?? 0
            #expect(mid > 0 && mid < CGFloat(bar.ghost?.width ?? 0) / 2)
            clock += 0.2
            bar.tick()
            #expect(!bar.isAnimating && area.tabs.count == 1)
        }
    }

    // MARK: P-032

    @Test func newTabAddsAStartPageTabWithAFocusedField() throws {
        try withWindow { wc, src in
            let w = try #require(wc.window)
            w.makeKeyAndOrderFront(nil)   // the offscreen guard keeps it off every display
            defer { w.orderOut(nil) }
            // One tab: no bar (the 2026-12-01 capture).
            #expect(wc.editorArea.tabTitles == ["New Tab"] && !wc.editorArea.isTabBarVisible)
            // ⌘T through the menu's action: a "Start Page" tab in the same bar.
            #expect(NSApp.sendAction(#selector(WorkspaceWindowController.newTab(_:)), to: wc, from: nil))
            let area = wc.editorArea
            #expect(area.tabTitles == ["New Tab", "Start Page"] && area.isTabBarVisible && w.tabbedWindows == nil)
            w.contentView?.layoutSubtreeIfNeeded()
            #expect(abs(area.tabBarView.frame.height - 32) < 0.5)
            let empty = try #require(wc.editor.emptyView)
            #expect(abs(empty.fieldBox.frame.width - 702) < 0.5 && abs(empty.fieldBox.frame.height - 40) < 0.5)
            #expect(empty.field.font?.pointSize == 22 && !empty.heading.isHidden)
            let focused = (w.firstResponder as? NSTextView)?.delegate as? NSSearchField
            #expect(focused === empty.field || w.firstResponder === empty.field)
            #expect(empty.fieldBox.showsFocusRing)
            save(wc.editor.view, "p032-start-page.png")
            // A second ⌘T adds another Start Page tab; ⌘W closes the selected one.
            wc.newTab(nil)
            #expect(area.tabTitles == ["New Tab", "Start Page", "Start Page"])
            wc.closeTab(nil)
            #expect(area.tabTitles == ["New Tab", "Start Page"])
            _ = src
        }
    }

    // MARK: P-069

    @Test func editedTitle() throws {
        try withWindow { wc, src in
            let shapes = src.appendingPathComponent("Shapes.swift")
            wc.open(path: shapes.path, line: nil)
            let base = WorkspaceWindowController.windowTitle(workspace: wc.session.model.displayName, document: "Shapes.swift")
            #expect(wc.windowTitle == base)
            wc.editor.textView.setSelectedRange(NSRange(location: 0, length: 0))
            wc.editor.textView.insertText("// x\n", replacementRange: NSRange(location: 0, length: 0))
            #expect(wc.editor.isDirty)
            #expect(wc.windowTitle == base + " \u{2014} Edited")
            try wc.editor.save()
            #expect(wc.windowTitle == base)
        }
    }

    // MARK: P-074, P-075, P-076

    @Test func jumpBarSegmentsAreMenus() throws {
        try withWindow { wc, src in
            let shapes = src.appendingPathComponent("Shapes.swift").path
            wc.open(path: shapes, line: 5)
            wc.editor.updateSymbolComponent()
            let bar = wc.editor.jumpBar
            // P-075: the symbol with its argument labels, after an "M" tile.
            #expect(bar.symbolTitle == "insert(_:)" && bar.pathState.tile?.letter == "M" && bar.pathState.tileView != nil)
            // P-074: each segment's menu; the file's siblings with it checked.
            let n = bar.pathState.parts.count
            #expect(n >= 2)
            let file = wc.jumpBarSegmentMenu(.component(n - 1), in: wc.editor)
            #expect(Set(file.items.map(\.title)) == ["More.swift", "Shapes.swift", "ShapesTests.swift"])
            #expect(file.items.first { $0.title == "Shapes.swift" }?.state == .on)
            let project = wc.jumpBarSegmentMenu(.component(0), in: wc.editor)
            #expect(!project.items.isEmpty && project.items.contains { $0.submenu != nil })
            // The symbol segment's menu: the filter field, a separator, then the rows (§7).
            let menu = wc.jumpBarSegmentMenu(.symbol, in: wc.editor)
            #expect(menu.items.first?.view != nil && menu.items[1].isSeparatorItem)
            let symbols = Array(menu.items.dropFirst(2))
            #expect(symbols.map(\.title) == ["Model", "Shapes", "area", "insert(_:)", "totalArea(of:)"])
            #expect(symbols[0].attributedTitle != nil && symbols[0].image != nil && symbols[3].state == .on && symbols[3].image != nil)
            // Choosing a row goes there.
            let row = symbols[4]
            _ = (row.target as? NSObject)?.perform(row.action, with: row)
            #expect(wc.editor.currentLine == 7)
            // The bar finds segments under the pointer and presses them.
            wc.window?.contentView?.layoutSubtreeIfNeeded()
            bar.layoutSubtreeIfNeeded()
            if let title = bar.pathState.parts.last?.title {
                let p = bar.convert(NSPoint(x: title.frame.midX, y: title.frame.midY), from: title.superview)
                #expect(bar.segment(at: p) == .component(n - 1))
                var opened: JumpBar.Segment?
                bar.press(.component(n - 1)) { s, _ in
                    opened = s
                    #expect(title.alphaValue < 1)   // the pressed tint while the menu is open
                }
                #expect(opened == .component(n - 1) && title.alphaValue == 1)
            }
            save(wc.editor.view, "p075-jump-bar.png")
        }
    }

    @Test func relatedItemsMenu() throws {
        try withWindow { wc, src in
            wc.open(path: src.appendingPathComponent("More.swift").path, line: nil)
            wc.open(path: src.appendingPathComponent("Shapes.swift").path, line: nil)
            let menu = wc.popUpRelatedItemsMenu()
            // §1, a file with a counterpart.
            #expect(menu.items.map(\.title) == ["Recent Files", "Locally Modified Files", "", "Counterparts (1)", "", "Preprocess", "Assembly", "",
                                                "Disassembly", "", "Generated Interface"])
            let recent = try #require(menu.items[0].submenu)
            #expect(recent.items.prefix(2).map(\.title) == ["Shapes.swift", "More.swift"])
            #expect(recent.items.contains { $0.title == "Clear Menu" } && recent.items.last?.submenu != nil)
            let counterparts = try #require(menu.items[3].submenu)
            #expect(counterparts.items.map(\.title) == ["ShapesTests.swift"])
            #expect(!menu.items[5].isEnabled && !menu.items[8].isEnabled)
            // ⌃1 is enabled and opens the same menu.
            let i = NSMenuItem(title: "", action: #selector(WorkspaceWindowController.showRelatedItemsMenu(_:)), keyEquivalent: "")
            #expect(wc.validateMenuItem(i))
            // Clear Menu empties Recent Files.
            let clear = try #require(recent.items.first { $0.title == "Clear Menu" })
            _ = (clear.target as? NSObject)?.perform(clear.action, with: clear)
            #expect(wc.navigator.recentFiles.isEmpty)
        }
    }

    // MARK: Fix round 1, bug 1

    /// Bug 1: AppKit's mouse-down path (`NSWindow.sendEvent`) hands a click to
    /// the view its content view's hit test returns. Below a jump-bar
    /// segment, in the text, that must be the text, not the bar (before the
    /// fix the bar answered for any point in a segment's x range and opened
    /// the segment's menu); on the segment it is the bar, at that segment.
    /// Synthesized clicks through `sendEvent` itself end this offscreen test
    /// process silently after the first one (see `docs/beta6/b6-tabs.md`),
    /// so the test drives the same hit test `sendEvent` uses.
    @Test func clicksInTheTextUnderASegmentAreTheTextsAndASegmentsAreTheBars() throws {
        try withWindow { wc, src in
            let w = try #require(wc.window)
            wc.open(path: src.appendingPathComponent("Shapes.swift").path, line: 1)
            w.contentView?.layoutSubtreeIfNeeded()
            let e = wc.editor, bar = e.jumpBar, content = try #require(w.contentView)
            bar.layoutSubtreeIfNeeded()
            let n = bar.pathState.parts.count
            let title = try #require(bar.pathState.parts.last?.title)
            let segment = bar.convert(NSPoint(x: title.frame.midX, y: title.frame.midY), from: title.superview)
            // In the text at the segment's x, on lines 2–7: the text view takes the click.
            for line in 2...7 {
                let tv = e.textView
                let r = try #require(tv.lineIndex.range(ofLine: line))
                let rect = try #require(tv.caretRect(at: r.location))
                let inWindow = NSPoint(x: bar.convert(segment, to: nil).x, y: tv.convert(NSPoint(x: rect.minX + 2, y: rect.midY), to: nil).y)
                let hit = content.hitTest(content.convert(inWindow, from: nil))
                #expect(hit !== bar, "line \(line): the jump bar took a click in the text")
                #expect(hit === tv || hit?.isDescendant(of: tv) == true, "line \(line): \(String(describing: hit)) took the click, not the text")
                #expect(bar.segment(at: bar.convert(inWindow, from: nil)) == nil)
            }
            // On the segment: the bar takes it, at that segment, and opens its menu.
            let onSegment = bar.convert(segment, to: nil)
            #expect(content.hitTest(content.convert(onSegment, from: nil)) === bar)
            #expect(bar.segment(at: segment) == .component(n - 1))
            JumpBarMenuTesting.suppressPopUp = true
            defer { JumpBarMenuTesting.suppressPopUp = false }
            let before = bar.pathState.menuRequests
            let open = try #require(bar.pathState.onSegment)
            bar.press(.component(n - 1), open)
            #expect(bar.pathState.menuRequests == before + 1)
        }
    }

    // MARK: Fix round 2

    /// ⌃6 (§7): the document items with a filter field at the top; typing
    /// narrows the rows; MARK titles bold with the flag, tiles, labelled names.
    @Test func documentItemsMenuHasAFilterField() throws {
        try withWindow { wc, src in
            wc.open(path: src.appendingPathComponent("Shapes.swift").path, line: 5)
            JumpBarMenuTesting.suppressPopUp = true
            defer { JumpBarMenuTesting.suppressPopUp = false }
            #expect(NSApp.sendAction(#selector(WorkspaceWindowController.showDocumentItemsMenu(_:)), to: wc, from: nil))
            let m = try #require(wc.documentItemsFilterMenu)
            let fieldItem = try #require(m.menu.items.first)
            #expect(fieldItem.view?.subviews.contains { $0 is NSSearchField } == true)
            #expect(m.shownTitles == ["Model", "Shapes", "area", "insert(_:)", "totalArea(of:)"])
            #expect(m.menu.items[2].attributedTitle != nil && m.menu.items[3].image != nil)
            // Typing in the field narrows the list.
            m.field.stringValue = "total"
            m.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: m.field))
            #expect(m.shownTitles == ["Shapes \u{203A} totalArea(of:)"])
            m.field.stringValue = ""
            m.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: m.field))
            #expect(m.shownTitles.count == 5)
        }
    }

    /// Fix round 3: ⌃6 as the running app reaches it (View ▸ Editor ▸ Show
    /// Document Items, from the editor through the responder chain). The
    /// round-2 test read `image != nil`, but linked against the macOS 27
    /// SDK AppKit hides a menu item's image unless the item asks for it
    /// (`preferredImageVisibility`), so the app drew no tiles, flags or
    /// to-do glyphs. Every row with an image asks for it; narrowed rows
    /// name their parent.
    @Test func documentItemsFromTheMenuBarShowTheirGlyphsAndParents() throws {
        try withWindow { wc, src in
            let file = src.appendingPathComponent("Ledger.swift")
            try "// MARK: - Books\nstruct Ledger {\n    func lookup(_ k: Int) {}\n}\n// TODO: lookup speed\nstruct Cache {\n    func lookup(_ k: Int) {}\n}\n"
                .write(to: file, atomically: true, encoding: .utf8)
            NSApp.mainMenu = MainMenu.make()
            wc.open(path: file.path, line: 3)
            let w = try #require(wc.window)
            w.makeFirstResponder(wc.editor.textView)
            JumpBarMenuTesting.suppressPopUp = true
            defer { JumpBarMenuTesting.suppressPopUp = false }
            func find(_ m: NSMenu?) -> NSMenuItem? {
                for i in m?.items ?? [] {
                    if i.action == #selector(WorkspaceWindowController.showDocumentItemsMenu(_:)) { return i }
                    if let f = find(i.submenu) { return f }
                }
                return nil
            }
            let item = try #require(find(NSApp.mainMenu))
            #expect(item.keyEquivalent == "6" && item.keyEquivalentModifierMask == [.control])
            var r = w.firstResponder
            while let x = r, !x.responds(to: item.action!) { r = x.nextResponder }
            let target = try #require(r)
            #expect((target as? NSMenuItemValidation)?.validateMenuItem(item) == true)
            #expect(NSApp.sendAction(item.action!, to: target, from: item))
            let m = try #require(wc.documentItemsFilterMenu)
            let rows = Array(m.menu.items.dropFirst(2)).filter { !$0.isSeparatorItem }
            #expect(rows.map(\.title) == ["Books", "Ledger", "lookup(_:)", "TODO: lookup speed", "Cache", "lookup(_:)"])
            #expect(rows.allSatisfy { $0.asksForImage }, "rows without a visible image: \(rows.filter { !$0.asksForImage }.map(\.title))")
            #expect(rows[0].attributedTitle != nil)
            if #available(macOS 27, *) { #expect(rows.allSatisfy { $0.preferredImageVisibility == .visible }) }
            // Typing narrows; the rows keep their parent's name and their tiles.
            m.field.stringValue = "look"
            m.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: m.field))
            #expect(m.shownTitles == ["Ledger \u{203A} lookup(_:)", "TODO: lookup speed", "Cache \u{203A} lookup(_:)"])
            #expect(m.menu.items.dropFirst(2).allSatisfy { $0.asksForImage })
            // The other jump-bar menus' rows ask for their images too.
            #expect(wc.popUpRelatedItemsMenu().items.filter { $0.image != nil }.allSatisfy { $0.asksForImage })
        }
    }

    /// P-069: "M" as soon as the file is edited (in a repository), before it is written.
    @Test func editedFileGetsItsLetterBeforeItIsWritten() throws {
        try withWindow { wc, src in
            let shapes = src.appendingPathComponent("Shapes.swift").path
            wc.open(path: shapes, line: nil)
            try #require(wc.repository != nil, "the sample lies in the work tree's repository")
            #expect(wc.statusWithEdits([:])[shapes] == nil)
            wc.editor.textView.insertText("// x\n", replacementRange: NSRange(location: 0, length: 0))
            #expect(wc.statusWithEdits([:])[shapes] == .modified)
            #expect(B6TabsState.of(wc).badgedEdits == [shapes])
        }
    }

    /// §1: the assistant's mode pop-up in the spec's groups, each row with a
    /// glyph, Counterparts a sub-menu.
    @Test func assistantModeMenuHasTheSpecsGroups() throws {
        try withWindow { wc, src in
            wc.open(path: src.appendingPathComponent("Shapes.swift").path, line: nil)
            wc.toggleAssistant(nil)
            let a = try #require(wc.editorArea.tab.assistant)
            let pop = try #require(a.jumpBar.modeMenu)
            let items = pop.itemArray
            #expect(items.filter(\.isSeparatorItem).count == AssistantModeCatalog.groups.count - 1)
            #expect(items.first?.title == "Counterparts" && items.first?.submenu != nil)
            #expect(items.filter { !$0.isSeparatorItem }.allSatisfy { $0.image != nil })
            #expect(items.first { $0.title == "Superclasses" }?.submenu?.items.first?.title == "No Items")
        }
    }

    /// §4 and the tab glyph: the field sits 125 pt below the jump bar.
    @Test func startPageFieldSitsLowerAndTheTabHasItsGlyph() throws {
        try withWindow { wc, _ in
            wc.newTab(nil)
            wc.window?.contentView?.layoutSubtreeIfNeeded()
            let empty = try #require(wc.editor.emptyView)
            #expect(abs(empty.fieldBox.frame.minY - 125) < 0.5 || abs(empty.bounds.height - empty.fieldBox.frame.maxY - 125) < 0.5)
            #expect(wc.editorArea.tabBarView.items.last?.descriptor.content == .startPage)
        }
    }

    /// OVERLAYS' requests (fix round 2): rename mode in its own tab, titled
    /// with the pencil and the file's name; Escape (a key event through the
    /// window) closes the tab.
    @Test func renameModeOpensInItsOwnTabAndEscapeClosesIt() throws {
        try withWindow { wc, src in
            let w = try #require(wc.window)
            wc.open(path: src.appendingPathComponent("Shapes.swift").path, line: 1)
            let v = wc.showRenameMode(RenameMode(oldName: "area", code: [:], files: [:]))
            #expect(wc.editorArea.tabs.count == 2 && wc.editorArea.tabTitles.last == "Shapes.swift")
            #expect({ if case .rename = wc.editorArea.tabBarView.items.last?.descriptor.content { true } else { false } }())
            #expect(wc.renameModeView === v && v.superview === wc.editorArea.tab.focusedEditor.view)
            w.makeFirstResponder(v)
            let esc = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: w.windowNumber, context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}",
                                                    isARepeat: false, keyCode: 53))
            w.sendEvent(esc)
            #expect(wc.renameModeView == nil && wc.editorArea.tabs.count == 1 && wc.editor.fileURL?.lastPathComponent == "Shapes.swift")
        }
    }

    /// OVERLAYS' requests: an SDK header's path reads SDK › Frameworks › Foundation › NSString.h.
    @Test func sdkHeadersHaveTheirOwnPath() {
        let u = URL(fileURLWithPath: "/Sdks/MacOSX.sdk/System/Library/Frameworks/Foundation.framework/Headers/NSString.h")
        #expect(WorkspaceChrome.sdkJumpPath(for: u, hideExtension: true)?.map(\.0) == ["SDK", "Frameworks", "Foundation", "NSString.h"])
    }
}
