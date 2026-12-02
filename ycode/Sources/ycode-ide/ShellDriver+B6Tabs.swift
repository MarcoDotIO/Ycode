import Foundation
import SwiftUI
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell
#if os(Linux)
import OVPlatform
#endif

// YCODE_IDE_B6TABS=<prefix>: the B6-TABS items (1.0.0-beta.6,
// `docs/beta6/b6-tabs.md`) on the Linux IDE. Open a workspace with a Swift
// file that declares a type with methods.
//
//   jumpbar          P-075: the symbol with its argument labels and tile
//   symbol-menu      P-074: the symbol segment's menu (outline, MARKs, tiles)
//   file-menu        P-074: the file segment's menu (siblings, current checked)
//   related-items    P-076: the Related Items menu
//   ctrl6-menu, ctrl1-menu  ⌃6 and ⌃1 open the focused bar's menus
//   start-page       P-032: ⌘T, the tab bar and the focused Start Page
//   start-search     P-032: typing in the Start Page's field
//   tabs             P-063: two capsule tabs, the second selected
//   tabs-light       P-063: the same in light
//   tab-hover        P-063: the first tab hovered (× and pin)
//   tab-pinned       P-063: the selected tab pinned
//   tab-closing      P-063: ⌘W, the closed tab half way through its collapse
//   split            L-147: two panes, the divider dragged 120 pt left
//   edited           P-069: an unsaved edit (`b6tabs title …` prints the title)
//
// Each state writes <prefix>-<state>.png.
extension ShellDriver {
    #if os(Linux)
    static func b6TabsWalk(_ app: ShellAppModel, prefix: String) async {
        guard let w = app.workspace else { say("b6tabs: no workspace"); return }
        func shot(_ state: String, settle: Double = 0.8, popups: Bool = false) async {
            await pause(settle)
            let path = "\(prefix)-\(state).png"
            say("b6tabs \(state): " + (popups ? OpenViewsAutomation.screenshotWithPopups(0, to: path) : OpenViewsAutomation.screenshot(0, to: path)))
        }
        let files = w.root.allFiles.compactMap(\.path).filter { $0.hasSuffix(".swift") && !$0.hasSuffix("Package.swift") }
        let withMethods = files.first { (try? String(contentsOfFile: $0, encoding: .utf8)).map { $0.contains("func ") && ($0.contains("struct ") || $0.contains("class ")) } ?? false }
        guard let path = withMethods ?? files.first else { say("b6tabs: no Swift file"); return }
        if let ids = w.root.idPath(to: path) { for id in ids.dropLast() { w.setExpanded(id, true) } }
        // The caret in the first method's body.
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        let lines = text.components(separatedBy: "\n")
        let methodLine = (lines.firstIndex { $0.contains("func ") && $0.hasPrefix(" ") } ?? 0) + 2
        w.open(path, line: methodLine)
        w.updateCaretSymbol()
        await pause(0.6)
        say("b6tabs symbol \(w.caretSymbolTitle) tile=\(w.caretSymbolTile?.letter ?? "-") frame=\(frame("jump bar symbol").map { "\($0)" } ?? "-")")
        await shot("jumpbar")

        // P-074: the symbol segment's menu and the file segment's.
        if frame("jump bar symbol") != nil {
            await click("jump bar symbol")
            await shot("symbol-menu", popups: true)
            say("b6tabs symbol-menu rows=\(w.symbolMenuItems.map(\.title))")
            OpenViewsAutomation.press(.escape)
        }
        let n = w.jumpPath(for: path).count
        if frame("jump path title \(n - 1)") != nil {
            await click("jump path title \(n - 1)")
            await shot("file-menu", popups: true)
            say("b6tabs file-menu rows=\(w.jumpBarSegmentMenu(n - 1, path: path).map { ($0.isChecked ? "✓" : "") + $0.title })")
            OpenViewsAutomation.press(.escape)
        }
        // P-076: Related Items.
        if frame("related items") != nil {
            await click("related items")
            await shot("related-items", popups: true)
            say("b6tabs related rows=\(w.relatedItems.map(\.title))")
            OpenViewsAutomation.press(.escape)
        }

        // ⌃6 and ⌃1 from the keyboard: the focused bar opens the menu (MenuTrigger).
        for (action, name) in [("showDocumentItemsMenu:", "ctrl6"), ("showRelatedItemsMenu:", "ctrl1")] {
            _ = app.performMenuAction(action)
            await pause(0.6)
            say("b6tabs \(name): popups=\(OpenViewsAutomation.popupFrames().count) filter field=\(frame("jump bar filter field").map { "\($0)" } ?? "-")")
            await shot("\(name)-menu", settle: 0.1, popups: true)
            if name == "ctrl6" {
                // The filter field has the keyboard: typing narrows the rows (§7).
                // The walk's typing reaches only the main window, so it sets
                // the field's text as typing in the popover does.
                w.jumpBarMenuRequests.documentItemsQuery = "look"
                await pause(0.4)
                say("b6tabs ctrl6 filtered rows=\(JumpBarSegmentMenus.filtered(w.symbolMenuItems, query: "look").map(\.title))")
                await shot("ctrl6-filtered", settle: 0.1, popups: true)
            }
            OpenViewsAutomation.press(.escape)
            await pause(0.3)
        }

        // Fix round 1, bug 1: a click in the text below a segment places the
        // caret and opens no menu (OpenViews hit-tests each menu's own frame).
        if let title = frame("jump path title \(n - 1)") {
            let before = w.editor?.buffer.caretLine ?? -1
            await OpenViewsAutomation.click(at: CGPoint(x: title.midX, y: title.maxY + 150))
            await pause(0.4)
            say("b6tabs bug1 click below segment: popups=\(OpenViewsAutomation.popupFrames().count) caret line \(before + 1) → \((w.editor?.buffer.caretLine ?? -1) + 1)")
            OpenViewsAutomation.press(.escape)
        } else {
            say("b6tabs bug1: no target jump path title \(n - 1)")
        }

        // P-032: ⌘T adds a "Start Page" tab; the tab bar shows, the field focused.
        _ = app.performMenuAction("newTab:")
        await pause(0.6)
        say("b6tabs tabs \(w.editorTabDescriptors.map(\.title)) selected=\(w.editorTabs.selected) startPage=\(w.showsStartPage) bar=\(frame("editor tab bar").map { "\($0)" } ?? "-") field=\(frame("start page field").map { "\($0)" } ?? "-") textInput=\(OpenViewsAutomation.textInput().active)")
        await shot("start-page")
        await w.editorTabs.startPage.indexIdle()
        OpenViewsAutomation.type("More")
        await pause(0.4)
        if w.editorTabs.startPage.query.isEmpty { w.editorTabs.startPage.query = "More" }
        say("b6tabs start-search query=\(w.editorTabs.startPage.query) results=\(w.editorTabs.startPage.results.map(\.title))")
        await shot("start-search")
        w.openStartPageResult(0)
        await pause(0.5)

        // P-063: two tabs, hover, pin, then ⌘W's collapse.
        say("b6tabs two \(w.editorTabDescriptors.map(\.title)) bar=\(frame("editor tab bar").map { "\($0)" } ?? "-")")
        await shot("tabs")
        // The same in light (the light fills are Ycode's: OPEN).
        let appearance = Preferences.shared.appearance
        Preferences.shared.appearance = .light
        await shot("tabs-light", settle: 1.0)
        Preferences.shared.appearance = appearance
        await pause(0.6)
        if let bar = frame("editor tab bar") {
            let f = EditorTabStrip.tabFrame(0, count: w.editorTabs.tabs.count, in: bar)
            OpenViewsAutomation.move(to: CGPoint(x: f.midX, y: f.midY))
        }
        await shot("tab-hover", settle: 0.5)
        if let f = frame("editor") { OpenViewsAutomation.move(to: CGPoint(x: f.midX, y: f.maxY - 60)) }
        _ = app.performMenuAction("togglePinEditorTab:")
        await shot("tab-pinned", settle: 0.5)
        _ = app.performMenuAction("togglePinEditorTab:")
        // A third tab, so the bar stays while the closed one collapses.
        _ = app.performMenuAction("newTab:")   // a second Start Page tab
        await pause(0.5)
        await shot("tabs-three", settle: 0.3)
        _ = app.performMenuAction("closeTab:")
        // The neighbours widen as the closed tab collapses (the toolkit's
        // 250-ms ease-out).
        await pause(0.12)
        await shot("tab-closing", settle: 0)
        say("b6tabs closing \(w.editorTabs.closing.map { "\($0.index) \($0.title)" } ?? "-") tabs=\(w.editorTabs.tabs.count)")
        await pause(0.3)

        // L-147: two panes in OpenViews' split view; the divider drags.
        w.perform(.splitEditor)
        await pause(0.6)
        if let a = frame("editor pane \(w.panes.panes[0].id)") {
            say("b6tabs split before: pane 0 width \(a.width)")
            OpenViewsAutomation.pointer(.down, at: CGPoint(x: a.maxX, y: a.midY + 100))
            OpenViewsAutomation.pointer(.moved, at: CGPoint(x: a.maxX - 120, y: a.midY + 100))
            OpenViewsAutomation.pointer(.up, at: CGPoint(x: a.maxX - 120, y: a.midY + 100))
            await pause(0.5)
            say("b6tabs split after drag: pane 0 width \(frame("editor pane \(w.panes.panes[0].id)").map { "\($0.width)" } ?? "-")")
        }
        await shot("split")
        // P-066 (fix round 2): Close "<file>" in a split: the emptied pane shows the Start Page.
        w.perform(.closeDocument)
        await pause(0.6)
        say("b6tabs emptied pane: panes=\(w.panes.panes.count) start page=\(frame("start page field").map { "\($0)" } ?? "-")")
        await shot("emptied-pane")
        while w.panes.isSplit, let last = w.panes.panes.last { w.closePane(last.id) }
        await pause(0.4)

        // P-069: an unsaved edit.
        w.open(path, line: methodLine)
        if let e = w.editor {
            e.buffer.setCaret(0)
            e.buffer.insertText("// edited\n")
        }
        await pause(0.3)
        say("b6tabs title \(w.windowTitle)")
        await shot("edited")
        w.closeCurrentDocument(discard: true)
        say("b6tabs title after discard \(w.windowTitle)")
    }
    #endif
}
