import Foundation
import Testing
@testable import YcodeIDECore
@testable import YcodeIDEShell

/// B6-LINUX (1.0.0-beta.6) on the Linux IDE's model: the Bookmark navigator
/// at ⌘3 (P-050, owner decision 13), the Find navigator (P-053), the File
/// inspector (P-095) and the menu commands (P-213).
@MainActor
@Suite(.serialized) struct B6LinuxShellTests {
    /// The menu item with an action, through the menu model (as a click).
    static func menuItem(_ action: String, _ app: ShellAppModel) -> MenuCommand? {
        ShellCommand.table.first { $0.action == action && !$0.isAlternate }
    }

    static func app(_ pkg: TempPackage) throws -> ShellAppModel {
        let app = ShellAppModel(recentProjects: RecentProjects(defaults: UserDefaults(suiteName: "b6-linux-\(UUID().uuidString)")!),
                                engine: { ScriptedEngine(lines: [], issues: []) })
        #expect(app.open(path: pkg.url.path))
        return app
    }

    // MARK: P-050

    @Test func commandThreeIsTheBookmarkNavigator() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        #expect(ShellNavigator.allCases.map(\.title) == CommandTable.navigators)
        #expect(ShellCommand.showBookmarkNavigator.shortcut?.text == "⌘3")
        m.perform(.showBookmarkNavigator)
        #expect(m.navigator == .bookmarks && m.isNavigatorShown)
        // No bookmarks: the macOS navigator's empty state.
        #expect(m.bookmarkRows.isEmpty && ShellBookmarksModel.emptyState == ["No Bookmarks", "Click the '…' button to add bookmarks"])
        #expect(ShellNavigator.bookmarks.toolTip == "Show the Bookmark navigator" && ShellNavigator.bookmarks.symbolName == "bookmark")
    }

    @Test func bookmarksFromTheMenusWithMarkAsDone() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let app = try Self.app(pkg)
        let m = try #require(app.workspace)
        let file = pkg.path("Sources/DemoCore/Greeting.swift")
        // Without a file the add items are disabled, the jumps too.
        for a in ["bookmarkLine:", "bookmarkFile:", "jumpToNextBookmark:"] {
            #expect(ShellMenuModel.isEnabled(try #require(Self.menuItem(a, app)), app: app) == false)
        }
        m.open(file)
        let b = try #require(m.editor?.buffer)
        b.setCaret(b.document.lineStart(1) + 3)   // line 2: "\tpublic var name: String"
        let line = try #require(Self.menuItem("bookmarkLine:", app))
        #expect(ShellMenuModel.isEnabled(line, app: app))
        ShellMenuModel.perform(line, app: app)
        ShellMenuModel.perform(try #require(Self.menuItem("bookmarkFile:", app)), app: app)
        #expect(m.bookmarks.all.count == 2)
        // The rows the macOS navigator draws: the file, then each bookmark.
        let rows = m.bookmarkRows
        // The file bookmark first (the store's order: by file, then line).
        #expect(rows.map(\.title) == ["Greeting.swift", "Greeting.swift", "public var name: String — line 2"])
        #expect(rows[0].level == 0 && rows[0].isExpandable && rows[2].level == 1 && rows[2].symbol == "bookmark.fill")
        let lineRow = rows[2]
        // Saved where the macOS IDE reads them (packages: under .swiftpm/xcode).
        let saved = pkg.url.appendingPathComponent(".swiftpm/xcode/xcuserdata/\(NSUserName()).xcuserdatad/ycode-bookmarks.json")
        #expect(FileManager.default.fileExists(atPath: saved.path))
        // Mark as Done: a check at the row's end; Incomplete Items hides it.
        let mark = try #require(m.bookmarks.bookmark(lineRow.id))
        #expect(ShellBookmarksModel.doneTitle(mark) == "Mark as Done")
        m.bookmarks.setDone(mark, true)
        #expect(m.bookmarkRows[2].trailingSymbol == "checkmark.circle.fill")
        #expect(ShellBookmarksModel.doneTitle(try #require(m.bookmarks.bookmark(lineRow.id))) == "Mark as Not Done")
        m.setFilterToggle(0, on: true, navigator: ShellNavigator.bookmarks.selectorIndex)
        #expect(m.bookmarkRows.map(\.title) == ["Greeting.swift", "Greeting.swift"])
        m.setFilterToggle(0, on: false, navigator: ShellNavigator.bookmarks.selectorIndex)
        // Jump to Next Bookmark goes to the line; a row opens its line.
        b.setCaret(0)
        ShellMenuModel.perform(try #require(Self.menuItem("jumpToNextBookmark:", app)), app: app)
        #expect(m.editor?.buffer.caretLine == 1)
        m.open(pkg.path("Sources/Demo/main.swift"))
        m.openBookmarkRow(lineRow.id)
        #expect(m.document?.path == file && m.editor?.buffer.caretLine == 1)
        // A second workspace on the same folder reads them back.
        let again = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        #expect(again.bookmarks.all.count == 2 && again.bookmarks.all.contains { $0.done == true })
        app.closeWorkspace()
    }

    // MARK: P-053

    @Test func findNavigatorKindsMatchesScopesAndRecents() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.showFindInWorkspace()
        // The header's defaults: Find › Text › Containing, case off.
        #expect(m.find.mode == .find && m.findPlaceholder == "Text" && m.findMatchTitles == ["Containing", "Matching Word", "Starting With", "Ending With"])
        m.findText = "name"
        m.runFind()
        await m.waitForFind()
        let all = m.find.matchCount
        #expect(all > 1 && m.findStatusText == "\(all) results in \(m.findRows.count) file\(m.findRows.count == 1 ? "" : "s")")
        // Matching Word: "nam" is no word; Starting With: every "name".
        m.findText = "nam"
        m.setFindOptions(match: FindQuery.Match.matchingWord.rawValue)
        await m.waitForFind()
        #expect(m.findStatusText == "No results")
        m.setFindOptions(match: FindQuery.Match.startingWith.rawValue)
        await m.waitForFind()
        #expect(m.find.matchCount == all)
        // Case: "Name" with case on finds nothing.
        m.findText = "Name"
        m.setFindOptions(match: 0, caseSensitive: true)
        await m.waitForFind()
        #expect(m.find.matchCount == 0 && !m.findIgnoreCase)
        m.setFindOptions(caseSensitive: false)
        await m.waitForFind()
        #expect(m.find.matchCount == all)
        // Regular Expression: the placeholder follows the kind.
        m.findText = "Gr[e]+t"
        m.setFindOptions(kind: .regularExpression)
        await m.waitForFind()
        #expect(m.findPlaceholder == "Regular Expression" && m.find.matchCount > 0)
        // Symbols lists Definitions and References; Asset References is not offered.
        m.setFindOptions(kind: .symbols)
        #expect(m.findMatchTitles == ["Definitions", "References"])
        m.setFindOptions(kind: .assetReferences)
        #expect(m.find.query.kind == .symbols)
        await m.waitForFind()
        #expect(m.findStatusText == "No language server")
        m.setFindOptions(kind: .text)
        // Recents: newest first.
        #expect(Array(m.findRecents.prefix(2)) == ["Gr[e]+t", "Name"])
        // Scopes: the menu as macOS builds it; Open Files searches the open file only.
        m.open(pkg.path("Sources/Demo/main.swift"))
        let titles = m.findScopeMenu.compactMap { e -> String? in if case .item(let t, _, _) = e { return t }; return nil }
        #expect(titles.first == "Workspace" && titles.contains("Current Find Results") && titles.contains("Open Files") && titles.last == "Custom Scopes…")
        #expect(m.findScopeMenu.contains(.heading("Containing Groups")))
        m.findText = "Greeting"
        m.runFind()
        await m.waitForFind()
        #expect(m.findRows.count >= 2)
        m.setFindScope(.openFiles)
        await m.waitForFind()
        #expect(m.findScopeTitle == "In Open Files" && m.findRows.map(\.name) == ["main.swift"])
        m.setFindScope(.workspace)
        await m.waitForFind()
        // Find Next in Workspace steps through the matches, opening each.
        let first = try #require(m.stepFindResult(forward: true))
        #expect(m.document?.path == first.path && m.findSelection != nil)
    }

    @Test func findNavigatorReplaceWithCheckboxesAndUndo() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.findText = "Greeting"
        m.setFindOptions(mode: .replace)
        await m.waitForFind()
        let plan = try #require(m.findPlan)
        #expect(plan.includedCount == m.find.matchCount && m.canReplaceAllFindMatches)
        m.findReplacement = "Welcome"
        // A file row's checkbox: all, mixed after one match is unchecked.
        let file = try #require(m.findRows.first)
        #expect(m.findInclusion(file.id) == .some(true))
        let firstMatch = try #require(file.matches.first)
        m.setFindInclusion(false, id: firstMatch.id)
        if file.matches.count > 1 { #expect(m.findInclusion(file.id) == .some(nil)) }
        #expect(m.findInclusion(firstMatch.id) == .some(false))
        #expect(m.findReplacementPreview(file: 0, match: 1 < file.matches.count ? 1 : 0) == "Welcome")
        let before = m.find.matchCount
        let t = try #require(m.replaceAllFindMatches())
        #expect(t.replacedCount == before - 1 && m.findStatusText.hasPrefix("Replaced \(before - 1) occurrence"))
        await m.waitForFind()
        // Undo puts every file back.
        m.undoFindReplace()
        await m.waitForFind()
        #expect(m.find.matchCount == before)
    }

    // MARK: P-095

    @Test func fileInspectorRenamesRevealsStepsAndEditsMembership() throws {
        let s = try ShellNavigatorSample()
        defer { s.remove() }
        let m = s.model
        let model = s.path("Nav/Helpers.swift")
        m.open(model)
        // Target Membership: every target listed in the data; "+" offers the others.
        let members = m.inspectedMemberships
        #expect(members.map(\.name).sorted() == ["Nav", "NavTool"])
        let other = try #require(members.first { !$0.isMember })
        #expect(m.addMembershipMenu.map(\.title) == [other.name])
        m.addInspectedMembership(other.targetID)
        #expect(m.inspectedMemberships.allSatisfy(\.isMember) && m.addMembershipMenu.map(\.title) == ["No Other Targets"])
        #expect(s.written.components(separatedBy: "Helpers.swift in Sources */ = {").count == 3)
        // "−" removes the selected target again.
        m.toggleMembershipSelection(other.targetID)
        #expect(m.canRemoveSelectedMemberships)
        m.removeSelectedMemberships()
        #expect(m.inspectedMemberships.first { $0.targetID == other.targetID }?.isMember == false)
        // Widths step within 1–16 and Indent Using sets the preference.
        let tab = Preferences.shared.tabWidth, tabs = Preferences.shared.indentWithTabs
        defer { Preferences.shared.tabWidth = tab; Preferences.shared.indentWithTabs = tabs }
        m.setInspectorWidth("Tab", 99)
        #expect(Preferences.shared.tabWidth == 16)
        m.chooseInspectorPopUp("Indent Using", title: "Spaces", index: 1)
        #expect(Preferences.shared.indentWithTabs)
        m.chooseInspectorPopUp("Line Endings", title: WorkspaceChrome.lineEndingItems[0], index: 1)
        #expect(m.inspectorPopUpTitle("Line Endings", title: WorkspaceChrome.lineEndingItems[0]) == WorkspaceChrome.lineEndingItems[1])
        // Full Path's arrow: the file manager.
        var revealed: URL?
        m.navigatorState.revealInFiles = { revealed = $0 }
        m.revealInspectedFile()
        #expect(revealed?.path == model)
        // Name ▸ Return renames the file and the inspector follows it.
        #expect(m.renameInspectedFile(to: "Assist.swift"))
        #expect(s.exists("Nav/Assist.swift") && !s.exists("Nav/Helpers.swift"))
        #expect(m.fileInspector.first?.rows.first?.value == .field("Assist.swift"))
    }

    // MARK: P-213

    /// P-213: the commands this beta adds to the Linux menu bar, with a
    /// Swift file focused, perform as the macOS IDE's.
    @Test func menuCommandsWithASwiftFileFocused() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let app = try Self.app(pkg)
        let m = try #require(app.workspace)
        var clipboard = "let pasted = 1\n"
        MenuCoverage.readClipboard = { clipboard }
        defer { MenuCoverage.readClipboard = nil }
        let file = pkg.path("Sources/DemoCore/Greeting.swift")
        m.open(file)
        let b = try #require(m.editor?.buffer)
        func item(_ a: String, tag: Int = 0) throws -> MenuCommand {
            try #require(ShellCommand.table.first { $0.action == a && $0.tag == tag && !$0.isAlternate } ?? ShellCommand.table.first { $0.action == a && $0.tag == tag })
        }
        func run(_ a: String, tag: Int = 0) throws {
            let c = try item(a, tag: tag)
            #expect(ShellMenuModel.isEnabled(c, app: app), "\(a) disabled")
            ShellMenuModel.perform(c, app: app)
        }
        // Edit ▸ Copy File and Line, Copy Symbol Name.
        b.setCaret(b.document.lineStart(1) + 16)   // "name" in "\tpublic var name: String"
        try run("copyFileAndLine:")
        #expect(ShellPasteboard.lastCopied == "Greeting.swift:2")
        try run("copySymbolName:")
        #expect(ShellPasteboard.lastCopied == "name")
        // Edit ▸ Duplicate: the caret's line again under it.
        let lines = b.lineCount
        try run("duplicateSelection:")
        #expect(b.lineCount == lines + 1 && b.document.lineText(2) == b.document.lineText(1))
        // Transformations: the word at the caret.
        b.setCaret(b.document.lineStart(0) + 1)   // "public"
        try run("uppercaseWord:")
        #expect(b.document.lineText(0).hasPrefix("PUBLIC"))
        // Re-Indent: the line's indentation follows the code.
        b.setCaret(b.document.lineStart(1))
        try run("reindent:")
        #expect(b.document.lineText(1).hasPrefix("    public var name"))
        // Paste ▸ Paste from the clipboard.
        b.setCaret(0)
        try run("paste:")
        #expect(b.text.hasPrefix("let pasted = 1\n"))
        // Font Size steps the shared setting.
        let size = Preferences.shared.sourceFontSize
        defer { Preferences.shared.sourceFontSize = size }
        Preferences.shared.sourceFontSize = 13
        try run("increaseFontSize:")
        #expect(Preferences.shared.sourceFontSize == 14)
        try run("resetFontSize:")
        #expect(Preferences.shared.sourceFontSize == nil)
        // Find ▸ Find and Replace in Workspace…: the Find navigator in Replace mode.
        try run("findAndReplaceInWorkspace:")
        #expect(m.navigator == .find && m.find.mode == .replace)
        // Find in Selected File…: the open file's scope.
        try run("findInSelectedGroups:")
        if case .group = m.find.scope {} else { Issue.record("scope \(m.find.scope)") }
        // View ▸ Inspectors ▸ History, Filter in Navigator.
        try run("showInspector:", tag: 1)
        #expect(m.languageFeatures.inspectorTab == .history)
        let focus = m.menuCoverage.filterFocusCount
        try run("filterInNavigator:")
        #expect(m.menuCoverage.filterFocusCount == focus + 1)
        // Find Next is enabled with a source file (as macOS); with no query it shows the find bar.
        m.findBar.isShown = false
        try run("performFindPanelAction:", tag: 2)
        #expect(m.findBar.isShown)
        // Show in Finder: the file manager.
        var revealed: URL?
        m.navigatorState.revealInFiles = { revealed = $0 }
        try run("showInFinder:")
        #expect(revealed?.path == file)
        // Open in Next Editor Pane: a second pane with the file.
        try run("openInNextEditorPane:")
        #expect(m.panes.panes.count == 2)
        // New File from Clipboard: "File" with the clipboard's text.
        clipboard = "// from the clipboard\n"
        try run("newFileFromClipboard:")
        #expect(m.document?.name == "File" && m.editor?.buffer.text == "// from the clipboard\n")
        app.closeWorkspace()
    }

    /// Editor ▸ Code Folding (B6-TEXT's folding, P-060): a command per
    /// selector, in the Editor menu with the macOS shortcuts; disabled until
    /// a source editor's view is there to fold.
    @Test func codeFoldingCommandsReachTheEditor() throws {
        let folding = ShellCommand.allCases.filter(\.isFolding)
        #expect(folding.map(\.action.selector) == EditorFoldingCommands.selectors)
        #expect(folding.allSatisfy { $0.menu == "Editor" && $0.menuCommand != nil })
        #expect(ShellCommand.fold.shortcut?.text == "⌥⌘←" && ShellCommand.unfoldMethodsAndFunctions.shortcut?.text == "⌥⇧⌘→")
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.open(pkg.path("Sources/DemoCore/Greeting.swift"))
        #expect(m.isEnabled(.fold) == m.canFold)
    }

    /// Round 2 (OpenViews' window controls and panels, owner decision 17):
    /// View ▸ Enter Full Screen, Window ▸ Minimize, Zoom, Bring All to Front,
    /// Edit ▸ Format ▸ Show Fonts / Show Colors and Ycode ▸ Show All are
    /// enabled (the view layer performs them); Hide Others stays disabled,
    /// as no Linux back end can hide other applications' windows.
    @Test func windowItemsPanelsAndShowAll() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let app = try Self.app(pkg)
        app.workspace?.open(pkg.path("Sources/DemoCore/Greeting.swift"))
        func row(_ a: String) -> ShellMenuRow? { ShellMenuModel.rows(app).first { $0.action == a } }
        for a in MenuCoverage.viewLayerActions { #expect(row(a)?.isEnabled == true, "\(a)") }
        #expect(row("hideOtherApplications:")?.isEnabled == false)
        // The same key equivalents as the macOS menus (Show Fonts ⌃⇧⌘T, never ⌘T).
        #expect(row("orderFrontFontPanel:")?.shortcut == "⌃⇧⌘T" && row("newTab:")?.shortcut == "⌘T")
        #expect(row("toggleWorkspaceFullScreen:")?.title == "Enter Full Screen" && MenuCoverage.fullScreenTitle(true) == "Exit Full Screen")
        app.closeWorkspace()
    }

    /// Fix round 2: SwiftPM's Linux test runners count as test processes
    /// (no user data written), and so does this one.
    @Test func linuxTestRunnersAreTestProcesses() {
        #expect(IDEProcess.isTestProcess(named: "YcodeIDEShellTests-test-runner", environment: [:]))
        #expect(IDEProcess.isTestProcess(named: "ycode-PackageTests", environment: [:]))
        #expect(!IDEProcess.isTestProcess(named: "ycode-ide", environment: [:]))
        #expect(IDEProcess.isTestProcess)
    }

    /// Fix round 2: Editor ▸ Syntax Coloring recolours the open file; the
    /// check follows the choice (Default for File Type while there is none).
    @Test func syntaxColoringItems() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let app = try Self.app(pkg)
        let m = try #require(app.workspace)
        m.open(pkg.path("Sources/DemoCore/Greeting.swift"))
        let b = try #require(m.editor?.buffer)
        func item(_ tag: Int) throws -> MenuCommand {
            try #require(ShellCommand.table.first { $0.action == "setSyntaxColoring:" && $0.tag == tag })
        }
        let json = EditorMenu.syntaxTag(.json)
        #expect(ShellMenuModel.checked(try item(EditorMenu.defaultSyntaxTag), app: app) == true)
        #expect(ShellMenuModel.isEnabled(try item(json), app: app))
        ShellMenuModel.perform(try item(json), app: app)
        #expect(b.coloringOverride == .json && b.language == .json)
        #expect(ShellMenuModel.checked(try item(json), app: app) == true)
        #expect(ShellMenuModel.checked(try item(EditorMenu.defaultSyntaxTag), app: app) == false)
        ShellMenuModel.perform(try item(EditorMenu.defaultSyntaxTag), app: app)
        #expect(b.coloringOverride == nil && b.language == .swift)
        app.closeWorkspace()
    }

    /// Review S1: Format File's result goes into the file that was
    /// formatted, also when another file is focused by the time
    /// `swift-format` returns.
    @Test func swiftFormatWritesTheFileItFormatted() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let tool = pkg.url.deletingLastPathComponent().appendingPathComponent("fake-swift-format")
        let started = pkg.url.deletingLastPathComponent().appendingPathComponent("format-started")
        try "#!/bin/sh\ncat > /dev/null\ntouch '\(started.path)'\nsleep 1\nprintf '// formatted\\n'\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let saved = WorkspaceShellModel.swiftFormatTool
        WorkspaceShellModel.swiftFormatTool = { tool }
        defer { WorkspaceShellModel.swiftFormatTool = saved }
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        m.open(pkg.path("Sources/DemoCore/Greeting.swift"))
        let formatted = try #require(m.editor)
        let run = Task { await m.formatWithSwiftFormat(selectionOnly: false) }
        // Another file is focused while the tool runs.
        while !FileManager.default.fileExists(atPath: started.path) { try await Task.sleep(nanoseconds: 20_000_000) }
        m.open(pkg.path("Sources/Demo/main.swift"))
        let other = try #require(m.editor)
        let before = other.buffer.text
        #expect(await run.value)
        #expect(formatted.buffer.text == "// formatted\n")
        #expect(other.buffer.text == before)
        #expect(m.editedPaths.contains(formatted.path) && !m.editedPaths.contains(other.path))
    }

    /// Review S7: a document closed while `swift-format` runs gets no
    /// result (nothing left edited that Save All cannot reach).
    @Test func swiftFormatDropsTheResultForAClosedDocument() async throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let tool = pkg.url.deletingLastPathComponent().appendingPathComponent("fake-swift-format")
        let started = pkg.url.deletingLastPathComponent().appendingPathComponent("format-started")
        try "#!/bin/sh\ncat > /dev/null\ntouch '\(started.path)'\nsleep 1\nprintf '// formatted\\n'\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let saved = WorkspaceShellModel.swiftFormatTool
        WorkspaceShellModel.swiftFormatTool = { tool }
        defer { WorkspaceShellModel.swiftFormatTool = saved }
        let m = try WorkspaceShellModel(url: pkg.url, engine: ScriptedEngine(lines: [], issues: []))
        let path = pkg.path("Sources/DemoCore/Greeting.swift")
        m.open(path)
        let run = Task { await m.formatWithSwiftFormat(selectionOnly: false) }
        while !FileManager.default.fileExists(atPath: started.path) { try await Task.sleep(nanoseconds: 20_000_000) }
        m.closeCurrentDocument()
        #expect(await run.value == false)
        #expect(!m.editedPaths.contains(path))
    }

    /// Review S5: Target Membership rows selected on one file do not act
    /// on the next file inspected.
    @Test func membershipSelectionBelongsToItsFile() throws {
        let s = try ShellNavigatorSample()
        defer { s.remove() }
        let m = s.model
        m.open(s.path("Nav/Helpers.swift"))
        let nav = try #require(m.inspectedMemberships.first { $0.isMember })
        m.toggleMembershipSelection(nav.targetID)
        #expect(m.canRemoveSelectedMemberships)
        m.open(s.path("Nav/Model.swift"))   // a member of the same target
        #expect(!m.canRemoveSelectedMemberships && m.membershipSelection.isEmpty)
        m.removeSelectedMemberships()
        #expect(m.inspectedMemberships.first { $0.targetID == nav.targetID }?.isMember == true)
    }

    /// With `YCODE_B6_MENU_ROWS=<file>`: the Linux menu bar's rows with a
    /// Swift file focused (path, title, enabled), for the docs' coverage
    /// table; the macOS side is `ParityMenuCompareTests`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["YCODE_B6_MENU_ROWS"] != nil)) func writeMenuRows() throws {
        let pkg = try TempPackage()
        defer { pkg.remove() }
        let app = try Self.app(pkg)
        let m = try #require(app.workspace)
        m.open(pkg.path("Sources/DemoCore/Greeting.swift"))
        m.editor?.buffer.setCaret(30)
        let rows = ShellMenuModel.rows(app).filter { !$0.isSubmenu }
        let text = rows.map { "\($0.path)\t\($0.title)\t\($0.action)\t\($0.tag)\t\($0.isEnabled ? "enabled" : "disabled")" }.joined(separator: "\n")
        try text.write(toFile: ProcessInfo.processInfo.environment["YCODE_B6_MENU_ROWS"]!, atomically: true, encoding: .utf8)
        app.closeWorkspace()
    }
}
