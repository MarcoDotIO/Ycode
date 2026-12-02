import Foundation
import Testing
import YcodeEditorKit
import YcodeIDECore
@testable import YcodeIDEShell

/// B6-TABS on the Linux IDE's model (headless, on macOS and Linux): editor
/// tabs and the Start Page (P-063, P-032), the jump bar's menus (P-074,
/// P-075, P-076), the edited title (P-069) and a scheme's remembered
/// destination (P-034, L-020).
@MainActor
@Suite(.serialized) struct B6TabsShellTests {
    func app(_ pkg: TempPackage) throws -> (ShellAppModel, WorkspaceShellModel) {
        let app = ShellAppModel(recentProjects: RecentProjects(defaults: UserDefaults(suiteName: "b6-tabs-\(UUID().uuidString)")!),
                                engine: { ScriptedEngine(lines: [], issues: []) })
        #expect(app.open(path: pkg.url.path))
        let m = try #require(app.workspace)
        m.recovery = EditorRecovery(directory: pkg.url.path + "/.recovery-test")
        return (app, m)
    }

    // MARK: P-063, P-032

    @Test func newTabShowsTheStartPageAndTabsSwitchAndClose() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let (app, m) = try app(pkg)
        let greeting = pkg.path("Sources/DemoCore/Greeting.swift"), main = pkg.path("Sources/Demo/main.swift")
        #expect(!m.editorTabs.isBarVisible && m.editorTabDescriptors.map(\.title) == ["New Tab"])
        m.open(greeting)
        #expect(m.editorTabDescriptors.map(\.title) == ["Greeting.swift"])
        // ⌘T: a second tab after the first, on the Start Page; the bar shows.
        #expect(app.menuActionState("newTab:")?.enabled == true)
        #expect(app.performMenuAction("newTab:"))
        #expect(m.editorTabs.tabs.count == 2 && m.editorTabs.selected == 1 && m.editorTabs.isBarVisible)
        #expect(m.editorTabDescriptors.map(\.title) == ["Greeting.swift", "Start Page"] && m.showsStartPage && m.document == nil)
        #expect(m.editorTabs.startPage.focusCount > 0)
        // The Start Page's field opens what it finds.
        await m.editorTabs.startPage.indexIdle()
        m.editorTabs.startPage.query = "main"
        #expect(m.editorTabs.startPage.results.first?.path == main)
        m.openStartPageResult(0)
        #expect(m.document?.path == main && m.editorTabDescriptors.map(\.title) == ["Greeting.swift", "main.swift"] && !m.showsStartPage)
        // ⌘{ / ⌘}: the other tab, wrapping; its file comes back.
        #expect(app.performMenuAction("showNextTab:"))
        #expect(m.editorTabs.selected == 0 && m.document?.path == greeting)
        #expect(app.performMenuAction("showPreviousTab:"))
        #expect(m.editorTabs.selected == 1 && m.document?.path == main)
        // ⌘W closes the tab while two are open, then the file.
        #expect(app.performMenuAction("closeTab:"))
        #expect(m.editorTabs.tabs.count == 1 && m.document?.path == greeting && m.editorTabs.closing?.index == 1)
        #expect(app.performMenuAction("closeTab:") && m.document == nil && app.workspace != nil)
    }

    @Test func pinnedTabOpensNavigatorFilesInANewTab() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let (app, m) = try app(pkg)
        let greeting = pkg.path("Sources/DemoCore/Greeting.swift"), main = pkg.path("Sources/Demo/main.swift")
        m.openFromNavigator(greeting)
        m.openFromNavigator(main)
        #expect(m.editorTabs.tabs.count == 1 && m.document?.path == main)   // replaces the unpinned tab
        #expect(app.performMenuAction("togglePinEditorTab:") && m.editorTabs.selectedTab.isPinned)
        #expect(app.menuActionState("togglePinEditorTab:")?.checked == true)
        m.openFromNavigator(greeting)
        #expect(m.editorTabs.tabs.count == 2 && m.editorTabs.selected == 1 && m.document?.path == greeting)
        #expect(m.editorTabDescriptors.map(\.isPinned) == [true, false])
        // The unpinned tab takes the next file, as on macOS (`EditorTabPolicy`).
        m.openFromNavigator(main)
        #expect(m.editorTabs.tabs.count == 2 && m.editorTabs.selected == 1 && m.document?.path == main)
        // The tab's × closes it; the bar's toggle.
        #expect(m.closeEditorTab(1) && m.editorTabs.tabs.count == 1)
        #expect(!m.editorTabs.isBarVisible)
        #expect(app.performMenuAction("toggleEditorTabBar:") && m.editorTabs.isBarVisible)
        #expect(EditorTabHoverControls.shows(selected: true, hovered: false))
        let tip = try #require(m.editorTabToolTip(m.editorTabDescriptors[0]))
        #expect(tip.name == "main.swift" && tip.groups.first == "Demo")
    }

    // MARK: P-074, P-075, P-076

    @Test func jumpBarMenus() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let (_, m) = try app(pkg)
        let greeting = pkg.path("Sources/DemoCore/Greeting.swift")
        try "// MARK: - Model\npublic struct Greeting {\n    public var name: String\n    func greet(_ who: String, loudly: Bool) {}\n}\n"
            .write(toFile: greeting, atomically: true, encoding: .utf8)
        m.open(greeting, line: 4)
        m.updateCaretSymbol()
        #expect(m.caretSymbolTitle == "greet(_:loudly:)" && m.caretSymbolTile?.letter == "M")
        let rows = m.symbolMenuItems
        #expect(rows.map(\.title) == ["Model", "Greeting", "name", "greet(_:loudly:)"] && rows[0].isBold)
        #expect(rows[3].isChecked && rows[2].tile?.letter == "P")
        // The path's segments: the package's contents, then siblings with the current checked.
        let path = m.jumpPath(for: greeting).map(\.title)
        #expect(path.last?.hasPrefix("Greeting") == true)
        let fileMenu = m.jumpBarSegmentMenu(path.count - 1, path: greeting)
        #expect(fileMenu.contains { $0.title == "Greeting.swift" && $0.isChecked })
        #expect(!m.jumpBarSegmentMenu(0, path: greeting).isEmpty)
        // Related Items: recent files, then the other rows.
        m.open(pkg.path("README.md"))
        let related = m.relatedItems
        #expect(related.map(\.title) == ["Recent Files", "Locally Modified Files", "", "Counterparts", "", "Preprocess", "Assembly", "", "Documentation Preview", "Disassembly", "", "Generated Interface"])
        #expect(related[0].children.prefix(2).map(\.title) == ["README.md", "Greeting.swift"])
        m.performJumpBarAction(.open(path: greeting, line: nil))
        #expect(m.document?.path == greeting)
        m.performJumpBarAction(.clearRecentFiles)
        #expect(m.relatedItems[0].children.first == .noItems)
    }

    // MARK: ⌃1–⌃6 and the window frame (fix round 1)

    @Test func keyboardJumpBarMenusAndTheWindowFrame() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let (app, m) = try app(pkg)
        m.open(pkg.path("Sources/DemoCore/Greeting.swift"))
        for (action, kind) in [("showRelatedItemsMenu:", ShellJumpBarMenuRequests.Kind.relatedItems), ("showTopLevelItemsMenu:", .topLevelItems),
                               ("showGroupFilesMenu:", .groupFiles), ("showDocumentItemsMenu:", .documentItems)] {
            #expect(app.menuActionState(action)?.enabled == true, "\(action)")
            let before = m.jumpBarMenuRequests.last?.serial ?? 0
            #expect(app.performMenuAction(action))
            #expect(m.jumpBarMenuRequests.last?.kind == kind && m.jumpBarMenuRequests.last?.serial == before + 1)
        }
        // A saved frame waits for the window (P-034).
        var state = WorkspaceUserState()
        state.windowFrame = WorkspaceUserState.WindowFrame(x: 40, y: 60, width: 1200, height: 800)
        m.restoreWindowLayout(from: state)
        #expect(m.restore.pendingWindowFrame == state.windowFrame)
    }

    // MARK: Fix round 2

    /// P-069: "M" as soon as a file in a repository is edited, before it is written.
    @Test func editedFileGetsItsLetterBeforeItIsWritten() async throws {
        let g = try GitPackage()
        defer { g.remove() }
        let m = try WorkspaceShellModel(url: g.url, engine: ScriptedEngine(lines: [], issues: []))
        m.recovery = EditorRecovery(directory: g.url.path + "/.recovery-test")
        await m.sourceControl.idle()
        let readme = g.url.appendingPathComponent("README.md").path
        m.open(readme)
        #expect(m.navigatorBadges[readme] == nil)
        m.editor?.buffer.setCaret(0)
        m.editor?.buffer.insertText("x")
        #expect(m.navigatorBadges[readme] == "M")
        // ⌃6's rows narrow with the filter (§7).
        let rows = JumpBarSegmentMenus.filtered(m.symbolMenuItems, query: "zzz")
        #expect(rows == [.noItems])
    }

    /// Fix round 3: ⌃6 (the command's request) and a filter: the narrowed
    /// rows name their parent type and keep their tiles, as the popover
    /// lists them (`DocumentItemsList`).
    @Test func filteredDocumentItemsNameTheirParent() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let (_, m) = try app(pkg)
        let file = pkg.path("Sources/DemoCore/Greeting.swift")
        try "// MARK: - Words\nstruct Greeting {\n    func lookup(_ k: Int) {}\n}\n// TODO: lookup cache\nstruct Store {\n    func lookup(_ k: Int) {}\n}\n"
            .write(toFile: file, atomically: true, encoding: .utf8)
        m.open(file)
        m.updateCaretSymbol()   // what the caret's debounce runs in the app
        let kind = try #require(ShellJumpBarMenuRequests.kind("showDocumentItemsMenu:"))
        m.jumpBarMenuRequests.open(kind)
        let all = m.symbolMenuItems
        #expect(all.first?.isBold == true && all.first?.glyphName == SourceMark.flagGlyph)
        #expect(all.contains { $0.glyphName == SourceMark.todoGlyph })
        m.jumpBarMenuRequests.documentItemsQuery = "look"
        let rows = JumpBarSegmentMenus.filtered(m.symbolMenuItems, query: m.jumpBarMenuRequests.documentItemsQuery)
        #expect(rows.map(\.title) == ["Greeting \u{203A} lookup(_:)", "TODO: lookup cache", "Store \u{203A} lookup(_:)"])
        #expect(rows[0].tile?.letter == "M" && rows[1].glyphName == SourceMark.todoGlyph)
    }

    /// Rename mode's own tab (spec §5): opened after the current one with the
    /// file's name and the pencil; Cancel closes it.
    @Test func renameModeHasItsOwnTab() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let (_, m) = try app(pkg)
        let main = pkg.path("Sources/Demo/main.swift")
        m.open(main)
        m.languageFeatures.renameMode = RenameMode(oldName: "x", code: [:], files: [:])
        m.openRenameEditorTab()
        #expect(m.editorTabs.tabs.count == 2 && m.editorTabDescriptors.last?.content == .rename("main.swift") && m.document?.path == main)
        m.cancelRenameMode()
        #expect(m.editorTabs.tabs.count == 1 && m.languageFeatures.renameMode == nil && m.document?.path == main)
    }

    // MARK: P-069

    @Test func editedTitleAndNoEditedMarks() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let (_, m) = try app(pkg)
        let readme = pkg.path("README.md")
        m.open(readme)
        #expect(m.windowTitle == "Demo \u{2014} README.md")
        m.editor?.buffer.setCaret(0)
        m.editor?.buffer.insertText("x")
        #expect(m.windowTitle == "Demo \u{2014} README.md \u{2014} Edited")
        #expect(m.saveCurrent() && m.windowTitle == "Demo \u{2014} README.md")
    }
}
