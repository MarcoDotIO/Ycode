import Foundation
import SwiftUI
import YcodeIDECore
import YcodeIDEShell
#if os(Linux)
import OVPlatform
#endif

// YCODE_IDE_B6LINUX=<prefix>: B6-LINUX (1.0.0-beta.6) on the Linux IDE.
// Open the core's navigator sample (a project with targets Nav and NavTool;
// files main, Model, Helpers, ToolMain; a synchronized folder Shared).
//
//   bookmarks-empty   P-050: ⌘3, no bookmarks: "No Bookmarks"
//   bookmarks         two bookmarks (line and file), one marked done
//   bookmarks-menu    a bookmark row's context menu (Mark as Not Done)
//   bookmarks-more    the "…" menu: Bookmark File, Bookmark Line
//   find-results      P-053: "model": the match bold on a pale yellow ground
//   find-kind         the Kind pull-down
//   find-scope        the scope pop-up ("In Workspace")
//   find-recents      the field's recent searches
//   find-replace      Replace mode: checkboxes, one unchecked, the preview
//   find-replaced     after Replace All: "Replaced N occurrences in M files"
//   inspector         P-095: Helpers.swift's File inspector
//   inspector-member  Target Membership's "+" menu (NavTool)
//   inspector-renamed Name ▸ "Assist.swift" ▸ Return
//   edit-menu         round 2: the Edit menu after typing ("Undo Typing")
//   font-panel, color-panel  decision 17: Show Fonts and Show Colors' panels
//
// Each state writes <prefix>-<state>.png and prints a "b6linux …" line.
extension ShellDriver {
    #if os(Linux)
    static func b6LinuxWalk(_ app: ShellAppModel, prefix: String) async {
        guard let w = app.workspace else { say("b6linux: no workspace"); return }
        w.navigatorState.revealInFiles = { say("b6linux reveal \($0.lastPathComponent)") }
        func shot(_ state: String, popups: Bool = false, settle: Double = 0.5) async {
            await pause(settle)
            let path = "\(prefix)-\(state).png"
            say("b6linux \(state): " + (popups ? OpenViewsAutomation.screenshotWithPopups(to: path) : OpenViewsAutomation.screenshot(to: path)))
        }
        func frame(_ name: String) -> CGRect? {
            let all = OpenViewsAutomation.identifiedFrames()
            return all[name] ?? all[name.replacingOccurrences(of: " ", with: "_")]
        }
        func center(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }
        func clickTarget(_ name: String, button: Int = 1) async -> Bool {
            guard let f = frame(name) else { say("b6linux: no \(name)"); return false }
            await OpenViewsAutomation.click(at: center(f), button: button)
            await pause(0.3)
            return true
        }
        func popupTexts() -> [String] { OpenViewsAutomation.texts().filter(\.inPopup).map(\.text) }
        func escape() async {
            OpenViewsAutomation.press(.escape)
            await pause(0.3)
        }
        let dir = w.session.model.url.deletingLastPathComponent()
        let helpers = dir.appendingPathComponent("Nav/Helpers.swift").path
        let model = dir.appendingPathComponent("Nav/Model.swift").path

        // P-050: the Bookmark navigator at ⌘3.
        w.perform(.showBookmarkNavigator)
        await shot("bookmarks-empty")
        say("b6linux bookmarks empty: navigator=\(w.navigator) title=\(ShellNavigator.bookmarks.title) tip=\(ShellNavigator.bookmarks.toolTip)")
        w.open(model, line: 2)
        await pause(0.3)
        ShellMenuModel.perform(ShellCommand.table.first { $0.action == "bookmarkLine:" }!, app: app)
        ShellMenuModel.perform(ShellCommand.table.first { $0.action == "bookmarkFile:" }!, app: app)
        w.open(helpers, line: 1)
        await pause(0.3)
        w.addLineBookmark()
        if let b = w.bookmarks.all.first(where: { $0.file == helpers }) { w.bookmarks.setDone(b, true) }
        await shot("bookmarks")
        say("b6linux bookmarks rows: \(w.bookmarkRows.map { "\(String(repeating: " ", count: $0.level))\($0.title)\($0.trailingSymbol == nil ? "" : " ✓")" })")
        if let row = w.bookmarkRows.last, let f = frame("row \(row.title)") {
            await OpenViewsAutomation.click(at: CGPoint(x: f.minX + 60, y: f.midY), button: 3)
            await shot("bookmarks-menu", popups: true)
            say("b6linux bookmark menu: \(popupTexts())")
            await escape()
        }
        if await clickTarget("navigator add") {
            await shot("bookmarks-more", popups: true)
            say("b6linux bookmarks more: \(popupTexts())")
            await escape()
        }

        // P-053: the Find navigator.
        w.perform(.showFindNavigator)
        w.findText = "model"
        w.runFind()
        await w.waitForFind()
        await shot("find-results")
        say("b6linux find: \(w.findStatusText) rows=\(w.findRows.map(\.title))")
        if await clickTarget("find kind") {
            await shot("find-kind", popups: true)
            say("b6linux find kinds: \(popupTexts())")
            await escape()
        }
        if await clickTarget("find scope") {
            await shot("find-scope", popups: true)
            say("b6linux find scopes: \(popupTexts())")
            await escape()
        }
        if await clickTarget("find recents") {
            await shot("find-recents", popups: true)
            say("b6linux find recents: \(popupTexts())")
            await escape()
        }
        w.setFindOptions(mode: .replace)
        await w.waitForFind()
        w.findReplacement = "Shape"
        if let first = w.findRows.first?.matches.first { w.setFindInclusion(false, id: first.id) }
        await shot("find-replace")
        say("b6linux replace: plan=\(w.findPlan?.includedCount ?? -1) of \(w.find.matchCount)")
        w.replaceAllFindMatches()
        await w.waitForFind()
        await shot("find-replaced")
        say("b6linux replaced: \(w.findStatusText)")
        w.undoFindReplace()
        await w.waitForFind()
        w.setFindOptions(mode: .find)

        // P-095: the File inspector.
        w.isInspectorShown = true
        w.showInspector(.file)
        w.open(helpers)
        await shot("inspector", settle: 0.8)
        say("b6linux inspector: \(w.fileInspector.map(\.title)) members=\(w.inspectedMemberships.map { "\($0.name)=\($0.isMember)" })")
        if await clickTarget("membership add") {
            await shot("inspector-member", popups: true)
            say("b6linux membership add: \(popupTexts())")
            await escape()
        }
        if let f = frame("inspector name") {
            await OpenViewsAutomation.click(at: center(f))
            await pause(0.2)
            OpenViewsAutomation.press(.character("a"), modifiers: [.control])
            OpenViewsAutomation.type("Assist.swift")
            OpenViewsAutomation.press(.return)
            await pause(0.6)
        }
        await shot("inspector-renamed", settle: 0.8)
        say("b6linux renamed: \(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Nav/Assist.swift").path)) document=\(w.document?.name ?? "-")")

        // Round 2: Undo names the edit after typing; the font and colour
        // panels (owner decision 17).
        w.open(model)
        w.focusEditor()
        await pause(0.4)
        if let ed = frame("source editor") ?? frame("editor") {
            await OpenViewsAutomation.click(at: CGPoint(x: ed.minX + 200, y: ed.minY + 40))
        }
        OpenViewsAutomation.type("x")
        await pause(0.3)
        OpenViewsAutomation.setMenuBarRevealed(true)
        await pause(0.4)
        if let t = OpenViewsAutomation.texts().filter({ $0.text == "Edit" && !$0.inPopup }).min(by: { $0.frame.minY < $1.frame.minY }) {
            await OpenViewsAutomation.click(at: center(t.frame))
            await shot("edit-menu", popups: true)
            say("b6linux edit menu: \(popupTexts().prefix(6))")
            await escape()
        }
        OpenViewsAutomation.setMenuBarRevealed(false)
        for (id, name) in [(FontPanelWindow.id, "font-panel"), (ColorPanelWindow.id, "color-panel")] {
            app.openWindow(id)
            await pause(1.0)
            if let i = OpenViewsAutomation.windowIndex(sceneID: id) {
                say("b6linux \(name): " + OpenViewsAutomation.screenshot(i, to: "\(prefix)-\(name).png"))
            } else {
                say("b6linux \(name): no window")
            }
        }

        // P-213: the menu bar with a Swift file focused.
        w.focusEditor()
        let rows = ShellMenuModel.rows(app)
        let enabled = rows.filter { !$0.isSubmenu && $0.isEnabled }.count
        say("b6linux menus: \(rows.count) rows, \(enabled) enabled")
    }
    #endif
}
